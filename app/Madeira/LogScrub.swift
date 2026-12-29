// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// Portions copyright 2026 RageMC (Triptych): additional log scrub rules from thebcd69/bcd-games pull request #78 (GPL-3.0-or-later)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
//
//  LogScrub.swift
//  Madeira
//
//  Takes paths, names, addresses and tokens out of a log line (the previous run's last lines, BCDSessionRecorderLive.swift).
//  Foundation only, so tests/host/check-log-scrub.py compiles it alone and holds it to tools/autotune-fixture.py's rules.
//

import Foundation

enum LogScrub {
    /// The same rules, in the same order, as tools/autotune-fixture.py's SCRUB.
    static let rules: [(NSRegularExpression, String)] = [
        (#"/(?:private/)?var/mobile/Containers/(?:Data|Shared/AppGroup)/(?:Application/)?[0-9A-Fa-f-]{36}"#, "<container>"),
        (#"(?i)(\\\\?users\\\\?)(?!public\b|mobile\b|<user>)[^\\/"' ]+"#, "$1<user>"),
        (#"/Users/[^/"' ]+"#, "/Users/<user>"),
        (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "<email>"),
        (#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "<ip>"),
        (#"\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\b"#, "<uuid>"),
        (#"\b[0-9a-f]{40}\b"#, "<id>"),
        // 2026-10-17, before the Send Log alpha: identifiers a long or networked session can show.
        (#"(?i)(userdata[\\/]+)\d+"#, "$1<steamid>"),
        (#"\b7656119\d{10}\b"#, "<steamid>"),
        (#"\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b"#, "<mac>"),
        (#"\b(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}\b"#, "<ip6>"),
        (#"(?i)\b(?:fe80|f[cd][0-9a-f]{2}|[23][0-9a-f]{3})(?::[0-9a-f]{1,4})*::(?:[0-9a-f]{1,4}(?::[0-9a-f]{1,4})*)?"#, "<ip6>"),
        (#"[^\s'’"\\/]{1,40}['’]s (?=(?:[A-Za-z0-9-]+ )?(?:iPhone|iPad|Mac|MacBook|AirPods|Keyboard|Mouse|Trackpad|Controller|DualSense|DualShock|Xbox|Joy-Con)\b)"#, "<name>'s "),
        // 2026-10-22, Epic Games sign-in (BCDEpic): Epic's two token families and the sign-in page's code.
        (#"\beg1~[A-Za-z0-9._~+/=-]+"#, "eg1~<token>"),
        (#"\begoc1~[A-Za-z0-9._~+/=-]+"#, "egoc1~<token>"),
        (#"("authorizationCode"\s*:\s*")[0-9A-Za-z]{16,64}"#, "$1<code>"),
        // 2026-10-22, Epic Games milestone 2 (BCDEpicStart): a game started signed in has Epic's one-time code, the account's ID and its
        // name on its command line, and a sign-in page may have a code in an address. The runtime masks the first three before they
        // are logged; these rules are the second line (a value is replaced, a mask or placeholder is left as it is).
        (#"(?i)(-AUTH_PASSWORD=)(?![*<])[^\s"'\\]+"#, "$1<code>"),
        (#"(?i)(-epicuserid=)(?![*<])[0-9A-Za-z]{8,64}"#, "$1<id>"),
        (#"(?i)(-epicusername=)(?![*<])(?:\\?"[^"]*?\\?"|[^\s"'\\]+)"#, "$1<name>"),
        (#"(?i)((?:exchangeCode|userCode)=|[?&]code=)(?![*<])[^&\s"'\\]+"#, "$1<code>"),
        // 2026-12-07, RageMC (Triptych, bcd-games PR #78, GPL-3.0-or-later): GitHub tokens, Bearer headers, and common key-value secrets.
        (#"\b(?:gh[opusr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})"#, "<token>"),
        (#"\b(Bearer\s+)(?![<*])[^\s"']+"#, "$1<token>"),
        (#"(?i)((?:access_token|refresh_token|api[_-]?key|password|passwd|cookie)\s*[=:]\s*)(?![*<]|Bearer\b)[^\s"'&;,]+"#, "$1<token>"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    static func scrub(_ line: String) -> String {
        var s = line
        for (re, template) in rules {
            let range = NSRange(s.startIndex..., in: s)
            s = re.stringByReplacingMatches(in: s, range: range, withTemplate: template)
        }
        return s
    }
}
