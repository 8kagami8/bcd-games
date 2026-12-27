// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import Foundation
import SwiftUI

/// Settings › JIT on sample data, for the preview app. Variants (-BCDTab settings-jit-<variant>):
/// none (paired, JIT on), "new" (not paired yet), "error" (the device rejected the pairing), "outside"
/// (JIT switched on outside BCD).
@MainActor final class BCDPreviewJITBackend: BCDJITBackend {
    @Published private(set) var state: BCDJITSectionState

    init(variant: String) {
        var s = BCDJITSectionState(system: "27.3")
        s.paired = variant != "new"
        s.setupAvailable = true
        switch variant {
        case "new":
            break
        case "error":
            s.error = "This device dropped the connection. Try again, and pair again if it still does."
            s.pairAgain = true
        case "outside":
            s.now = .enableAgain
        default:
            s.now = .on
            s.message = "BCD's helper has attached."
            s.txm = true
        }
        state = s
    }

    func refresh() {}
    func enableJIT() {
        state.error = nil
        state.pairAgain = false
        state.now = .on
        state.message = "Sample: JIT is on."
    }
    func startPairing() { state.pairing = .code("482 913") }
    func stopPairing() { state.pairing = .idle }
    func checkSetup() { state.message = "Sample: the connection works and the disk image is ready." }
    func clearDiskImageCache() {}
    func runSetup() {}
}
