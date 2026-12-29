// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import Foundation

// The game page's "Help with this game", engine side (BCDGameHelp.swift has the section's words; BCDHelpCore.swift the rules; BCDHelpLive.swift
// the debug run). Engine-bound like BCDGamePageLive.swift, so the preview build leaves it out (tools/ui-preview.py, ENGINE_BOUND).
//
// What the player typed is kept in memory per game while the app runs (a half-written message is not a setting). Starting a debug run
// arms it (BCDDebugRunLive), closes the page, and starts the game through the store.

@MainActor final class BCDHelpDrafts {
    static let shared = BCDHelpDrafts()
    var problem: [String: BCDHelpProblem] = [:]
    var steps: [String: String] = [:]
}

extension BCDGamePageLive {
    /// The section for an installed game that has its own program (not the Wine desktop).
    func helpGroup(_ game: BCDGame, _ entry: LibraryEntry) -> BCDGameSettingGroup {
        let drafts = BCDHelpDrafts.shared
        var state = BCDHelpState()
        state.problem = drafts.problem[game.id]
        state.steps = drafts.steps[game.id] ?? ""
        state.readiness = BCDReadinessLive.shared.note(for: entry) { [weak self] in self?.onChange?() }
        state.readinessChecked = BCDReadinessLive.shared.checked(entry)
        return BCDGameHelp.group(state)
    }

    /// The section's settings: true when `setting` was one of them.
    func helpSet(_ setting: String, to value: String, for game: BCDGame) -> Bool {
        guard setting.hasPrefix("help.") else { return false }
        let drafts = BCDHelpDrafts.shared
        switch setting {
        case BCDGameHelp.problem:
            drafts.problem[game.id] = value.isEmpty ? nil : (BCDHelpProblem(rawValue: value) ?? .other)
        case BCDGameHelp.steps:
            drafts.steps[game.id] = BCDDebugRules.clean(value)
        case BCDGameHelp.start:
            helpStartRun(game)
            return true
        default:
            break
        }
        return true
    }

    // MARK: A debug run

    private func helpStartRun(_ game: BCDGame) {
        guard let entry = entry(for: game), entry.desktop != true else { return }
        let drafts = BCDHelpDrafts.shared
        let run = BCDDebugRun(entryID: entry.id.uuidString, title: game.title,
                              program: entry.launchWindowsPath.split(separator: "\\").last.map(String.init) ?? "",
                              problem: drafts.problem[game.id]?.rawValue ?? "", steps: BCDDebugRules.clean(drafts.steps[game.id] ?? ""),
                              armedAt: Date().timeIntervalSince1970, steamAppID: entry.steamAppID)
        BCDDebugRunLive.shared.arm(run)
        // The page closes and the store starts the game, as Play does.
        onNotice?()
        BCDLiveStore.shared.play(game)
    }
}
