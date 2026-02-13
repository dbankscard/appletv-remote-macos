import CryptoKit
import Foundation

enum CryptoHelpers {
    /// Right-align an ASCII string in a 12-byte nonce (used during pairing).
    static func padNonce(_ string: String) -> ChaChaPoly.Nonce {
        var nonceBytes = [UInt8](repeating: 0, count: 12)
        let ascii = Array(string.utf8)
        let start = 12 - ascii.count
        for i in 0..<ascii.count {
            nonceBytes[start + i] = ascii[i]
        }
        return try! ChaChaPoly.Nonce(data: nonceBytes)
    }

    /// HKDF-SHA512 key derivation with 32-byte output.
    static func hkdf(inputKey: Data, salt: String, info: String) -> SymmetricKey {
        let ikm = SymmetricKey(data: inputKey)
        let derived = HKDF<SHA512>.deriveKey(
            inputKeyMaterial: ikm,
            salt: Data(salt.utf8),
            info: Data(info.utf8),
            outputByteCount: 32
        )
        return derived
    }

    /// Build a 12-byte nonce from an 8-byte little-endian counter (used during transport).
    static func transportNonce(counter: UInt64) -> ChaChaPoly.Nonce {
        var nonceBytes = [UInt8](repeating: 0, count: 12)
        var le = counter.littleEndian
        withUnsafeBytes(of: &le) { buf in
            for i in 0..<8 {
                nonceBytes[i] = buf[i]
            }
        }
        return try! ChaChaPoly.Nonce(data: nonceBytes)
    }
}
