# NectarLink para iPhone (MVP)

App SwiftUI sobre o mesmo core Rust do Android (`core/nectarlink-ffi`, UniFFI 0.33). Estado: escrito e revisado só por leitura; **ainda não compilou** (foi escrito num PC Windows, sem Xcode). O primeiro build é o do CI macOS.

O que faz hoje: pareia com um computador pelo link do código QR, lista os computadores pareados com o estado da conexão, recebe texto e imagem na área de transferência, manda o texto copiado para o PC, abre um link no PC e mostra links que o PC manda (com botão "Abrir").

## Como o CI monta o app (passo 5 do plano)

O workflow é `.github/workflows/ios-ipa.yml` (só `workflow_dispatch`). Em resumo, num runner macOS, a partir da raiz do repositório:

1. `rustup target add aarch64-apple-ios`
2. Biblioteca estática (o `Cargo.toml` só declara `cdylib` e `lib`, então o tipo vai na linha de comando):
   `cargo rustc -p nectarlink-ffi --lib --release --target aarch64-apple-ios --crate-type staticlib`
   → `target/aarch64-apple-ios/release/libnectarlink_ffi.a`.
   Para conferir os frameworks do `project.yml`, a mesma linha com `-- --print native-static-libs`.
3. Bindings Swift (modo biblioteca, lê o `uniffi.toml`):
   `cargo run --locked -p nectarlink-ffi --features bindgen --bin uniffi-bindgen -- generate --library target/aarch64-apple-ios/release/libnectarlink_ffi.a --language swift --no-format --out-dir ios/NectarLink/Sources/Generated`
   → `nectarlink_ffi.swift`, `NectarLinkFFI.h`, `NectarLinkFFI.modulemap`. Não renomear o modulemap: o `project.yml` aponta para ele por `-fmodule-map-file`.
4. `cd ios/NectarLink && xcodegen generate`
5. `xcodebuild -project NectarLink.xcodeproj -scheme NectarLink -configuration Release -sdk iphoneos -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO build`, depois `Payload/NectarLink.app` zipado como `NectarLink.ipa`. A assinatura é do iloader, no PC, com a conta Apple grátis.

`Sources/Generated/`, `build/` e o `.xcodeproj` não vão para o git (`.gitignore`).

## Estrutura

- `project.yml`: dois targets. `NectarLinkCore` (framework estático) compila o Swift gerado, para o app escrever `import NectarLinkCore`. `NectarLink` (app) liga o `.a` do Rust e os frameworks Security, SystemConfiguration e CoreFoundation, que são os pedidos no iOS pelas crates do grafo do `nectarlink-ffi` (security-framework, system-configuration, core-foundation e os objc2 equivalentes). Também liga a `libresolv` (`-lresolv`), usada pelo `netdev` para ler os servidores DNS. CoreWLAN e SecurityFoundation também aparecem no `Cargo.lock`, mas só para macOS, e não estão no iOS.
- `Sources/App/`: `AppModel` (estado e chamadas ao core), `IOSPlatform` (os 78 métodos de `Platform`), `KeychainKeyProtector`, `CoreBridge` (eventos, rede e pastas), telas.
- `Resources/Info.plist`: `NSLocalNetworkUsageDescription` (rede local) e o esquema `nectarlink://`, para o QR lido pela câmera do iPhone abrir o app. Sem `NSCameraUsageDescription` (o app não usa câmera) e sem `NSBonjourServices` (não usa Bonjour).
- `API-MAP.md`: cada símbolo Swift esperado com a assinatura Rust e a linha. O Codex confere por ele.

## Limitações do iOS

- **Sem descoberta na rede (mDNS).** Multicast no iOS exige o entitlement `com.apple.developer.networking.multicast`, que a Apple dá só sob pedido e a conta grátis não tem. O iPhone não acha computadores sozinho e não há a lista "por perto". O pareamento é pelo link do QR do PC: câmera do iPhone ou colar o link. A conexão usa os endereços do link ou o relay.
- **"Conectar fora de casa" vem ligado**, porque o relay só funciona com ele (`internet_on` no core).
- **Em segundo plano o iOS suspende o app** e a conexão cai. Ao voltar para a frente, o app pede para o core religar (`networkChanged` + `refresh`).
- **Fora do iOS:** tocar no silencioso, notificações, SMS, ligações, espelhar a tela e controle do aparelho. Esses métodos de `Platform` são stubs.
- **Nome do aparelho:** desde o iOS 16, sem entitlement, `UIDevice.name` devolve "iPhone".
- **Assinatura grátis vence em 7 dias**: reinstalar pelo iloader.

## O que falta (passo 7 do plano)

Testar com um PC real, um recurso por vez: área de transferência (os dois sentidos), links, enviar e receber arquivos (ainda não há tela: `send_files` e os eventos `Transfer`) e linha do tempo (`timeline_page`). Depois, passo 8: instalar no iPhone 15 e testar o pareamento na Wi-Fi de casa e fora dela.
