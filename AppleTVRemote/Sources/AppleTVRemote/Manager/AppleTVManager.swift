import Foundation
import os

private let logger = Logger(subsystem: "com.appletv-remote", category: "Manager")

private func debugLog(_ msg: String) {
    let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(msg)\n"
    if let data = line.data(using: .utf8) {
        if let fh = FileHandle(forWritingAtPath: "/tmp/atv-debug.log") {
            fh.seekToEndOfFile()
            fh.write(data)
            fh.closeFile()
        } else {
            FileManager.default.createFile(atPath: "/tmp/atv-debug.log", contents: data)
        }
    }
}

@Observable
@MainActor
final class AppleTVManager {
    var connectionStatus: ConnectionStatus = .disconnected
    var currentDevice: AppleTVDevice?

    private var connection: CompanionConnection?
    private var pairSetup: PairSetup?
    private var m2Response: CompanionFrame?
    private var retryCount = 0
    private let maxRetries = 3

    // MARK: - Connect

    func connect(to device: AppleTVDevice, isRetry: Bool = false) {
        guard connectionStatus != .connecting else { return }

        currentDevice = device
        connectionStatus = .connecting
        if !isRetry {
            retryCount = 0
        }

        // Disconnect old connection cleanly
        connection?.disconnect()

        let conn = CompanionConnection(host: device.host, port: device.port)
        self.connection = conn

        conn.onConnect = { [weak self] in
            Task { @MainActor in
                await self?.onConnected(device: device)
            }
        }

        conn.onDisconnect = { [weak self] error in
            Task { @MainActor in
                self?.onDisconnected(error: error)
            }
        }

        conn.onFrame = { [weak self] frame in
            Task { @MainActor in
                self?.handleFrame(frame)
            }
        }

        conn.connect()
    }

    func disconnect() {
        connection?.disconnect()
        connection = nil
        connectionStatus = .disconnected
        currentDevice = nil
    }

    // MARK: - Pairing

    func submitPIN(_ pin: String) {
        guard let connection, let pairSetup, let m2Response else { return }

        Task {
            do {
                let m4 = try await pairSetup.sendM3(m2Response: m2Response, pin: pin)
                let (_, credentials) = try await pairSetup.sendM5(m4Response: m4)

                // Save credentials
                if let device = currentDevice {
                    try KeychainStorage.save(credentials: credentials, for: device.id)
                    logger.info("Pairing complete, credentials saved for \(device.name)")
                }

                // Now verify the session
                await verifySession(connection: connection, credentials: credentials)
            } catch {
                logger.error("Pairing failed: \(error)")
                connectionStatus = .error("Pairing failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Button Commands

    func pressButton(_ button: CompanionButton) {
        guard let connection, connectionStatus == .connected else { return }

        Task {
            do {
                let down = CompanionCommands.buttonDown(button)
                let _ = try await connection.sendAndReceive(down)

                try await Task.sleep(for: .milliseconds(50))

                let up = CompanionCommands.buttonUp(button)
                let _ = try await connection.sendAndReceive(up)
            } catch {
                logger.error("Button press failed: \(error)")
            }
        }
    }

    func sendTouchEvent(phase: Int, x: Double, y: Double) {
        guard let connection, connectionStatus == .connected else { return }

        let frame = CompanionCommands.touchEvent(phase: phase, x: x, y: y)
        connection.send(frame)
    }

    func sendText(_ text: String) {
        guard let connection, connectionStatus == .connected else { return }

        let frame = CompanionCommands.sendText(text)
        connection.send(frame)
    }

    func launchApp(bundleID: String) {
        guard let connection, connectionStatus == .connected else { return }

        let frame = CompanionCommands.launchApp(bundleID: bundleID)
        connection.send(frame)
    }

    func forgetDevice(_ device: AppleTVDevice) {
        KeychainStorage.delete(for: device.id)
    }

    // MARK: - Private

    private func onConnected(device: AppleTVDevice) async {
        guard let connection else { return }

        // Check for stored credentials
        if let credentials = KeychainStorage.load(for: device.id) {
            debugLog("[Manager] Found stored credentials for \(device.name), verifying...")
            await verifySession(connection: connection, credentials: credentials)
        } else {
            debugLog("[Manager] No credentials for \(device.name), starting pair setup...")
            await startPairing(connection: connection)
        }
    }

    private func startPairing(connection: CompanionConnection) async {
        let setup = PairSetup(connection: connection)
        self.pairSetup = setup

        do {
            debugLog("[Manager] Sending pair-setup M1...")
            let m2 = try await setup.sendM1()
            debugLog("[Manager] Got M2 response! Showing PIN entry.")
            self.m2Response = m2
            connectionStatus = .pairing
        } catch {
            debugLog("[Manager] Pair setup M1 failed: \(error)")
            connectionStatus = .error("Failed to start pairing: \(error.localizedDescription)")
        }
    }

    private func verifySession(connection: CompanionConnection, credentials: HAPCredentials) async {
        let verify = PairVerify(connection: connection, credentials: credentials)

        do {
            debugLog("[Manager] Sending pair-verify M1...")
            let m2 = try await verify.sendM1()
            debugLog("[Manager] Got verify M2, sending M3...")
            let crypto = try await verify.sendM3(m2Response: m2)

            connection.enableEncryption(crypto)
            logger.info("Session verified, encryption enabled")

            // Start the companion session
            let sessionFrame = CompanionCommands.sessionStart(xid: 0)
            let _ = try await connection.sendAndReceive(sessionFrame)

            connectionStatus = .connected
            retryCount = 0
        } catch {
            logger.error("Session verify failed: \(error)")
            // If verify fails, credentials might be stale - delete and re-pair
            if let device = currentDevice {
                KeychainStorage.delete(for: device.id)
                logger.info("Deleted stale credentials, starting fresh pair setup")
                await startPairing(connection: connection)
            } else {
                connectionStatus = .error("Verification failed: \(error.localizedDescription)")
            }
        }
    }

    private func onDisconnected(error: Error?) {
        guard connectionStatus == .connected || connectionStatus == .connecting else { return }

        if retryCount < maxRetries, let device = currentDevice {
            retryCount += 1
            debugLog("[Manager] Disconnected, retrying (\(retryCount)/\(maxRetries))...")
            connectionStatus = .disconnected

            Task {
                try await Task.sleep(for: .seconds(2))
                connect(to: device, isRetry: true)
            }
        } else {
            debugLog("[Manager] Disconnected, no more retries")
            connectionStatus = .disconnected
            currentDevice = nil
        }
    }

    private func handleFrame(_ frame: CompanionFrame) {
        // Handle unsolicited frames (e.g., now playing updates)
        if frame.type == .opackData, let opack = OPACK.decode(frame.payload) {
            logger.debug("Received frame: \(String(describing: opack))")
        }
    }
}
