import CryptoKit
import Foundation

/// Everything the sync server must not be able to read is keyed by one
/// 32-byte secret that only the user's devices hold (iCloud Keychain, see
/// `SyncCredentialStore`). From it:
///
/// - an **auth token** the server checks (it stores only the token's hash);
/// - per ledger, an **id key**: the server sees `HMAC(recordName)`, not which
///   table or row a record is;
/// - per ledger, an **encryption key**: each record travels as AES-GCM
///   ciphertext, bound to its id so the server can't swap two records.
///
/// Mock, sandbox and production ledgers get different keys from the same
/// secret, so one can't decrypt another's rows.
struct SyncKeys: Sendable {
    let authToken: String
    private let idKey: SymmetricKey
    private let encryptionKey: SymmetricKey

    init(secret: Data, ledger: String) {
        let material = SymmetricKey(data: secret)
        func derive(_ purpose: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(
                inputKeyMaterial: material,
                salt: Data("cedar-sync-v1".utf8),
                info: Data(purpose.utf8),
                outputByteCount: 32)
        }
        authToken = derive("auth").withUnsafeBytes { Data($0) }.hexString
        idKey = derive("id|" + ledger)
        encryptionKey = derive("encrypt|" + ledger)
    }

    /// A fresh secret for a ledger that doesn't exist yet.
    static func newSecret() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    /// The opaque id the server stores a record under.
    func recordID(_ recordName: String) -> String {
        Data(HMAC<SHA256>.authenticationCode(for: Data(recordName.utf8), using: idKey)).hexString
    }

    func seal(_ envelope: SyncEnvelope, id: String) throws -> String {
        let plaintext = try JSONEncoder().encode(envelope)
        let box = try AES.GCM.seal(plaintext, using: encryptionKey, authenticating: Data(id.utf8))
        guard let combined = box.combined else { throw SyncKeysError.sealFailed }
        return combined.base64EncodedString()
    }

    func open(_ blob: String, id: String) throws -> SyncEnvelope {
        guard let data = Data(base64Encoded: blob) else { throw SyncKeysError.malformed }
        let box = try AES.GCM.SealedBox(combined: data)
        let plaintext = try AES.GCM.open(box, using: encryptionKey, authenticating: Data(id.utf8))
        return try JSONDecoder().decode(SyncEnvelope.self, from: plaintext)
    }
}

/// What a record's ciphertext holds: the row's name (so a deletion can be
/// applied) and, unless it is a deletion, the row.
struct SyncEnvelope: Codable, Equatable, Sendable {
    var recordName: String
    var record: SyncRecord?
}

enum SyncKeysError: Error {
    case sealFailed
    case malformed
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
