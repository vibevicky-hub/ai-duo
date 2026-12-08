import Cocoa

/// Only one AI Duo at a time. Two copies can meet after an update: Homebrew keeps each version in
/// its own folder, so the old copy goes on running when the new one is opened. The newest version
/// stays (of two equal ones, the one opened last) and the other one is asked to quit.
enum SingleCopy {
    /// Called first thing at launch. False = a newer AI Duo is already running, so this one quits.
    static func settle() -> Bool {
        let me = NSRunningApplication.current
        guard let id = Bundle.main.bundleIdentifier else { return true }
        let mine = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me.processIdentifier && alive($0.processIdentifier) }
        guard !others.isEmpty else { return true }

        for other in others {
            let theirs = version(of: other)
            let theyWin = Updater.isNewer(theirs, than: mine)
                || (theirs == mine && (other.launchDate ?? .distantPast) > (me.launchDate ?? .distantPast))
            if theyWin {
                Timeline.note("another AI Duo (\(theirs)) is already running: this copy (\(mine)) quits")
                return false
            }
        }
        for other in others {
            Timeline.note("another AI Duo (\(version(of: other))) was running: asked it to quit")
            other.terminate()
        }
        // They get three seconds to quit properly (and take their pets off the Touch Bar); one that
        // is still there after that is stopped.
        let until = Date().addingTimeInterval(3)
        while others.contains(where: { alive($0.processIdentifier) }) && Date() < until {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        for other in others where alive(other.processIdentifier) {
            Timeline.note("the other AI Duo didn't quit in time: stopped it")
            other.forceTerminate()
        }
        return true
    }

    /// The version of a running copy, read from its app folder. A copy whose folder is gone (Homebrew
    /// removes old versions) counts as the oldest.
    private static func version(of app: NSRunningApplication) -> String {
        guard let url = app.bundleURL,
              let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let v = info["CFBundleShortVersionString"] as? String else { return "0" }
        return v
    }

    private static func alive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }
}
