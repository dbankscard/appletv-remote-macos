import XCTest
@testable import AppleTVRemote

final class OPACKTests: XCTestCase {

    func testEncodeDecodeNull() {
        let value = OPACK.Value.null
        let data = OPACK.encode(value)
        let decoded = OPACK.decode(data)
        if case .null = decoded {
            // success
        } else {
            XCTFail("Expected null, got \(String(describing: decoded))")
        }
    }

    func testEncodeDecodeBool() {
        let trueData = OPACK.encode(.bool(true))
        let falseData = OPACK.encode(.bool(false))

        XCTAssertEqual(OPACK.decode(trueData)?.boolValue, true)
        XCTAssertEqual(OPACK.decode(falseData)?.boolValue, false)
    }

    func testEncodeDecodeSmallInt() {
        for i in 0...39 {
            let data = OPACK.encode(.int(Int64(i)))
            XCTAssertEqual(data.count, 1, "Small int \(i) should encode to 1 byte")
            let decoded = OPACK.decode(data)
            XCTAssertEqual(decoded?.intValue, Int64(i))
        }
    }

    func testEncodeDecodeLargerInts() {
        let values: [Int64] = [-1, 100, 256, 70000, -32768, Int64(Int32.max), Int64(Int32.min)]
        for v in values {
            let data = OPACK.encode(.int(v))
            let decoded = OPACK.decode(data)
            XCTAssertEqual(decoded?.intValue, v, "Failed for \(v)")
        }
    }

    func testEncodeDecodeString() {
        let short = "hello"
        let data = OPACK.encode(.string(short))
        let decoded = OPACK.decode(data)
        XCTAssertEqual(decoded?.stringValue, short)

        let empty = ""
        let emptyData = OPACK.encode(.string(empty))
        let emptyDecoded = OPACK.decode(emptyData)
        XCTAssertEqual(emptyDecoded?.stringValue, empty)
    }

    func testEncodeDecodeLongString() {
        let long = String(repeating: "a", count: 300)
        let data = OPACK.encode(.string(long))
        let decoded = OPACK.decode(data)
        XCTAssertEqual(decoded?.stringValue, long)
    }

    func testEncodeDecodeData() {
        let bytes = Data([0x01, 0x02, 0x03, 0xFF])
        let data = OPACK.encode(.data(bytes))
        let decoded = OPACK.decode(data)
        XCTAssertEqual(decoded?.dataValue, bytes)
    }

    func testEncodeDecodeArray() {
        let arr: OPACK.Value = .array([.int(1), .string("two"), .bool(true)])
        let data = OPACK.encode(arr)
        let decoded = OPACK.decode(data)

        guard let items = decoded?.arrayValue, items.count == 3 else {
            XCTFail("Expected array of 3")
            return
        }
        XCTAssertEqual(items[0].intValue, 1)
        XCTAssertEqual(items[1].stringValue, "two")
        XCTAssertEqual(items[2].boolValue, true)
    }

    func testEncodeDecodeDict() {
        let dict: OPACK.Value = .dict([
            ("_t", .int(2)),
            ("_i", .string("_hidC")),
        ])
        let data = OPACK.encode(dict)
        let decoded = OPACK.decode(data)

        XCTAssertEqual(decoded?["_t"]?.intValue, 2)
        XCTAssertEqual(decoded?["_i"]?.stringValue, "_hidC")
    }

    func testNestedDict() {
        let nested: OPACK.Value = .dict([
            ("_t", .int(2)),
            ("_c", .dict([
                ("_hBtS", .int(1)),
                ("_hidC", .int(6)),
            ])),
        ])
        let data = OPACK.encode(nested)
        let decoded = OPACK.decode(data)

        XCTAssertEqual(decoded?["_t"]?.intValue, 2)
        XCTAssertEqual(decoded?["_c"]?["_hBtS"]?.intValue, 1)
        XCTAssertEqual(decoded?["_c"]?["_hidC"]?.intValue, 6)
    }

    func testStringBackReference() {
        // Encode two dicts with the same key - the second should use a back-reference
        let value: OPACK.Value = .array([
            .dict([("key", .int(1))]),
            .dict([("key", .int(2))]),
        ])
        let data = OPACK.encode(value)
        let decoded = OPACK.decode(data)

        guard let items = decoded?.arrayValue, items.count == 2 else {
            XCTFail("Expected array of 2")
            return
        }
        XCTAssertEqual(items[0]["key"]?.intValue, 1)
        XCTAssertEqual(items[1]["key"]?.intValue, 2)
    }
}
