import Foundation

enum CompanionButton: Int {
    case up = 1
    case down = 2
    case left = 3
    case right = 4
    case menu = 5
    case select = 6
    case home = 7
    case volumeUp = 8
    case volumeDown = 9
    case siri = 10
    case sleep = 12
    case wake = 13
    case playPause = 14
}

enum CompanionCommands {
    /// Start a Companion session with the Apple TV.
    static func sessionStart(xid: Int) -> CompanionFrame {
        let payload = OPACK.encode(.dict([
            ("_i", .string("_sessionStart")),
            ("_t", .int(2)),
            ("_c", .dict([
                ("_srvT", .string("com.apple.tvremoteservices")),
            ])),
        ]))
        return CompanionFrame(type: .opackData, payload: payload)
    }

    /// HID button press (down).
    static func buttonDown(_ button: CompanionButton) -> CompanionFrame {
        let payload = OPACK.encode(.dict([
            ("_i", .string("_hidC")),
            ("_t", .int(2)),
            ("_c", .dict([
                ("_hBtS", .int(1)),  // Button state: pressed
                ("_hidC", .int(Int64(button.rawValue))),
            ])),
        ]))
        return CompanionFrame(type: .opackData, payload: payload)
    }

    /// HID button release (up).
    static func buttonUp(_ button: CompanionButton) -> CompanionFrame {
        let payload = OPACK.encode(.dict([
            ("_i", .string("_hidC")),
            ("_t", .int(2)),
            ("_c", .dict([
                ("_hBtS", .int(2)),  // Button state: released
                ("_hidC", .int(Int64(button.rawValue))),
            ])),
        ]))
        return CompanionFrame(type: .opackData, payload: payload)
    }

    /// HID touch event for trackpad emulation.
    /// - phase: 1 = began, 2 = moved, 3 = ended
    /// - x, y: normalized coordinates (0.0 to 1.0, origin at top-left)
    /// - finger: finger index (usually 1)
    static func touchEvent(phase: Int, x: Double, y: Double, finger: Int = 1) -> CompanionFrame {
        let payload = OPACK.encode(.dict([
            ("_i", .string("_hidC")),
            ("_t", .int(2)),
            ("_c", .dict([
                ("_hTcS", .int(Int64(phase))),
                ("_hTcXN", .float64(x)),
                ("_hTcYN", .float64(y)),
                ("_hTcID", .int(Int64(finger))),
            ])),
        ]))
        return CompanionFrame(type: .opackData, payload: payload)
    }

    /// Send keyboard text input.
    static func sendText(_ text: String) -> CompanionFrame {
        let payload = OPACK.encode(.dict([
            ("_i", .string("_kbC")),
            ("_t", .int(2)),
            ("_c", .dict([
                ("_kbS", .string(text)),
            ])),
        ]))
        return CompanionFrame(type: .opackData, payload: payload)
    }

    /// Launch an app by bundle ID.
    static func launchApp(bundleID: String) -> CompanionFrame {
        let payload = OPACK.encode(.dict([
            ("_i", .string("_launchApp")),
            ("_t", .int(2)),
            ("_c", .dict([
                ("_bundleID", .string(bundleID)),
            ])),
        ]))
        return CompanionFrame(type: .opackData, payload: payload)
    }
}
