// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import Foundation
import SwiftUI
import UIKit

// Settings › JIT: whether JIT is on now, Enable JIT, and the pairing it needs. The section names no
// engine type: it reads and asks through BCDJITBackend, which BCDJITLive.swift carries out on the app's
// JIT code and the preview app on sample data (docs/BCD-UI-ARCHITECTURE.md).

// MARK: - What the section shows and asks for

/// Whether JIT can serve a game right now.
enum BCDJITNow: Equatable {
    case on
    case off
    /// JIT was switched on outside BCD: no debugger stayed
    /// to set up BCD's JIT memory, so it has to be turned on again from BCD.
    case enableAgain
    /// Enable JIT is under way; the step, when known.
    case working(String?)
    /// This copy is signed so that no debugger may attach.
    case impossible
}

/// Pairing on the device itself, while it runs.
enum BCDJITPairingRun: Equatable {
    case idle
    /// Waiting for Settings; `shortBackground`: BCD gets only a short while in the background.
    case waiting(shortBackground: Bool)
    case code(String)
    case paired(String)
    case failed(String)
}

struct BCDJITSectionState: Equatable {
    /// "27.3".
    var system: String
    var now: BCDJITNow = .off
    var paired = false
    var pairing: BCDJITPairingRun = .idle
    var busy = false
    /// What the last action reported, and what went wrong.
    var message: String?
    var error: String?
    /// The device rejected the pairing: offer to pair again next to the error.
    var pairAgain = false
    var setupAvailable = false
    /// TXM (SPTM) on this device, as the helper last reported it; nil until it ran.
    var txm: Bool?
}

@MainActor protocol BCDJITBackend: ObservableObject {
    var state: BCDJITSectionState { get }
    func refresh()
    func enableJIT()
    func startPairing()
    func stopPairing()
    /// Tests the connection and prepares the Developer Disk Image.
    func checkSetup()
    func clearDiskImageCache()
    func runSetup()
}

// MARK: - The section

/// Settings › JIT. A host that scrolls and runs the buttons itself (Settings) passes
/// `scrolls: false` and `backHook`; on its own, `back` is what B does here.
struct BCDJITSection<Backend: BCDJITBackend>: View {
    @ObservedObject var backend: Backend
    var showsTitle = true
    var scrolls = true
    var back: (() -> Void)? = nil
    var backHook: BCDSectionKit.BackHook? = nil
    @EnvironmentObject private var focus: BCDFocus
    private static var prefix: String { "settings.jit." }
    private var state: BCDJITSectionState { backend.state }
    private var device: String { BCDSectionKit.deviceWord }

    var body: some View {
        BCDSectionKit.Page(title: "JIT", subtitle: "BCD translates Windows games while they run, and iOS allows that only with JIT.",
                           showsTitle: showsTitle, scrolls: scrolls, focusPrefix: Self.prefix) {
            BCDSectionKit.Columns {
                statusCard
                troubleCard
            } right: {
                pairingCard
            }
        }
        .modifier(BCDSectionKit.Buttons(focus: focus, key: 0, inner: { false }, back: back, hook: backHook))
        .onAppear { backend.refresh() }
    }

    // MARK: Now

    private var statusCard: some View {
        BCDSectionKit.Card(accent: state.now != .on && state.now != .impossible) {
            headline
            if case .working(let step) = state.now, let step {
                BCDSectionKit.Note(text: step, symbol: "hourglass", tone: .info)
            } else if let error = state.error {
                BCDSectionKit.Note(text: error, symbol: "exclamationmark.triangle.fill", tone: .bad)
                if state.pairAgain {
                    BCDSectionKit.ActionButton(title: "Pair again", symbol: "link", fill: true,
                                               id: Self.prefix + "fix.pair") { backend.startPairing() }
                }
            } else if let message = state.message {
                BCDSectionKit.Note(text: message, symbol: "checkmark.circle", tone: .good)
            }
            if state.now != .on && state.now != .impossible {
                BCDSectionKit.ActionButton(title: state.busy ? "Turning JIT on…" : "Enable JIT", symbol: state.busy ? "hourglass" : "bolt.fill",
                                           kind: .primary, fill: true, id: Self.prefix + "enable",
                                           enabled: !state.busy) { backend.enableJIT() }
            }
            Text(environmentLine).bcdFont(.body, 12).foregroundStyle(BCDStyle.textSoft)
        }
    }

    @ViewBuilder private var headline: some View {
        switch state.now {
        case .on:
            BCDSectionKit.Headline(text: "JIT is on", symbol: "bolt.fill", tone: .good,
                                   detail: "BCD prepares the game's JIT memory when you press Play.")
        case .off:
            BCDSectionKit.Headline(text: "JIT is off", symbol: "bolt.slash.fill", tone: .warn,
                                   detail: "Turn it on here, or press Play: BCD turns it on before the game starts.")
        case .enableAgain:
            BCDSectionKit.Headline(text: "Turn JIT on again from BCD", symbol: "bolt.badge.clock", tone: .warn,
                                   detail: "JIT was switched on outside BCD, so BCD can't set up the memory games run in. Enable JIT here fixes it.")
        case .working:
            BCDSectionKit.Headline(text: "Turning JIT on…", symbol: "hourglass", tone: .info,
                                   detail: "BCD connects its VPN and attaches its helper.")
        case .impossible:
            BCDSectionKit.Headline(text: "This copy of BCD can't use JIT", symbol: "xmark.octagon.fill", tone: .bad,
                                   detail: "It was signed in a way that lets no debugger attach to it. Install BCD again with a development signature.")
        }
    }

    private var environmentLine: String {
        "iOS \(state.system)" + (state.txm.map { $0 ? " · TXM present" : " · no TXM" } ?? "")
    }

    // MARK: Pairing

    private var pairingCard: some View {
        BCDSectionKit.Card(eyebrow: "Pairing", symbol: "link") {
            BCDSectionKit.Note(text: state.paired ? "This \(device) is paired with BCD." : "Not paired yet. JIT needs this \(device) paired with BCD, once.",
                               symbol: state.paired ? "checkmark.circle.fill" : "link.badge.plus", tone: state.paired ? .good : .warn)
            BCDJITPairingPanel(run: state.pairing, idPrefix: Self.prefix) { backend.stopPairing() }
            BCDSectionKit.ActionButton(title: state.paired ? "Pair again" : "Pair this \(device)",
                                       symbol: "iphone.radiowaves.left.and.right", kind: state.paired ? .outline : .primary,
                                       id: Self.prefix + "pair", enabled: !pairingActive) { backend.startPairing() }
            Text("BCD keeps the pairing in this \(device)'s Keychain. It turns JIT on through its own VPN, which only connects this \(device) to itself and is on only while JIT is being set up.")
                .bcdFont(.body, 12).foregroundStyle(BCDStyle.textSoft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pairingActive: Bool {
        switch state.pairing {
        case .waiting, .code: return true
        default: return false
        }
    }

    // MARK: When it does not work

    private var troubleCard: some View {
        BCDSectionKit.Card(eyebrow: "If JIT doesn't turn on", symbol: "wrench.and.screwdriver") {
            BCDSectionKit.Note(text: "JIT can't be turned on over cellular data. Without Wi-Fi: tap Enable JIT with cellular data on, turn on Airplane Mode, then tap Enable JIT again. You can turn Airplane Mode off once the game is running.",
                               symbol: "antenna.radiowaves.left.and.right.slash")
            BCDSectionKit.Flow {
                BCDSectionKit.ActionButton(title: "Check setup", symbol: "checkmark.seal", kind: .outline, id: Self.prefix + "check",
                                           enabled: !state.busy && state.paired) { backend.checkSetup() }
                BCDSectionKit.ActionButton(title: "Clear disk image", symbol: "trash", kind: .quiet, id: Self.prefix + "ddi",
                                           enabled: !state.busy) { backend.clearDiskImageCache() }
                if state.setupAvailable {
                    BCDSectionKit.ActionButton(title: "Run setup again", symbol: "wand.and.stars", kind: .quiet,
                                               id: Self.prefix + "setup") { backend.runSetup() }
                }
            }
            Text("Check setup tests the connection and gets the Developer Disk Image ready. Clear disk image makes BCD fetch that image again.")
                .bcdFont(.body, 12).foregroundStyle(BCDStyle.textSoft).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Pairing on the device, while it runs

/// Pairing on the device itself while it runs: the steps while BCD waits for
/// Settings, the code to type, the outcome; nothing when no pairing runs. Settings › JIT shows
/// it, and BCD's setup can too (BCDJITLive.pairingRun() reads the app's pairing).
struct BCDJITPairingPanel: View {
    let run: BCDJITPairingRun
    /// Its Stop button's focus ID is this plus "pair.stop".
    var idPrefix = "settings.jit."
    let stop: () -> Void

    var body: some View {
        switch run {
        case .idle:
            EmptyView()
        case .waiting(let shortBackground):
            VStack(alignment: .leading, spacing: 10) {
                BCDSectionKit.Steps(steps: [
                    .init(id: 1, text: "Open **Settings › Privacy & Security › Developer Mode**."),
                    .init(id: 2, text: "Scroll to the bottom and tap **Pair with BCD**. Keep Wi-Fi on."),
                    .init(id: 3, text: "Come back here for the code."),
                ])
                if shortBackground {
                    BCDSectionKit.Note(text: "This copy of BCD gets only about 30 seconds in the background, so go to Settings right away.",
                                       symbol: "timer", tone: .warn)
                }
                stopButton
            }
        case .code(let pin):
            VStack(alignment: .leading, spacing: 8) {
                Text("Type this code in Settings when it asks for it:").bcdFont(.body, 15)
                Text(pin).font(.system(size: 38, weight: .bold, design: .monospaced)).tracking(6)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(BCDStyle.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Code: \(pin.map(String.init).joined(separator: " "))")
                stopButton
            }
        case .paired(let name):
            BCDSectionKit.Note(text: "Pairing complete for \(name).", symbol: "checkmark.circle.fill", tone: .good)
        case .failed(let message):
            BCDSectionKit.Note(text: message, symbol: "exclamationmark.triangle.fill", tone: .bad)
        }
    }

    private var stopButton: some View {
        BCDSectionKit.ActionButton(title: "Stop pairing", symbol: "xmark", kind: .quiet, id: idPrefix + "pair.stop", action: stop)
    }
}
