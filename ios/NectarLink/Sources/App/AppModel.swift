// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import NectarLinkCore
import SwiftUI
import UIKit

/// Estado da tela e única dona do `NectarlinkNode` (um por processo, como no
/// Android: Core.kt). Vive na main; o core é chamado fora dela quando bloqueia.
@MainActor
final class AppModel: ObservableObject {
    enum CoreStatus: Equatable {
        case stopped
        case starting
        case running
        case failed(String)
    }

    enum PairingStage: Equatable {
        case idle
        case joining
        /// Só aparece se o PC pedir comparação de código (fluxo "por perto").
        case comparing(peer: String, code: String)
        case confirmed
        case paired(name: String)
        case failed(String)
    }

    struct IncomingLink: Identifiable, Equatable {
        let id = UUID()
        let fromName: String
        let url: String
    }

    @Published private(set) var status: CoreStatus = .stopped
    @Published private(set) var devices: [String: PairedDevice] = [:]
    @Published private(set) var deviceId: String = ""
    @Published private(set) var hasLocalNetwork = true
    @Published var pairing: PairingStage = .idle
    @Published var incomingLink: IncomingLink?
    @Published var message: String?
    @Published var awayMode: Bool {
        didSet {
            UserDefaults.standard.set(awayMode, forKey: Self.awayKey)
            node?.setAwayMode(enabled: awayMode)
        }
    }

    private static let awayKey = "awayMode"
    private var node: NectarlinkNode?
    private var signalTask: Task<Void, Never>?
    private let network = NetworkWatcher()
    private static var loggingStarted = false

    init() {
        // Ligado por padrão: sem mDNS no iPhone (ver README), o relay é o
        // caminho que acha o PC quando o link não traz um endereço que funcione.
        // O core só usa o relay com isto ligado (node.rs: internet_on).
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.awayKey) == nil {
            defaults.set(true, forKey: Self.awayKey)
        }
        awayMode = defaults.bool(forKey: Self.awayKey)
    }

    var sortedDevices: [PairedDevice] {
        devices.values.sorted { $0.info.name.localizedCaseInsensitiveCompare($1.info.name) == .orderedAscending }
    }

    func name(of id: String) -> String {
        devices[id]?.info.name ?? "Computador"
    }

    // MARK: - Ciclo de vida

    /// Liga o core uma vez. `NectarlinkNode.start` bloqueia: roda fora da main.
    func start() {
        guard node == nil, status != .starting else { return }
        status = .starting

        let (stream, continuation) = AsyncStream<AppSignal>.makeStream()
        signalTask?.cancel()
        signalTask = Task { [weak self] in
            for await signal in stream {
                self?.handle(signal)
            }
        }

        let platform = IOSPlatform(signals: continuation)
        let listener = CoreEventListener(signals: continuation)
        let protector = KeychainKeyProtector()
        let device = AppInfo.deviceInfo()
        let away = awayMode
        let startLogging = !Self.loggingStarted
        Self.loggingStarted = true

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let paths = try AppPaths.prepare()
                if startLogging {
                    // lib.rs:6329
                    initLogging(
                        filter: "info,iroh=warn,swarm_discovery=error",
                        diagDir: paths.diag,
                        dataDir: paths.data,
                        version: AppInfo.version
                    )
                }
                // lib.rs:4214. usbPort nil: o túnel USB é do adb do Android.
                let options = NodeOptions(
                    dataDir: paths.data,
                    device: device,
                    appVersion: AppInfo.version,
                    power: .basic,
                    awayMode: away,
                    usbOnly: false,
                    downloadsDir: paths.downloads,
                    usbPort: nil
                )
                // lib.rs:4411 (bloqueia).
                let started = try NectarlinkNode.start(
                    options: options,
                    platform: platform,
                    keyProtector: protector,
                    listener: listener
                )
                // lib.rs:5178: o que este iPhone oferece além do básico.
                await started.updatePower(power: .basic, capabilities: AppInfo.capabilities)
                // lib.rs:4553
                let paired = (try? started.pairedDevices()) ?? []
                await self?.didStart(started, paired: paired)
            } catch {
                await self?.startFailed(error)
            }
        }
    }

    private func didStart(_ started: NectarlinkNode, paired: [PairedDevice]) {
        node = started
        deviceId = started.deviceId()
        devices = Dictionary(paired.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        status = .running
        network.start { [weak self] local in
            // Fila do monitor de rede, fora da main.
            started.setLocalNetwork(available: local)
            Task { await started.networkChanged() }
            Task { @MainActor in self?.hasLocalNetwork = local }
        }
    }

    private func startFailed(_ error: Error) {
        status = .failed(Self.describe(error))
    }

    /// O app voltou para a frente: religa o que caiu enquanto o iOS o suspendia.
    func becameActive() {
        guard let node else {
            start()
            return
        }
        Task {
            await node.networkChanged()
            await node.refresh()
        }
    }

    // MARK: - Pareamento

    /// Pareia com o link do QR do PC (`nectarlink://pair?...`), colado ou
    /// aberto pela câmera do iPhone (esquema registrado no Info.plist).
    func join(link: String) {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let node else {
            pairing = .failed("O NectarLink ainda está iniciando. Tente de novo em instantes.")
            return
        }
        pairing = .joining
        Task {
            do {
                // lib.rs:4511
                try await node.pairingJoin(link: trimmed)
                if pairing == .joining {
                    // O evento Paired normalmente chega antes; isto cobre o contrário.
                    await reloadDevices()
                    pairing = .paired(name: "computador")
                }
            } catch {
                if case .joining = pairing {
                    pairing = .failed(Self.describe(error))
                }
            }
        }
    }

    func confirmCode(_ matches: Bool) {
        guard let node, case .comparing = pairing else { return }
        pairing = matches ? .confirmed : .failed("Você disse que os códigos não batem.")
        Task {
            do {
                // lib.rs:4525 (síncrona: roda fora da main).
                try await Task.detached { try node.pairingConfirm(codesMatch: matches) }.value
            } catch {
                if matches { pairing = .failed(Self.describe(error)) }
            }
        }
    }

    /// Fecha a tela de pareamento: abandona o que estiver no meio.
    func endPairing() {
        let wasPaired: Bool
        if case .paired = pairing { wasPaired = true } else { wasPaired = false }
        pairing = .idle
        guard !wasPaired, let node else { return }
        // lib.rs:4529
        Task.detached { node.pairingCancel() }
    }

    // MARK: - Computadores

    func unpair(_ id: String) {
        guard let node else { return }
        Task {
            do {
                // lib.rs:4557
                try await node.unpair(id: id)
                devices.removeValue(forKey: id)
            } catch {
                message = Self.describe(error)
            }
        }
    }

    /// Manda o texto copiado no iPhone para o PC. Ler a área de transferência
    /// mostra o aviso do iOS ("colou de"), por isso só com o toque do usuário.
    func sendClipboard(to id: String) {
        guard let node else { return }
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            message = "A área de transferência do iPhone não tem texto."
            return
        }
        Task {
            do {
                // lib.rs:4929
                try await node.sendClipboard(id: id, text: text)
                message = "Texto enviado para \(name(of: id))."
            } catch {
                message = Self.describe(error)
            }
        }
    }

    /// Abre um link no navegador do PC.
    func sendLink(_ url: String, to id: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let node, !trimmed.isEmpty else { return }
        Task {
            do {
                // lib.rs:5348
                try await node.openLink(id: id, url: trimmed)
                message = "Link aberto em \(name(of: id))."
            } catch {
                message = Self.describe(error)
            }
        }
    }

    func openIncomingLink() {
        guard let link = incomingLink, let url = URL(string: link.url) else { return }
        incomingLink = nil
        UIApplication.shared.open(url)
    }

    private func reloadDevices() async {
        guard let node else { return }
        let paired = await Task.detached { (try? node.pairedDevices()) ?? [] }.value
        devices = Dictionary(paired.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    // MARK: - Eventos do core

    private func handle(_ signal: AppSignal) {
        switch signal {
        case .linkFromPc(let fromId, let url):
            incomingLink = IncomingLink(fromName: name(of: fromId), url: url)
        case .core(let event):
            handle(event)
        }
    }

    private func handle(_ event: NectarLinkCore.Event) {
        switch event {
        case .deviceAdded(let device):
            devices[device.id] = device
        case .paired(let device):
            devices[device.id] = device
            pairing = .paired(name: device.info.name)
        case .deviceRemoved(let id):
            devices.removeValue(forKey: id)
        case .linkChanged(let id, let link):
            devices[id]?.link = link
        case .peerInfoChanged(let id, let info):
            devices[id]?.info = info
        case .reconnectChanged(let id, let on):
            devices[id]?.reconnect = on
        case .pairingCode(let peer, let code):
            pairing = .comparing(peer: peer, code: code)
        case .pairingFailed(let failure):
            pairing = .failed(Self.describe(failure))
        case .clipboardReceived(let id):
            message = "\(name(of: id)) pôs um texto na área de transferência."
        default:
            // Os outros eventos são de recursos fora do MVP (plano ios-nectarlink.md).
            break
        }
    }

    // MARK: - Textos

    static func describe(_ link: NectarLinkCore.Link) -> String {
        switch link {
        case .offline(let lastSeen):
            guard let lastSeen else { return "Desconectado" }
            let date = Date(timeIntervalSince1970: TimeInterval(lastSeen))
            let when = date.formatted(.relative(presentation: .named))
            return "Desconectado · visto \(when)"
        case .connecting:
            return "Conectando…"
        case .online(let relayed, let usb, let bluetooth, _, let rttMs):
            let path = relayed ? "pelo relay" : (usb ? "pelo cabo" : (bluetooth ? "pelo Bluetooth" : "na rede local"))
            return "Conectado \(path) · \(rttMs) ms"
        }
    }

    static func isOnline(_ link: NectarLinkCore.Link) -> Bool {
        if case .online = link { return true }
        return false
    }

    static func describe(_ failure: PairingFailure) -> String {
        switch failure {
        case .rejected: return "O computador recusou o pareamento."
        case .declined: return "O pareamento foi cancelado."
        case .expired: return "O código de pareamento expirou. Gere um novo no computador."
        case .unreachable: return "Não deu para alcançar o computador. Confira a rede ou ligue “Conectar fora de casa”."
        case .notPairing: return "O computador não está na tela de pareamento."
        case .other(let message): return "Falhou: \(message)"
        }
    }

    static func describe(_ error: Error) -> String {
        guard let error = error as? NectarlinkError else {
            return error.localizedDescription
        }
        switch error {
        case .InvalidPairingLink: return "Isso não é um link de pareamento do NectarLink."
        case .Offline: return "O computador está desconectado."
        case .NotPaired: return "Este computador não está pareado."
        case .Denied, .Declined: return "O computador recusou."
        case .Timeout: return "Tempo esgotado."
        case .Unsupported: return "O computador não aceita isso."
        case .VersionTooOld(let thisDevice):
            return thisDevice ? "Este app está desatualizado para essa conexão." : "O NectarLink do computador está desatualizado."
        case .Network(let reason): return "Erro de rede: \(reason)"
        case .Storage(let reason): return "Erro ao gravar: \(reason)"
        case .Internal(let reason): return "Erro interno: \(reason)"
        default: return String(describing: error)
        }
    }
}

/// Dados fixos do app e do aparelho.
enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.6"
    }

    /// O que este iPhone oferece aos PCs, além do que o core já põe sozinho
    /// (docs/protocol/capabilities.md). Só a área de transferência no MVP.
    static let capabilities = ["clip.write", "clip.share"]

    /// lib.rs:64. No iOS 16+ `UIDevice.name` devolve o genérico "iPhone"
    /// (o nome real pede um entitlement que a conta grátis não tem).
    @MainActor
    static func deviceInfo() -> DeviceInfo {
        DeviceInfo(
            name: UIDevice.current.name,
            kind: .phone,
            os: "ios",
            osVersion: UIDevice.current.systemVersion,
            model: modelIdentifier(),
            accent: nil,
            screen: nil,
            installId: nil
        )
    }

    /// Ex.: "iPhone15,4".
    private static func modelIdentifier() -> String? {
        var info = utsname()
        uname(&info)
        let id = withUnsafeBytes(of: &info.machine) { raw -> String in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        return id.isEmpty ? nil : id
    }
}
