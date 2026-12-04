import Foundation

/// A short diary of what the pets showed and when, for hunting delays:
/// ~/Library/Application Support/TouchPets/timeline.txt
/// Only states and times are written (never a word of any chat).
enum Timeline {
    private static var lines: [String] = []
    private static var dirty = false
    private static var lastWrite = Date.distantPast
    private static var lastTick: Date?
    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()
    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func clock(_ date: Date) -> String { clockFormat.string(from: date) }

    static func note(_ text: String) {
        lines.append(dayFormat.string(from: Date()) + "  " + text)
        if lines.count > 400 { lines.removeFirst(lines.count - 400) }
        dirty = true
    }

    /// Called on every screen refresh (5 times a second). A long silence between two calls means
    /// the app itself was held up (the Mac slept, macOS put the app to rest, something blocked it),
    /// so whatever happened meanwhile is shown late.
    static func tick() {
        let now = Date()
        if let last = lastTick, now.timeIntervalSince(last) > 2 {
            note(String(format: "the app was paused for %.1f s (nothing was checked in that time)", now.timeIntervalSince(last)))
        }
        lastTick = now
        if dirty, now.timeIntervalSince(lastWrite) > 1 {
            dirty = false
            lastWrite = now
            try? (lines.joined(separator: "\n") + "\n").write(
                to: Paths.support.appendingPathComponent("timeline.txt"), atomically: true, encoding: .utf8)
        }
    }
}
