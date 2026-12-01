import Foundation

enum Fmt {
    /// "Now" under 45 s, else "3 min".
    static func eta(_ seconds: Double) -> String {
        seconds < 45 ? "Now" : "\(Int((seconds / 60).rounded())) min"
    }

    static func minutes(_ seconds: Double) -> String {
        "\(max(1, Int((seconds / 60).rounded()))) min"
    }

    /// "350 m" under a kilometre, else "1.2 km".
    static func distance(_ meters: Double) -> String {
        meters < 1000 ? "\(Int((meters / 10).rounded()) * 10) m" : String(format: "%.1f km", meters / 1000)
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f
    }()

    static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }

    /// "7:25 AM": for timetables, where morning and evening times sit side by side. New York time,
    /// since that's the timetable's clock.
    private static let timetableFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a"
        return f
    }()

    static func timetable(_ date: Date) -> String { timetableFormatter.string(from: date) }
}
