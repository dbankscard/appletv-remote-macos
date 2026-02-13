import Foundation

enum ConnectionStatus: Equatable {
    case disconnected
    case connecting
    case pairing
    case connected
    case error(String)
}

struct AppleTVDevice: Identifiable, Hashable {
    let id: String        // Bonjour service name (stable identifier)
    let name: String
    let host: String
    let port: Int
    let modelName: String
}

struct HAPCredentials: Codable {
    let clientLTSK: Data   // Ed25519 secret key (64 bytes)
    let clientLTPK: Data   // Ed25519 public key (32 bytes)
    let clientID: Data     // UUID as data
    let serverLTPK: Data   // Server's Ed25519 public key
    let serverID: Data     // Server's identifier
}
