import Foundation

/// Hebrew "time ago" text for lists ("לפני 2 דקות", "אתמול").
enum RelativeTime {
    static func hebrew(_ date: Date, relativeTo now: Date = .now) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "he_IL")
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return clean(formatter.localizedString(for: date, relativeTo: now))
    }

    /// The system's Hebrew singular and dual forms come with the number
    /// repeated in brackets ("לפני שעה (1)", "לפני שעתיים (2)"); drop it.
    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*\(\d+\)$"#, with: "", options: .regularExpression)
    }
}
