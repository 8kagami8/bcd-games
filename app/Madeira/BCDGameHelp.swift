// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import Foundation

// "Help with this game" on a game's page (round 604): the section of Options in BCD's words. No views and no engine types, like
// the save backups section: the live backend (BCDGamePageLiveHelp.swift) fills the state in, the page's own lists draw the section from the
// settings below, and the preview app can build it from sample state.
//
// Two things: a debug run (say what goes wrong and what you will do; BCD starts the game with more detail recorded and offers to open a
// GitHub issue with your notes afterwards), and the launch check (what the game's programs want that this device does not have yet).

/// What the section shows, filled in by the live backend.
struct BCDHelpState: Equatable {
    /// nil: the player did not say.
    var problem: BCDHelpProblem?
    var steps = ""
    /// The launch check's note, or nil when nothing is missing (or the check has not finished).
    var readiness: String?
    var readinessChecked = false
}

enum BCDGameHelp {
    static let groupID = "help"
    static let problem = "help.problem"
    static let steps = "help.steps"
    static let start = "help.start"
    static let ready = "help.ready"

    static let startQuestion = BCDGameQuestion(
        title: "Start a debug run?",
        message: "BCD turns on the detailed log and the performance trace for this one run and starts the game. When you come back, it offers to open a GitHub issue with your notes. A run slows the game a little. Both are off again afterwards.",
        confirm: "Start the game", destructive: false)

    static func headline(_ s: BCDHelpState) -> String {
        if let ready = s.readiness, !ready.isEmpty { return "Something is missing" }
        return "Debug run"
    }

    static func group(_ s: BCDHelpState) -> BCDGameSettingGroup {
        var rows: [BCDGameSetting] = []

        rows.append(BCDGameSetting(
            id: ready, title: "Launch check", kind: .info,
            value: !s.readinessChecked ? "Looking…" : s.readiness == nil ? "Nothing missing" : "See below",
            note: s.readiness ?? "BCD reads which Windows files the game's programs ask for and tells you here, and above Play, when this device does not have one yet. It changes nothing.",
            heading: "Before you play"))

        rows.append(BCDGameSetting(
            id: problem, title: "What goes wrong",
            kind: .choice([BCDGameChoice(value: "", label: "Not said")] + BCDHelpProblem.allCases.map { BCDGameChoice(value: $0.rawValue, label: $0.title) }),
            value: s.problem?.rawValue ?? "", defaultValue: "",
            note: "A debug run records the game's start with more detail than usual.",
            heading: "Debug run"))
        rows.append(BCDGameSetting(
            id: steps, title: "What you will do", kind: .text(prompt: "For example: open the shop, then press Buy"), value: s.steps,
            note: "Optional. These words go into the GitHub issue if you open one."))
        rows.append(BCDGameSetting(
            id: start, title: "Start a debug run", kind: .action,
            note: "Starts the game now. Afterwards BCD offers to open a GitHub issue with your notes. The run's log and performance trace (one line a second) are in \(BCDDebugRules.logPlace).",
            question: startQuestion))

        return BCDGameSettingGroup(id: groupID, title: "Help with this game", symbol: "lifepreserver", settings: rows, headline: headline(s))
    }
}
