// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Modified by BCD on 2026-12-03 for the selected interface appearance.

import Combine
import Darwin
import Foundation
import UIKit
import SwiftUI

/// Settings › JIT on the engine, for a host to show (Settings' detail pane): it owns its
/// BCDJITLive while it is on screen. `enableJIT` is the interface's own Enable JIT
/// (BCDActions.enableJIT), the same path Play takes.
struct BCDJITLiveSection: View {
    var showsTitle = true
    var scrolls = true
    var back: (() -> Void)? = nil
    var backHook: BCDSectionKit.BackHook? = nil
    @StateObject private var backend: BCDJITLive

    init(enableJIT: @escaping () -> Void, showsTitle: Bool = true, scrolls: Bool = true,
         back: (() -> Void)? = nil, backHook: BCDSectionKit.BackHook? = nil) {
        self.showsTitle = showsTitle
        self.scrolls = scrolls
        self.back = back
        self.backHook = backHook
        _backend = StateObject(wrappedValue: BCDJITLive(enableJIT: enableJIT))
    }

    var body: some View {
        BCDJITSection(backend: backend, showsTitle: showsTitle, scrolls: scrolls, back: back, backHook: backHook)
    }
}

/// The JIT setup the app opens when this device still has to be paired (JITCoordinator.showSetup,
/// ContentView): Settings › JIT on its own, with Done. `enableJIT` is ContentView's Enable JIT,
/// the path Play takes. Touch only, as the sheet it replaces, unless the host passes its BCDFocus.
struct BCDJITSetupSheet: View {
    let enableJIT: () -> Void
    var focus: BCDFocus? = nil
    @StateObject private var ownFocus = BCDFocus(watchControllers: false)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        BCDJITLiveSection(enableJIT: enableJIT, back: { dismiss() })
            .overlay(alignment: .topTrailing) {
                BCDSectionKit.ActionButton(title: "Done", kind: .outline, id: "settings.jit.done") { dismiss() }
                    .padding(.horizontal, 18).padding(.top, 10)
            }
            .background { BCDBackdrop() }
            .coordinateSpace(name: BCDFocus.space)
            .environmentObject(focus ?? ownFocus)
            .foregroundStyle(BCDStyle.text)
            .preferredColorScheme(BCDEdition.colorScheme)
    }
}

/// Settings › JIT on the engine (engine-bound: tools/ui-preview.py's ENGINE_BOUND keeps it out
/// of the preview app). It only reads the JIT code's state and calls what the old JIT
/// settings and setup called; it changes nothing about how JIT is turned on:
/// - the state: StikJITHelper.ready and .flaggedWithoutDebugger (what Play itself checks),
///   SigningStatus, JITCoordinator (pairing, progress, errors), OnDevicePairing;
/// - Enable JIT: the closure it is given, the interface's own Enable JIT (BCDActions.enableJIT,
///   carried out with ContentView's enableJIT), so the section and Play take the same path;
/// - the rest: JITCoordinator's setup check and disk image reset, OnDevicePairing.start/cancel.
@MainActor final class BCDJITLive: BCDJITBackend {
    @Published private(set) var state: BCDJITSectionState
    private let enable: () -> Void
    private var watching: Set<AnyCancellable> = []

    /// `enableJIT`: what Enable JIT does in the rest of the interface (BCDActions.enableJIT).
    init(enableJIT: @escaping () -> Void) {
        enable = enableJIT
        state = BCDJITSectionState(system: Self.system)
        let changes: [AnyPublisher<Void, Never>] = [
            JITCoordinator.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            OnDevicePairing.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes).receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.read() } }
            .store(in: &watching)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.read() } }
            .store(in: &watching)
        read()
    }

    private static var system: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)"
    }

    /// The app's pairing on the device (OnDevicePairing), as BCDJITPairingPanel shows it.
    static func pairingRun() -> BCDJITPairingRun {
        let pairing = OnDevicePairing.shared
        switch pairing.phase {
        case .idle: return .idle
        case .waiting: return .waiting(shortBackground: pairing.backgroundLimited)
        case .pin(let code): return .code(code)
        case .paired(let device): return .paired(device)
        case .failed(let message): return .failed(message)
        }
    }

    func refresh() {
        JITCoordinator.shared.refreshPairingStatus()
        read()
    }

    private func read() {
        let jit = JITCoordinator.shared
        var next = BCDJITSectionState(system: state.system)

        if !SigningStatus.current.debuggable {
            next.now = .impossible
        } else if jit.busy {
            next.now = .working(jit.status)
        } else if StikJITHelper.ready {
            next.now = .on
        } else if StikJITHelper.flaggedWithoutDebugger {
            next.now = .enableAgain
        } else {
            next.now = .off
        }
        next.paired = jit.paired
        next.pairing = Self.pairingRun()
        next.busy = jit.busy
        next.message = jit.busy ? nil : jit.status
        next.error = jit.error
        next.pairAgain = jit.connectionProblem == .pairing
        next.setupAvailable = OnboardingModel.shared.available
        next.txm = jit.txmPresent
        if next != state { state = next }
    }

    func enableJIT() { enable() }

    func startPairing() { OnDevicePairing.shared.start() }
    func stopPairing() { OnDevicePairing.shared.cancel() }
    func checkSetup() { JITCoordinator.shared.checkSetup() }
    func clearDiskImageCache() { JITCoordinator.shared.resetDDI() }
    func runSetup() { OnboardingModel.shared.rerun() }
}
