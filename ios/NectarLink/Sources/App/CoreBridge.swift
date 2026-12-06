// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network
import NectarLinkCore

/// O que chega das threads do core (eventos e pedidos da Platform) para a
/// tela, em ordem, por um único `AsyncStream`.
enum AppSignal {
    case core(NectarLinkCore.Event)
    case linkFromPc(fromId: String, url: String)
}

/// Recebe os eventos do core (`trait EventListener`, lib.rs:3540) numa
/// thread do core e só repassa: o Rust pede para não bloquear.
final class CoreEventListener: EventListener, @unchecked Sendable {
    private let signals: AsyncStream<AppSignal>.Continuation

    init(signals: AsyncStream<AppSignal>.Continuation) {
        self.signals = signals
    }

    // lib.rs:3541
    func onEvent(event: NectarLinkCore.Event) {
        signals.yield(.core(event))
    }
}

/// Mudança de rede do iPhone para o core, como o Android faz em
/// Core.applyDialing (setLocalNetwork) e nos callbacks de rede (networkChanged).
///
/// - `setLocalNetwork(available:)` (lib.rs:5194): true com Wi-Fi, cabo ou
///   VPN (`.other`); sem isso e sem o modo fora de casa, o core não disca.
/// - `networkChanged()` (lib.rs:5990): a cada troca de caminho, para o iroh
///   refazer endereços e religar as sessões.
/// `setLanAddresses` (lib.rs:5202) não é usado: o core só o lê no Android.
final class NetworkWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "app.nectarlink.ios.network")
    private var lastSignature: String?

    /// `onChange(local)` roda na fila do monitor.
    func start(onChange: @escaping @Sendable (Bool) -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let local = path.status == .satisfied
                && (path.usesInterfaceType(.wifi)
                    || path.usesInterfaceType(.wiredEthernet)
                    || path.usesInterfaceType(.other))
            // Só avisa quando algo muda de fato (o monitor repete caminhos iguais).
            let signature = "\(path.status)|\(local)|\(path.availableInterfaces.map { "\($0.name)" }.joined(separator: ","))"
            if signature == self.lastSignature { return }
            self.lastSignature = signature
            onChange(local)
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor.cancel()
    }
}

/// Pastas do app. A do core fica fora do backup do iCloud/iTunes, como o
/// `noBackupFilesDir` do Android: a chave AES do Keychain é "ThisDeviceOnly"
/// e não volta num backup, então uma identidade restaurada nunca abriria.
enum AppPaths {
    static func prepare() throws -> (data: String, diag: String, downloads: String) {
        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let caches = try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var core = support.appendingPathComponent("core", isDirectory: true)
        let diag = support.appendingPathComponent("diag", isDirectory: true)
        let received = caches.appendingPathComponent("received", isDirectory: true)
        for dir in [core, diag, received] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try core.setResourceValues(values)
        return (core.path, diag.path, received.path)
    }
}
