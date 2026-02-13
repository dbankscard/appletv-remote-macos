# Apple TV Remote for macOS

A native macOS menu bar app to control your Apple TV over the local network using the Companion Link Protocol.

No App Store, no iPhone required — just click the menu bar icon and control your Apple TV from your Mac.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) ![Swift 5.10](https://img.shields.io/badge/Swift-5.10-orange) ![License](https://img.shields.io/badge/license-MIT-green)

## Features

- **Device Discovery** — automatically finds Apple TVs on your local network via Bonjour
- **Secure Pairing** — SRP6a PIN-based pairing with credentials stored in macOS Keychain
- **Auto-Reconnect** — remembers paired devices and reconnects without PIN on relaunch
- **Full Remote Control** — trackpad navigation, play/pause, volume, home, back, sleep
- **Trackpad Gestures** — two-finger swipe to navigate, click to select
- **Keyboard Shortcuts** — arrow keys, Return, Escape, Space, H for Home, Cmd+Up/Down for volume
- **Dynamic UI** — popover resizes to fit content, no wasted space

## Build & Run

Requires **macOS 14+** and **Xcode 15+** (or Swift 5.10 toolchain).

```bash
cd AppleTVRemote
swift build
.build/debug/AppleTVRemote
```

The app appears as a remote icon in the menu bar — no Dock icon.

## Usage

1. **Click the menu bar icon** to open the remote
2. **Select your Apple TV** from the device list
3. **Enter the 4-digit PIN** shown on your TV (first time only)
4. **Control your TV** using the trackpad, buttons, or keyboard

### Keyboard Shortcuts

| Key | Action |
|-----|--------|
| Arrow keys | Navigate |
| Return | Select |
| Escape | Back / Menu |
| Space | Play / Pause |
| H | Home |
| Cmd + Up | Volume Up |
| Cmd + Down | Volume Down |

## Run at Login

To start the app automatically at login:

```bash
# Create a LaunchAgent (update the path to match your build location)
cat > ~/Library/LaunchAgents/com.appletv-remote.plist << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.appletv-remote</string>
    <key>ProgramArguments</key>
    <array>
        <string>/path/to/AppleTVRemote/.build/debug/AppleTVRemote</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>
EOF

launchctl load ~/Library/LaunchAgents/com.appletv-remote.plist
```

## Architecture

```
Sources/AppleTVRemote/
├── AppleTVRemoteApp.swift        # Menu bar app entry point
├── AppState.swift                # Device & credential models
├── Discovery/
│   └── DeviceDiscovery.swift     # Bonjour mDNS device discovery
├── Protocol/
│   ├── CompanionConnection.swift # TCP transport + frame I/O
│   ├── CompanionFrame.swift      # Frame serialization
│   ├── CompanionCommands.swift   # Button & touch commands
│   ├── OPACK.swift               # Apple binary serialization
│   └── TLV8.swift                # Type-Length-Value encoding
├── Crypto/
│   ├── PairSetup.swift           # SRP6a 4-digit PIN pairing
│   ├── PairVerify.swift          # Curve25519 session verification
│   ├── CompanionCrypto.swift     # ChaCha20-Poly1305 transport encryption
│   ├── CryptoHelpers.swift       # HKDF-SHA512, nonce utilities
│   └── KeychainStorage.swift     # macOS Keychain persistence
├── Manager/
│   └── AppleTVManager.swift      # Connection state machine
└── UI/
    ├── DevicePickerView.swift    # Device list with pairing status
    ├── PairingView.swift         # PIN entry
    └── RemoteControlView.swift   # Trackpad, buttons, keyboard handler
```

## Protocol

This app implements the **Companion Link Protocol** used by Apple devices for remote control:

1. **Discovery** — find `_companion-link._tcp.` services via Bonjour
2. **Pair Setup** — SRP6a key exchange authenticated by a 4-digit PIN displayed on the TV
3. **Pair Verify** — Curve25519 ephemeral key exchange to establish an encrypted session
4. **Encrypted Transport** — ChaCha20-Poly1305 authenticated encryption for all commands
5. **HID Commands** — button presses and touch events sent as OPACK-encoded frames

Credentials (Ed25519 long-term keys) are stored in the macOS Keychain so subsequent connections skip pairing.

## Dependencies

- [swift-srp](https://github.com/adam-fowler/swift-srp) — SRP6a authentication
- [swift-protobuf](https://github.com/apple/swift-protobuf) — Protocol Buffers
- CryptoKit, Network, SwiftUI (system frameworks)

## License

MIT
