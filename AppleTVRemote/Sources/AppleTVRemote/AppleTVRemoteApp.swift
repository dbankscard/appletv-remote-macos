import SwiftUI

@main
struct AppleTVRemoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let manager = AppleTVManager()
    private let discovery = DeviceDiscovery()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Create the status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "appletvremote.gen4.fill", accessibilityDescription: "Apple TV Remote")
            button.action = #selector(togglePopover)
            button.target = self
        }

        // Create the popover
        popover = NSPopover()
        popover.contentSize = NSSize(width: 300, height: 200)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: ContentView(manager: manager, discovery: discovery, popover: popover)
        )

        // Start discovery
        discovery.startSearching()
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Ensure popover gets focus
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}

struct ContentView: View {
    let manager: AppleTVManager
    let discovery: DeviceDiscovery
    let popover: NSPopover

    private var contentHeight: CGFloat {
        switch manager.connectionStatus {
        case .disconnected:
            if discovery.devices.isEmpty {
                return 200
            }
            // Header ~50 + each card ~62 + container padding 16
            let cardHeight: CGFloat = CGFloat(discovery.devices.count) * 62
            return min(50 + cardHeight + 16, 400)
        case .connecting:
            return 180
        case .pairing:
            return 340
        case .connected:
            return 420
        case .error:
            return 260
        }
    }

    var body: some View {
        Group {
            switch manager.connectionStatus {
            case .disconnected:
                DevicePickerView(discovery: discovery, manager: manager)
            case .connecting:
                VStack(spacing: 0) {
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(.white.opacity(0.04))
                            .frame(width: 72, height: 72)
                        Circle()
                            .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
                            .frame(width: 72, height: 72)
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                    Spacer().frame(height: 16)
                    Text("Connecting")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Spacer().frame(height: 6)
                    if let device = manager.currentDevice {
                        Text(device.name)
                            .font(.system(size: 11, weight: .regular, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .pairing:
                PairingView(manager: manager)
            case .connected:
                RemoteControlView(manager: manager)
            case .error(let message):
                VStack(spacing: 0) {
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(.red.opacity(0.08))
                            .frame(width: 72, height: 72)
                        Circle()
                            .strokeBorder(.red.opacity(0.15), lineWidth: 0.5)
                            .frame(width: 72, height: 72)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    Spacer().frame(height: 16)
                    Text("Connection Error")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Spacer().frame(height: 6)
                    Text(message)
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                    Spacer().frame(height: 24)
                    HStack(spacing: 12) {
                        Button {
                            manager.disconnect()
                        } label: {
                            Text("Back")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .frame(width: 80, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(.white.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
                                )
                        }
                        .buttonStyle(.plain)

                        Button {
                            if let device = manager.currentDevice {
                                manager.connect(to: device)
                            } else {
                                manager.disconnect()
                            }
                        } label: {
                            Text("Retry")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 80, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(.white.opacity(0.12))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(.white.opacity(0.15), lineWidth: 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 300, height: contentHeight)
        .animation(.easeInOut(duration: 0.25), value: contentHeight)
        .onChange(of: contentHeight) { _, newHeight in
            popover.contentSize = NSSize(width: 300, height: newHeight)
        }
    }
}
