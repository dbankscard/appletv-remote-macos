import SwiftUI

struct PairingView: View {
    let manager: AppleTVManager
    @State private var pin = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "lock.shield.fill")
                .font(.system(size: 40))
                .foregroundStyle(.blue)

            Text("Enter PIN")
                .font(.headline)

            Text("Enter the 4-digit code shown on your Apple TV")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            TextField("0000", text: $pin)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .frame(width: 140)
                .focused($isFocused)
                .onSubmit {
                    submitPIN()
                }

            HStack(spacing: 16) {
                Button("Cancel") {
                    manager.disconnect()
                }

                Button("Submit") {
                    submitPIN()
                }
                .buttonStyle(.borderedProminent)
                .disabled(pin.count != 4)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isFocused = true
        }
    }

    private func submitPIN() {
        guard pin.count == 4 else { return }
        manager.submitPIN(pin)
    }
}
