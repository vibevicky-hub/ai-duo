import Foundation

/// Adds or removes our hook in ~/.claude/settings.json (used by Claude Code in the
/// Claude app and in every terminal). A backup is written before each change.
enum HookInstaller {
    static let command = "sh \"$HOME/.claude/touchpets/hook.sh\""
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                         "Notification", "Stop", "SessionEnd"]

    static var isInstalled: Bool {
        guard let hooks = readSettings()["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { contains(hooks[$0]) }
    }

    static func install() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Paths.events, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let src = Paths.resource("hook.sh") {
            try? fm.removeItem(at: Paths.hookScript)
            try fm.copyItem(at: src, to: Paths.hookScript)
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Paths.hookScript.path)
        }
        var settings = readSettings()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events where !contains(hooks[event]) {
            var groups = hooks[event] as? [[String: Any]] ?? []
            var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if event == "PreToolUse" || event == "PostToolUse" { group["matcher"] = "*" }
            groups.append(group)
            hooks[event] = groups
        }
        settings["hooks"] = hooks
        try write(settings)
    }

    static func uninstall() throws {
        var settings = readSettings()
        guard var hooks = settings["hooks"] as? [String: Any] else { return }
        for (event, value) in hooks {
            guard var groups = value as? [[String: Any]] else { continue }
            groups = groups.compactMap { group in
                var g = group
                let list = (g["hooks"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
                if list.isEmpty { return nil }
                g["hooks"] = list
                return g
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try write(settings)
    }

    private static func isOurs(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String ?? "").contains("touchpets/hook.sh")
    }

    private static func contains(_ value: Any?) -> Bool {
        guard let groups = value as? [[String: Any]] else { return false }
        return groups.contains { ($0["hooks"] as? [[String: Any]] ?? []).contains(where: isOurs) }
    }

    private static func readSettings() -> [String: Any] {
        guard let data = try? Data(contentsOf: Paths.claudeSettings),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    private static func write(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: Paths.claudeSettings.path) {
            let backup = Paths.claudeSettings.deletingLastPathComponent().appendingPathComponent("settings.json.touchpets-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: Paths.claudeSettings, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .withoutEscapingSlashes])
        try data.write(to: Paths.claudeSettings, options: .atomic)
    }
}
