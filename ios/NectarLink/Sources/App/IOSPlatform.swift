// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import NectarLinkCore
import UIKit
import UniformTypeIdentifiers

/// O que o app faz para o core (`trait Platform`, core/nectarlink-ffi/src/lib.rs:3220).
///
/// São 78 métodos. No MVP do iPhone só a área de transferência e os links
/// vindos do PC fazem algo de verdade; o resto devolve false, vazio, nil ou
/// "não disponível", com o comentário "fora do MVP (plano ios-nectarlink.md)".
/// As assinaturas foram geradas a partir do Rust (lib.rs:3220-3528) por
/// script e conferidas por leitura; o arquivo não foi compilado aqui.
///
/// Todos os métodos rodam em threads do core. Nunca usar
/// `DispatchQueue.main.sync` aqui: se a main estiver presa numa chamada
/// síncrona ao core, trava tudo.
final class IOSPlatform: Platform, @unchecked Sendable {
    private let signals: AsyncStream<AppSignal>.Continuation
    private let lock = NSLock()
    /// `changeCount` da área de transferência logo depois de pôr uma senha
    /// (`setClipboardPrivate`): só limpa se ninguém copiou outra coisa depois.
    /// Ler `.string` para comparar mostraria o aviso de "colou de" do iOS.
    private var privateChangeCount: Int?

    init(signals: AsyncStream<AppSignal>.Continuation) {
        self.signals = signals
    }

    // MARK: - MVP: área de transferência

    // lib.rs:3235
    func setClipboard(text: String) -> Bool {
        UIPasteboard.general.string = text
        return true
    }

    // lib.rs:3238
    func setClipboardRich(text: String, html: String?, rtf: String?) -> Bool {
        var item: [String: Any] = [UTType.utf8PlainText.identifier: text]
        if let html {
            item[UTType.html.identifier] = html
        }
        if let rtf, let data = rtf.data(using: .utf8) {
            item[UTType.rtf.identifier] = data
        }
        UIPasteboard.general.setItems([item], options: [:])
        return true
    }

    // lib.rs:3241
    func setClipboardPrivate(text: String) -> Bool {
        let pasteboard = UIPasteboard.general
        // Só neste aparelho (sem Handoff) e some sozinho em 2 minutos.
        pasteboard.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(120),
            ]
        )
        lock.lock()
        privateChangeCount = pasteboard.changeCount
        lock.unlock()
        return true
    }

    // lib.rs:3243
    func clearClipboardPrivate(text: String) {
        let pasteboard = UIPasteboard.general
        lock.lock()
        let saved = privateChangeCount
        privateChangeCount = nil
        lock.unlock()
        if let saved, pasteboard.changeCount == saved {
            pasteboard.items = []
        }
    }

    // lib.rs:3246
    // O tipo vem da imagem decodificada, não do `mime`: se o PC mandar "png"
    // com bytes de jpeg (ou o contrário), a área de transferência não fica
    // com um tipo errado. O `mime` fica na assinatura porque o protocolo pede.
    func setClipboardImage(mime: String, bytes: Data) -> Bool {
        guard let image = UIImage(data: bytes) else { return false }
        UIPasteboard.general.image = image
        return true
    }

    // MARK: - MVP: link vindo do PC

    // lib.rs:3261. O core já conferiu que é http ou https. Não abre sozinho:
    // a tela mostra o link e o botão "Abrir" (o iOS só abre com o app na frente).
    func openLink(fromId: String, url: String) -> Bool {
        guard URL(string: url) != nil else { return false }
        signals.yield(.linkFromPc(fromId: fromId, url: url))
        return true
    }

    // MARK: - Fora do MVP (plano ios-nectarlink.md)
    //
    // O iOS não deixa app comum fazer o que estes pedem (tocar no silencioso,
    // ler notificações, SMS, ligações, espelhar a tela, controlar o aparelho)
    // ou o MVP ainda não faz (fotos, arquivos do aparelho, câmera, microfone).
    // Os que lançam erro usam o caso "Unsupported" do erro que o Rust declara.

    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3222
    func startRinging() {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3223
    func stopRinging() {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3225
    func dismissNotification(key: String) throws { throw NectarLinkCore.NotificationFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3228
    func runNotificationAction(key: String, action: String, reply: String?) throws { throw NectarLinkCore.NotificationFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3249
    func mediaCommand(player: String, action: NectarLinkCore.MediaAction, position: UInt64?) throws { throw NectarLinkCore.MediaFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3258
    func adbMayBeConnected() -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3266
    func watchOffered(fromId: String, player: String, title: String?, file: NectarLinkCore.WatchFileOffer?) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3275
    func taskNotify(fromId: String, task: NectarLinkCore.TaskNotify) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3281
    func openPhoto(id: String, shows: [String]) -> NectarLinkCore.FileToSend? { return nil }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3284
    func photoAlbums() -> [NectarLinkCore.PhotoAlbum] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3290
    func photoList(album: String?, before: Int64?, beforeId: String, limit: UInt32) -> [NectarLinkCore.PhotoItem] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3299
    func photoThumbs(ids: [String]) -> [NectarLinkCore.PhotoThumb] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3301
    func photoDelete(ids: [String]) -> UInt32 { return 0 }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3304
    func callCommand(id: String, command: NectarLinkCore.CallCommand) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3307
    func callLog(before: Int64?, limit: UInt32) -> [NectarLinkCore.CallLogEntry] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3310
    func callDial(number: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3312
    func callSims() -> [NectarLinkCore.CallSim] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3314
    func callDialOn(number: String, sim: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3317
    func contacts(query: String?, offset: UInt32, limit: UInt32) -> [NectarLinkCore.Contact] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3320
    func diagFacts() -> NectarLinkCore.ReportDevice? { return nil }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3326
    func mirrorRequested(pcId: String, options: NectarLinkCore.MirrorOptions) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3328
    func appUninstallRequested(pcId: String, pkg: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3333
    func appManageRequested(pcId: String, pkg: String, action: String) -> NectarLinkCore.AppManageResult { return .unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3335
    func mirrorStopRequested(pcId: String, session: UInt32) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3337
    func mirrorKeyframeRequested(pcId: String, session: UInt32) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3340
    func mirrorResizeRequested(pcId: String, session: UInt32, width: UInt32, height: UInt32, zoom: UInt32) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3342
    func mirrorPowerRequested(pcId: String, stayAwake: Bool, screenOff: Bool) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3344
    func mirrorRotateRequested(pcId: String, landscape: Bool) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3347
    func mirrorSoundRequested(pcId: String, on: Bool) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3349
    func mirrorVolumeChanged(pcId: String, level: UInt8) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3352
    func mirrorInput(pcId: String, session: UInt32, input: NectarLinkCore.MirrorInputEvent) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3357
    func pointerEnter(pcId: String, edge: String, y: Float) -> NectarLinkCore.PointerScreen? { return nil }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3360
    func pointerMove(pcId: String, dx: Int32, dy: Int32, buttons: UInt8, wheel: Int8) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3362
    func pointerWhere(pcId: String) -> NectarLinkCore.PointerPosition? { return nil }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3364
    func pointerLeave(pcId: String) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3368
    func webcamRequested(pcId: String, options: NectarLinkCore.WebcamOptions) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3370
    func webcamStopRequested(pcId: String) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3373
    func micRequested(pcId: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3375
    func micStopRequested(pcId: String) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3381
    func proximityAllowOnce(pcId: String, pcName: String, what: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3384
    func callAudioRequested(pcId: String, callId: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3386
    func callAudioStopRequested(pcId: String) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3388
    func webcamKeyframeRequested(pcId: String) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3391
    func cameraCaptureRequested(pcId: String, requestId: String, mode: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3393
    func cameraCaptureCancelled(pcId: String, requestId: String) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3396
    func phoneApps(withOff: Bool) -> [NectarLinkCore.PhoneApp] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3398
    func smsThreads(limit: UInt32) -> [NectarLinkCore.SmsThread] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3401
    func smsMessages(thread: String, before: Int64?, limit: UInt32) -> [NectarLinkCore.SmsMessage] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3404
    func smsSend(to: [String], body: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3407
    func sendSmsWithAttachments(to: [String], body: String, attachments: [NectarLinkCore.SmsAttachment]) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3414
    func smsSims() -> [NectarLinkCore.CallSim] { return [] }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3416
    func smsSendOn(to: [String], body: String, attachments: [NectarLinkCore.SmsAttachment], sim: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3426
    func smsSendGroup(to: [String], body: String, attachments: [NectarLinkCore.SmsAttachment], sim: String?) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3436
    func smsMarkRead(thread: String) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3440
    func smsMarkUnread(thread: String, message: String?) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3446
    func smsDelete(thread: String, messages: [String], before: Int64?) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3448
    func smsPart(id: String) -> NectarLinkCore.SmsPartData? { return nil }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3452
    func setPhoneToggle(id: String, value: NectarLinkCore.PhoneToggleValue) -> Bool { return false }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3456
    func phoneWallpaper() -> NectarLinkCore.PhoneWallpaper { return NectarLinkCore.PhoneWallpaper(jpeg: nil, why: "store") }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3463
    func unlockWrap(pc: String, pcName: String, userName: String, user: String, key: Data) throws -> Data { throw NectarLinkCore.UnlockRefusal.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3474
    func unlockUnwrap(pc: String, pcName: String, userName: String, user: String, wrapped: Data) throws -> Data { throw NectarLinkCore.UnlockRefusal.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3484
    func unlockForget(pc: String, user: String?) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3486
    func linuxUnlockEnroll(pc: String, pcName: String, userName: String, uid: UInt32, timeoutMs: UInt64, attempt: NectarLinkCore.LinuxUnlockAttempt) throws -> Data { throw NectarLinkCore.UnlockRefusal.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3496
    func linuxUnlockSign(pc: String, uid: UInt32, transcript: Data, attempt: NectarLinkCore.LinuxUnlockAttempt) throws -> Data { throw NectarLinkCore.UnlockRefusal.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3504
    func linuxUnlockForget(pc: String, uid: UInt32?) {}
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3506
    func storageList(path: String) throws -> [NectarLinkCore.StorageEntry] { throw NectarLinkCore.StorageFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3508
    func storageOpenRead(path: String) throws -> NectarLinkCore.StorageReadFile { throw NectarLinkCore.StorageFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3511
    func storageWrite(path: String, stagedPath: String, modified: Int64?) throws -> NectarLinkCore.StorageWriteDone { throw NectarLinkCore.StorageFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3518
    func storageMkdir(path: String) throws { throw NectarLinkCore.StorageFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3522
    func storageRename(from: String, to: String, replace: Bool) throws { throw NectarLinkCore.StorageFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3525
    func storageDelete(path: String, confirmed: Bool) throws { throw NectarLinkCore.StorageFailure.Unsupported }
    // fora do MVP (plano ios-nectarlink.md) · lib.rs:3528
    func deviceInput(peer: String, input: NectarLinkCore.DeviceInput) -> Bool { return false }
}
