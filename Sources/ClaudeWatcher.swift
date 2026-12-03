import Cocoa
import ApplicationServices

/// Follows Claude Code sessions (Claude app and terminals) through the hook script,
/// which drops one JSON file per hook event into ~/.claude/touchpets/events.
final class ClaudeWatcher {
    struct Session {
        var id: String
        var mood: Mood = .idle
        var since = Date()
        var updated = Date()
        var cwd = ""
        var transcript = ""
        var host = ""
        var text = ""
        var tool = ""               // tool Claude is using right now ("" = thinking)
        var toolEndedAt: Date?      // the tool finished; we keep naming it for a few seconds
        var workStart: Date?        // when the current run started
        var finishedIn: TimeInterval?
    }

    private(set) var sessions: [String: Session] = [:]
    private var timer: Timer?
    private var doingLabel = SteadyLabel()

    static let appId = "com.anthropic.claudefordesktop"
    private static let chatId = "app-chat"
    private let axQueue = DispatchQueue(label: "touchpets.ax.claude")
    private var chatScanning = false
    private var lastChatScan = Date.distantPast

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    // MARK: - Events

    private func poll() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = ((try? fm.contentsOfDirectory(at: Paths.events, includingPropertiesForKeys: keys)) ?? [])
            .filter { $0.pathExtension == "json" }
            .map { ($0, (try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 < $1.1 }
        for (url, date) in files {
            defer { try? fm.removeItem(at: url) }
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any] else { continue }
            apply(payload, host: hostBundle(obj), at: date)
        }
        expire()
        pollChat()
    }

    // MARK: - Ordinary chats in the Claude app

    /// Claude Code (the Code tab, terminals) reports through hooks, but ordinary chats in the Claude
    /// app don't. For them we look for the Stop button in the app's window (needs Accessibility).
    private func pollChat() {
        guard Date().timeIntervalSince(lastChatScan) >= 1.5 else { return }
        lastChatScan = Date()
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.appId).first else {
            sessions[Self.chatId] = nil
            return
        }
        guard AXIsProcessTrusted(), !chatScanning else { return }
        chatScanning = true
        let pid = app.processIdentifier
        axQueue.async { [weak self] in
            let scan = StopButton.scan(pid: pid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.chatScanning = false
                if let writing = scan.writing { self.updateChat(writing: writing) }
                self.writeDiagnostics("Claude app: running\nAccessibility: allowed\nElements seen: \(scan.visited)\n" +
                    "Writing: \(scan.writing.map { "\($0)" } ?? "unknown (slow)")\nButtons:\n" + scan.labels.joined(separator: "\n"))
            }
        }
    }

    private func updateChat(writing: Bool) {
        let now = Date()
        // The Code tab shows a Stop button too while Claude Code works. That session already reports
        // through hooks, so the window doesn't count it a second time.
        let codeBusy = sessions.values.contains {
            $0.id != Self.chatId && $0.host == Self.appId && now.timeIntervalSince($0.updated) < 120
                && ($0.mood == .working || $0.mood == .permission || $0.mood == .question)
        }
        var s = sessions[Self.chatId] ?? Session(id: Self.chatId)
        s.host = Self.appId
        s.updated = now
        if writing && !codeBusy {
            if s.mood != .working {
                s.mood = .working; s.since = now; s.workStart = now
                s.tool = "ChatReply"; s.toolEndedAt = nil
                s.text = phrase(for: .working)
            }
        } else if s.mood == .working {
            if codeBusy {
                s.mood = .idle                                 // it was the Code tab after all
            } else {
                s.finishedIn = s.workStart.map { now.timeIntervalSince($0) }
                s.mood = .done; s.since = now
                s.text = phrase(for: .done)
            }
            s.workStart = nil
        }
        // Only a chat that is writing or has just answered shows up; a quiet one isn't a session.
        sessions[Self.chatId] = s.mood == .idle ? nil : s
    }

    /// What the chat watcher sees, for troubleshooting: ~/Library/Application Support/TouchPets/claude-debug.txt
    private var lastDiagnostics = Date.distantPast
    private func writeDiagnostics(_ text: String) {
        guard Date().timeIntervalSince(lastDiagnostics) > 3 else { return }
        lastDiagnostics = Date()
        try? (text + "\nUpdated: \(Date())\n").write(
            to: Paths.support.appendingPathComponent("claude-debug.txt"), atomically: true, encoding: .utf8)
    }

    private func hostBundle(_ obj: [String: Any]) -> String {
        if let h = obj["host"] as? String, !h.isEmpty { return h }
        switch obj["term"] as? String ?? "" {
        case "Apple_Terminal": return "com.apple.Terminal"
        case "iTerm.app": return "com.googlecode.iterm2"
        case "vscode": return "com.microsoft.VSCode"
        case "WarpTerminal": return "dev.warp.Warp-Stable"
        case "ghostty": return "com.mitchellh.ghostty"
        default: return ""
        }
    }

    private func apply(_ p: [String: Any], host: String, at date: Date) {
        guard let id = p["session_id"] as? String else { return }
        let event = p["hook_event_name"] as? String ?? ""
        var s = sessions[id] ?? Session(id: id)
        if let cwd = p["cwd"] as? String { s.cwd = cwd }
        if let t = p["transcript_path"] as? String { s.transcript = t }
        if !host.isEmpty { s.host = host }
        s.updated = date

        var mood: Mood? = nil
        switch event {
        case "SessionStart":
            mood = s.mood == .off ? .idle : nil
        case "UserPromptSubmit":
            mood = .working
            s.tool = ""
            s.workStart = date
        case "PostToolUse":
            mood = .working
            s.toolEndedAt = date           // keep "Запускає команду" a moment longer instead of flicking to "Думає"
        case "PreToolUse":
            let tool = p["tool_name"] as? String ?? ""
            s.tool = tool
            s.toolEndedAt = nil
            mood = (tool == "AskUserQuestion" || tool == "ExitPlanMode") ? .question : .working
        case "PermissionRequest":
            mood = .permission
        case "Notification":
            let type = p["notification_type"] as? String ?? ""
            let message = (p["message"] as? String ?? "").lowercased()
            if type == "permission_prompt" || message.contains("permission") {
                mood = .permission
            } else if type == "elicitation_dialog" {
                mood = .question
            } else if type == "idle_prompt" || message.contains("waiting for your input") {
                // Claude finished a while ago and is still waiting: keep "done".
                mood = s.mood == .working ? .done : nil
            }
        case "Stop":
            mood = .done
            s.finishedIn = s.workStart.map { date.timeIntervalSince($0) }
            s.workStart = nil
        case "SessionEnd":
            sessions[id] = nil
            return
        default:
            break
        }
        if mood == .working && s.workStart == nil { s.workStart = date }
        if let mood, mood != s.mood {
            s.mood = mood
            s.since = date
            s.text = phrase(for: mood)
        }
        sessions[id] = s
    }

    private func phrase(for mood: Mood) -> String {
        switch mood {
        case .permission: return Texts.next("claude_permission", fallback: tr("Claude просить дозволу", "Claude asks for permission"))
        case .question: return Texts.next("claude_question", fallback: tr("Claude має питання", "Claude has a question"))
        case .working: return Texts.next("claude_working", fallback: tr("Claude працює…", "Claude is working…"))
        case .done: return Texts.next("claude_done", fallback: tr("Claude закінчив", "Claude is done"))
        default: return ""
        }
    }

    private func expire() {
        let now = Date()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        for (id, s) in sessions {
            let age = now.timeIntervalSince(s.updated)
            if age > 12 * 3600 {
                sessions[id] = nil
            } else if s.mood == .done && !s.host.isEmpty && s.host == front && now.timeIntervalSince(s.since) > 8 {
                sessions[id]?.mood = .idle            // you're already looking at it
            } else if s.mood == .done && now.timeIntervalSince(s.since) > 15 * 60 {
                sessions[id]?.mood = .idle
            } else if s.mood == .working && age > 30 * 60 {
                sessions[id]?.mood = .idle            // probably closed without SessionEnd
            }
        }
    }

    /// The user switched to an app: "done" sessions living there are now seen.
    func appActivated(_ bundleId: String) {
        for (id, s) in sessions where s.mood == .done && s.host == bundleId {
            sessions[id]?.mood = .idle
        }
    }

    // MARK: - Status

    private var top: Session? {
        sessions.values.max { ($0.mood, $0.updated) < ($1.mood, $1.updated) }
    }

    /// When the task the pet is showing began (kept through permission prompts).
    var runStart: Date? { top?.workStart }

    var status: PetStatus {
        guard let top else {
            // No sessions: show the pet only while the Claude app is open, hide it otherwise
            // (someone who only uses ChatGPT never sees an empty Claude).
            let appOpen = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").isEmpty
            return PetStatus(mood: appOpen ? .idle : .off, text: "",
                             detail: Texts.label(.claude) + tr(": зараз немає відкритих сесій", ": no open sessions right now"), count: 0)
        }
        let count = sessions.values.filter { $0.mood == top.mood }.count
        var st = PetStatus(mood: top.mood, text: top.text, detail: details(top), count: count)
        let now = Date()
        switch top.mood {
        case .working:
            // Like Claude Code's own spinner: a playful verb that changes now and then (every 9 s),
            // running dots, then what it's doing and for how long.
            let verbs = Texts.lines("claude_working")
            if !verbs.isEmpty {
                let seed = abs(top.id.hashValue) % verbs.count
                st.text = verbs[(seed + Int(now.timeIntervalSince1970 / 9) * 7) % verbs.count]   // a new verb every 9 s
            }
            st.dots = Int(now.timeIntervalSince1970 * 2.5) % 4
            let toolFresh = top.toolEndedAt.map { now.timeIntervalSince($0) < 8 } ?? true
            var sub = doingLabel.update(Words.doing(toolFresh ? top.tool : ""))
            if let start = top.workStart { sub += " · " + Words.duration(now.timeIntervalSince(start)) }
            if count > 1 { sub += tr(" · сесій: \(count)", " · sessions: \(count)") }
            st.sub = sub
        case .permission:
            st.sub = Words.wants(top.tool)
        case .done:
            if let t = top.finishedIn, t >= 1 { st.sub = tr("за ", "in ") + Words.duration(t) }
        default:
            break
        }
        return st
    }

    private func details(_ s: Session) -> String {
        var parts = [Texts.label(.claude)]
        if !s.cwd.isEmpty { parts.append(URL(fileURLWithPath: s.cwd).lastPathComponent) }
        if let info = TranscriptInfo.read(s.transcript) {
            parts.append(info.model)
            parts.append(tr("\(info.tokens / 1000)k токенів", "\(info.tokens / 1000)k tokens"))
        }
        parts.append(Apps.name(for: s.host))
        if sessions.count > 1 { parts.append(tr("сесій: \(sessions.count)", "sessions: \(sessions.count)")) }
        return parts.joined(separator: " · ")
    }

    /// Tap on the Claude pet: bring up the app where the most urgent session lives.
    func open() {
        let bundle = top?.host ?? ""
        if bundle.isEmpty || !Apps.activate(bundle) {
            Apps.activate("com.anthropic.claudefordesktop")
        }
        if let top, top.mood == .done { sessions[top.id]?.mood = .idle }
    }
}

/// Model name and context size from the tail of a Claude Code transcript.
enum TranscriptInfo {
    private static var cache: [String: (Date, (model: String, tokens: Int)?)] = [:]

    /// Cached by file date, because the status is asked for several times a second.
    static func read(_ path: String) -> (model: String, tokens: Int)? {
        guard !path.isEmpty else { return nil }
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date ?? .distantPast
        if let hit = cache[path], hit.0 == modified { return hit.1 }
        let result = parse(path)
        cache[path] = (modified, result)
        return result
    }

    private static func parse(_ path: String) -> (model: String, tokens: Int)? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 300_000 ? size - 300_000 : 0)
        guard let data = try? h.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() where line.contains("\"usage\"") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let msg = obj["message"] as? [String: Any],
                  let usage = msg["usage"] as? [String: Any] else { continue }
            let n = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
                .reduce(0) { $0 + ((usage[$1] as? Int) ?? 0) }
            return (prettyModel(msg["model"] as? String ?? ""), n)
        }
        return nil
    }

    /// "claude-opus-5-5" -> "Opus 5.5"
    static func prettyModel(_ id: String) -> String {
        let parts = id.replacingOccurrences(of: "claude-", with: "").split(separator: "-")
        guard let name = parts.first else { return id }
        let version = parts.dropFirst().filter { $0.count <= 2 && Int($0) != nil }.joined(separator: ".")
        return name.capitalized + (version.isEmpty ? "" : " " + version)
    }
}
