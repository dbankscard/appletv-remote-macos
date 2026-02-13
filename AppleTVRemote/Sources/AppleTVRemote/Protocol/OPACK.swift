import Foundation

enum OPACK {
    enum Value {
        case null
        case bool(Bool)
        case int(Int64)
        case float32(Float)
        case float64(Double)
        case string(String)
        case data(Data)
        case uuid(UUID)
        case date(Date)
        case array([Value])
        case dict([(String, Value)])

        var stringValue: String? {
            if case .string(let s) = self { return s }
            return nil
        }

        var intValue: Int64? {
            if case .int(let i) = self { return i }
            return nil
        }

        var dataValue: Data? {
            if case .data(let d) = self { return d }
            return nil
        }

        var boolValue: Bool? {
            if case .bool(let b) = self { return b }
            return nil
        }

        var arrayValue: [Value]? {
            if case .array(let a) = self { return a }
            return nil
        }

        var dictValue: [(String, Value)]? {
            if case .dict(let d) = self { return d }
            return nil
        }

        subscript(key: String) -> Value? {
            guard case .dict(let pairs) = self else { return nil }
            return pairs.first(where: { $0.0 == key })?.1
        }
    }

    // MARK: - Encode

    static func encode(_ value: Value) -> Data {
        var data = Data()
        encodeValue(value, into: &data)
        return data
    }

    private static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var v = value.littleEndian
        data.append(Data(bytes: &v, count: MemoryLayout<T>.size))
    }

    private static func encodeValue(_ value: Value, into data: inout Data) {
        switch value {
        case .null:
            data.append(0x04)

        case .bool(let b):
            data.append(b ? 0x01 : 0x02)

        case .int(let n):
            if n >= 0 && n <= 39 {
                data.append(UInt8(0x08 + n))
            } else if n >= 0 && n <= 0xFF {
                data.append(0x30)
                data.append(UInt8(n))
            } else if n >= 0 && n <= 0xFFFF {
                data.append(0x31)
                appendLE(UInt16(n), to: &data)
            } else if n >= 0 && n <= 0xFFFF_FFFF {
                data.append(0x32)
                appendLE(UInt32(n), to: &data)
            } else {
                data.append(0x33)
                appendLE(UInt64(bitPattern: n), to: &data)
            }

        case .float32(let f):
            data.append(0x35)
            appendLE(f.bitPattern, to: &data)

        case .float64(let d):
            data.append(0x36)
            appendLE(d.bitPattern, to: &data)

        case .string(let s):
            let utf8 = Array(s.utf8)
            let len = utf8.count
            if len <= 32 {
                // 0x40 = empty string, 0x41 = 1 byte, ... 0x60 = 32 bytes
                data.append(UInt8(0x40 + len))
            } else if len <= 0xFF {
                data.append(0x61)
                data.append(UInt8(len))
            } else if len <= 0xFFFF {
                data.append(0x62)
                appendLE(UInt16(len), to: &data)
            } else if len <= 0xFF_FFFF {
                data.append(0x63)
                // 3-byte LE length
                data.append(UInt8(len & 0xFF))
                data.append(UInt8((len >> 8) & 0xFF))
                data.append(UInt8((len >> 16) & 0xFF))
            } else {
                data.append(0x64)
                appendLE(UInt32(len), to: &data)
            }
            data.append(contentsOf: utf8)

        case .data(let d):
            let len = d.count
            if len <= 32 {
                // 0x70 = empty data, 0x71 = 1 byte, ... 0x90 = 32 bytes
                data.append(UInt8(0x70 + len))
            } else if len <= 0xFF {
                data.append(0x91)
                data.append(UInt8(len))
            } else if len <= 0xFFFF {
                data.append(0x92)
                appendLE(UInt16(len), to: &data)
            } else if len <= 0xFFFF_FFFF {
                data.append(0x93)
                appendLE(UInt32(len), to: &data)
            } else {
                data.append(0x94)
                appendLE(UInt64(len), to: &data)
            }
            data.append(d)

        case .uuid(let u):
            data.append(0x05)
            let (b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,b10,b11,b12,b13,b14,b15) = u.uuid
            data.append(contentsOf: [b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,b10,b11,b12,b13,b14,b15])

        case .date(let d):
            data.append(0x06)
            appendLE(d.timeIntervalSince1970.bitPattern, to: &data)

        case .array(let arr):
            let count = arr.count
            if count < 15 {
                data.append(UInt8(0xD0 + count))
            } else {
                data.append(0xDF)
            }
            for item in arr {
                encodeValue(item, into: &data)
            }
            if count >= 15 {
                data.append(0x03) // terminator
            }

        case .dict(let pairs):
            let count = pairs.count
            if count < 15 {
                data.append(UInt8(0xE0 + count))
            } else {
                data.append(0xEF)
            }
            for (key, val) in pairs {
                encodeValue(.string(key), into: &data)
                encodeValue(val, into: &data)
            }
            if count >= 15 {
                data.append(0x03) // terminator
            }
        }
    }

    // MARK: - Decode

    static func decode(_ data: Data) -> Value? {
        var offset = 0
        var strings: [String] = []
        return decodeValue(data, offset: &offset, strings: &strings)
    }

    private static func decodeValue(_ data: Data, offset: inout Int, strings: inout [String]) -> Value? {
        guard offset < data.count else { return nil }
        let tag = data[offset]
        offset += 1

        switch tag {
        case 0x01: return .bool(true)
        case 0x02: return .bool(false)
        case 0x03: return nil // terminator
        case 0x04: return .null

        case 0x05: // UUID
            guard offset + 16 <= data.count else { return nil }
            let bytes = data[offset..<offset+16]
            offset += 16
            let uuid = NSUUID(uuidBytes: [UInt8](bytes)) as UUID
            return .uuid(uuid)

        case 0x06: // Date
            guard offset + 8 <= data.count else { return nil }
            let bits = data[offset..<offset+8].withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian }
            offset += 8
            return .date(Date(timeIntervalSince1970: Double(bitPattern: bits)))

        case 0x08...0x2F: // Small ints 0-39
            return .int(Int64(tag - 0x08))

        case 0x30: // UInt8
            guard offset + 1 <= data.count else { return nil }
            let v = data[offset]
            offset += 1
            return .int(Int64(v))

        case 0x31: // UInt16 LE
            guard offset + 2 <= data.count else { return nil }
            let v = data[offset..<offset+2].withUnsafeBytes { $0.loadUnaligned(as: UInt16.self).littleEndian }
            offset += 2
            return .int(Int64(v))

        case 0x32: // UInt32 LE
            guard offset + 4 <= data.count else { return nil }
            let v = data[offset..<offset+4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
            offset += 4
            return .int(Int64(v))

        case 0x33: // Int64 LE
            guard offset + 8 <= data.count else { return nil }
            let v = data[offset..<offset+8].withUnsafeBytes { $0.loadUnaligned(as: Int64.self).littleEndian }
            offset += 8
            return .int(v)

        case 0x35: // Float32
            guard offset + 4 <= data.count else { return nil }
            let bits = data[offset..<offset+4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
            offset += 4
            return .float32(Float(bitPattern: bits))

        case 0x36: // Float64
            guard offset + 8 <= data.count else { return nil }
            let bits = data[offset..<offset+8].withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian }
            offset += 8
            return .float64(Double(bitPattern: bits))

        // Strings: 0x40 = empty, 0x41-0x60 = inline (1-32 bytes)
        case 0x40:
            let s = ""
            strings.append(s)
            return .string(s)

        case 0x41...0x60:
            let len = Int(tag - 0x40)
            guard offset + len <= data.count else { return nil }
            let s = String(bytes: data[offset..<offset+len], encoding: .utf8) ?? ""
            offset += len
            strings.append(s)
            return .string(s)

        case 0x61: // String with 1-byte length
            guard offset + 1 <= data.count else { return nil }
            let len = Int(data[offset])
            offset += 1
            guard offset + len <= data.count else { return nil }
            let s = String(bytes: data[offset..<offset+len], encoding: .utf8) ?? ""
            offset += len
            strings.append(s)
            return .string(s)

        case 0x62: // String with 2-byte LE length
            guard offset + 2 <= data.count else { return nil }
            let len = Int(data[offset..<offset+2].withUnsafeBytes { $0.loadUnaligned(as: UInt16.self).littleEndian })
            offset += 2
            guard offset + len <= data.count else { return nil }
            let s = String(bytes: data[offset..<offset+len], encoding: .utf8) ?? ""
            offset += len
            strings.append(s)
            return .string(s)

        case 0x63: // String with 3-byte LE length
            guard offset + 3 <= data.count else { return nil }
            let len = Int(data[offset]) | (Int(data[offset+1]) << 8) | (Int(data[offset+2]) << 16)
            offset += 3
            guard offset + len <= data.count else { return nil }
            let s = String(bytes: data[offset..<offset+len], encoding: .utf8) ?? ""
            offset += len
            strings.append(s)
            return .string(s)

        case 0x64: // String with 4-byte LE length
            guard offset + 4 <= data.count else { return nil }
            let len = Int(data[offset..<offset+4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian })
            offset += 4
            guard offset + len <= data.count else { return nil }
            let s = String(bytes: data[offset..<offset+len], encoding: .utf8) ?? ""
            offset += len
            strings.append(s)
            return .string(s)

        // Data: 0x70 = empty, 0x71-0x90 = inline (1-32 bytes)
        case 0x70:
            return .data(Data())

        case 0x71...0x90:
            let len = Int(tag - 0x70)
            guard offset + len <= data.count else { return nil }
            let d = Data(data[offset..<offset+len])
            offset += len
            return .data(d)

        case 0x91: // Data with 1-byte length
            guard offset + 1 <= data.count else { return nil }
            let len = Int(data[offset])
            offset += 1
            guard offset + len <= data.count else { return nil }
            let d = Data(data[offset..<offset+len])
            offset += len
            return .data(d)

        case 0x92: // Data with 2-byte LE length
            guard offset + 2 <= data.count else { return nil }
            let len = Int(data[offset..<offset+2].withUnsafeBytes { $0.loadUnaligned(as: UInt16.self).littleEndian })
            offset += 2
            guard offset + len <= data.count else { return nil }
            let d = Data(data[offset..<offset+len])
            offset += len
            return .data(d)

        case 0x93: // Data with 4-byte LE length
            guard offset + 4 <= data.count else { return nil }
            let len = Int(data[offset..<offset+4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian })
            offset += 4
            guard offset + len <= data.count else { return nil }
            let d = Data(data[offset..<offset+len])
            offset += len
            return .data(d)

        case 0x94: // Data with 8-byte LE length
            guard offset + 8 <= data.count else { return nil }
            let len = Int(data[offset..<offset+8].withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian })
            offset += 8
            guard offset + len <= data.count else { return nil }
            let d = Data(data[offset..<offset+len])
            offset += len
            return .data(d)

        case 0xA0...0xC4: // String back-reference
            let index = Int(tag - 0xA0)
            guard index < strings.count else { return nil }
            return .string(strings[index])

        case 0xD0: // Empty array
            return .array([])

        case 0xD1...0xDE: // Fixed-size arrays (1-14)
            let count = Int(tag - 0xD0)
            var arr: [Value] = []
            for _ in 0..<count {
                guard let v = decodeValue(data, offset: &offset, strings: &strings) else { break }
                arr.append(v)
            }
            return .array(arr)

        case 0xDF: // Terminated array
            var arr: [Value] = []
            while offset < data.count {
                if data[offset] == 0x03 {
                    offset += 1
                    break
                }
                guard let v = decodeValue(data, offset: &offset, strings: &strings) else { break }
                arr.append(v)
            }
            return .array(arr)

        case 0xE0: // Empty dict
            return .dict([])

        case 0xE1...0xEE: // Fixed-size dicts (1-14)
            let count = Int(tag - 0xE0)
            var pairs: [(String, Value)] = []
            for _ in 0..<count {
                guard let keyVal = decodeValue(data, offset: &offset, strings: &strings),
                      let key = keyVal.stringValue,
                      let val = decodeValue(data, offset: &offset, strings: &strings) else { break }
                pairs.append((key, val))
            }
            return .dict(pairs)

        case 0xEF: // Terminated dict
            var pairs: [(String, Value)] = []
            while offset < data.count {
                if data[offset] == 0x03 {
                    offset += 1
                    break
                }
                guard let keyVal = decodeValue(data, offset: &offset, strings: &strings),
                      let key = keyVal.stringValue,
                      let val = decodeValue(data, offset: &offset, strings: &strings) else { break }
                pairs.append((key, val))
            }
            return .dict(pairs)

        default:
            return nil
        }
    }

    // MARK: - Convenience builders

    static func buildDict(_ pairs: [(String, Value)]) -> Value {
        .dict(pairs)
    }
}
