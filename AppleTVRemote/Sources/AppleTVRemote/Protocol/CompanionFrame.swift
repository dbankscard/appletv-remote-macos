import Foundation

enum CompanionFrameType: UInt8 {
    case noOp = 1
    case pairSetupStart = 3
    case pairSetupNext = 4
    case pairVerifyStart = 5
    case pairVerifyNext = 6
    case opackData = 7
    case opackEncrypted = 8
}

struct CompanionFrame {
    let type: CompanionFrameType
    let payload: Data

    func serialize() -> Data {
        var data = Data()
        data.append(type.rawValue)
        // 3-byte big-endian length
        let len = UInt32(payload.count)
        data.append(UInt8((len >> 16) & 0xFF))
        data.append(UInt8((len >> 8) & 0xFF))
        data.append(UInt8(len & 0xFF))
        data.append(payload)
        return data
    }

    static func parse(from buffer: Data) -> (frame: CompanionFrame, consumed: Int)? {
        guard buffer.count >= 4 else { return nil }

        guard let frameType = CompanionFrameType(rawValue: buffer[buffer.startIndex]) else {
            return nil
        }

        let len = Int(buffer[buffer.startIndex + 1]) << 16
            | Int(buffer[buffer.startIndex + 2]) << 8
            | Int(buffer[buffer.startIndex + 3])

        let totalSize = 4 + len
        guard buffer.count >= totalSize else { return nil }

        let payload = Data(buffer[buffer.startIndex + 4 ..< buffer.startIndex + totalSize])
        let frame = CompanionFrame(type: frameType, payload: payload)
        return (frame, totalSize)
    }
}
