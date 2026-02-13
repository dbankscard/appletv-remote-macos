import Foundation
import Network
import os

private let logger = Logger(subsystem: "com.appletv-remote", category: "Connection")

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

final class CompanionConnection: @unchecked Sendable {
    private let host: String
    private let port: Int
    private var connection: NWConnection?
    private var buffer = Data()
    private var crypto: CompanionCrypto?
    private var nextXID: Int = 1
    private var keepAliveTimer: Timer?

    // For pair frames we use a simple queue: the next incoming pair response resolves the oldest waiter
    private var pairSetupWaiters: [CheckedContinuation<CompanionFrame, Error>] = []
    private var pairVerifyWaiters: [CheckedContinuation<CompanionFrame, Error>] = []
    private var xidRequests: [Int: CheckedContinuation<CompanionFrame, Error>] = [:]
    private let lock = NSLock()

    var onFrame: ((CompanionFrame) -> Void)?
    var onConnect: (() -> Void)?
    var onDisconnect: ((Error?) -> Void)?

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    // MARK: - Connect / Disconnect

    func connect() {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(integerLiteral: UInt16(port))
        )
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 30
        let params = NWParameters(tls: nil, tcp: tcp)

        let conn = NWConnection(to: endpoint, using: params)
        self.connection = conn

        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                debugLog("[Connection] TCP connected to \(self?.host ?? ""):\(self?.port ?? 0)")
                self?.onConnect?()
                self?.startReceiving()
                self?.startKeepAlive()
            case .failed(let error):
                debugLog("[Connection] TCP failed: \(error)")
                self?.cancelAllPending(error: error)
                self?.onDisconnect?(error)
            case .cancelled:
                debugLog("[Connection] TCP cancelled")
                self?.cancelAllPending(error: ConnectionError.disconnected)
                self?.onDisconnect?(nil)
            case .waiting(let error):
                debugLog("[Connection] TCP waiting: \(error)")
            default:
                break
            }
        }

        conn.start(queue: .main)
    }

    func disconnect() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        connection?.cancel()
        connection = nil
        crypto = nil
        cancelAllPending(error: ConnectionError.disconnected)
    }

    func enableEncryption(_ crypto: CompanionCrypto) {
        self.crypto = crypto
        debugLog("[Connection] Encryption enabled")
    }

    // MARK: - Send

    func send(_ frame: CompanionFrame) {
        guard let connection else {
            debugLog("[Connection] Send failed: no connection")
            return
        }

        var frameToSend = frame
        if let crypto, frame.type == .opackData || frame.type == .opackEncrypted {
            let encryptedLength = frame.payload.count + 16
            var header = Data()
            header.append(CompanionFrameType.opackEncrypted.rawValue)
            header.append(UInt8((encryptedLength >> 16) & 0xFF))
            header.append(UInt8((encryptedLength >> 8) & 0xFF))
            header.append(UInt8(encryptedLength & 0xFF))

            do {
                let encrypted = try crypto.encrypt(plaintext: frame.payload, aad: header)
                frameToSend = CompanionFrame(type: .opackEncrypted, payload: encrypted)
            } catch {
                debugLog("[Connection] Encryption error: \(error)")
                return
            }
        }

        let data = frameToSend.serialize()
        debugLog("[Connection] Sending frame type=\(frameToSend.type.rawValue) len=\(frameToSend.payload.count) rawBytes=\(data.count) hex=\(data.map { String(format: "%02x", $0) }.joined(separator: " "))")
        connection.send(content: data, completion: .contentProcessed { error in
            if let error {
                debugLog("[Connection] Send completion error: \(error)")
            } else {
                debugLog("[Connection] Send completed OK")
            }
        })
    }

    func sendAndReceive(_ frame: CompanionFrame) async throws -> CompanionFrame {
        // For pair frames, queue up a waiter
        if frame.type == .pairSetupStart || frame.type == .pairSetupNext {
            return try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                pairSetupWaiters.append(continuation)
                debugLog("[Connection] Queued pair-setup waiter (total: \(pairSetupWaiters.count))")
                lock.unlock()
                send(frame)
            }
        }

        if frame.type == .pairVerifyStart || frame.type == .pairVerifyNext {
            return try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                pairVerifyWaiters.append(continuation)
                debugLog("[Connection] Queued pair-verify waiter (total: \(pairVerifyWaiters.count))")
                lock.unlock()
                send(frame)
            }
        }

        // For OPACK frames, correlate by XID
        let currentXID = allocateXID()
        var frameToSend = frame

        if let opack = OPACK.decode(frame.payload), case .dict(var pairs) = opack {
            pairs.append(("_x", .int(Int64(currentXID))))
            let newPayload = OPACK.encode(.dict(pairs))
            frameToSend = CompanionFrame(type: frame.type, payload: newPayload)
        }

        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            xidRequests[currentXID] = continuation
            lock.unlock()
            send(frameToSend)
        }
    }

    // MARK: - Receive

    private func startReceiving() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] content, _, isComplete, error in
            if let data = content, !data.isEmpty {
                debugLog("[Connection] Received \(data.count) bytes: \(data.prefix(64).map { String(format: "%02x", $0) }.joined(separator: " "))\(data.count > 64 ? "..." : "")")
                self?.buffer.append(data)
                self?.processBuffer()
            }
            if isComplete {
                debugLog("[Connection] Receive: isComplete")
                self?.cancelAllPending(error: ConnectionError.disconnected)
                self?.onDisconnect?(nil)
            } else if let error {
                debugLog("[Connection] Receive error: \(error)")
                self?.cancelAllPending(error: error)
                self?.onDisconnect?(error)
            } else {
                self?.startReceiving()
            }
        }
    }

    private func processBuffer() {
        while let result = CompanionFrame.parse(from: buffer) {
            buffer.removeFirst(result.consumed)
            var frame = result.frame
            debugLog("[Connection] Parsed frame type=\(frame.type.rawValue) payloadLen=\(frame.payload.count)")

            // Decrypt if encrypted
            if frame.type == .opackEncrypted, let crypto {
                let header = frame.serialize().prefix(4)
                do {
                    let plaintext = try crypto.decrypt(ciphertextAndTag: frame.payload, aad: Data(header))
                    frame = CompanionFrame(type: .opackData, payload: plaintext)
                    debugLog("[Connection] Decrypted frame, plaintext len=\(plaintext.count)")
                } catch {
                    debugLog("[Connection] Decryption error: \(error)")
                    continue
                }
            }

            var handled = false

            // Route pair-setup responses
            if frame.type == .pairSetupStart || frame.type == .pairSetupNext {
                lock.lock()
                let waiter = pairSetupWaiters.isEmpty ? nil : pairSetupWaiters.removeFirst()
                lock.unlock()
                if let waiter {
                    debugLog("[Connection] Routed pair-setup response to waiter")
                    waiter.resume(returning: frame)
                    handled = true
                } else {
                    debugLog("[Connection] No pair-setup waiter for frame type=\(frame.type.rawValue)")
                }
            }

            // Route pair-verify responses
            if !handled && (frame.type == .pairVerifyStart || frame.type == .pairVerifyNext) {
                lock.lock()
                let waiter = pairVerifyWaiters.isEmpty ? nil : pairVerifyWaiters.removeFirst()
                lock.unlock()
                if let waiter {
                    debugLog("[Connection] Routed pair-verify response to waiter")
                    waiter.resume(returning: frame)
                    handled = true
                } else {
                    debugLog("[Connection] No pair-verify waiter for frame type=\(frame.type.rawValue)")
                }
            }

            // Route OPACK response by XID
            if !handled, frame.type == .opackData,
               let opack = OPACK.decode(frame.payload),
               let xid = opack["_x"]?.intValue {
                lock.lock()
                let continuation = xidRequests.removeValue(forKey: Int(xid))
                lock.unlock()
                if let c = continuation {
                    debugLog("[Connection] Routed OPACK response xid=\(xid)")
                    c.resume(returning: frame)
                    handled = true
                }
            }

            if !handled {
                debugLog("[Connection] Unhandled frame type=\(frame.type.rawValue)")
                onFrame?(frame)
            }
        }
    }

    // MARK: - Keep-alive

    private func startKeepAlive() {
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            let noOp = CompanionFrame(type: .noOp, payload: Data())
            self?.send(noOp)
        }
    }

    // MARK: - Helpers

    private func allocateXID() -> Int {
        lock.lock()
        let xid = nextXID
        nextXID += 1
        lock.unlock()
        return xid
    }

    private func cancelAllPending(error: Error) {
        lock.lock()
        let setupWaiters = pairSetupWaiters
        let verifyWaiters = pairVerifyWaiters
        let xidReqs = xidRequests
        pairSetupWaiters.removeAll()
        pairVerifyWaiters.removeAll()
        xidRequests.removeAll()
        lock.unlock()

        for c in setupWaiters { c.resume(throwing: error) }
        for c in verifyWaiters { c.resume(throwing: error) }
        for (_, c) in xidReqs { c.resume(throwing: error) }
    }

    enum ConnectionError: Error {
        case disconnected
        case timeout
    }
}
