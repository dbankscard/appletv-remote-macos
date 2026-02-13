import CryptoKit
import Foundation
import SRP

private func debugLog(_ msg: String) {
    let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(msg)\n"
    if let data = line.data(using: .utf8) {
        if let fh = FileHandle(forWritingAtPath: "/tmp/atv-debug.log") {
            fh.seekToEndOfFile()
            fh.write(data)
            fh.closeFile()
        } else {
            FileManager.default.createFile(atPath: "/tmp/atv-debug.log", contents: data)
        }
    }
}

enum PairSetupError: Error {
    case invalidResponse(String)
    case authenticationFailed
    case encryptionFailed
    case serverError(UInt8)
}

final class PairSetup {
    private let connection: CompanionConnection
    private let srpClient: SRPClient<SHA512>
    private var clientKeys: SRPKeyPair?
    private var sharedSecret: SRPKey?
    private var clientProofBytes: [UInt8]?
    private var sessionKeyBytes: [UInt8]?
    private var saltCache: [UInt8]?
    private var serverPubKeyCache: Data?

    // Long-term identity
    private let clientSigningKey: Curve25519.Signing.PrivateKey
    let clientLTPK: Data
    let clientID: Data

    init(connection: CompanionConnection) {
        self.connection = connection
        let config = SRPConfiguration<SHA512>(.N3072)
        self.srpClient = SRPClient(configuration: config)
        self.clientSigningKey = Curve25519.Signing.PrivateKey()
        self.clientLTPK = Data(clientSigningKey.publicKey.rawRepresentation)
        self.clientID = Data(UUID().uuidString.utf8)
    }

    // MARK: - M1: Initiate pair setup

    func sendM1() async throws -> CompanionFrame {
        clientKeys = srpClient.generateKeys()

        let tlv = TLV8.encode([
            (.seqNo, Data([0x01])),
            (.method, Data([0x00])),
        ])
        let opackPayload = OPACK.encode(.dict([
            ("_pd", .data(tlv)),
            ("_pwTy", .int(1)),
        ]))
        let frame = CompanionFrame(type: .pairSetupStart, payload: opackPayload)
        return try await connection.sendAndReceive(frame)
    }

    // MARK: - M3: Send client proof (after user enters PIN)

    func sendM3(m2Response: CompanionFrame, pin: String) async throws -> CompanionFrame {
        guard let clientKeys else {
            throw PairSetupError.invalidResponse("Missing client keys")
        }

        guard let opack = OPACK.decode(m2Response.payload),
              let pd = opack["_pd"]?.dataValue else {
            throw PairSetupError.invalidResponse("Missing _pd in M2")
        }
        let tlvItems = TLV8.decode(pd)

        if let errorData = TLV8.find(.error, in: tlvItems), let errByte = errorData.first {
            throw PairSetupError.serverError(errByte)
        }

        guard let salt = TLV8.find(.salt, in: tlvItems),
              let serverPubKeyData = TLV8.find(.publicKey, in: tlvItems) else {
            throw PairSetupError.invalidResponse("Missing salt or public key in M2")
        }

        self.saltCache = [UInt8](salt)
        self.serverPubKeyCache = serverPubKeyData

        // Use swift-srp for the core DH math (computing shared secret S)
        let serverPubKey = SRPKey([UInt8](serverPubKeyData))
        let shared = try srpClient.calculateSharedSecret(
            username: "Pair-Setup",
            password: pin,
            salt: [UInt8](salt),
            clientKeys: clientKeys,
            serverPublicKey: serverPubKey
        )
        self.sharedSecret = shared

        // Manually compute K and M1 to match pyatv's srptools convention.
        // srptools uses minimal-length big-endian bytes (leading zeros stripped).
        let sBytes = trimLeadingZeros(shared.bytes)
        let aBytes = trimLeadingZeros(clientKeys.public.bytes)
        let bBytes = trimLeadingZeros([UInt8](serverPubKeyData))

        // K = H(S) with minimal bytes
        let K = sha512(sBytes)
        self.sessionKeyBytes = K

        // M1 = H( (H(N) XOR H(g)) | H(I) | salt | A | B | K )
        let nBytes = Self.srpN3072Bytes
        let gBytes: [UInt8] = [5]

        let hN = sha512(nBytes)
        let hG = sha512(gBytes)
        var xorResult = [UInt8](repeating: 0, count: 64)
        for i in 0..<64 {
            xorResult[i] = hN[i] ^ hG[i]
        }
        let hI = sha512(Array("Pair-Setup".utf8))

        var m1Input = [UInt8]()
        m1Input.append(contentsOf: xorResult)
        m1Input.append(contentsOf: hI)
        m1Input.append(contentsOf: [UInt8](salt))
        m1Input.append(contentsOf: aBytes)
        m1Input.append(contentsOf: bBytes)
        m1Input.append(contentsOf: K)

        let M1 = sha512(m1Input)
        self.clientProofBytes = M1

        let tlvOut = TLV8.encode([
            (.seqNo, Data([0x03])),
            (.publicKey, Data(clientKeys.public.bytes)),
            (.proof, Data(M1)),
        ])
        let opackPayload = OPACK.encode(.dict([
            ("_pd", .data(tlvOut)),
            ("_pwTy", .int(1)),
        ]))
        let frame = CompanionFrame(type: .pairSetupNext, payload: opackPayload)
        return try await connection.sendAndReceive(frame)
    }

    // MARK: - M5: Send encrypted identity

    func sendM5(m4Response: CompanionFrame) async throws -> (CompanionFrame, HAPCredentials) {
        debugLog("[PairSetup] sendM5 called")

        guard let opack = OPACK.decode(m4Response.payload),
              let pd = opack["_pd"]?.dataValue else {
            throw PairSetupError.invalidResponse("Missing _pd in M4")
        }
        let tlvItems = TLV8.decode(pd)

        if let errorData = TLV8.find(.error, in: tlvItems), let errByte = errorData.first {
            debugLog("[PairSetup] M4 error: \(errByte)")
            throw PairSetupError.serverError(errByte)
        }

        guard let serverProof = TLV8.find(.proof, in: tlvItems) else {
            throw PairSetupError.invalidResponse("Missing server proof in M4")
        }
        debugLog("[PairSetup] M4 server proof: \(serverProof.count) bytes")

        guard let clientKeys = self.clientKeys,
              let clientProof = self.clientProofBytes,
              let sessionKey = self.sessionKeyBytes else {
            throw PairSetupError.invalidResponse("Missing client state")
        }

        // Verify server proof: M2 = H(A | M1 | K)
        let aBytes = trimLeadingZeros(clientKeys.public.bytes)
        var m2Input = [UInt8]()
        m2Input.append(contentsOf: aBytes)
        m2Input.append(contentsOf: clientProof)
        m2Input.append(contentsOf: sessionKey)
        let expectedM2 = sha512(m2Input)

        guard [UInt8](serverProof) == expectedM2 else {
            debugLog("[PairSetup] Server proof mismatch!")
            throw PairSetupError.authenticationFailed
        }
        debugLog("[PairSetup] Server proof verified OK")

        // Derive encryption key from SRP session key K = SHA512(S)
        let sessionKeyData = Data(sessionKey)
        let signingKey = CryptoHelpers.hkdf(
            inputKey: sessionKeyData,
            salt: "Pair-Setup-Encrypt-Salt",
            info: "Pair-Setup-Encrypt-Info"
        )
        debugLog("[PairSetup] Derived signing key from session key K (\(sessionKey.count) bytes)")

        // Build sub-TLV with identity
        let controllerKey = CryptoHelpers.hkdf(
            inputKey: sessionKeyData,
            salt: "Pair-Setup-Controller-Sign-Salt",
            info: "Pair-Setup-Controller-Sign-Info"
        )
        let controllerKeyData = controllerKey.withUnsafeBytes { Data($0) }

        let sigMaterial = controllerKeyData + clientID + clientLTPK
        let signature = try clientSigningKey.signature(for: sigMaterial)
        debugLog("[PairSetup] Signed identity, signature: \(signature.count) bytes")

        let subTLV = TLV8.encode([
            (.identifier, clientID),
            (.publicKey, clientLTPK),
            (.signature, Data(signature)),
        ])
        debugLog("[PairSetup] Sub-TLV: \(subTLV.count) bytes")

        // Encrypt sub-TLV
        let nonce = CryptoHelpers.padNonce("PS-Msg05")
        let sealed = try ChaChaPoly.seal(subTLV, using: signingKey, nonce: nonce)
        let encrypted = Data(sealed.ciphertext) + Data(sealed.tag)
        debugLog("[PairSetup] Encrypted sub-TLV: \(encrypted.count) bytes")

        let tlvOut = TLV8.encode([
            (.seqNo, Data([0x05])),
            (.encryptedData, Data(encrypted)),
        ])
        debugLog("[PairSetup] M5 TLV: \(tlvOut.count) bytes")

        let opackPayload = OPACK.encode(.dict([
            ("_pd", .data(tlvOut)),
        ]))
        let frame = CompanionFrame(type: .pairSetupNext, payload: opackPayload)
        debugLog("[PairSetup] Sending M5...")
        let m6Response = try await connection.sendAndReceive(frame)
        debugLog("[PairSetup] Got M6 response")

        // Parse M6: extract server identity
        guard let m6Opack = OPACK.decode(m6Response.payload),
              let m6Pd = m6Opack["_pd"]?.dataValue else {
            throw PairSetupError.invalidResponse("Missing _pd in M6")
        }
        let m6TLV = TLV8.decode(m6Pd)

        if let errorData = TLV8.find(.error, in: m6TLV), let errByte = errorData.first {
            debugLog("[PairSetup] M6 error: \(errByte)")
            throw PairSetupError.serverError(errByte)
        }

        guard let encryptedData = TLV8.find(.encryptedData, in: m6TLV) else {
            throw PairSetupError.invalidResponse("Missing encrypted data in M6")
        }
        debugLog("[PairSetup] M6 encrypted data: \(encryptedData.count) bytes")

        // Decrypt server identity
        let decryptNonce = CryptoHelpers.padNonce("PS-Msg06")
        let edBytes = [UInt8](encryptedData)
        let ciphertext = Data(edBytes[0..<edBytes.count - 16])
        let edTag = Data(edBytes[edBytes.count - 16..<edBytes.count])
        let sealedBox = try ChaChaPoly.SealedBox(nonce: decryptNonce, ciphertext: ciphertext, tag: edTag)
        let decrypted = try ChaChaPoly.open(sealedBox, using: signingKey)
        debugLog("[PairSetup] Decrypted M6 server identity: \(decrypted.count) bytes")

        let serverTLV = TLV8.decode(decrypted)
        guard let serverID = TLV8.find(.identifier, in: serverTLV),
              let serverLTPK = TLV8.find(.publicKey, in: serverTLV) else {
            throw PairSetupError.invalidResponse("Missing server identity in M6")
        }
        debugLog("[PairSetup] Server ID: \(serverID.count) bytes, Server LTPK: \(serverLTPK.count) bytes")

        let credentials = HAPCredentials(
            clientLTSK: Data(clientSigningKey.rawRepresentation),
            clientLTPK: clientLTPK,
            clientID: clientID,
            serverLTPK: serverLTPK,
            serverID: serverID
        )
        debugLog("[PairSetup] Pairing complete!")
        return (m6Response, credentials)
    }

    // MARK: - Helpers

    private func sha512(_ bytes: [UInt8]) -> [UInt8] {
        Array(SHA512.hash(data: bytes))
    }

    private func trimLeadingZeros(_ bytes: [UInt8]) -> [UInt8] {
        guard let firstNonZero = bytes.firstIndex(where: { $0 != 0 }) else {
            return [0]
        }
        return Array(bytes[firstNonZero...])
    }

    // RFC 5054 N3072 prime (384 bytes big-endian)
    static let srpN3072Bytes: [UInt8] = {
        let hex = "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF"
        var bytes = [UInt8]()
        var i = hex.startIndex
        while i < hex.endIndex {
            let next = hex.index(i, offsetBy: 2)
            bytes.append(UInt8(hex[i..<next], radix: 16)!)
            i = next
        }
        return bytes
    }()
}
