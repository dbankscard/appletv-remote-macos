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
        popover.contentSize = NSSize(width: 300, height: 420)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: ContentView(manager: manager, discovery: discovery)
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

    var body: some View {
        Group {
            switch manager.connectionStatus {
            case .disconnected:
                DevicePickerView(discovery: discovery, manager: manager)
            case .connecting:
                VStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("Connecting...")
                        .font(.headline)
                    if let device = manager.currentDevice {
                        Text(device.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .pairing:
                PairingView(manager: manager)
            case .connected:
                RemoteControlView(manager: manager)
            case .error(let message):
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.red)
                    Text("Connection Error")
                        .font(.headline)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Button("Retry") {
                        if let device = manager.currentDevice {
                            manager.connect(to: device)
                        } else {
                            manager.disconnect()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Back") {
                        manager.disconnect()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 300, height: 420)
    }
}
