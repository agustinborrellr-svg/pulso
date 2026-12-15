import Foundation

/// Shared date formatters. Creating a `DateFormatter` costs tens of microseconds and screens asked for new ones
/// on every redraw (chart axes, lists): one per format and locale is kept here. They follow the phone's current
/// time zone even after travelling (`autoupdatingCurrent`). Never mutate one you get from here.
enum FormatterCache {
    private static var cache: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    static func date(_ format: String, locale: String? = "es_ES") -> DateFormatter {
        let key = format + "|" + (locale ?? "")
        lock.lock(); defer { lock.unlock() }
        if let f = cache[key] { return f }
        let f = DateFormatter()
        f.locale = locale.map(Locale.init(identifier:)) ?? .autoupdatingCurrent
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
        cache[key] = f
        return f
    }
}
