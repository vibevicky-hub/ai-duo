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
        // Tool calls that began and haven't finished yet (their ids), and which agent made each:
        // the main one ("") or a helper it started.
        var openTools: [String: OpenTool] = [:]
        // Set while Claude waits for you: the tool calls that were open at that moment. Only one of
        // them finishing (or its agent moving on) means you answered; what other helpers do
        // meanwhile must not hide the question.
        var promptTools: Set<String> = []
        var promptAgents: Set<String> = []
        // The turn ended with an error (a usage limit, the service): shown as "needs you" until
        // you have looked, like an answer that is ready.
        var failed = false
        // The app this session reports as its home was seen running. (Inside tmux the home can be
        // a terminal that was closed long ago; such a session must not be taken for a dead one.)
        var hostSeen = false
        // An ordinary chat in the Claude app that was writing when something else came on screen
        // (the Code tab, another chat, a minimized window). It is still counted as writing.
        var away = false
    }

    struct OpenTool { var agent: String; var at: Date }

    /// How long a session that has just finished is shown even while another is still working.
    private static let flash: TimeInterval = 10

    private(set) var sessions: [String: Session] = [:]
    private var timer: Timer?
    private var folderWatch: DispatchSourceFileSystemObject?
    private var doingLabel = SteadyLabel()

    static let appId = "com.anthropic.claudefordesktop"
    /// Ordinary chats in the Claude app are sessions too, one per chat: "app-chat" followed by the
    /// chat's address in the app (kept in memory only, to tell chats apart; never written anywhere).
    private static let chatPrefix = "app-chat"
    /// A chat that is writing while it can't be seen is counted as writing for at most this long:
    /// nothing in the app says when it finishes until it is on screen again.
    private static let unseenLimit: TimeInterval = 10 * 60

    private static func isChat(_ id: String) -> Bool { id.hasPrefix(chatPrefix) }
    /// The Code tab (Claude Code), whose Stop button belongs to sessions that report through hooks.
    private static func isCodePage(_ path: String) -> Bool {
        let first = path.split(separator: "/").first.map(String.init) ?? ""
        return first == "epitaxy" || first == "code"
    }
    /// A page that is one particular chat, as opposed to the "new chat" page or a project page.
    private static func isChatPage(_ path: String) -> Bool { path.hasPrefix("/chat/") }
    /// What is on screen, for the troubleshooting file (no addresses).
    private static func view(_ path: String?) -> String {
        guard let path else { return "can't tell" }
        if isCodePage(path) { return "the Code tab" }
        if isChatPage(path) { return "a chat" }
        if path == "/" || path.hasPrefix("/new") { return "a new chat" }
        return "another page"
    }
    private let axQueue = DispatchQueue(label: "touchpets.ax.claude")
    private var chatScanning = false
    private var lastChatScan = Date.distantPast

    func start() {
        poll()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)          // keeps going while a menu is open
        timer = t
    }

    // MARK: - Events

    private func poll() {
        if folderWatch == nil { watchEvents() }
        readEvents()
        expire()
        pollChat()
    }

    /// A new event file wakes us at once, not at the next half-second tick.
    private func watchEvents() {
        let fd = Darwin.open(Paths.events.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            if !source.data.intersection([.delete, .rename]).isEmpty {
                source.cancel()                     // the folder itself was replaced: watch the new one
                self.folderWatch = nil
            } else {
                self.readEvents()
            }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        folderWatch = source
    }

    private func readEvents() {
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
    }

    // MARK: - Ordinary chats in the Claude app

    /// Claude Code (the Code tab, terminals) reports through hooks, but ordinary chats in the Claude
    /// app don't. For them we look for the Stop button in the app's window (needs Accessibility).
    private func pollChat() {
        guard Date().timeIntervalSince(lastChatScan) >= 1.5 else { return }
        lastChatScan = Date()
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.appId).first else {
            for id in sessions.keys where Self.isChat(id) { sessions[id] = nil }
            return
        }
        guard AXIsProcessTrusted(), !chatScanning else { return }
        chatScanning = true
        let pid = app.processIdentifier
        axQueue.async { [weak self] in
            let began = Date()
            let scan = StopButton.scan(pid: pid)
            let took = Date().timeIntervalSince(began)
            DispatchQueue.main.async {
                guard let self else { return }
                self.chatScanning = false
                if let writing = scan.writing {
                    self.updateChats(writing: writing, page: scan.page)
                } else if scan.noWindow {
                    self.markAway(except: nil)            // nothing can be seen (a minimized or closed window)
                }
                let away = self.sessions.values.filter { Self.isChat($0.id) && $0.away }.count
                self.writeDiagnostics("Claude app: running\nAccessibility: allowed\n\(scan.note)\nOn screen: \(Self.view(scan.page))\n" +
                    "Chats writing out of sight: \(away)\nElements seen: \(scan.visited) in \(String(format: "%.2f", took)) s\n" +
                    "Writing: \(scan.writing.map { "\($0)" } ?? "can't tell")\nButtons:\n" + scan.labels.joined(separator: "\n"))
            }
        }
    }

    /// What the window shows decides which chat the Stop button belongs to. Chats that are not on
    /// screen keep what they were doing: switching to the Code tab or to another chat doesn't
    /// finish an answer that is still being written.
    private func updateChats(writing: Bool, page: String?) {
        guard let page else {
            // The page can't be told (an older app): one chat, as before.
            markAway(except: Self.chatPrefix)
            updateChat(id: Self.chatPrefix, writing: writing, pageKnown: false)
            return
        }
        if Self.isCodePage(page) {
            // The Code tab is on screen. Its Stop button belongs to Claude Code, which reports
            // through hooks, and every chat is out of sight.
            markAway(except: nil)
            return
        }
        let id = Self.chatPrefix + page
        if writing, sessions[id] == nil,
           let begun = sessions.first(where: { Self.isChat($0.key) && $0.key != id && $0.value.mood == .working
                                                && !Self.isChatPage(String($0.key.dropFirst(Self.chatPrefix.count))) })?.key {
            // A chat started on the "new chat" page gets its own address once the answer begins.
            sessions[id] = sessions[begun]
            sessions[id]?.id = id
            sessions[begun] = nil
        }
        markAway(except: id)
        updateChat(id: id, writing: writing, pageKnown: true)
    }

    /// Chats that were writing and can't be seen now are still counted as writing (see `unseenLimit`).
    private func markAway(except id: String?) {
        for (k, s) in sessions where Self.isChat(k) && k != id && s.mood == .working && !s.away {
            sessions[k]?.away = true
            Timeline.note("claude chat: out of sight while writing, still counted as working")
        }
    }

    private func updateChat(id: String, writing: Bool, pageKnown: Bool) {
        let now = Date()
        // Without the page, a Stop button in the Code tab can't be told from a chat's. While a
        // Claude Code session in the app is busy (it reports through hooks), the window doesn't
        // count it a second time.
        let codeBusy = !pageKnown && sessions.values.contains {
            !Self.isChat($0.id) && $0.host == Self.appId && now.timeIntervalSince($0.updated) < 120
                && ($0.mood == .working || $0.mood == .permission || $0.mood == .question)
        }
        var s = sessions[id] ?? Session(id: id)
        s.host = Self.appId
        s.updated = now
        if s.away { Timeline.note("claude chat: back on screen, \(writing ? "still writing" : "finished meanwhile")") }
        s.away = false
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
        sessions[id] = s.mood == .idle ? nil : s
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
            s.promptTools = []; s.promptAgents = []
        case "PostToolUse":
            let call = p["tool_use_id"] as? String
            if let call { s.openTools[call] = nil }
            let waiting = s.mood == .permission || s.mood == .question
            if waiting, let call, !s.promptTools.isEmpty, !s.promptTools.contains(call) {
                // Another helper finished something of its own: Claude is still waiting for you.
                break
            }
            mood = .working
            s.promptTools = []; s.promptAgents = []
            s.toolEndedAt = date           // keep "Запускає команду" a moment longer instead of flicking to "Думає"
        case "PreToolUse":
            let tool = p["tool_name"] as? String ?? ""
            let agent = p["agent_id"] as? String ?? ""
            let call = p["tool_use_id"] as? String
            if let call {
                s.openTools = s.openTools.filter { date.timeIntervalSince($0.value.at) < 3600 }
                s.openTools[call] = OpenTool(agent: agent, at: date)
            }
            if tool == "AskUserQuestion" || tool == "ExitPlanMode" {
                mood = .question
                s.tool = tool; s.toolEndedAt = nil
                s.promptTools = call.map { [$0] } ?? []; s.promptAgents = [agent]
            } else if (s.mood == .permission || s.mood == .question), !s.promptTools.isEmpty, !s.promptAgents.contains(agent) {
                // Another helper started something: the question to you is still open.
                break
            } else {
                // (The agent that was waiting has moved on, so you answered.)
                mood = .working
                s.tool = tool; s.toolEndedAt = nil
                s.promptTools = []; s.promptAgents = []
            }
        case "PermissionRequest":
            mood = .permission
            s.promptTools = Set(s.openTools.keys); s.promptAgents = Set(s.openTools.values.map(\.agent))
        case "Notification":
            let type = p["notification_type"] as? String ?? ""
            let message = (p["message"] as? String ?? "").lowercased()
            if type == "permission_prompt" || message.contains("permission") {
                if s.mood == .question, !s.failed {
                    // A question to you is already open and this is only the reminder about it:
                    // it stays a question, not a permission.
                    break
                }
                if s.mood != .permission {
                    s.promptTools = Set(s.openTools.keys); s.promptAgents = Set(s.openTools.values.map(\.agent))
                }
                mood = .permission
            } else if type == "elicitation_dialog" || type == "elicitation_url_dialog" || type == "agent_needs_input" {
                mood = .question
                s.promptTools = Set(s.openTools.keys); s.promptAgents = Set(s.openTools.values.map(\.agent))
            } else if type == "idle_prompt" || message.contains("waiting for your input") {
                // Claude finished a while ago and is still waiting: keep "done".
                mood = s.mood == .working ? .done : nil
            }
        case "Stop":
            mood = .done
            s.finishedIn = s.workStart.map { date.timeIntervalSince($0) }
            s.workStart = nil
            s.promptTools = []; s.promptAgents = []
        case "SessionEnd":
            let wasBusy = !s.failed && (s.mood == .working || s.mood == .permission || s.mood == .question)
            sessions[id] = nil
            if wasBusy { forgetShownAnswers(except: id, Date()) }
            return
        default:
            break
        }
        if mood == .working && s.workStart == nil { s.workStart = date }
        if let mood {
            if mood != s.mood || s.failed {
                s.mood = mood
                // "Done" is timed from when it was noticed, so one picked up late (the Mac was
                // asleep, the app was held up) is still shown, not dropped as already seen.
                s.since = mood == .done ? max(date, Date()) : date
                s.text = phrase(for: mood)
            }
            s.failed = false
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
        var hostRuns: [String: Bool] = [:]
        for (id, s) in sessions {
            let age = now.timeIntervalSince(s.updated)
            let busy = !s.failed && (s.mood == .working || s.mood == .permission || s.mood == .question)
            let notice = s.mood == .done || s.failed
            let hostUp = s.host.isEmpty || running(s.host, &hostRuns)
            if hostUp && !s.hostSeen { sessions[id]?.hostSeen = true }
            if age > 12 * 3600 {
                sessions[id] = nil
            } else if Self.isChat(id), s.mood == .working, s.away, age > Self.unseenLimit {
                // Out of sight for a long time: nobody knows any more whether it is still writing.
                Timeline.note("claude chat: working -> gone (out of sight for \(Int(Self.unseenLimit / 60)) min)")
                sessions[id] = nil
            } else if notice && !s.host.isEmpty && s.host == front && Presence.watched(since: s.since, now) > 8 {
                Timeline.note("claude session: \(s.failed ? "error" : "done") -> idle (its app is in front, you saw it)")
                sessions[id]?.mood = .idle            // you're already looking at it
                sessions[id]?.failed = false
            } else if notice && Presence.present(since: s.since, now) > 15 * 60 {
                // (The time you are away from the Mac doesn't count: the answer waits for you.)
                Timeline.note("claude session: \(s.failed ? "error" : "done") -> idle (shown long enough)")
                sessions[id]?.mood = .idle
                sessions[id]?.failed = false
            } else if busy, !Self.isChat(id), age > 5, !s.host.isEmpty, s.hostSeen, !hostUp {
                // The app this session lived in (the Claude app, a terminal) has been closed.
                Timeline.note("claude session: \(s.mood) -> gone (its app was closed)")
                sessions[id] = nil
                forgetShownAnswers(except: id, now)
            } else if busy, !Self.isChat(id), age > 3, let end = TurnEnd.at(s.transcript), end.at > s.updated.addingTimeInterval(-1),
                      end.why != .failed || now.timeIntervalSince(end.at) > 20 {
                // (A plain service error is believed only after 20 quiet seconds: Claude Code often
                // carries on by itself after one. A usage limit and your own stop are final.)
                // Claude Code sends no event when a turn ends without an answer; it only notes it
                // in the session's transcript.
                if end.why == .stopped {
                    // Esc or the Stop button: nothing is running and nothing is being asked any more.
                    Timeline.note("claude session: \(s.mood) -> idle (stopped by you)")
                    sessions[id]?.mood = .idle
                } else {
                    // A usage limit or a service error: Claude can't go on until you step in.
                    Timeline.note("claude session: \(s.mood) -> needs you (ended with \(end.why == .limit ? "a usage limit" : "an error"))")
                    sessions[id]?.mood = .question
                    sessions[id]?.failed = true
                    sessions[id]?.text = end.why == .limit
                        ? tr("Claude зупинився: ліміт вичерпано", "Claude stopped: usage limit reached")
                        : tr("Claude зупинився через помилку", "Claude stopped with an error")
                }
                sessions[id]?.since = now
                sessions[id]?.workStart = nil
                sessions[id]?.promptTools = []; sessions[id]?.promptAgents = []
                forgetShownAnswers(except: id, now)
            } else if s.mood == .working && age > 30 * 60 {
                sessions[id]?.mood = .idle            // probably closed without SessionEnd
                forgetShownAnswers(except: id, now)
            }
        }
    }

    private func running(_ bundle: String, _ cache: inout [String: Bool]) -> Bool {
        if let known = cache[bundle] { return known }
        let runs = !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
        cache[bundle] = runs
        return runs
    }

    /// When a session stops or disappears, another session's "done" that was already announced
    /// while this one was working must not pop up again as if it had just happened.
    private func forgetShownAnswers(except id: String, _ now: Date) {
        for (k, v) in sessions where k != id && v.mood == .done && now.timeIntervalSince(v.since) > Self.flash {
            sessions[k]?.mood = .idle
        }
    }

    /// The user switched to an app: "done" sessions living there are now seen.
    func appActivated(_ bundleId: String) {
        for (id, s) in sessions where (s.mood == .done || s.failed) && s.host == bundleId {
            sessions[id]?.mood = .idle
            sessions[id]?.failed = false
        }
    }

    // MARK: - Status

    /// The session the pet shows: the one that needs you most. One that has just finished wins
    /// over one still working for a few seconds, so its "done" isn't hidden (and silent) until the
    /// last session ends.
    private var top: Session? {
        let now = Date()
        func rank(_ s: Session) -> Int {
            if s.mood == .done, now.timeIntervalSince(s.since) < Self.flash { return Mood.working.rawValue * 2 + 1 }
            return s.mood.rawValue * 2
        }
        return sessions.values.max { (rank($0), $0.updated) < (rank($1), $1.updated) }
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
            var sub = doingLabel.update(Words.doing(top.away ? "ChatReplyAway" : toolFresh ? top.tool : ""))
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
        if let top, top.mood == .done || top.failed {
            sessions[top.id]?.mood = .idle
            sessions[top.id]?.failed = false
        }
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

/// How a Claude Code turn ended when no "finished" event came: stopped by you (Esc, the Stop
/// button, "No" to a permission) or cut short by an error (a usage limit, the service).
/// Claude Code sends no event for either; it writes a short line into the session's transcript:
/// a "user" entry whose text is "[Request interrupted by user…]", or an "assistant" entry marked
/// as an error message. Only those marks are looked for; the text of the conversation is not kept.
enum TurnEnd {
    enum Why { case stopped, failed, limit }

    private static var cache: [String: (modified: Date, end: (at: Date, why: Why)?)] = [:]
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// When the last thing in the transcript is such a mark: the time it was written and what it
    /// says. Otherwise nil.
    static func at(_ path: String) -> (at: Date, why: Why)? {
        guard !path.isEmpty else { return nil }
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date ?? .distantPast
        if let hit = cache[path], hit.modified == modified { return hit.end }
        if cache.count > 200 { cache.removeAll() }
        let result = look(path, fallback: modified)
        cache[path] = (modified, result)
        return result
    }

    private static func look(_ path: String, fallback: Date) -> (at: Date, why: Why)? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 65_536 ? size - 65_536 : 0)
        guard let data = try? h.readToEnd() else { return nil }
        // Back from the end to the last thing said by you or by Claude (other lines are bookkeeping).
        for line in data.split(separator: 0x0A).reversed() {
            guard line.count < 20_000 else { return nil }             // a real message, not a short mark
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let type = obj["type"] as? String else { continue }
            guard type == "user" || type == "assistant" else { continue }
            if (obj["isSidechain"] as? Bool) == true { continue }      // a helper's own conversation
            let when = (obj["timestamp"] as? String).flatMap { iso.date(from: $0) } ?? fallback
            if type == "assistant" {
                guard (obj["isApiErrorMessage"] as? Bool) == true else { return nil }
                let limit = (obj["apiError"] as? String) == "usage_limit_reached"
                return (when, limit ? .limit : .failed)
            }
            guard let message = obj["message"] as? [String: Any] else { return nil }
            var text = message["content"] as? String
            if text == nil, let parts = message["content"] as? [[String: Any]], parts.count == 1,
               parts[0]["type"] as? String == "text" { text = parts[0]["text"] as? String }
            guard let text, text.hasPrefix("[Request interrupted by user") else { return nil }
            return (when, .stopped)
        }
        return nil
    }
}
