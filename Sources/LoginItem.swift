import Cocoa
import ServiceManagement

/// "Запускати разом із Mac". On macOS 13 and later AI Duo joins the system's own list
/// (System Settings → General → Login Items), so it can be seen and switched off there too.
/// Older systems have no such list for apps to join, so a small file in ~/Library/LaunchAgents
/// opens the app at login instead.
enum LoginItem {
    enum Problem: LocalizedError {
        case notInstalled
        var errorDescription: String? {
            tr("Спершу перетягни AI Duo у папку «Програми» і відкрий його звідти. Зараз він запущений просто з образу диска.",
               "First drag AI Duo into Applications and open it from there. Right now it is running straight from the disk image.")
        }
    }

    private static let agent = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/com.touchpets.app.login.plist")

    /// The app's steady address. Homebrew keeps every version in its own folder plus a shortcut to
    /// the newest one; the shortcut is the address that still works after an update.
    private static var home: String {
        let path = Bundle.main.bundlePath
        let steady = path.replacingOccurrences(of: "/Cellar/ai-duo/[^/]+/", with: "/opt/ai-duo/", options: .regularExpression)
        return steady != path && FileManager.default.fileExists(atPath: steady) ? steady : path
    }

    static var isOn: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return FileManager.default.fileExists(atPath: agent.path)
    }

    /// False for a copy opened from the disk image (or one macOS runs from a hidden temporary place
    /// before it is moved to Applications): it would be gone by the next login.
    static var isInstalled: Bool {
        let path = Bundle.main.bundlePath
        return !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/")
    }

    static func set(_ on: Bool) throws {
        if on, !isInstalled { throw Problem.notInstalled }
        if #available(macOS 13.0, *) {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } else if on {
            let job: [String: Any] = ["Label": "com.touchpets.app.login", "ProgramArguments": ["/usr/bin/open", home], "RunAtLoad": true]
            try FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: agent, options: .atomic)
        } else if FileManager.default.fileExists(atPath: agent.path) {
            try FileManager.default.removeItem(at: agent)
        }
    }

    /// Called at launch, so the setting keeps working after the app moves (a Homebrew update puts
    /// every version in a new folder). macOS keeps one entry per app and points it at the app's new
    /// place by itself once the old copy is gone and the app asks about its entry; on older systems
    /// the file is written again with the current address.
    static func refresh() {
        if #available(macOS 13.0, *) { _ = SMAppService.mainApp.status } else if isOn { try? set(true) }
    }
}
