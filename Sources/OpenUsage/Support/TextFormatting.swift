import Foundation

/// Compact relative age ("just now", "32m ago", "3h ago", "2d ago"), shared by the Fleet cards and the
/// iCloud Sync settings row so the phrasing is defined once. Sub-unit ages floor to at least 1 so a
/// value that just crossed a boundary never reads "0m ago".
enum RelativeAge {
    static func string(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        if seconds < 3_600 { return "\(max(1, Int(seconds / 60)))m ago" }
        if seconds < 86_400 { return "\(max(1, Int(seconds / 3_600)))h ago" }
        return "\(max(1, Int(seconds / 86_400)))d ago"
    }
}

/// "1 machine" / "2 machines" - count plus a naively pluralized noun (append "s" unless the count is
/// one). Good enough for the Fleet copy nouns (machine, project, session).
func pluralize(_ count: Int, _ noun: String) -> String {
    "\(count) \(noun)\(count == 1 ? "" : "s")"
}
