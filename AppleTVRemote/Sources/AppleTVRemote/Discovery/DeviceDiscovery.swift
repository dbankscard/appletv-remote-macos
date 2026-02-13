import Foundation
import os

private let logger = Logger(subsystem: "com.appletv-remote", category: "Discovery")

@Observable
final class DeviceDiscovery: NSObject {
    var devices: [AppleTVDevice] = []
    var isSearching = false

    private var browser: NetServiceBrowser?
    private var services: [NetService] = []
    private var resolving: Set<NetService> = []

    func startSearching() {
        stopSearching()
        isSearching = true
        devices.removeAll()
        services.removeAll()

        let b = NetServiceBrowser()
        b.delegate = self
        b.searchForServices(ofType: "_companion-link._tcp.", inDomain: "local.")
        browser = b
    }

    func stopSearching() {
        browser?.stop()
        browser = nil
        isSearching = false
        resolving.removeAll()
    }
}

extension DeviceDiscovery: NetServiceBrowserDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        logger.info("Found service: \(service.name)")
        services.append(service)
        service.delegate = self
        resolving.insert(service)
        service.resolve(withTimeout: 10)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        logger.info("Lost service: \(service.name)")
        services.removeAll { $0 == service }
        devices.removeAll { $0.id == service.name }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        logger.error("Browse failed: \(errorDict)")
        isSearching = false
    }

    func netServiceBrowserDidStopSearch(_ browser: NetServiceBrowser) {
        isSearching = false
    }
}

extension DeviceDiscovery: NetServiceDelegate {
    func netServiceDidResolveAddress(_ service: NetService) {
        resolving.remove(service)

        guard let hostName = service.hostName else { return }

        // Read TXT record
        let txtData = service.txtRecordData() ?? Data()
        let txtDict = NetService.dictionary(fromTXTRecord: txtData)

        let modelName = txtDict["rpMd"].flatMap { String(data: $0, encoding: .utf8) }

        // Only show Apple TV devices (model ID starts with "AppleTV")
        guard let modelName, modelName.hasPrefix("AppleTV") else {
            logger.info("Skipping \(service.name) - not an Apple TV (rpMd=\(modelName ?? "nil"))")
            return
        }

        let device = AppleTVDevice(
            id: service.name,
            name: service.name,
            host: hostName,
            port: service.port,
            modelName: modelName
        )

        if !devices.contains(where: { $0.id == device.id }) {
            devices.append(device)
            logger.info("Resolved: \(device.name) at \(device.host):\(device.port) (\(device.modelName))")
        }
    }

    func netService(_ service: NetService, didNotResolve errorDict: [String: NSNumber]) {
        resolving.remove(service)
        logger.error("Failed to resolve \(service.name): \(errorDict)")
    }
}
