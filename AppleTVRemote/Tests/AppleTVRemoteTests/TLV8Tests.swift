import XCTest
@testable import AppleTVRemote

final class TLV8Tests: XCTestCase {

    func testEncodeSimple() {
        let items: [(TLV8.Tag, Data)] = [
            (.seqNo, Data([0x01])),
            (.method, Data([0x00])),
        ]
        let encoded = TLV8.encode(items)

        // seqNo(0x06), length(1), value(0x01), method(0x00), length(1), value(0x00)
        XCTAssertEqual(encoded, Data([0x06, 0x01, 0x01, 0x00, 0x01, 0x00]))
    }

    func testEncodeFragmentation() {
        // Data longer than 255 bytes should be fragmented
        let longData = Data(repeating: 0xAA, count: 300)
        let items: [(TLV8.Tag, Data)] = [(.publicKey, longData)]
        let encoded = TLV8.encode(items)

        // First fragment: tag(0x03) + length(255) + 255 bytes
        // Second fragment: tag(0x03) + length(45) + 45 bytes
        XCTAssertEqual(encoded.count, 2 + 255 + 2 + 45)
        XCTAssertEqual(encoded[0], TLV8.Tag.publicKey.rawValue)
        XCTAssertEqual(encoded[1], 255)
        XCTAssertEqual(encoded[257], TLV8.Tag.publicKey.rawValue)
        XCTAssertEqual(encoded[258], 45)
    }

    func testDecodeSimple() {
        let data = Data([0x06, 0x01, 0x01, 0x00, 0x01, 0x00])
        let items = TLV8.decode(data)

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].0, .seqNo)
        XCTAssertEqual(items[0].1, Data([0x01]))
        XCTAssertEqual(items[1].0, .method)
        XCTAssertEqual(items[1].1, Data([0x00]))
    }

    func testDecodeFragmentConcatenation() {
        // Two fragments of the same tag should be concatenated
        let frag1 = Data(repeating: 0xBB, count: 255)
        let frag2 = Data(repeating: 0xCC, count: 10)

        var encoded = Data()
        encoded.append(TLV8.Tag.publicKey.rawValue)
        encoded.append(255)
        encoded.append(frag1)
        encoded.append(TLV8.Tag.publicKey.rawValue)
        encoded.append(10)
        encoded.append(frag2)

        let items = TLV8.decode(encoded)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].0, .publicKey)
        XCTAssertEqual(items[0].1.count, 265)
    }

    func testFindTag() {
        let items: [(TLV8.Tag, Data)] = [
            (.seqNo, Data([0x03])),
            (.publicKey, Data([0x01, 0x02])),
            (.proof, Data([0xFF])),
        ]
        XCTAssertEqual(TLV8.find(.seqNo, in: items), Data([0x03]))
        XCTAssertEqual(TLV8.find(.publicKey, in: items), Data([0x01, 0x02]))
        XCTAssertEqual(TLV8.find(.proof, in: items), Data([0xFF]))
        XCTAssertNil(TLV8.find(.error, in: items))
    }

    func testRoundTrip() {
        let original: [(TLV8.Tag, Data)] = [
            (.seqNo, Data([0x05])),
            (.encryptedData, Data(repeating: 0x42, count: 512)),
        ]
        let encoded = TLV8.encode(original)
        let decoded = TLV8.decode(encoded)

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(TLV8.find(.seqNo, in: decoded), Data([0x05]))
        XCTAssertEqual(TLV8.find(.encryptedData, in: decoded)?.count, 512)
    }
}
