import Foundation

/// Parses the `Retry-After` header.
///
/// Atlassian documents an ISO 8601 instant such as `2021-05-10T11:00Z` (no seconds) instead of
/// the RFC 9110 forms, so all of these are accepted: delay seconds, ISO 8601 (with or without
/// seconds and fractional seconds) and HTTP-date.
public enum RetryAfter {
    public static func parse(_ header: String?, now: Date) -> Date? {
        guard let value = header?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }

        if let seconds = Int(value), seconds >= 0 {
            return now.addingTimeInterval(TimeInterval(seconds))
        }

        let isoFormats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mmXXXXX",
        ]
        for format in isoFormats {
            if let date = formatter(format).date(from: value) { return date }
        }

        // IMF-fixdate, e.g. "Wed, 21 Oct 2015 07:28:00 GMT".
        return formatter("EEE, dd MMM yyyy HH:mm:ss zzz").date(from: value)
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = format
        return f
    }
}
