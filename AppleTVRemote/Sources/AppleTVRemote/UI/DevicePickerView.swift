import SwiftUI

struct DevicePickerView: View {
    let discovery: DeviceDiscovery
    let manager: AppleTVManager

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Apple TV Devices")
                    .font(.headline)
                Spacer()
                if discovery.isSearching {
                    ProgressView()
                        .scaleEffect(0.7)
                }
                Button {
                    discovery.startSearching()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }
            .padding()

            Divider()

            if discovery.devices.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tv")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No devices found")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Make sure your Apple TV is on the same network")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(discovery.devices) { device in
                    DeviceRow(device: device, isPaired: KeychainStorage.hasCreds(for: device.id))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            manager.connect(to: device)
                        }
                        .contextMenu {
                            if KeychainStorage.hasCreds(for: device.id) {
                                Button("Forget Device", role: .destructive) {
                                    manager.forgetDevice(device)
                                }
                            }
                        }
                }
                .listStyle(.plain)
            }
        }
    }
}

private struct DeviceRow: View {
    let device: AppleTVDevice
    let isPaired: Bool

    var body: some View {
        HStack {
            Image(systemName: "appletv.fill")
                .font(.title2)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.body)
                    .lineLimit(1)
                Text(device.modelName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isPaired {
                Text("Paired")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.green.opacity(0.2))
                    .foregroundStyle(.green)
                    .clipShape(Capsule())
            }

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}
