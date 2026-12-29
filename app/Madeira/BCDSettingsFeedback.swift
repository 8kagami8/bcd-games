// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Settings › Feedback: problems and ideas go to this repository's GitHub issues.
struct BCDFeedbackSettings: View {
    var body: some View {
        BCDSettingsGroup(title: "GitHub issues") {
            BCDSettingsActionRow(id: BCDSettingsID.control(.feedback, "issue"), title: "Open a GitHub issue",
                                 note: BCDIssueReport.attachNote, symbol: "exclamationmark.bubble") {
                BCDIssueReport.open()
            }
        }
    }
}
