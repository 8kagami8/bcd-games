// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit

/// Problems and ideas go to this repository's GitHub issues: BCD opens the new-issue page in the browser.
enum BCDIssueReport {
    /// Where the logs are, for the person who attaches one.
    static let logPlace = BCDDebugRules.logPlace
    /// The words beside a button that opens the page.
    static let attachNote = "Opens GitHub in the browser. Attach the game's log from \(logPlace)."

    static func url(title: String = "", body: String = "") -> URL {
        var page = URLComponents(string: "https://github.com/ssig33/bcd-games/issues/new")!
        let items = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body)].filter { $0.value?.isEmpty == false }
        if !items.isEmpty { page.queryItems = items }
        return page.url!
    }

    @MainActor static func open(title: String = "", body: String = "") {
        UIApplication.shared.open(url(title: title, body: body))
    }
}
