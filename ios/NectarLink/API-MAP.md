# API-MAP: app iOS ↔ core Rust (UniFFI 0.33)

Toda chamada do app ao core e todo método que o core chama no app. Fonte: `core/nectarlink-ffi/src/lib.rs` no commit 4b4cd28. O app não foi compilado (Windows, sem Xcode): os nomes Swift abaixo são os que o UniFFI 0.33 deve gerar, derivados das assinaturas Rust e das regras do gerador Swift, conferidas no código do uniffi-rs v0.33.0.

## Regras de nome usadas (uniffi-rs v0.33.0, `bindings/swift`)

- Funções, métodos, argumentos e campos: snake_case vira lowerCamelCase (`codes_match` → `codesMatch`). Os rótulos dos argumentos aparecem (`omit_argument_labels = false`).
- Trait com `#[uniffi::export(with_foreign)]` vira `public protocol <Nome>: AnyObject, Sendable`. A classe que embrulha a implementação em Rust se chama `<Nome>Impl` (`object_names` em `gen_swift/mod.rs`). Por isso o app declara `final class IOSPlatform: Platform, @unchecked Sendable`.
- Variante de enum comum: lowerCamelCase (`PowerLevel::Basic` → `.basic`). Variante de **erro** (`uniffi::Error`): UpperCamelCase (`StorageFailure::Unsupported` → `.Unsupported`, filtro `error_variant_swift_quoted`).
- `Result<T, E>` vira `throws` sem tipo (macro `throws`). `Result<T>` sem `E` usa `NectarlinkError` (lib.rs:2389).
- Construtor nomeado (`#[uniffi::constructor] fn start`) vira `public static func start(...)`.
- Tipos: `Vec<u8>` → `Data`; `Vec<T>` → `[T]`; `Option<T>` → `T?`; `u8/u16/u32/u64` → `UInt8/UInt16/UInt32/UInt64`; `i8/i16/i32/i64` → `Int8/Int16/Int32/Int64`; `f32` → `Float`; `Arc<Objeto>` → a classe do objeto.
- Campos de record são `var` (`generate_immutable_records = false`), por isso `devices[id]?.link = link` compila.

## Funções e métodos do core que o app chama

| Símbolo Swift esperado | Assinatura Rust | Arquivo:linha | Onde no app |
|---|---|---|---|
| `initLogging(filter: String, diagDir: String, dataDir: String, version: String)` | `pub fn init_logging(filter: String, diag_dir: String, data_dir: String, version: String)` | lib.rs:6329 | AppModel.start |
| `NectarlinkNode.start(options: NodeOptions, platform: Platform, keyProtector: KeyProtector, listener: EventListener) throws -> NectarlinkNode` | `#[uniffi::constructor] pub fn start(options: NodeOptions, platform: Arc<dyn Platform>, key_protector: Arc<dyn KeyProtector>, listener: Arc<dyn EventListener>) -> Result<Arc<Self>>` | lib.rs:4410-4416 | AppModel.start (em `Task.detached`: bloqueia) |
| `NectarlinkNode.deviceId() -> String` | `pub fn device_id(&self) -> String` | lib.rs:4481 | AppModel.didStart |
| `NectarlinkNode.updatePower(power: PowerLevel, capabilities: [String]) async` | `pub async fn update_power(&self, power: PowerLevel, mut capabilities: Vec<String>)` | lib.rs:5178 | AppModel.start (`.basic`, `["clip.write", "clip.share"]`) |
| `NectarlinkNode.pairedDevices() throws -> [PairedDevice]` | `pub fn paired_devices(&self) -> Result<Vec<PairedDevice>>` | lib.rs:4553 | AppModel.start, reloadDevices (fora da main) |
| `NectarlinkNode.pairingJoin(link: String) async throws` | `pub async fn pairing_join(&self, link: String) -> Result<()>` | lib.rs:4511 | AppModel.join |
| `NectarlinkNode.pairingConfirm(codesMatch: Bool) throws` | `pub fn pairing_confirm(&self, codes_match: bool) -> Result<()>` | lib.rs:4525 | AppModel.confirmCode |
| `NectarlinkNode.pairingCancel()` | `pub fn pairing_cancel(&self)` | lib.rs:4529 | AppModel.endPairing |
| `NectarlinkNode.unpair(id: String) async throws` | `pub async fn unpair(&self, id: String) -> Result<()>` | lib.rs:4557 | AppModel.unpair |
| `NectarlinkNode.sendClipboard(id: String, text: String) async throws` | `pub async fn send_clipboard(&self, id: String, text: String) -> Result<()>` | lib.rs:4929 | AppModel.sendClipboard |
| `NectarlinkNode.openLink(id: String, url: String) async throws` | `pub async fn open_link(&self, id: String, url: String) -> Result<()>` | lib.rs:5348 | AppModel.sendLink |
| `NectarlinkNode.setLocalNetwork(available: Bool)` | `pub fn set_local_network(&self, available: bool)` | lib.rs:5194 | AppModel.didStart → NetworkWatcher (NWPathMonitor) |
| `NectarlinkNode.networkChanged() async` | `pub async fn network_changed(&self)` | lib.rs:5990 | NetworkWatcher; AppModel.becameActive |
| `NectarlinkNode.refresh() async` | `pub async fn refresh(&self)` | lib.rs:5984 | AppModel.becameActive |
| `NectarlinkNode.setAwayMode(enabled: Bool)` | `pub fn set_away_mode(&self, enabled: bool)` | lib.rs:5207 | AppModel.awayMode (didSet) |

## Records, enums e erros que o app monta ou lê

| Símbolo Swift esperado | Rust | Arquivo:linha | Uso |
|---|---|---|---|
| `NodeOptions(dataDir:device:appVersion:power:awayMode:usbOnly:downloadsDir:usbPort:)` | `pub struct NodeOptions { data_dir, device, app_version, power, away_mode, usb_only (default false), downloads_dir, usb_port: Option<u16> (default Some(53319)) }` | lib.rs:4214 | `usbPort: nil` (o túnel USB é do adb do Android) |
| `DeviceInfo(name:kind:os:osVersion:model:accent:screen:installId:)` | `pub struct DeviceInfo { name, kind, os, os_version, model, accent, screen, install_id }` | lib.rs:64 | `kind: .phone`, `os: "ios"` |
| `DeviceKind.phone`, `.laptop` | `pub enum DeviceKind { Phone, Tablet, Desktop, Laptop, Unknown }` | lib.rs:26 | |
| `PowerLevel.basic` | `pub enum PowerLevel { Basic, Assist, Elevated, NotApplicable }` | lib.rs:81 | |
| `PairedDevice` (`id`, `info`, `pairedAt`, `link`, `canWake`, `reconnect`) | `pub struct PairedDevice` | lib.rs:132 | lista de PCs |
| `Link.offline(lastSeen:)`, `.connecting`, `.online(relayed:usb:bluetooth:usbNetwork:rttMs:)` | `pub enum Link` | lib.rs:111 | status. No app sempre `NectarLinkCore.Link` (o SwiftUI também tem `Link`) |
| `PairingFailure.rejected/.declined/.expired/.unreachable/.notPairing/.other(message:)` | `pub enum PairingFailure` | lib.rs:165 | texto do erro |
| `NectarlinkError.InvalidPairingLink`, `.Offline`, `.NotPaired`, `.Denied`, `.Declined`, `.Timeout`, `.Unsupported`, `.VersionTooOld(thisDevice:)`, `.Network(reason:)`, `.Storage(reason:)`, `.Internal(reason:)` | `pub enum NectarlinkError` (`uniffi::Error`) | lib.rs:2276 | textos; `.Internal` é o erro do KeyProtector |
| `Event.deviceAdded(device:)` | `Event::DeviceAdded { device }` | lib.rs:587 | |
| `Event.deviceRemoved(id:)` | `Event::DeviceRemoved { id }` | lib.rs:590 | |
| `Event.linkChanged(id:link:)` | `Event::LinkChanged { id, link }` | lib.rs:593 | |
| `Event.peerInfoChanged(id:info:)` | `Event::PeerInfoChanged { id, info }` | lib.rs:597 | |
| `Event.pairingCode(peer:code:)` | `Event::PairingCode { peer, code }` | lib.rs:638 | |
| `Event.paired(device:)` | `Event::Paired { device }` | lib.rs:642 | |
| `Event.pairingFailed(failure:)` | `Event::PairingFailed { failure }` | lib.rs:645 | |
| `Event.clipboardReceived(id:)` | `Event::ClipboardReceived { id }` | lib.rs:665 | |
| `Event.reconnectChanged(id:on:)` | `Event::ReconnectChanged { id, on }` | lib.rs:753 | |
| `PhoneWallpaper(jpeg: nil, why: "store")` | `pub struct PhoneWallpaper { jpeg: Option<Vec<u8>>, why: String }` | lib.rs:1677 | stub de `phoneWallpaper` |
| `AppManageResult.unsupported` | `pub enum AppManageResult` | lib.rs:1577 | stub de `appManageRequested` |
| `NotificationFailure.Unsupported`, `MediaFailure.Unsupported`, `StorageFailure.Unsupported`, `UnlockRefusal.Unsupported` | erros `uniffi::Error` | lib.rs:3123, 3153, 3183, 3086 | stubs que lançam erro |

Os demais casos de `Event` caem no `default` (fora do MVP).

## Interfaces que o app implementa (o core chama)

### KeyProtector (lib.rs:3532) → `KeychainKeyProtector`

| Símbolo Swift esperado | Assinatura Rust | Arquivo:linha | Estado |
|---|---|---|---|
| `func protect(plaintext: Data) throws -> Data` | `fn protect(&self, plaintext: Vec<u8>) -> Result<Vec<u8>>;` | lib.rs:3534 | AES-256-GCM, chave no Keychain |
| `func unprotect(ciphertext: Data) throws -> Data` | `fn unprotect(&self, ciphertext: Vec<u8>) -> Result<Vec<u8>>;` | lib.rs:3535 | inverso |

Formato: `nonce(12) ‖ cifrado ‖ tag(16)` = `AES.GCM.SealedBox.combined`, o mesmo leiaute do Android (KeystoreKeyProtector.kt). Item genérico do Keychain com `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` e `kSecAttrSynchronizable = false`.

### EventListener (lib.rs:3539) → `CoreEventListener`

| Símbolo Swift esperado | Assinatura Rust | Arquivo:linha | Estado |
|---|---|---|---|
| `func onEvent(event: Event)` | `fn on_event(&self, event: Event);` | lib.rs:3541 | repassa para um `AsyncStream` (não bloqueia) |

### Platform (lib.rs:3219) → `IOSPlatform`

78 métodos (o pedido dizia 28; a contagem no Rust é 78). 6 fazem algo de verdade (MVP), 72 são stubs com o comentário "fora do MVP (plano ios-nectarlink.md)": devolvem `false`, `nil`, `[]`, `0`, `.unsupported`, `PhoneWallpaper(jpeg: nil, why: "store")`, ou lançam o caso `Unsupported` do erro declarado no Rust. Linhas geradas por script a partir de lib.rs:3220-3528.

| Símbolo Swift esperado | Assinatura Rust | Arquivo:linha | Estado |
|---|---|---|---|
| `func startRinging()` | `fn start_ringing(&self);` | lib.rs:3222 | stub |
| `func stopRinging()` | `fn stop_ringing(&self);` | lib.rs:3223 | stub |
| `func dismissNotification(key: String) throws` | `fn dismiss_notification(&self, key: String) -> Result<(), NotificationFailure>;` | lib.rs:3225 | stub |
| `func runNotificationAction(key: String, action: String, reply: String?) throws` | `fn run_notification_action(&self, key: String, action: String, reply: Option<String>) -> Result<(), NotificationFailure>;` | lib.rs:3228 | stub |
| `func setClipboard(text: String) -> Bool` | `fn set_clipboard(&self, text: String) -> bool;` | lib.rs:3235 | MVP |
| `func setClipboardRich(text: String, html: String?, rtf: String?) -> Bool` | `fn set_clipboard_rich(&self, text: String, html: Option<String>, rtf: Option<String>) -> bool;` | lib.rs:3238 | MVP |
| `func setClipboardPrivate(text: String) -> Bool` | `fn set_clipboard_private(&self, text: String) -> bool;` | lib.rs:3241 | MVP |
| `func clearClipboardPrivate(text: String)` | `fn clear_clipboard_private(&self, text: String);` | lib.rs:3243 | MVP |
| `func setClipboardImage(mime: String, bytes: Data) -> Bool` | `fn set_clipboard_image(&self, mime: String, bytes: Vec<u8>) -> bool;` | lib.rs:3246 | MVP |
| `func mediaCommand(player: String, action: MediaAction, position: UInt64?) throws` | `fn media_command(&self, player: String, action: MediaAction, position: Option<u64>) -> Result<(), MediaFailure>;` | lib.rs:3249 | stub |
| `func adbMayBeConnected() -> Bool` | `fn adb_may_be_connected(&self) -> bool;` | lib.rs:3258 | stub |
| `func openLink(fromId: String, url: String) -> Bool` | `fn open_link(&self, from_id: String, url: String) -> bool;` | lib.rs:3261 | MVP |
| `func watchOffered(fromId: String, player: String, title: String?, file: WatchFileOffer?) -> Bool` | `fn watch_offered(&self, from_id: String, player: String, title: Option<String>, file: Option<WatchFileOffer>) -> bool;` | lib.rs:3266 | stub |
| `func taskNotify(fromId: String, task: TaskNotify) -> Bool` | `fn task_notify(&self, from_id: String, task: TaskNotify) -> bool;` | lib.rs:3275 | stub |
| `func openPhoto(id: String, shows: [String]) -> FileToSend?` | `fn open_photo(&self, id: String, shows: Vec<String>) -> Option<FileToSend>;` | lib.rs:3281 | stub |
| `func photoAlbums() -> [PhotoAlbum]` | `fn photo_albums(&self) -> Vec<PhotoAlbum>;` | lib.rs:3284 | stub |
| `func photoList(album: String?, before: Int64?, beforeId: String, limit: UInt32) -> [PhotoItem]` | `fn photo_list(&self, album: Option<String>, before: Option<i64>, before_id: String, limit: u32) -> Vec<PhotoItem>;` | lib.rs:3290 | stub |
| `func photoThumbs(ids: [String]) -> [PhotoThumb]` | `fn photo_thumbs(&self, ids: Vec<String>) -> Vec<PhotoThumb>;` | lib.rs:3299 | stub |
| `func photoDelete(ids: [String]) -> UInt32` | `fn photo_delete(&self, ids: Vec<String>) -> u32;` | lib.rs:3301 | stub |
| `func callCommand(id: String, command: CallCommand) -> Bool` | `fn call_command(&self, id: String, command: CallCommand) -> bool;` | lib.rs:3304 | stub |
| `func callLog(before: Int64?, limit: UInt32) -> [CallLogEntry]` | `fn call_log(&self, before: Option<i64>, limit: u32) -> Vec<CallLogEntry>;` | lib.rs:3307 | stub |
| `func callDial(number: String) -> Bool` | `fn call_dial(&self, number: String) -> bool;` | lib.rs:3310 | stub |
| `func callSims() -> [CallSim]` | `fn call_sims(&self) -> Vec<CallSim>;` | lib.rs:3312 | stub |
| `func callDialOn(number: String, sim: String) -> Bool` | `fn call_dial_on(&self, number: String, sim: String) -> bool;` | lib.rs:3314 | stub |
| `func contacts(query: String?, offset: UInt32, limit: UInt32) -> [Contact]` | `fn contacts(&self, query: Option<String>, offset: u32, limit: u32) -> Vec<Contact>;` | lib.rs:3317 | stub |
| `func diagFacts() -> ReportDevice?` | `fn diag_facts(&self) -> Option<ReportDevice>;` | lib.rs:3320 | stub |
| `func mirrorRequested(pcId: String, options: MirrorOptions) -> Bool` | `fn mirror_requested(&self, pc_id: String, options: MirrorOptions) -> bool;` | lib.rs:3326 | stub |
| `func appUninstallRequested(pcId: String, pkg: String) -> Bool` | `fn app_uninstall_requested(&self, pc_id: String, pkg: String) -> bool;` | lib.rs:3328 | stub |
| `func appManageRequested(pcId: String, pkg: String, action: String) -> AppManageResult` | `fn app_manage_requested(&self, pc_id: String, pkg: String, action: String) -> AppManageResult;` | lib.rs:3333 | stub |
| `func mirrorStopRequested(pcId: String, session: UInt32)` | `fn mirror_stop_requested(&self, pc_id: String, session: u32);` | lib.rs:3335 | stub |
| `func mirrorKeyframeRequested(pcId: String, session: UInt32)` | `fn mirror_keyframe_requested(&self, pc_id: String, session: u32);` | lib.rs:3337 | stub |
| `func mirrorResizeRequested(pcId: String, session: UInt32, width: UInt32, height: UInt32, zoom: UInt32)` | `fn mirror_resize_requested(&self, pc_id: String, session: u32, width: u32, height: u32, zoom: u32);` | lib.rs:3340 | stub |
| `func mirrorPowerRequested(pcId: String, stayAwake: Bool, screenOff: Bool)` | `fn mirror_power_requested(&self, pc_id: String, stay_awake: bool, screen_off: bool);` | lib.rs:3342 | stub |
| `func mirrorRotateRequested(pcId: String, landscape: Bool)` | `fn mirror_rotate_requested(&self, pc_id: String, landscape: bool);` | lib.rs:3344 | stub |
| `func mirrorSoundRequested(pcId: String, on: Bool)` | `fn mirror_sound_requested(&self, pc_id: String, on: bool);` | lib.rs:3347 | stub |
| `func mirrorVolumeChanged(pcId: String, level: UInt8)` | `fn mirror_volume_changed(&self, pc_id: String, level: u8);` | lib.rs:3349 | stub |
| `func mirrorInput(pcId: String, session: UInt32, input: MirrorInputEvent)` | `fn mirror_input(&self, pc_id: String, session: u32, input: MirrorInputEvent);` | lib.rs:3352 | stub |
| `func pointerEnter(pcId: String, edge: String, y: Float) -> PointerScreen?` | `fn pointer_enter(&self, pc_id: String, edge: String, y: f32) -> Option<PointerScreen>;` | lib.rs:3357 | stub |
| `func pointerMove(pcId: String, dx: Int32, dy: Int32, buttons: UInt8, wheel: Int8)` | `fn pointer_move(&self, pc_id: String, dx: i32, dy: i32, buttons: u8, wheel: i8);` | lib.rs:3360 | stub |
| `func pointerWhere(pcId: String) -> PointerPosition?` | `fn pointer_where(&self, pc_id: String) -> Option<PointerPosition>;` | lib.rs:3362 | stub |
| `func pointerLeave(pcId: String)` | `fn pointer_leave(&self, pc_id: String);` | lib.rs:3364 | stub |
| `func webcamRequested(pcId: String, options: WebcamOptions) -> Bool` | `fn webcam_requested(&self, pc_id: String, options: WebcamOptions) -> bool;` | lib.rs:3368 | stub |
| `func webcamStopRequested(pcId: String)` | `fn webcam_stop_requested(&self, pc_id: String);` | lib.rs:3370 | stub |
| `func micRequested(pcId: String) -> Bool` | `fn mic_requested(&self, pc_id: String) -> bool;` | lib.rs:3373 | stub |
| `func micStopRequested(pcId: String)` | `fn mic_stop_requested(&self, pc_id: String);` | lib.rs:3375 | stub |
| `func proximityAllowOnce(pcId: String, pcName: String, what: String) -> Bool` | `fn proximity_allow_once(&self, pc_id: String, pc_name: String, what: String) -> bool;` | lib.rs:3381 | stub |
| `func callAudioRequested(pcId: String, callId: String) -> Bool` | `fn call_audio_requested(&self, pc_id: String, call_id: String) -> bool;` | lib.rs:3384 | stub |
| `func callAudioStopRequested(pcId: String)` | `fn call_audio_stop_requested(&self, pc_id: String);` | lib.rs:3386 | stub |
| `func webcamKeyframeRequested(pcId: String)` | `fn webcam_keyframe_requested(&self, pc_id: String);` | lib.rs:3388 | stub |
| `func cameraCaptureRequested(pcId: String, requestId: String, mode: String) -> Bool` | `fn camera_capture_requested(&self, pc_id: String, request_id: String, mode: String) -> bool;` | lib.rs:3391 | stub |
| `func cameraCaptureCancelled(pcId: String, requestId: String)` | `fn camera_capture_cancelled(&self, pc_id: String, request_id: String);` | lib.rs:3393 | stub |
| `func phoneApps(withOff: Bool) -> [PhoneApp]` | `fn phone_apps(&self, with_off: bool) -> Vec<PhoneApp>;` | lib.rs:3396 | stub |
| `func smsThreads(limit: UInt32) -> [SmsThread]` | `fn sms_threads(&self, limit: u32) -> Vec<SmsThread>;` | lib.rs:3398 | stub |
| `func smsMessages(thread: String, before: Int64?, limit: UInt32) -> [SmsMessage]` | `fn sms_messages(&self, thread: String, before: Option<i64>, limit: u32) -> Vec<SmsMessage>;` | lib.rs:3401 | stub |
| `func smsSend(to: [String], body: String) -> Bool` | `fn sms_send(&self, to: Vec<String>, body: String) -> bool;` | lib.rs:3404 | stub |
| `func sendSmsWithAttachments(to: [String], body: String, attachments: [SmsAttachment]) -> Bool` | `fn send_sms_with_attachments(&self, to: Vec<String>, body: String, attachments: Vec<SmsAttachment>) -> bool;` | lib.rs:3407 | stub |
| `func smsSims() -> [CallSim]` | `fn sms_sims(&self) -> Vec<CallSim>;` | lib.rs:3414 | stub |
| `func smsSendOn(to: [String], body: String, attachments: [SmsAttachment], sim: String) -> Bool` | `fn sms_send_on(&self, to: Vec<String>, body: String, attachments: Vec<SmsAttachment>, sim: String) -> bool;` | lib.rs:3416 | stub |
| `func smsSendGroup(to: [String], body: String, attachments: [SmsAttachment], sim: String?) -> Bool` | `fn sms_send_group(&self, to: Vec<String>, body: String, attachments: Vec<SmsAttachment>, sim: Option<String>) -> bool;` | lib.rs:3426 | stub |
| `func smsMarkRead(thread: String) -> Bool` | `fn sms_mark_read(&self, thread: String) -> bool;` | lib.rs:3436 | stub |
| `func smsMarkUnread(thread: String, message: String?) -> Bool` | `fn sms_mark_unread(&self, thread: String, message: Option<String>) -> bool;` | lib.rs:3440 | stub |
| `func smsDelete(thread: String, messages: [String], before: Int64?) -> Bool` | `fn sms_delete(&self, thread: String, messages: Vec<String>, before: Option<i64>) -> bool;` | lib.rs:3446 | stub |
| `func smsPart(id: String) -> SmsPartData?` | `fn sms_part(&self, id: String) -> Option<SmsPartData>;` | lib.rs:3448 | stub |
| `func setPhoneToggle(id: String, value: PhoneToggleValue) -> Bool` | `fn set_phone_toggle(&self, id: String, value: PhoneToggleValue) -> bool;` | lib.rs:3452 | stub |
| `func phoneWallpaper() -> PhoneWallpaper` | `fn phone_wallpaper(&self) -> PhoneWallpaper;` | lib.rs:3456 | stub |
| `func unlockWrap(pc: String, pcName: String, userName: String, user: String, key: Data) throws -> Data` | `fn unlock_wrap(&self, pc: String, pc_name: String, user_name: String, user: String, key: Vec<u8>) -> Result<Vec<u8>, UnlockRefusal>;` | lib.rs:3463 | stub |
| `func unlockUnwrap(pc: String, pcName: String, userName: String, user: String, wrapped: Data) throws -> Data` | `fn unlock_unwrap(&self, pc: String, pc_name: String, user_name: String, user: String, wrapped: Vec<u8>) -> Result<Vec<u8>, UnlockRefusal>;` | lib.rs:3474 | stub |
| `func unlockForget(pc: String, user: String?)` | `fn unlock_forget(&self, pc: String, user: Option<String>);` | lib.rs:3484 | stub |
| `func linuxUnlockEnroll(pc: String, pcName: String, userName: String, uid: UInt32, timeoutMs: UInt64, attempt: LinuxUnlockAttempt) throws -> Data` | `fn linux_unlock_enroll(&self, pc: String, pc_name: String, user_name: String, uid: u32, timeout_ms: u64, attempt: Arc<LinuxUnlockAttempt>) -> Result<Vec<u8>, UnlockRefusal>;` | lib.rs:3486 | stub |
| `func linuxUnlockSign(pc: String, uid: UInt32, transcript: Data, attempt: LinuxUnlockAttempt) throws -> Data` | `fn linux_unlock_sign(&self, pc: String, uid: u32, transcript: Vec<u8>, attempt: Arc<LinuxUnlockAttempt>) -> Result<Vec<u8>, UnlockRefusal>;` | lib.rs:3496 | stub |
| `func linuxUnlockForget(pc: String, uid: UInt32?)` | `fn linux_unlock_forget(&self, pc: String, uid: Option<u32>);` | lib.rs:3504 | stub |
| `func storageList(path: String) throws -> [StorageEntry]` | `fn storage_list(&self, path: String) -> Result<Vec<StorageEntry>, StorageFailure>;` | lib.rs:3506 | stub |
| `func storageOpenRead(path: String) throws -> StorageReadFile` | `fn storage_open_read(&self, path: String) -> Result<StorageReadFile, StorageFailure>;` | lib.rs:3508 | stub |
| `func storageWrite(path: String, stagedPath: String, modified: Int64?) throws -> StorageWriteDone` | `fn storage_write(&self, path: String, staged_path: String, modified: Option<i64>) -> Result<StorageWriteDone, StorageFailure>;` | lib.rs:3511 | stub |
| `func storageMkdir(path: String) throws` | `fn storage_mkdir(&self, path: String) -> Result<(), StorageFailure>;` | lib.rs:3518 | stub |
| `func storageRename(from: String, to: String, replace: Bool) throws` | `fn storage_rename(&self, from: String, to: String, replace: bool) -> Result<(), StorageFailure>;` | lib.rs:3522 | stub |
| `func storageDelete(path: String, confirmed: Bool) throws` | `fn storage_delete(&self, path: String, confirmed: bool) -> Result<(), StorageFailure>;` | lib.rs:3525 | stub |
| `func deviceInput(peer: String, input: DeviceInput) -> Bool` | `fn device_input(&self, peer: String, input: DeviceInput) -> bool;` | lib.rs:3528 | stub |

## Lacunas e pontos que precisam de mudança no core

- **Sem código de 6 dígitos para digitar.** Nenhuma função do core recebe um código digitado. O código de 6 dígitos (`Event::PairingCode`, lib.rs:638) é a comparação do pareamento "por perto" (`pairing_start_nearby`, lib.rs:4518), que começa por um aparelho achado pelo mDNS (`discovered_devices`). No iPhone sem mDNS, o pareamento é só pelo link do QR (`pairing_join`). O app mostra a comparação se o evento chegar, mas não a inicia. Lacuna, não inventada.
- **mDNS no iPhone.** O core sempre tenta subir o mDNS (`install_mdns_locked`, core/nectarlink-core/src/node.rs:6601). Se falhar, `start_lan_discovery` (node.rs:6568) devolve erro, o `Node::start` só registra aviso e tenta de novo com espera crescente até 60 s (node.rs:2741-2743 e `retry_lan_discovery`, node.rs:6534-6560). Não derruba o app; gasta um pouco de bateria. Se o Codex achar que deve parar de tentar no iOS: **precisa de mudança no core** (ex.: `NodeConfig.lan_discovery = false` exposto em `NodeOptions`, que hoje não tem esse campo).
- **Relay depende do modo fora de casa.** `internet_on()` = `away_mode && !usb_only` (node.rs:933). O app liga `awayMode` por padrão (botão "Conectar fora de casa") porque sem mDNS o iPhone só tem os endereços que vêm no link.
- **`set_lan_addresses` (lib.rs:5202) não é chamado:** o core só usa a lista no Android (node.rs:2891-2915, bloco `#[cfg(target_os = "android")]`).
- **Id do protetor de chave.** `KeyProtectorAdapter::id()` devolve `ANDROID_KEYSTORE_PROTECTOR = 2` (lib.rs:4197-4201) também no iOS. Só um rótulo no arquivo da chave; não quebra nada. Separar seria **mudança no core** (opcional).
- **`os = "ios"`.** Com `kind = Phone`, o papel é Phone sem olhar o `os` (`role_from`, core/nectarlink-core/src/features.rs:331). Funções que olham `os == "android"` (ex.: `android_release`) devolvem `None` para "ios"; algum recurso pode aparecer como não suportado no PC. Não conferido de ponta a ponta.
- **`mirror.view`** é posto sempre pelo core (lib.rs:4431 e 5179). O MVP ignora os eventos `PcMirror*`.
- **Biblioteca estática.** `core/nectarlink-ffi/Cargo.toml` tem `crate-type = ["cdylib", "lib"]`: não sai `.a`. Sem mexer no Cargo.toml, o CI usa `cargo rustc -p nectarlink-ffi --lib --release --target aarch64-apple-ios --crate-type staticlib`. O app liga o `.a` pelo caminho completo (com `-lnectarlink_ffi` o ld preferiria um `.dylib` na mesma pasta).
