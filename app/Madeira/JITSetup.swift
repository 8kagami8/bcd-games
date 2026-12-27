// SPDX-License-Identifier: GPL-3.0-or-later
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
// Modified by BCD on 2026-12-14 for local connection recovery.

import Foundation
import Security
import SwiftUI

/// This iPhone's remote pairing file for Built-in StikJIT. It is a credential
/// for the device itself, so it lives in the Keychain (this device only, while
/// unlocked), as the Steam sign-in token does, and never in Documents, where
/// the Files app and every Windows program in Madeira could read it. Its bytes
/// go only to the bundled helper, over XPC, for one request. A copy an earlier
/// build left at Documents/StikJIT/pairingFile.plist moves into the Keychain
/// and is deleted.
enum JITPairingFileStore {
    private static let service = "MadeiraJITPairing"
    private static let account = "rppairing"

    static var isPaired: Bool { (try? data()) != nil }

    static func data() throws -> Data {
        moveLegacyFile()
        var result: AnyObject?
        let status = SecItemCopyMatching([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ] as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, !data.isEmpty else {
            throw NSError(domain: "MadeiraJIT", code: 11,
                          userInfo: [NSLocalizedDescriptionKey: "This device has no saved pairing file."])
        }
        return data
    }

    /// Validates an RPPairing plist and makes it the pairing file.
    static func store(_ data: Data) throws {
        guard !data.isEmpty,
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = plist as? [String: Any],
              let publicKey = dictionary["public_key"] as? Data, publicKey.count == 32,
              let privateKey = dictionary["private_key"] as? Data, privateKey.count == 32,
              let identifier = dictionary["identifier"] as? String, !identifier.isEmpty else {
            throw NSError(domain: "MadeiraJIT", code: 10,
                          userInfo: [NSLocalizedDescriptionKey:
                            "The pairing this device made can't be read. Pair it again."])
        }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(item as CFDictionary)
        var add = item
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: "MadeiraJIT", code: 12,
                          userInfo: [NSLocalizedDescriptionKey:
                            "BCD couldn't save the pairing file to the Keychain (error \(status)). Make sure this device is unlocked, then try again."])
        }
    }

    /// Documents/StikJIT/pairingFile.plist, where builds before the Keychain kept it.
    private static var legacyFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StikJIT", isDirectory: true)
    }

    private static func moveLegacyFile() {
        let manager = FileManager.default
        let file = legacyFolder.appendingPathComponent("pairingFile.plist")
        guard manager.fileExists(atPath: file.path), let data = try? Data(contentsOf: file) else { return }
        // Deleted only once the Keychain holds it (a locked device keeps it for later).
        if (try? store(data)) != nil {
            try? manager.removeItem(at: file)
            if (try? manager.contentsOfDirectory(atPath: legacyFolder.path))?.isEmpty == true {
                try? manager.removeItem(at: legacyFolder)
            }
            LogStore.shared.log("[jit] pairing file moved from Documents into the Keychain")
        }
    }
}

@MainActor
final class JITCoordinator: ObservableObject {
    static let shared = JITCoordinator()

    enum CoordinatorError: LocalizedError {
        case setupRequired(String)
        case pairingMissing
        case scriptMissing

        var errorDescription: String? {
            switch self {
            case .setupRequired(let message): return message
            case .pairingMissing: return "This device isn't paired yet. Pair it first."
            case .scriptMissing: return "This copy of BCD is missing its JIT script. Install BCD again to restore it."
            }
        }
    }

    /// Why the built-in helper could not reach this device, read from its error.
    enum ConnectionProblem: Equatable {
        /// The helper could not reach this device through BCD's VPN.
        case vpn
        /// The device closed the connection, usually because it no longer accepts this
        /// pairing (every new pairing replaces the last).
        case pairing

        init?(helperMessage: String) {
            let text = helperMessage.lowercased()
            let has = { (needles: [String]) in needles.contains(where: text.contains) }
            if has(["connectionreset", "connection reset", "device refused connection"]) {
                self = .pairing
            } else if has(["connectionrefused", "connection refused", "timedout", "timed out",
                           "networkunreachable", "network unreachable", "hostunreachable", "host unreachable", "no route"]) {
                self = .vpn
            } else {
                return nil
            }
        }

        var message: String {
            switch self {
            case .vpn:
                return "BCD couldn't reach this device through its VPN. Try again."
            case .pairing:
                return "This device dropped the connection. Try again, and pair again if it still does."
            }
        }
    }

    @Published private(set) var connectionProblem: ConnectionProblem?
    @Published var showSetup = false
    @Published private(set) var busy = false
    @Published private(set) var status: String?
    @Published private(set) var error: String?
    @Published private(set) var txmPresent: Bool?
    @Published private(set) var paired = JITPairingFileStore.isPaired
    /// BCD's helper attached the debugger in this app run; false for one attached from outside (Xcode, say).
    private(set) var attachedByBCD = false
    /// The requests of the Enable JIT under way.
    private var waiting: [(Result<Void, Error>) -> Void] = []

    private init() {}

    func refreshPairingStatus() { paired = JITPairingFileStore.isPaired }

    /// Connects BCD's VPN and attaches the debugger with BCD's helper. The VPN stays connected until the game
    /// has its JIT pool (ContentView), or until this fails for another reason than cellular data.
    func enable(completion: @escaping (Result<Void, Error>) -> Void) {
        guard SigningStatus.current.debuggable else {
            completion(.failure(Self.failure(11, SigningStatus.notDebuggableMessage)))
            return
        }
        if StikJITHelper.ready {
            completion(.success(()))
            return
        }
        waiting.append(completion)
        guard waiting.count == 1 else { return }
        guard JITPairingFileStore.isPaired else {
            let message = "BCD turns on JIT once this device is paired with it."
            showSetup = true
            finish(.failure(CoordinatorError.setupRequired(message)))
            return
        }
        guard MadeiraBuiltInJIT.isAvailable else {
            finish(.failure(Self.failure(12, MadeiraBuiltInJIT.unavailableReason ?? "JIT can't be used on this device.")))
            return
        }
        begin("Connecting BCD's VPN…")
        Task {
            do {
                try await reachDevice()
                status = "BCD's JIT helper is starting…"
                attach { [weak self] in self?.finish($0) }
            } catch {
                if case JITTunnel.Failure.notConnected = error { connectionProblem = .vpn }
                finish(.failure(error))
            }
        }
    }

    private func begin(_ step: String) {
        busy = true
        error = nil
        connectionProblem = nil
        status = step
    }

    private func finish(_ result: Result<Void, Error>) {
        busy = false
        switch result {
        case .success:
            attachedByBCD = true
            status = "BCD's helper has attached."
            error = nil
        case .failure(let failure):
            disconnect(after: failure)
            status = nil
            error = failure.localizedDescription
        }
        let requests = waiting
        waiting = []
        requests.forEach { $0(result) }
    }

    private static func failure(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "MadeiraJIT", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    /// What the person has to do about the network before the next Enable JIT.
    private enum NetworkStep: LocalizedError {
        case connect, airplaneMode

        var errorDescription: String? {
            switch self {
            case .connect:
                return "There is no network. Turn on Wi-Fi or cellular data, then try again."
            case .airplaneMode:
                return "JIT can't be turned on over cellular data. BCD's VPN is connected now: turn on Airplane Mode, then try again. "
                    + "You can turn Airplane Mode off once the game is running."
            }
        }
    }

    /// Connects the VPN and checks that this device answers through it. iOS connects a VPN only while there is a network,
    /// and refuses the helper's connections over cellular data: without Wi-Fi the VPN comes first, then Airplane Mode.
    private func reachDevice() async throws {
        if JITTunnel.shared.noNetwork, !JITTunnel.shared.connected {
            LogStore.shared.log("[jit-loopback] no network to connect the VPN on")
            throw NetworkStep.connect
        }
        try await JITTunnel.shared.connect()
        let probe = await LoopbackProbe.check()
        if probe.reachable {
            LogStore.shared.log("[jit-loopback] reachable (\(probe.detail))")
            return
        }
        if JITTunnel.shared.cellularOnly {
            LogStore.shared.log("[jit-loopback] cellular data only (\(probe.detail)): Airplane Mode comes next")
            DockOffline.airplaneForJIT = true
            throw NetworkStep.airplaneMode
        }
        LogStore.shared.log("[jit-loopback] unreachable (\(probe.detail))", level: .error)
        connectionProblem = .vpn
        throw Self.failure(14, ConnectionProblem.vpn.message)
    }

    /// The VPN stays connected for the next try when Airplane Mode is all that is missing.
    private func disconnect(after failure: Error) {
        if case NetworkStep.airplaneMode = failure { return }
        JITTunnel.shared.disconnect()
    }

    /// OnDevicePairing finished.
    func storePairing(_ data: Data) throws {
        try JITPairingFileStore.store(data)
        refreshPairingStatus()
        status = "This device is now paired with BCD."
        error = nil
    }

    /// Check setup: the connection and the Developer Disk Image, without attaching.
    func checkSetup() {
        guard !busy, let pairing = try? JITPairingFileStore.data() else {
            if !busy { error = CoordinatorError.pairingMissing.localizedDescription }
            return
        }
        begin("Checking the device connection and preparing the Developer Disk Image…")
        Task {
            do {
                try await reachDevice()
            } catch {
                disconnect(after: error)
                busy = false
                status = nil
                self.error = error.localizedDescription
                return
            }
            RemotePairingPort.find { port in
                var request = MadeiraJITRequest.prepare(pairingData: pairing)
                request.rsdPort = port
                MadeiraBuiltInJIT.send(request) { [weak self] result in
                    JITTunnel.shared.disconnect()
                    guard let self else { return }
                    busy = false
                    status = nil
                    switch result {
                    case .success(let response):
                        txmPresent = response.txmPresent
                        if response.success { status = response.message } else { error = helperFailure(response.message) }
                    case .failure(let failure):
                        error = failure.localizedDescription
                    }
                }
            }
        }
    }

    private func attach(completion: @escaping (Result<Void, Error>) -> Void) {
        guard let pairing = try? JITPairingFileStore.data() else {
            completion(.failure(CoordinatorError.pairingMissing))
            return
        }
        guard let script = StikJITHelper.scriptData else {
            completion(.failure(CoordinatorError.scriptMissing))
            return
        }
        RemotePairingPort.find { [weak self] port in
            self?.attach(pairing: pairing, script: script, port: port, completion: completion)
        }
    }

    private func attach(pairing: Data, script: Data, port: UInt16?, completion: @escaping (Result<Void, Error>) -> Void) {
        var readinessTimer: Timer?
        var ended = false
        func end(_ result: Result<Void, Error>) {
            guard !ended else { return }
            ended = true
            readinessTimer?.invalidate()
            completion(result)
        }
        var request = MadeiraJITRequest.enable(targetPID: getpid(), pairingData: pairing,
                                               scriptBase64: script.base64EncodedString())
        request.rsdPort = port
        MadeiraBuiltInJIT.send(request, started: { [weak self] in
            self?.status = "The JIT helper is attaching to BCD…"
            readinessTimer = StikJITHelper.waitForDebugger { end($0) }
        }, completion: { [weak self] result in
            switch result {
            case .success(let response):
                self?.txmPresent = response.txmPresent
                LogStore.shared.log("[jit-built-in] \(response.message)", level: response.success ? .success : .error)
                if !response.success, !ended {
                    end(.failure(Self.failure(13, self?.helperFailure(response.message) ?? response.message)))
                }
            case .failure(let failure):
                end(.failure(failure))
            }
        })
    }

    /// The helper's failure as shown: a connection problem gets its plain explanation
    /// (the helper's own message is already in the log).
    private func helperFailure(_ message: String) -> String {
        connectionProblem = ConnectionProblem(helperMessage: message)
        return connectionProblem?.message ?? message
    }

    func resetDDI() {
        begin("Clearing the cached Developer Disk Image…")
        MadeiraBuiltInJIT.send(.resetDDI) { [weak self] result in
            self?.busy = false
            switch result {
            case .success(let response):
                self?.status = response.success ? response.message : nil
                self?.error = response.success ? nil : response.message
            case .failure(let failure):
                self?.error = failure.localizedDescription
            }
        }
    }
}

/// The fix a JIT connection problem offers: pair again when the device rejected the pairing.
@MainActor func jitConnectionActions(_ problem: JITCoordinator.ConnectionProblem, then dismiss: @escaping () -> Void = {}) -> some View {
    Group {
        if problem == .pairing {
            Button("Pair Again") {
                dismiss()
                OnDevicePairing.shared.start()
                JITCoordinator.shared.showSetup = true
            }
        }
    }
}
