import XCTest
@testable import AppleTVRemote

final class CompanionFrameTests: XCTestCase {

    func testSerialize() {
        let frame = CompanionFrame(type: .noOp, payload: Data())
        let data = frame.serialize()
        // type(1) + 3-byte length(0,0,0) = 4 bytes
        XCTAssertEqual(data, Data([0x01, 0x00, 0x00, 0x00]))
    }

    func testSerializeWithPayload() {
        let payload = Data([0xDE, 0xAD, 0xBE, 0xEF])
        let frame = CompanionFrame(type: .opackData, payload: payload)
        let data = frame.serialize()

        XCTAssertEqual(data.count, 8)
        XCTAssertEqual(data[0], CompanionFrameType.opackData.rawValue)
        XCTAssertEqual(data[1], 0x00) // length high
        XCTAssertEqual(data[2], 0x00) // length mid
        XCTAssertEqual(data[3], 0x04) // length low
        XCTAssertEqual(Data(data[4...]), payload)
    }

    func testParse() {
        let data = Data([0x07, 0x00, 0x00, 0x03, 0x01, 0x02, 0x03])
        let result = CompanionFrame.parse(from: data)

        XCTAssertNotNil(result)
        XCTAssertEqual(result?.frame.type, .opackData)
        XCTAssertEqual(result?.frame.payload, Data([0x01, 0x02, 0x03]))
        XCTAssertEqual(result?.consumed, 7)
    }

    func testParseIncompleteHeader() {
        let data = Data([0x07, 0x00])
        XCTAssertNil(CompanionFrame.parse(from: data))
    }

    func testParseIncompletePayload() {
        let data = Data([0x07, 0x00, 0x00, 0x05, 0x01, 0x02])
        XCTAssertNil(CompanionFrame.parse(from: data))
    }

    func testRoundTrip() {
        let payload = Data(repeating: 0x42, count: 1000)
        let frame = CompanionFrame(type: .opackEncrypted, payload: payload)
        let serialized = frame.serialize()
        let parsed = CompanionFrame.parse(from: serialized)

        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.frame.type, .opackEncrypted)
        XCTAssertEqual(parsed?.frame.payload, payload)
        XCTAssertEqual(parsed?.consumed, serialized.count)
    }

    func testParseLargePayload() {
        // Payload > 255 bytes to test 3-byte length encoding
        let payload = Data(repeating: 0xFF, count: 70000)
        let frame = CompanionFrame(type: .opackData, payload: payload)
        let serialized = frame.serialize()

        // Verify length bytes
        XCTAssertEqual(serialized[1], 0x01) // 70000 >> 16
        XCTAssertEqual(serialized[2], 0x11) // (70000 >> 8) & 0xFF
        XCTAssertEqual(serialized[3], 0x70) // 70000 & 0xFF

        let parsed = CompanionFrame.parse(from: serialized)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.frame.payload.count, 70000)
    }

    func testParseMultipleFrames() {
        let frame1 = CompanionFrame(type: .noOp, payload: Data())
        let frame2 = CompanionFrame(type: .opackData, payload: Data([0xAA, 0xBB]))
        var buffer = frame1.serialize()
        buffer.append(frame2.serialize())

        let result1 = CompanionFrame.parse(from: buffer)
        XCTAssertNotNil(result1)
        XCTAssertEqual(result1?.frame.type, .noOp)

        let remaining = Data(buffer[result1!.consumed...])
        let result2 = CompanionFrame.parse(from: remaining)
        XCTAssertNotNil(result2)
        XCTAssertEqual(result2?.frame.type, .opackData)
        XCTAssertEqual(result2?.frame.payload, Data([0xAA, 0xBB]))
    }
}
