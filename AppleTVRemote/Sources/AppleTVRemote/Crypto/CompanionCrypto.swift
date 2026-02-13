import CryptoKit
import Foundation

final class CompanionCrypto {
    private let encryptKey: SymmetricKey
    private let decryptKey: SymmetricKey
    private var encryptCounter: UInt64 = 0
    private var decryptCounter: UInt64 = 0

    init(encryptKey: SymmetricKey, decryptKey: SymmetricKey) {
        self.encryptKey = encryptKey
        self.decryptKey = decryptKey
    }

    /// Encrypt plaintext with ChaCha20-Poly1305. AAD is the 4-byte frame header.
    func encrypt(plaintext: Data, aad: Data) throws -> Data {
        let nonce = CryptoHelpers.transportNonce(counter: encryptCounter)
        encryptCounter += 1
        let sealed = try ChaChaPoly.seal(plaintext, using: encryptKey, nonce: nonce, authenticating: aad)
        return sealed.ciphertext + sealed.tag
    }

    /// Decrypt ciphertext+tag with ChaCha20-Poly1305. AAD is the 4-byte frame header.
    func decrypt(ciphertextAndTag: Data, aad: Data) throws -> Data {
        guard ciphertextAndTag.count >= 16 else {
            throw CryptoError.invalidData
        }
        let nonce = CryptoHelpers.transportNonce(counter: decryptCounter)
        decryptCounter += 1

        let ciphertext = ciphertextAndTag[ciphertextAndTag.startIndex..<ciphertextAndTag.endIndex - 16]
        let tag = ciphertextAndTag[ciphertextAndTag.endIndex - 16..<ciphertextAndTag.endIndex]

        let sealedBox = try ChaChaPoly.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        return try ChaChaPoly.open(sealedBox, using: decryptKey, authenticating: aad)
    }

    enum CryptoError: Error {
        case invalidData
    }
}
