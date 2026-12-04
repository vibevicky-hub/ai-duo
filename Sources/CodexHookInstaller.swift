import Foundation

/// Adds or removes our hook in ~/.codex/hooks.json, which Codex reads both in the ChatGPT app and
/// in a terminal. The hook tells AI Duo one thing: a conversation has stopped to ask for your
/// permission (the log Codex keeps doesn't say so). Codex runs a new hook only after you have
/// approved it there yourself; AI Duo never approves it for you.
enum CodexHookInstaller {
    enum Problem: LocalizedError {
        case noCodex, unreadable, noScript
        var errorDescription: String? {
            switch self {
            case .noCodex:
                return tr("Codex на цьому Mac ще не запускався. Відкрий застосунок ChatGPT (новий, на основі Codex) або Codex у Терміналі й спробуй ще раз.",
                          "Codex hasn't been used on this Mac yet. Open the ChatGPT app (the new one, built on Codex) or Codex in Terminal, then try again.")
            case .unreadable:
                return tr("Файл ~/.codex/hooks.json не вдалося прочитати, тому AI Duo його не чіпав. Виправ або прибери цей файл і спробуй ще раз.",
                          "~/.codex/hooks.json couldn't be read, so AI Duo left it alone. Fix or remove that file and try again.")
            case .noScript:
                return tr("У програмі бракує скрипта для Codex. Встанови AI Duo заново.", "The script for Codex is missing from the app. Install AI Duo again.")
            }
        }
    }

    static let event = "PermissionRequest"

    /// What Codex runs. Codex remembers your approval for exactly this text and this timeout, so
    /// neither changes from one version of AI Duo to the next (the script itself may).
    static var command: String {
        let path = Paths.codexHookScript.path
        let plain = path.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "/._-".unicodeScalars.contains($0) }
        return plain ? path : "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    private static let timeout = 5

    /// Codex has been used on this Mac (it keeps everything in ~/.codex).
    static var isAvailable: Bool { FileManager.default.fileExists(atPath: Paths.codexHome.path) }

    static var isInstalled: Bool { read().flatMap(place) != nil }

    /// Whether you have approved the hook in Codex (it runs only then). Codex notes an approval in
    /// its config.toml under the hook's place in hooks.json; this only reads that note.
    static var isApproved: Bool { noted.approved }

    /// Whether the hook has been switched off in Codex since (the ChatGPT app has a switch next to
    /// each hook on its Hooks page). Codex doesn't run a hook that is off, approved or not, so the
    /// chef can't show that Codex is waiting. AI Duo only reads this; the switch is yours.
    static var isSwitchedOff: Bool { noted.off }

    private static var noted: (approved: Bool, off: Bool) {
        guard let at = read().flatMap(place),
              let config = try? String(contentsOf: Paths.codexConfig, encoding: .utf8) else { return (false, false) }
        let tail = ":permission_request:\(at.group):\(at.entry)\"]"
        // Codex names the file by its real path (links followed).
        var files = Set([Paths.codexHooks.path, Paths.codexHooks.resolvingSymlinksInPath().path])
        if let real = realpath(Paths.codexHooks.path, nil) {
            files.insert(String(cString: real))
            free(real)
        }
        var inside = false, approved = false, off = false
        for raw in config.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inside = files.contains { line == "[hooks.state.\"" + $0 + tail }
            } else if inside {
                if line.hasPrefix("trusted_hash"), line.contains("sha256:") { approved = true }
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, parts[0] == "enabled" { off = parts[1].hasPrefix("false") }
            }
        }
        return (approved, off)
    }

    static func install() throws {
        guard isAvailable else { throw Problem.noCodex }
        guard var settings = read() else { throw Problem.unreadable }
        try copyScript()
        guard place(in: settings) == nil else { return }
        var hooks: [String: Any] = [:]
        if let existing = settings["hooks"] {
            guard let table = existing as? [String: Any] else { throw Problem.unreadable }
            hooks = table
        }
        var groups: [[String: Any]] = []
        if let existing = hooks[event] {
            guard let list = existing as? [[String: Any]] else { throw Problem.unreadable }
            groups = list
        }
        // Added last: Codex remembers approvals by a hook's place in the file, so the places of
        // your own hooks must not move.
        groups.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]])
        hooks[event] = groups
        settings["hooks"] = hooks
        try write(settings)
    }

    static func uninstall() throws {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: Paths.codexHookScript) }
        guard fm.fileExists(atPath: Paths.codexHooks.path) else { return }
        guard var settings = read() else { throw Problem.unreadable }
        guard var hooks = settings["hooks"] as? [String: Any] else { return }
        var changed = false
        for (name, value) in hooks {
            guard let groups = value as? [[String: Any]], groups.contains(where: holdsOurs) else { continue }
            changed = true
            let kept = groups.compactMap { group -> [String: Any]? in
                guard holdsOurs(group) else { return group }
                let rest = (group["hooks"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
                if rest.isEmpty { return nil }
                var g = group
                g["hooks"] = rest
                return g
            }
            hooks[name] = kept.isEmpty ? nil : kept
        }
        guard changed else { return }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try write(settings)
    }

    /// Puts this version's script where the hook expects it.
    static func copyScript() throws {
        let fm = FileManager.default
        guard let src = Paths.resource("codex-hook.sh"), fm.fileExists(atPath: src.path) else { throw Problem.noScript }
        for dir in [Paths.claudeDir, Paths.codexEvents] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try? fm.removeItem(at: Paths.codexHookScript)
        try fm.copyItem(at: src, to: Paths.codexHookScript)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Paths.codexHookScript.path)
    }

    private static func isOurs(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String ?? "").contains("touchpets/codex-hook.sh")
    }

    private static func holdsOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains(where: isOurs)
    }

    /// Where our hook sits: which group of PermissionRequest, and which entry in that group.
    private static func place(in settings: [String: Any]) -> (group: Int, entry: Int)? {
        guard let groups = (settings["hooks"] as? [String: Any])?[event] as? [Any] else { return nil }
        for (g, group) in groups.enumerated() {
            let list = (group as? [String: Any])?["hooks"] as? [Any] ?? []
            if let e = list.firstIndex(where: { ($0 as? [String: Any]).map(isOurs) ?? false }) { return (g, e) }
        }
        return nil
    }

    /// The file as it is now: empty when there is none yet, nil when it is there but isn't
    /// something that can be changed safely (then it is left alone).
    private static func read() -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: Paths.codexHooks.path) else { return [:] }
        guard let data = try? Data(contentsOf: Paths.codexHooks) else { return nil }
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }) { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// A copy of the file as it was is kept next to it. A file that held nothing but our hook is
    /// simply removed again.
    private static func write(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        let file = Paths.codexHooks
        if settings.isEmpty {
            try fm.removeItem(at: file)
            return
        }
        var mode: Any?
        if fm.fileExists(atPath: file.path) {
            mode = (try? fm.attributesOfItem(atPath: file.path))?[.posixPermissions]
            let backup = file.deletingLastPathComponent().appendingPathComponent("hooks.json.touchpets-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: file, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
        try (data + Data([0x0A])).write(to: file, options: .atomic)
        if let mode { try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path) }
    }
}
