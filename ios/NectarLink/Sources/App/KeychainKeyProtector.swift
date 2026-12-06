// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation
import NectarLinkCore
import Security

/// Cifra em repouso a chave de identidade do aparelho (o core chama
/// `protect` ao gravar e `unprotect` ao ler o arquivo da chave).
///
/// Algoritmo: AES-256-GCM (CryptoKit). A chave AES de 256 bits fica no
/// Keychain como item genérico, com `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
/// e sem sincronizar com o iCloud: não sai deste iPhone nem volta de backup.
///
/// Formato do que `protect` devolve (`AES.GCM.SealedBox.combined`):
///   bytes 0..<12  nonce (12 bytes, aleatório a cada chamada)
///   bytes 12..<n-16  texto cifrado (mesmo tamanho do texto claro)
///   bytes n-16..<n  tag de autenticação (16 bytes)
/// É o mesmo leiaute do Android (KeystoreKeyProtector: IV de 12 bytes, depois
/// cifrado + tag de 128 bits). `unprotect` faz o caminho inverso e falha se a
/// tag não confere.
///
/// Erros vão ao core como `NectarlinkError.Internal`, nunca derrubam o app.
final class KeychainKeyProtector: KeyProtector, @unchecked Sendable {
    private static let service = "app.nectarlink.ios.identity"
    private static let account = "nectarlink.identity.v1"
    private static let nonceLength = 12
    private static let tagLength = 16
    /// Uma de cada vez: duas primeiras chamadas ao mesmo tempo criariam duas
    /// chaves, e o que a primeira cifrou nunca mais abriria.
    private static let lock = NSLock()

    func protect(plaintext: Data) throws -> Data {
        do {
            let sealed = try AES.GCM.seal(plaintext, using: try Self.key())
            guard let combined = sealed.combined else {
                throw NectarlinkError.Internal(reason: "keychain: nonce fora do padrão")
            }
            return combined
        } catch let error as NectarlinkError {
            throw error
        } catch {
            throw NectarlinkError.Internal(reason: "keychain: \(error)")
        }
    }

    func unprotect(ciphertext: Data) throws -> Data {
        guard ciphertext.count >= Self.nonceLength + Self.tagLength else {
            throw NectarlinkError.Internal(reason: "keychain: chave protegida curta demais")
        }
        do {
            let box = try AES.GCM.SealedBox(combined: ciphertext)
            return try AES.GCM.open(box, using: try Self.key())
        } catch let error as NectarlinkError {
            throw error
        } catch {
            throw NectarlinkError.Internal(reason: "keychain: \(error)")
        }
    }

    /// Lê a chave AES do Keychain ou cria uma (32 bytes aleatórios).
    private static func key() throws -> SymmetricKey {
        lock.lock()
        defer { lock.unlock() }
        if let existing = try read() {
            return SymmetricKey(data: existing)
        }
        let fresh = SymmetricKey(size: .bits256)
        let bytes = fresh.withUnsafeBytes { Data($0) }
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecValueData as String: bytes,
        ]
        let status = SecItemAdd(add as CFDictionary, nil)
        switch status {
        case errSecSuccess:
            return fresh
        case errSecDuplicateItem:
            // Outro processo gravou antes: vale a que está lá.
            if let existing = try read() {
                return SymmetricKey(data: existing)
            }
            throw NectarlinkError.Internal(reason: "keychain: chave sumiu depois de duplicada")
        default:
            throw NectarlinkError.Internal(reason: "keychain: SecItemAdd \(status)")
        }
    }

    private static func read() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, data.count == 32 else {
                throw NectarlinkError.Internal(reason: "keychain: chave com tamanho errado")
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            // Ex.: aparelho ainda não desbloqueado desde que ligou.
            throw NectarlinkError.Internal(reason: "keychain: SecItemCopyMatching \(status)")
        }
    }
}
