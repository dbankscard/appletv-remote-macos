import SwiftUI

struct RemoteControlView: View {
    let manager: AppleTVManager

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(manager.currentDevice?.name ?? "Apple TV")
                        .font(.headline)
                        .lineLimit(1)
                    Text("Connected")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
                Spacer()
                Button {
                    manager.disconnect()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Disconnect")
            }
            .padding(.horizontal)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            // Trackpad area
            TrackpadView(manager: manager)
                .frame(height: 180)
                .padding(.horizontal, 20)
                .padding(.top, 12)

            Text("Swipe or tap to navigate")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)

            // Button rows
            VStack(spacing: 10) {
                // Menu / Home row
                HStack(spacing: 20) {
                    RemoteButton(symbol: "chevron.backward", label: "Menu") {
                        manager.pressButton(.menu)
                    }
                    RemoteButton(symbol: "house.fill", label: "Home") {
                        manager.pressButton(.home)
                    }
                    RemoteButton(symbol: "playpause.fill", label: "Play") {
                        manager.pressButton(.playPause)
                    }
                }

                // Volume / Power row
                HStack(spacing: 20) {
                    RemoteButton(symbol: "speaker.minus.fill", label: "Vol-") {
                        manager.pressButton(.volumeDown)
                    }
                    RemoteButton(symbol: "speaker.plus.fill", label: "Vol+") {
                        manager.pressButton(.volumeUp)
                    }
                    RemoteButton(symbol: "power", label: "Sleep") {
                        manager.pressButton(.sleep)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KeyboardShortcutHandler(manager: manager))
    }
}

// MARK: - Trackpad View

struct TrackpadView: NSViewRepresentable {
    let manager: AppleTVManager

    func makeNSView(context: Context) -> TrackpadNSView {
        let view = TrackpadNSView()
        view.manager = manager
        return view
    }

    func updateNSView(_ nsView: TrackpadNSView, context: Context) {
        nsView.manager = manager
    }
}

final class TrackpadNSView: NSView {
    var manager: AppleTVManager?
    private var trackingArea: NSTrackingArea?
    private var touchStartLocation: CGPoint?
    private var isDragging = false

    private let swipeThreshold: CGFloat = 10
    private var lastSendTime: Date = .distantPast
    private let sendInterval: TimeInterval = 0.016 // ~60fps

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
            owner: self
        )
        addTrackingArea(trackingArea!)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 16, yRadius: 16)
        NSColor.quaternaryLabelColor.setFill()
        path.fill()
        NSColor.tertiaryLabelColor.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        touchStartLocation = loc
        isDragging = false

        let (nx, ny) = normalized(loc)
        manager?.sendTouchEvent(phase: 1, x: nx, y: ny)
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        isDragging = true

        // Throttle touch events
        let now = Date()
        guard now.timeIntervalSince(lastSendTime) >= sendInterval else { return }
        lastSendTime = now

        let (nx, ny) = normalized(loc)
        manager?.sendTouchEvent(phase: 2, x: nx, y: ny)
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)

        if !isDragging {
            // Tap -> Select
            manager?.pressButton(.select)
        } else {
            let (nx, ny) = normalized(loc)
            manager?.sendTouchEvent(phase: 3, x: nx, y: ny)

            // Check for directional swipe
            if let start = touchStartLocation {
                let dx = loc.x - start.x
                let dy = loc.y - start.y
                let distance = sqrt(dx * dx + dy * dy)

                if distance > swipeThreshold {
                    if abs(dx) > abs(dy) {
                        manager?.pressButton(dx > 0 ? .right : .left)
                    } else {
                        // Note: NSView Y is flipped (up = positive)
                        manager?.pressButton(dy > 0 ? .up : .down)
                    }
                }
            }
        }

        touchStartLocation = nil
        isDragging = false
    }

    private func normalized(_ point: CGPoint) -> (Double, Double) {
        let x = max(0, min(1, point.x / bounds.width))
        let y = max(0, min(1, 1.0 - point.y / bounds.height)) // Flip Y
        return (x, y)
    }
}

// MARK: - Remote Button

struct RemoteButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                Text(label)
                    .font(.caption2)
            }
            .frame(width: 60, height: 48)
        }
        .buttonStyle(.bordered)
    }
}

// MARK: - Keyboard Shortcuts

struct KeyboardShortcutHandler: NSViewRepresentable {
    let manager: AppleTVManager

    func makeNSView(context: Context) -> NSView {
        let view = KeyboardNSView()
        view.manager = manager
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

final class KeyboardNSView: NSView {
    var manager: AppleTVManager?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            setupMonitor()
        } else {
            removeMonitor()
        }
    }

    private func setupMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let manager = self.manager else { return event }

            // Check for Cmd modifier (for volume)
            let hasCmd = event.modifierFlags.contains(.command)

            switch event.keyCode {
            case 126: // Up arrow
                if hasCmd {
                    manager.pressButton(.volumeUp)
                } else {
                    manager.pressButton(.up)
                }
                return nil
            case 125: // Down arrow
                if hasCmd {
                    manager.pressButton(.volumeDown)
                } else {
                    manager.pressButton(.down)
                }
                return nil
            case 123: // Left arrow
                manager.pressButton(.left)
                return nil
            case 124: // Right arrow
                manager.pressButton(.right)
                return nil
            case 36: // Return
                manager.pressButton(.select)
                return nil
            case 53: // Escape
                manager.pressButton(.menu)
                return nil
            case 49: // Space
                manager.pressButton(.playPause)
                return nil
            case 4: // H
                if !hasCmd {
                    manager.pressButton(.home)
                    return nil
                }
            default:
                break
            }
            return event
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    deinit {
        removeMonitor()
    }
}
