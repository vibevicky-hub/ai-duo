import Cocoa

/// When the pets are on screen, so they don't get in the way of a film or a presentation.
enum ShowPolicy: String, CaseIterable {
    /// Hide while a video, slideshow or call is on; pop up only when you're needed.
    case smart
    /// Only when one of them waits for you or has just finished.
    case whenNeeded
    /// Always on.
    case always

    static var current: ShowPolicy {
        get { ShowPolicy(rawValue: UserDefaults.standard.string(forKey: "showPolicy") ?? "") ?? .smart }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "showPolicy") }
    }

    var title: String {
        switch self {
        case .smart: return tr("Завжди, крім відео, презентацій і дзвінків", "Always, except during videos, slides and calls")
        case .whenNeeded: return tr("Лише коли кличуть або щось готово", "Only when you're needed or something's done")
        case .always: return tr("Завжди, навіть під час відео", "Always, even during videos")
        }
    }
}

import IOKit.pwr_mgt

/// "Something is being watched or presented": an app keeps the screen from dimming, which is what
/// video players, browsers playing video, slideshows and video calls do. Full-screen work apps
/// (a full-screen Claude, say) don't, so they don't hide the pets. Keep-awake tools are ignored.
enum FullScreen {
    private static let ignored: Set<String> = [
        "com.if.Amphetamine", "info.marcel-dierkes.KeepingYouAwake", "com.sindresorhus.Lungo",
        "com.apple.caffeinate", "com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex",
    ]

    static func frontAppIsFullScreen() -> Bool { somethingIsPlaying() }

    static func somethingIsPlaying() -> Bool {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
              let byPid = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        for (pid, assertions) in byPid {
            let keepsScreenOn = assertions.contains {
                let type = $0[kIOPMAssertionTypeKey] as? String ?? ""
                return type == kIOPMAssertionTypePreventUserIdleDisplaySleep || type == "NoDisplaySleepAssertion"
            }
            guard keepsScreenOn,
                  let app = NSRunningApplication(processIdentifier: pid.int32Value),   // apps only, not command-line tools
                  let id = app.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier, !ignored.contains(id) else { continue }
            return true
        }
        return false
    }
}
