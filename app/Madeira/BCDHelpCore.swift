// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

import Foundation

// Help with a game that does not run well: the values and rules behind the guided debug run of a game's page (Options › Help). A player who
// has a problem says what it is and what they will do, BCD turns on the detailed log and the performance trace for that one run, starts the
// game, and when the run is over offers to open a GitHub issue with those words. Nothing stays turned on: the trace and the detailed log are
// asked for by the run, never saved as settings.
//
// Plain values only: nothing here touches the engine or UIKit, and tests/host/check-bcd-help.py compiles this file alone. The engine side is
// BCDHelpLive.swift, the page's rows BCDGamePageLiveHelp.swift.

// MARK: - The problem a debug run is about

enum BCDHelpProblem: String, CaseIterable, Identifiable {
    case wontStart, crashes, blackScreen, slow, noSound, controls, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .wontStart: return "It does not start"
        case .crashes: return "It crashes or closes"
        case .blackScreen: return "Black or wrong picture"
        case .slow: return "Slow or stutters"
        case .noSound: return "No or wrong sound"
        case .controls: return "Controls do not work"
        case .other: return "Something else"
        }
    }
}

// MARK: - A debug run

/// One guided debug run, kept in the app's defaults from the moment it is armed until its log has been offered (or dropped).
struct BCDDebugRun: Codable, Equatable {
    enum Phase: String, Codable { case armed, running, ended }

    /// The library entry the run is for: the session that starts with this entry is the run.
    var entryID: String
    var title: String
    /// The program's file name, as the session log is named.
    var program: String
    var problem: String
    /// The player's words: what they will do to make it happen.
    var steps: String
    var armedAt: Double
    var phase = Phase.armed
    /// The session log's inode once the run started: the log is found again by it, after a restart too.
    var logInode: UInt64?
    var endedAt: Double?
    /// A Steam game's App ID: such a game's library entry may not be saved yet, and then it has a new id each time it is made, so the run
    /// recognises its session by the App ID too.
    var steamAppID: Int?

    /// Whether the session of a library entry with this id (and App ID) is this run's.
    func matches(entryID id: String, steamAppID app: Int?) -> Bool {
        id == entryID || (steamAppID != nil && steamAppID == app)
    }
}

enum BCDDebugRules {
    static let maxSteps = 600
    /// An armed run whose game did not start (JIT was off, an error) is dropped after ten minutes, so a later ordinary start of that game is
    /// never taken for the run.
    static let armedLifetime: Double = 10 * 60
    /// A finished run is offered for three days.
    static let offerLifetime: Double = 3 * 24 * 3600
    static let defaultsKey = "madeira.bcd.debugrun"

    /// The player's words as they travel: control characters out, a line break a space, the ends trimmed, at most `maxSteps` characters.
    static func clean(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == "\n" || scalar == "\r" || scalar == "\t" { out.append(" ") }
            else if scalar.properties.generalCategory != .control { out.append(scalar) }
        }
        let words = String(out).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return String(String.UnicodeScalarView(words.unicodeScalars.prefix(maxSteps)))
    }

    /// What the run is about; nil when the player did not say (an unknown word from another build reads as "something else").
    static func problem(_ run: BCDDebugRun) -> BCDHelpProblem? { run.problem.isEmpty ? nil : (BCDHelpProblem(rawValue: run.problem) ?? .other) }
    static func problemWords(_ run: BCDDebugRun) -> String { problem(run)?.rawValue ?? "not said" }

    /// Where the logs are.
    static let logPlace = "Files › BCD › logs"

    /// What the GitHub issue starts with for this run: the problem, and the steps if there are any. One line, at most 2000 characters.
    static func comment(for run: BCDDebugRun) -> String {
        var text = "Guided debug run" + (problem(run).map { ": \($0.title)" } ?? "") + "."
        let steps = clean(run.steps)
        if !steps.isEmpty { text += " What I did: \(steps)" }
        return String(String.UnicodeScalarView(text.unicodeScalars.prefix(2000)))
    }

    /// A run that was armed and never started is stale after `armedLifetime`.
    static func stale(_ run: BCDDebugRun, now: Double) -> Bool {
        switch run.phase {
        case .armed: return now - run.armedAt > armedLifetime
        case .running: return now - run.armedAt > offerLifetime
        case .ended: return now - (run.endedAt ?? run.armedAt) > offerLifetime
        }
    }

    /// Whether the run is to be offered now: it started, and either ended or was found "running" at the next start of the app (the app
    /// closed during it: the crash question is covered by this one).
    static func offerable(_ run: BCDDebugRun, appJustStarted: Bool, now: Double) -> Bool {
        guard !stale(run, now: now) else { return false }
        switch run.phase {
        case .armed: return false
        case .running: return appJustStarted
        case .ended: return true
        }
    }

    /// The words of the question after a run.
    private static func about(_ run: BCDDebugRun) -> String { problem(run).map { " (\($0.title.lowercased()))" } ?? "" }
    static func offerTitle(_ run: BCDDebugRun, closed: Bool) -> String { closed ? "The debug run closed BCD" : "Debug run finished" }
    static func offerMessage(_ run: BCDDebugRun, closed: Bool, log: String?) -> String {
        let what = closed
            ? "BCD was closed during the debug run of \(run.title)\(about(run))."
            : "The debug run of \(run.title)\(about(run)) is over."
        return what + " Its log has the detail you asked for, and there is a performance trace.\n\nOpen a GitHub issue with your notes? "
            + "Attach the log from \(logPlace)\(log.map { " (\($0))" } ?? "")."
    }

    // MARK: Keeping it

    static func load(_ defaults: UserDefaults = .standard) -> BCDDebugRun? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(BCDDebugRun.self, from: data)
    }

    static func save(_ run: BCDDebugRun?, _ defaults: UserDefaults = .standard) {
        guard let run, let data = try? JSONEncoder().encode(run) else { defaults.removeObject(forKey: defaultsKey); return }
        defaults.set(data, forKey: defaultsKey)
    }
}
