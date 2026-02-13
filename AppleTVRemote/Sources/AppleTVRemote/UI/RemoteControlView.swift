import SwiftUI

struct RemoteControlView: View {
    let manager: AppleTVManager
    @State private var isPressedMenu = false
    @State private var isPressedHome = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)

                Text(manager.currentDevice?.name ?? "Apple TV")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                Button {
                    manager.disconnect()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Disconnect")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // Trackpad
            TrackpadView(manager: manager)
                .frame(height: 200)
                .padding(.horizontal, 24)

            Text("Swipe or click to navigate")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.quaternary)
                .padding(.top, 6)

            Spacer().frame(height: 20)

            // Transport controls
            HStack(spacing: 0) {
                TransportButton(symbol: "backward.fill", size: 14) {
                    manager.pressButton(.left)
                }
                Spacer()
                TransportButton(symbol: "playpause.fill", size: 16) {
                    manager.pressButton(.playPause)
                }
                Spacer()
                TransportButton(symbol: "forward.fill", size: 14) {
                    manager.pressButton(.right)
                }
            }
            .padding(.horizontal, 50)

            Spacer().frame(height: 16)

            // Bottom button row
            HStack(spacing: 0) {
                BottomButton(symbol: "chevron.backward", label: "Back") {
                    manager.pressButton(.menu)
                }
                Spacer()
                BottomButton(symbol: "tv.fill", label: "Home") {
                    manager.pressButton(.home)
                }
                Spacer()
                BottomButton(symbol: "speaker.wave.2.fill", label: "Vol +") {
                    manager.pressButton(.volumeUp)
                }
                Spacer()
                BottomButton(symbol: "speaker.fill", label: "Vol -") {
                    manager.pressButton(.volumeDown)
                }
                Spacer()
                BottomButton(symbol: "power", label: "Sleep") {
                    manager.pressButton(.sleep)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KeyboardShortcutHandler(manager: manager))
    }
}

// MARK: - Transport Button

private struct TransportButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .fill(isPressed ? .white.opacity(0.1) : isHovered ? .white.opacity(0.06) : .clear)
                )
                .scaleEffect(isPressed ? 0.9 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isPressed)
                .animation(.easeOut(duration: 0.2), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }
}

// MARK: - Bottom Button

private struct BottomButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isHovered ? .primary : .secondary)
                Text(label)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(isHovered ? .secondary : .quaternary)
            }
            .frame(width: 44, height: 38)
            .animation(.easeOut(duration: 0.2), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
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
    private var isHovered = false
    private var isPressed = false

    private let swipeThreshold: CGFloat = 10
    private var lastSendTime: Date = .distantPast
    private let sendInterval: TimeInterval = 0.016

    // Scroll state - accumulate deltas and fire directional presses
    private var scrollAccumX: CGFloat = 0
    private var scrollAccumY: CGFloat = 0
    private let scrollThreshold: CGFloat = 30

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
        let cornerRadius: CGFloat = 20
        let insetRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: cornerRadius, yRadius: cornerRadius)

        // Background fill - subtle gradient
        let bgColor: NSColor = isPressed
            ? NSColor.white.withAlphaComponent(0.08)
            : isHovered
                ? NSColor.white.withAlphaComponent(0.05)
                : NSColor.white.withAlphaComponent(0.035)
        bgColor.setFill()
        path.fill()

        // Border
        let borderColor: NSColor = isHovered
            ? NSColor.white.withAlphaComponent(0.15)
            : NSColor.white.withAlphaComponent(0.08)
        borderColor.setStroke()
        path.lineWidth = 0.5
        path.stroke()

        // Inner shadow effect at top
        let innerHighlight = NSBezierPath(roundedRect: insetRect.insetBy(dx: 1, dy: 1), xRadius: cornerRadius - 1, yRadius: cornerRadius - 1)
        NSColor.white.withAlphaComponent(0.03).setStroke()
        innerHighlight.lineWidth = 0.5
        innerHighlight.stroke()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        touchStartLocation = loc
        isDragging = false
        isPressed = true
        needsDisplay = true

        let (nx, ny) = normalized(loc)
        manager?.sendTouchEvent(phase: 1, x: nx, y: ny)
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        isDragging = true

        let now = Date()
        guard now.timeIntervalSince(lastSendTime) >= sendInterval else { return }
        lastSendTime = now

        let (nx, ny) = normalized(loc)
        manager?.sendTouchEvent(phase: 2, x: nx, y: ny)
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        isPressed = false
        needsDisplay = true

        if !isDragging {
            manager?.pressButton(.select)
        } else {
            let (nx, ny) = normalized(loc)
            manager?.sendTouchEvent(phase: 3, x: nx, y: ny)

            if let start = touchStartLocation {
                let dx = loc.x - start.x
                let dy = loc.y - start.y
                let distance = sqrt(dx * dx + dy * dy)

                if distance > swipeThreshold {
                    if abs(dx) > abs(dy) {
                        manager?.pressButton(dx > 0 ? .right : .left)
                    } else {
                        manager?.pressButton(dy > 0 ? .up : .down)
                    }
                }
            }
        }

        touchStartLocation = nil
        isDragging = false
    }

    override func scrollWheel(with event: NSEvent) {
        scrollAccumX += event.scrollingDeltaX
        scrollAccumY += event.scrollingDeltaY

        // Fire a directional press when accumulated delta exceeds threshold
        if abs(scrollAccumX) > abs(scrollAccumY) {
            if scrollAccumX > scrollThreshold {
                manager?.pressButton(.right)
                scrollAccumX = 0
                scrollAccumY = 0
            } else if scrollAccumX < -scrollThreshold {
                manager?.pressButton(.left)
                scrollAccumX = 0
                scrollAccumY = 0
            }
        } else {
            if scrollAccumY > scrollThreshold {
                manager?.pressButton(.up)
                scrollAccumX = 0
                scrollAccumY = 0
            } else if scrollAccumY < -scrollThreshold {
                manager?.pressButton(.down)
                scrollAccumX = 0
                scrollAccumY = 0
            }
        }

        // Decay accumulators if scroll stops (phase ended)
        if event.phase == .ended || event.phase == .cancelled {
            scrollAccumX = 0
            scrollAccumY = 0
        }
    }

    private func normalized(_ point: CGPoint) -> (Double, Double) {
        let x = max(0, min(1, point.x / bounds.width))
        let y = max(0, min(1, 1.0 - point.y / bounds.height))
        return (x, y)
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

            let hasCmd = event.modifierFlags.contains(.command)

            switch event.keyCode {
            case 126: // Up
                manager.pressButton(hasCmd ? .volumeUp : .up)
                return nil
            case 125: // Down
                manager.pressButton(hasCmd ? .volumeDown : .down)
                return nil
            case 123: // Left
                manager.pressButton(.left)
                return nil
            case 124: // Right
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
