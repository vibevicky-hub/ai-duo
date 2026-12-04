import Cocoa

/// Whether you are at the Mac, so that a "done" (or "needs you") that appears while you are away
/// waits for you. With the AI's own window in front it would otherwise count as seen after a few
/// seconds and be gone by the time you come back.
enum Presence {
    private static var lastInput = Date()                        // your last key, click or pointer move
    private static var resumedAt = Date.distantPast              // when you last came back after a pause
    private static var lastIdle: TimeInterval = 0
    private static var lastTick: Date?
    private static var awayFrom: Date?                           // set while you are away
    private static var absences: [(from: Date, to: Date)] = []   // finished ones, last day only

    /// Called on every screen refresh. "Away" = no key, click or pointer move for a minute, or the
    /// Mac was asleep.
    static func tick(now: Date = Date(), idle measured: TimeInterval? = nil) {
        var idle = measured ?? CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if !idle.isFinite || idle < 0 { idle = 0 }
        // The app itself stood still (the Mac slept): nobody was looking in that time either.
        let slept = lastTick.map { now.timeIntervalSince($0) > 5 } ?? false
        if slept, awayFrom == nil { awayFrom = lastTick }
        lastTick = now
        let input = now.addingTimeInterval(-idle)
        if idle > 60 {
            if awayFrom == nil { awayFrom = input }
        } else if let from = awayFrom {
            let back = max(from, input)
            absences.append((from, back))
            absences.removeAll { now.timeIntervalSince($0.to) > 24 * 3600 }
            if absences.count > 300 { absences.removeFirst(absences.count - 300) }
            awayFrom = nil
            resumedAt = back
            if back.timeIntervalSince(from) >= 300 {
                Timeline.note(String(format: "you were away for %.0f min (answers waited for you)", back.timeIntervalSince(from) / 60))
            }
        } else if idle < lastIdle - 1, lastIdle >= 10 {
            resumedAt = input                                    // back after a short pause
        }
        lastInput = input
        lastIdle = idle
    }

    /// How long you have been looking since something appeared at `since`: nothing until you touch
    /// the Mac after it appeared, and counted from your return if you had paused.
    static func watched(since: Date, _ now: Date = Date()) -> TimeInterval {
        guard awayFrom == nil, lastInput > since else { return 0 }
        return max(0, now.timeIntervalSince(max(since, resumedAt)))
    }

    /// The time you have been at the Mac since `since` (the time you were away isn't counted).
    static func present(since: Date, _ now: Date = Date()) -> TimeInterval {
        var t = now.timeIntervalSince(since)
        for a in absences where a.to > since { t -= a.to.timeIntervalSince(max(a.from, since)) }
        if let from = awayFrom { t -= now.timeIntervalSince(max(from, since)) }
        return max(0, t)
    }
}
