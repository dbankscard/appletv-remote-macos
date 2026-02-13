import SwiftUI

struct PairingView: View {
    let manager: AppleTVManager
    @State private var pin = ""
    @FocusState private var isFocused: Bool
    @State private var shake = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Pair")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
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
                .help("Cancel")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 14)

            Spacer()

            // Lock icon
            ZStack {
                Circle()
                    .fill(.white.opacity(0.04))
                    .frame(width: 72, height: 72)
                Circle()
                    .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
                    .frame(width: 72, height: 72)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.7))
            }

            Spacer().frame(height: 18)

            Text("Enter PIN")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            Spacer().frame(height: 6)

            Text("Type the 4-digit code\nshown on your Apple TV")
                .font(.system(size: 11, weight: .regular, design: .rounded))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)

            Spacer().frame(height: 24)

            // PIN digit boxes
            PINDisplay(pin: pin)
                .offset(x: shake ? -6 : 0)

            // Hidden text field for keyboard input
            TextField("", text: $pin)
                .textFieldStyle(.plain)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .focused($isFocused)
                .onChange(of: pin) { _, newValue in
                    // Only allow digits, max 4
                    let filtered = String(newValue.filter(\.isNumber).prefix(4))
                    if filtered != newValue {
                        pin = filtered
                    }
                    if filtered.count == 4 {
                        submitPIN()
                    }
                }
                .onSubmit {
                    submitPIN()
                }

            Spacer().frame(height: 28)

            // Submit button
            Button {
                submitPIN()
            } label: {
                Text("Connect")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(pin.count == 4 ? .white : .white.opacity(0.3))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(pin.count == 4 ? .white.opacity(0.15) : .white.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(.white.opacity(pin.count == 4 ? 0.15 : 0.05), lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            .disabled(pin.count != 4)
            .padding(.horizontal, 40)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isFocused = true
        }
        .onTapGesture {
            isFocused = true
        }
    }

    private func submitPIN() {
        guard pin.count == 4 else {
            withAnimation(.default.speed(3).repeatCount(3, autoreverses: true)) {
                shake = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                shake = false
            }
            return
        }
        manager.submitPIN(pin)
    }
}

// MARK: - PIN Display

private struct PINDisplay: View {
    let pin: String

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<4, id: \.self) { index in
                PINDigitBox(
                    digit: digit(at: index),
                    isActive: index == pin.count && pin.count < 4,
                    isFilled: index < pin.count
                )
            }
        }
    }

    private func digit(at index: Int) -> String? {
        guard index < pin.count else { return nil }
        let i = pin.index(pin.startIndex, offsetBy: index)
        return String(pin[i])
    }
}

private struct PINDigitBox: View {
    let digit: String?
    let isActive: Bool
    let isFilled: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(isActive ? 0.08 : isFilled ? 0.06 : 0.03))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(isActive ? 0.2 : isFilled ? 0.12 : 0.06), lineWidth: 0.5)

            if let digit {
                Text(digit)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
            } else if isActive {
                RoundedRectangle(cornerRadius: 1)
                    .fill(.white.opacity(0.5))
                    .frame(width: 2, height: 20)
                    .blinking()
            }
        }
        .frame(width: 48, height: 52)
        .animation(.easeOut(duration: 0.15), value: isFilled)
        .animation(.easeOut(duration: 0.15), value: isActive)
    }
}

// MARK: - Blinking Cursor

private struct BlinkingModifier: ViewModifier {
    @State private var isVisible = true

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
                    isVisible = false
                }
            }
    }
}

private extension View {
    func blinking() -> some View {
        modifier(BlinkingModifier())
    }
}
