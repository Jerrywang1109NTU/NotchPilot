import Foundation

/// Compact formatting helpers for the dashboard.
enum Fmt {

    static func tokens(_ n: Int) -> String { tokens(Double(n)) }

    static func tokens(_ n: Double) -> String {
        let a = abs(n)
        switch a {
        case 1_000_000_000...: return trim(n / 1_000_000_000) + "B"
        case 1_000_000...:     return trim(n / 1_000_000) + "M"
        case 1_000...:         return trim(n / 1_000) + "k"
        default:               return String(Int(n.rounded()))
        }
    }

    private static func trim(_ x: Double) -> String {
        if abs(x) >= 100 { return String(Int(x.rounded())) }
        return String(format: "%.1f", x)
    }

    /// fraction in 0...1 → "73%"
    static func pct(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// value already in 0...100 → "73%"
    static func pctRaw(_ p: Double) -> String {
        "\(Int(p.rounded()))%"
    }

    static func usd(_ x: Double) -> String {
        if x >= 100 { return String(format: "$%.0f", x) }
        if x >= 1 { return String(format: "$%.2f", x) }
        return String(format: "$%.3f", x)
    }

    /// "3h 12m" / "12m" / "<1m" / "now"
    static func countdown(to date: Date, now: Date = Date()) -> String {
        let s = Int(date.timeIntervalSince(now))
        if s <= 0 { return "now" }
        let h = s / 3600, m = (s % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "<1m"
    }

    /// "frees in 12m" style remaining within a rolling window
    static func remaining(_ seconds: Double) -> String {
        let s = Int(seconds)
        if s <= 0 { return "now" }
        let h = s / 3600, m = (s % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "<1m"
    }

    static func shortTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    /// Concrete reset/refresh clock time. Same day → "21:30"; next day → "21:30+"; ≥2 days out
    /// (e.g. a weekly window) → "M/d". Returns nil when there is no known reset (proxy weekly, no
    /// Codex session, or an already-passed/rolled-over window) so callers can show a dash.
    static func resetClock(_ date: Date?, now: Date = Date()) -> String? {
        guard let date, date > now else { return nil }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
        let f = DateFormatter()
        switch days {
        case ...0: f.dateFormat = "HH:mm"; return f.string(from: date)
        case 1:    f.dateFormat = "HH:mm"; return f.string(from: date) + "+"
        default:   f.dateFormat = "M/d";   return f.string(from: date)
        }
    }

    /// "m:ss" media time.
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Single-letter weekday for chart axes.
    static func weekdayLetter(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEEE"
        return f.string(from: date)
    }

    /// "HH:mm" if today, else "MM-dd HH:mm".
    static func asOf(_ date: Date, now: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "MM-dd HH:mm"
        return f.string(from: date)
    }

    /// Compact file size: "1.3 MB" / "242 KB" / "8.0 GB".
    static func bytes(_ n: Int64) -> String {
        let x = Double(n)
        if x >= 1_000_000_000 { return String(format: "%.1f GB", x / 1_000_000_000) }
        if x >= 1_000_000 { return String(format: "%.1f MB", x / 1_000_000) }
        if x >= 1_000 { return String(format: "%.0f KB", x / 1_000) }
        return "\(n) B"
    }
}
