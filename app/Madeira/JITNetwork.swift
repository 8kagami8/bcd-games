// SPDX-License-Identifier: GPL-3.0-or-later
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
//
// This device's network path to itself, for JIT.
//
// The JIT helper reaches this device's lockdownd and remotepairingdeviced through BCD's own VPN
// (app/MadeiraVPN), which sends traffic for 10.7.0.1 back to this device. JITTunnel connects it when JIT is
// turned on, and disconnects it once the game's JIT pool is mapped and the debugger has left. iOS refuses
// these connections while cellular data is the network in use; they work on Wi-Fi and with no network.
// Log tags: [jit-vpn], [jit-loopback], [jit-port].

import Darwin
import dnssd
import Foundation
import Network
import NetworkExtension

/// Whether BCD's VPN reaches this device's lockdownd at 10.7.0.1:62078. Two steps, neither depending on
/// what lockdownd says:
/// 1. The route: the interface traffic to 10.7.0.1 would leave by, asked of the kernel with an unsent UDP
///    connect (no packets, microseconds). It must be BCD's tunnel: another VPN or a proxy may accept a
///    connection to any address.
/// 2. Through the tunnel: a TCP connection, at most `timeout`. Nothing is sent, and it is closed at once.
enum LoopbackProbe {
    static let address = "10.7.0.1"
    static let port: UInt16 = 62078

    struct Result {
        let reachable: Bool
        let milliseconds: Double
        let detail: String
    }

    struct Route {
        let interface: String
        let address: String
        /// utun (packet tunnels such as BCD's), ipsec or ppp.
        var isVPN: Bool { ["utun", "ipsec", "ppp"].contains { interface.hasPrefix($0) } }
        /// A VPN interface with the address of BCD's tunnel (LoopbackPacket.device).
        var isTunnel: Bool { isVPN && address == "10.7.1.1" }
    }

    private static func target(port: UInt16 = port) -> sockaddr_in? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        return inet_pton(AF_INET, address, &addr.sin_addr) == 1 ? addr : nil
    }

    private static func connect(_ fd: Int32, _ addr: inout sockaddr_in) -> Int32 {
        withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    /// The interface and local address traffic to 10.7.0.1 would leave by; nil without a route.
    static func route() -> Route? {
        guard var addr = target() else { return nil }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard connect(fd, &addr) == 0 else { return nil }
        var local = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        guard got == 0 else { return nil }
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var sin = local.sin_addr
        inet_ntop(AF_INET, &sin, &text, socklen_t(INET_ADDRSTRLEN))
        return Route(interface: interfaceName(holding: local.sin_addr.s_addr) ?? "?", address: String(cString: text))
    }

    private static func interfaceName(holding ip: in_addr_t) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            if let sa = entry.pointee.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET),
               sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1, { $0.pointee.sin_addr.s_addr }) == ip {
                return String(cString: entry.pointee.ifa_name)
            }
            cursor = entry.pointee.ifa_next
        }
        return nil
    }

    /// Blocks for at most `timeout`; use the async `check(timeout:)` from the main thread.
    /// `requireVPN` is false only for host tests, whose listeners are on lo0.
    static func check(timeout: TimeInterval = 0.4, requireVPN: Bool = true, port: UInt16 = port) -> Result {
        let start = CFAbsoluteTimeGetCurrent()
        func done(_ ok: Bool, _ detail: String) -> Result {
            Result(reachable: ok, milliseconds: (CFAbsoluteTimeGetCurrent() - start) * 1000, detail: detail)
        }
        guard let route = route() else { return done(false, "no route") }
        if requireVPN, !route.isVPN { return done(false, "routed via \(route.interface), not a VPN") }
        if requireVPN, !route.isTunnel {
            return done(false, "routed via \(route.interface) \(route.address): unexpected local tunnel route")
        }
        guard var addr = target(port: port) else { return done(false, "bad address") }
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return done(false, "socket: \(String(cString: strerror(errno)))") }
        defer { close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        if connect(fd, &addr) != 0 {
            guard errno == EINPROGRESS else { return done(false, String(cString: strerror(errno))) }
            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let ready = poll(&pfd, 1, Int32(max(1, (start + timeout - CFAbsoluteTimeGetCurrent()) * 1000)))
            guard ready > 0 else { return done(false, ready == 0 ? "timed out via \(route.interface) \(route.address)" : String(cString: strerror(errno))) }
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
            guard err == 0 else { return done(false, "\(String(cString: strerror(err))) via \(route.interface) \(route.address)") }
        }
        return done(true, "connected via \(route.interface) \(route.address)")
    }

    static func check(timeout: TimeInterval = 0.4) async -> Result {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: check(timeout: timeout)) }
        }
    }
}

/// BCD's VPN, from the app's side. iOS asks once whether BCD may add it.
@MainActor final class JITTunnel {
    static let shared = JITTunnel()

    enum Failure: LocalizedError {
        case notAllowed
        case notConnected(String)

        var errorDescription: String? {
            switch self {
            case .notAllowed:
                return "BCD needs its VPN to turn on JIT, and iOS didn't add it. Try again and allow the VPN configuration."
            case .notConnected(let why):
                return "BCD's VPN didn't connect (\(why)). Try again."
            }
        }
    }

    private var manager: NETunnelProviderManager?
    private let monitor = NWPathMonitor()

    private init() {
        monitor.start(queue: DispatchQueue(label: "madeira.jit-network.path"))
    }

    var connected: Bool { manager?.connection.status == .connected }

    var noNetwork: Bool { monitor.currentPath.status != .satisfied }

    /// Cellular data is the network in use: iOS refuses the helper's connections then.
    var cellularOnly: Bool {
        let path = monitor.currentPath
        return path.status == .satisfied && path.usesInterfaceType(.cellular) && !path.usesInterfaceType(.wifi)
    }

    /// At launch: starts following the network, and disconnects a VPN an earlier run left connected.
    func start() {
        Task {
            guard manager == nil, let saved = try? await NETunnelProviderManager.loadAllFromPreferences().first,
                  manager == nil else { return }
            manager = saved
            if saved.connection.status != .disconnected, saved.connection.status != .invalid { disconnect() }
        }
    }

    func connect() async throws {
        let manager = try await configured()
        if manager.connection.status == .connected { return }
        do { try manager.connection.startVPNTunnel() }
        catch { throw failed(error.localizedDescription) }
        let deadline = Date().addingTimeInterval(15)
        var began = false
        while Date() < deadline {
            switch manager.connection.status {
            case .connected:
                LogStore.shared.log("[jit-vpn] connected")
                return
            case .connecting, .reasserting:
                began = true
            case .disconnected, .invalid:
                if began { throw failed(await Self.lastError(manager.connection)) }
            default:
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        manager.connection.stopVPNTunnel()
        throw failed("no answer within 15 seconds")
    }

    func disconnect() {
        guard let manager, manager.connection.status != .disconnected, manager.connection.status != .invalid else { return }
        manager.connection.stopVPNTunnel()
        LogStore.shared.log("[jit-vpn] disconnected")
    }

    /// From the launch thread, right after the debugger detached.
    nonisolated static func disconnectAsync() {
        DispatchQueue.main.async { MainActor.assumeIsolated { shared.disconnect() } }
    }

    /// The saved configuration, added or switched on when needed.
    private func configured() async throws -> NETunnelProviderManager {
        let provider = (Bundle.main.bundleIdentifier ?? "") + ".VPN"
        do {
            let manager = try await NETunnelProviderManager.loadAllFromPreferences().first ?? NETunnelProviderManager()
            self.manager = manager
            if (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier != provider || !manager.isEnabled {
                let settings = NETunnelProviderProtocol()
                settings.providerBundleIdentifier = provider
                settings.serverAddress = "This device"
                manager.protocolConfiguration = settings
                manager.localizedDescription = "BCD JIT"
                manager.isEnabled = true
                try await manager.saveToPreferences()
                try await manager.loadFromPreferences()   // a configuration just saved starts only after a reload
            }
            return manager
        } catch {
            LogStore.shared.log("[jit-vpn] configuration: \(error.localizedDescription)", level: .error)
            throw Failure.notAllowed
        }
    }

    private func failed(_ why: String) -> Failure {
        LogStore.shared.log("[jit-vpn] not connected: \(why)", level: .error)
        return .notConnected(why)
    }

    private static func lastError(_ connection: NEVPNConnection) async -> String {
        await withCheckedContinuation { done in
            connection.fetchLastDisconnectError { done.resume(returning: $0?.localizedDescription ?? "it stopped") }
        }
    }
}

/// The port this device's remotepairingdeviced listens on, for Built-in StikJIT. iOS gives
/// the daemon a port when it starts, often but not always 49152 (StikJIT's default), and
/// the daemon advertises it as `_remotepairing._tcp`. Other devices on the network
/// advertise the same service, so a port counts only when it answers at 10.7.0.1, which is
/// this device. Log tag: [jit-port].
enum RemotePairingPort {
    /// Calls back with nil when no advertised port answers within `timeout`.
    static func find(timeout: TimeInterval = 2, completion: @escaping @MainActor (UInt16?) -> Void) {
        let start = CFAbsoluteTimeGetCurrent()
        RemotePairingSearch { port, detail in
            let milliseconds = (CFAbsoluteTimeGetCurrent() - start) * 1000
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    LogStore.shared.log(String(format: "[jit-port] %@ in %.0f ms (%@)",
                                               port.map { "found \($0)" } ?? "not found, using the default",
                                               milliseconds, detail))
                    completion(port)
                }
            }
        }.start(timeout: timeout)
    }
}

/// One search. Everything after `start` runs on `queue`; it keeps itself alive until it ends.
private final class RemotePairingSearch: @unchecked Sendable {
    private let queue = DispatchQueue(label: "madeira.jit-port")
    private let completion: (UInt16?, String) -> Void
    private var refs: [DNSServiceRef] = []
    private var refused: [UInt16] = []
    private var alive: RemotePairingSearch?

    init(completion: @escaping (UInt16?, String) -> Void) { self.completion = completion }

    func start(timeout: TimeInterval) {
        alive = self
        queue.async { self.browse() }
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self else { return }
            finish(nil, "timed out, advertised but not answering here: \(refused)")
        }
    }

    private var context: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    private func browse() {
        var ref: DNSServiceRef?
        let error = DNSServiceBrowse(&ref, 0, 0, "_remotepairing._tcp", "local.", { _, flags, interface, error, name, type, domain, context in
            guard let context else { return }
            let search = Unmanaged<RemotePairingSearch>.fromOpaque(context).takeUnretainedValue()
            guard error == DNSServiceErrorType(kDNSServiceErr_NoError) else {
                search.finish(nil, "browse error \(error)")
                return
            }
            guard flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, let name, let type, let domain else { return }
            search.resolve(interface, name, type, domain)
        }, context)
        guard error == DNSServiceErrorType(kDNSServiceErr_NoError), let ref else {
            finish(nil, "browse error \(error)")
            return
        }
        refs.append(ref)
        DNSServiceSetDispatchQueue(ref, queue)
    }

    private func resolve(_ interface: UInt32, _ name: UnsafePointer<CChar>, _ type: UnsafePointer<CChar>, _ domain: UnsafePointer<CChar>) {
        guard alive != nil else { return }
        var ref: DNSServiceRef?
        let error = DNSServiceResolve(&ref, 0, interface, name, type, domain, { _, _, _, error, _, _, port, _, _, context in
            guard error == DNSServiceErrorType(kDNSServiceErr_NoError), let context else { return }
            Unmanaged<RemotePairingSearch>.fromOpaque(context).takeUnretainedValue().check(UInt16(bigEndian: port))
        }, context)
        guard error == DNSServiceErrorType(kDNSServiceErr_NoError), let ref else { return }
        refs.append(ref)
        DNSServiceSetDispatchQueue(ref, queue)
    }

    private func check(_ port: UInt16) {
        guard alive != nil, !refused.contains(port) else { return }
        let result = LoopbackProbe.check(port: port)
        if result.reachable { finish(port, result.detail) } else { refused.append(port) }
    }

    private func finish(_ port: UInt16?, _ detail: String) {
        guard alive != nil else { return }
        refs.forEach { DNSServiceRefDeallocate($0) }
        refs = []
        completion(port, detail)
        alive = nil
    }
}
