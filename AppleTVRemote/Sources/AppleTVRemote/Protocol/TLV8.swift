import Foundation

enum TLV8 {
    enum Tag: UInt8 {
        case method = 0x00
        case identifier = 0x01
        case salt = 0x02
        case publicKey = 0x03
        case proof = 0x04
        case encryptedData = 0x05
        case seqNo = 0x06
        case error = 0x07
        case signature = 0x0A
    }

    static func encode(_ items: [(Tag, Data)]) -> Data {
        var result = Data()
        for (tag, value) in items {
            let bytes = [UInt8](value)
            var offset = 0
            repeat {
                let chunkSize = min(255, bytes.count - offset)
                result.append(tag.rawValue)
                result.append(UInt8(chunkSize))
                if chunkSize > 0 {
                    result.append(contentsOf: bytes[offset..<offset + chunkSize])
                }
                offset += chunkSize
            } while offset < bytes.count
        }
        return result
    }

    static func decode(_ data: Data) -> [(Tag, Data)] {
        let bytes = [UInt8](data)
        var items: [(Tag, Data)] = []
        var offset = 0
        while offset + 1 < bytes.count {
            let tagByte = bytes[offset]
            let length = Int(bytes[offset + 1])
            offset += 2
            let value: Data
            if length > 0 && offset + length <= bytes.count {
                value = Data(bytes[offset..<offset + length])
                offset += length
            } else if length == 0 {
                value = Data()
            } else {
                break
            }
            guard let tag = Tag(rawValue: tagByte) else {
                continue
            }
            // Concatenate fragments: same tag in sequence
            if let lastIndex = items.indices.last, items[lastIndex].0 == tag {
                items[lastIndex].1.append(value)
            } else {
                items.append((tag, value))
            }
        }
        return items
    }

    static func find(_ tag: Tag, in items: [(Tag, Data)]) -> Data? {
        items.first(where: { $0.0 == tag })?.1
    }
}
