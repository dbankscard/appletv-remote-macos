import CryptoKit
import Foundation

enum PairVerifyError: Error {
    case invalidResponse(String)
    case authenticationFailed
    case serverError(UInt8)
}

final class PairVerify {
    private let connection: CompanionConnection
    private let credentials: HAPCredentials

    private let ephemeralKey = Curve25519.KeyAgreement.PrivateKey()
    private var sharedSecret: SharedSecret?

    init(connection: CompanionConnection, credentials: HAPCredentials) {
        self.connection = connection
        self.credentials = credentials
    }

    // MARK: - M1: Send ephemeral public key

    func sendM1() async throws -> CompanionFrame {
        let tlv = TLV8.encode([
            (.seqNo, Data([0x01])),
            (.publicKey, Data(ephemeralKey.publicKey.rawRepresentation)),
        ])
        let opackPayload = OPACK.encode(.dict([
            ("_pd", .data(tlv)),
            ("_auTy", .int(4)),
        ]))
        let frame = CompanionFrame(type: .pairVerifyStart, payload: opackPayload)
        return try await connection.sendAndReceive(frame)
    }

    // MARK: - M3: Verify server + send our proof

    func sendM3(m2Response: CompanionFrame) async throws -> CompanionCrypto {
        guard let opack = OPACK.decode(m2Response.payload),
              let pd = opack["_pd"]?.dataValue else {
            throw PairVerifyError.invalidResponse("Missing _pd in M2")
        }
        let tlvItems = TLV8.decode(pd)

        if let errorData = TLV8.find(.error, in: tlvItems), let errByte = errorData.first {
            throw PairVerifyError.serverError(errByte)
        }

        guard let serverEphemeralPK = TLV8.find(.publicKey, in: tlvItems),
              let encryptedData = TLV8.find(.encryptedData, in: tlvItems) else {
            throw PairVerifyError.invalidResponse("Missing public key or encrypted data in M2")
        }

        // Compute shared secret
        let serverPubKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverEphemeralPK)
        let shared = try ephemeralKey.sharedSecretFromKeyAgreement(with: serverPubKey)
        self.sharedSecret = shared

        // Derive session key
        let sessionKey = shared.hkdfDerivedSymmetricKey(
            using: SHA512.self,
            salt: Data("Pair-Verify-Encrypt-Salt".utf8),
            sharedInfo: Data("Pair-Verify-Encrypt-Info".utf8),
            outputByteCount: 32
        )

        // Decrypt server proof
        let decryptNonce = CryptoHelpers.padNonce("PV-Msg02")
        guard encryptedData.count >= 16 else {
            throw PairVerifyError.invalidResponse("Encrypted data too short")
        }
        let ciphertext = encryptedData[encryptedData.startIndex..<encryptedData.endIndex - 16]
        let tag = encryptedData[encryptedData.endIndex - 16..<encryptedData.endIndex]
        let sealedBox = try ChaChaPoly.SealedBox(nonce: decryptNonce, ciphertext: ciphertext, tag: tag)
        let decrypted = try ChaChaPoly.open(sealedBox, using: sessionKey)

        let serverTLV = TLV8.decode(decrypted)
        guard let serverIdentifier = TLV8.find(.identifier, in: serverTLV),
              let serverSignature = TLV8.find(.signature, in: serverTLV) else {
            throw PairVerifyError.invalidResponse("Missing server identity in verify response")
        }

        // Verify server signature using stored LTPK
        let serverLTPK = try Curve25519.Signing.PublicKey(rawRepresentation: credentials.serverLTPK)
        let serverSigMaterial = serverEphemeralPK + serverIdentifier + Data(ephemeralKey.publicKey.rawRepresentation)
        guard serverLTPK.isValidSignature(serverSignature, for: serverSigMaterial) else {
            throw PairVerifyError.authenticationFailed
        }

        // Build and encrypt our proof
        let clientSigningKey = try Curve25519.Signing.PrivateKey(rawRepresentation: credentials.clientLTSK)
        let clientSigMaterial = Data(ephemeralKey.publicKey.rawRepresentation) + credentials.clientID + serverEphemeralPK
        let signature = try clientSigningKey.signature(for: clientSigMaterial)

        let subTLV = TLV8.encode([
            (.identifier, credentials.clientID),
            (.signature, Data(signature)),
        ])

        let encryptNonce = CryptoHelpers.padNonce("PV-Msg03")
        let sealed = try ChaChaPoly.seal(subTLV, using: sessionKey, nonce: encryptNonce)
        let encryptedProof = sealed.ciphertext + sealed.tag

        let tlvOut = TLV8.encode([
            (.seqNo, Data([0x03])),
            (.encryptedData, encryptedProof),
        ])
        let opackPayload = OPACK.encode(.dict([
            ("_pd", .data(tlvOut)),
        ]))
        let frame = CompanionFrame(type: .pairVerifyNext, payload: opackPayload)
        let m4Response = try await connection.sendAndReceive(frame)

        // Check M4 for errors
        if let m4Opack = OPACK.decode(m4Response.payload),
           let m4Pd = m4Opack["_pd"]?.dataValue {
            let m4TLV = TLV8.decode(m4Pd)
            if let errorData = TLV8.find(.error, in: m4TLV), let errByte = errorData.first {
                throw PairVerifyError.serverError(errByte)
            }
        }

        // Derive transport encryption keys
        let sharedData = shared.withUnsafeBytes { Data($0) }
        let encKey = CryptoHelpers.hkdf(
            inputKey: sharedData,
            salt: "",
            info: "ClientEncrypt-main"
        )
        let decKey = CryptoHelpers.hkdf(
            inputKey: sharedData,
            salt: "",
            info: "ServerEncrypt-main"
        )

        return CompanionCrypto(encryptKey: encKey, decryptKey: decKey)
    }
}
