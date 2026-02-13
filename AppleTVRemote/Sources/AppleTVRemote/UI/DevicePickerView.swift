import SwiftUI

struct DevicePickerView: View {
    let discovery: DeviceDiscovery
    let manager: AppleTVManager

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Devices")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                Button {
                    discovery.startSearching()
                } label: {
                    Group {
                        if discovery.isSearching {
                            ProgressView()
                                .scaleEffect(0.5)
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Refresh")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 14)

            if discovery.devices.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "appletv.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.quaternary)
                    Text("Looking for Apple TVs")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text("Make sure your Apple TV is on\nthe same network")
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                    if discovery.isSearching {
                        ProgressView()
                            .scaleEffect(0.7)
                            .padding(.top, 4)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(discovery.devices) { device in
                            DeviceCard(
                                device: device,
                                isPaired: KeychainStorage.hasCreds(for: device.id)
                            ) {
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
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 14)
                }
            }
        }
    }
}

private struct DeviceCard: View {
    let device: AppleTVDevice
    let isPaired: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "appletv.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(isHovered ? .primary : .secondary)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.white.opacity(isHovered ? 0.08 : 0.04))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(device.modelName)
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if isPaired {
                    Text("Paired")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.green.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(.green.opacity(0.12))
                        )
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.quaternary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(isHovered ? 0.06 : 0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(isHovered ? 0.1 : 0.04), lineWidth: 0.5)
            )
            .animation(.easeOut(duration: 0.2), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
