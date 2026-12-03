import Cocoa
import ApplicationServices

/// Follows the ChatGPT Mac app: its Codex task logs (started / asks you / finished) and, if allowed,
/// its "Stop" button through Accessibility for ordinary chats.
final class ChatGPTWatcher {
    static let appIds = ["com.openai.chat", "com.openai.codex"]

    private struct Source {
        var mood: Mood
        var since: Date
        var seen: Date
        var focused: Bool
        var text: String
        var activity = ""                 // what it's busy with right now (Codex tells us)
        var took: TimeInterval? = nil     // how long the last answer took
    }

    private var app: Source?
    private var doingLabel = SteadyLabel()
    private var timer: Timer?
    private let axQueue = DispatchQueue(label: "touchpets.ax")
    private var scanning = false
    private var enabledManualAX: Set<pid_t> = []

    var accessibilityAllowed: Bool { AXIsProcessTrusted() }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        // The moment ChatGPT is closed, its pet goes too (no waiting for the next check).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let quit = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = quit.bundleIdentifier else { return }
            if ChatGPTWatcher.appIds.contains(id) { self?.app = nil }
        }
    }

    // MARK: - Mac app

    private var runningApp: NSRunningApplication? {
        Self.appIds.lazy.compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }.first
    }

    private func poll() {
        pollCodex()
        guard let running = runningApp else { app = nil; writeDiagnostics("ChatGPT app: not running"); return }
        guard accessibilityAllowed else {
            if app == nil { app = Source(mood: .idle, since: Date(), seen: Date(), focused: false, text: "") }
            writeDiagnostics("ChatGPT app: running (\(running.bundleIdentifier ?? "?"))\nAccessibility: NOT allowed")
            return
        }
        guard !scanning else { return }
        scanning = true
        let pid = running.processIdentifier
        let frontmost = running.isActive
        let bundle = running.bundleIdentifier ?? "?"
        axQueue.async { [weak self] in
            guard let scan = self?.isWriting(pid: pid) else { return }
            DispatchQueue.main.async {
                self?.scanning = false
                self?.updateApp(writing: scan.writing, frontmost: frontmost)
                self?.writeDiagnostics("ChatGPT app: running (\(bundle))\nAccessibility: allowed\n" +
                    "Elements seen: \(scan.visited)\nWriting: \(scan.writing)\nButtons:\n" + scan.labels.joined(separator: "\n"))
            }
        }
    }

    private func updateApp(writing: Bool, frontmost: Bool) {
        let now = Date()
        var s = app ?? Source(mood: .idle, since: now, seen: now, focused: frontmost, text: "")
        s.seen = now
        s.focused = frontmost
        if writing, s.mood != .working {
            s = Source(mood: .working, since: now, seen: now, focused: frontmost,
                       text: Texts.next("chatgpt_working", fallback: tr("ChatGPT пише", "ChatGPT is writing")))
        } else if !writing, s.mood == .working {
            let started = s.since
            s = Source(mood: .done, since: now, seen: now, focused: frontmost,
                       text: Texts.next("chatgpt_done", fallback: tr("ChatGPT відповів. Твоя черга", "ChatGPT answered. Your turn")))
            s.took = now.timeIntervalSince(started)
        } else if s.mood == .done, frontmost, now.timeIntervalSince(s.since) > 8 {
            s.mood = .idle   // you are looking at it already
        }
        app = s
    }

    /// Walks the app's windows looking for a "Stop" button (shown while an answer is being written).
    private func isWriting(pid: pid_t) -> (writing: Bool, visited: Int, labels: [String]) {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.5)
        if !enabledManualAX.contains(pid) {
            // Electron-based apps only expose their UI after this.
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            enabledManualAX.insert(pid)
        }
        var queue: [AXUIElement] = [root]
        var budget = 4000
        var labels: [String] = []
        while !queue.isEmpty && budget > 0 {
            let el = queue.removeFirst()
            budget -= 1
            if string(el, kAXRoleAttribute) == kAXButtonRole {
                let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXIdentifierAttribute]
                    .compactMap { string(el, $0) }.joined(separator: " ").lowercased()
                if labels.count < 60 && !label.isEmpty && !labels.contains(label) { labels.append(label) }
                if label.contains("stop") || label.contains("зупин") || label.contains("останов") {
                    // Ignore voice / dictation buttons.
                    if !label.contains("record") && !label.contains("voice") && !label.contains("dictat") {
                        return (true, 4000 - budget, labels)
                    }
                }
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                queue.append(contentsOf: list)
            }
        }
        return (false, 4000 - budget, labels)
    }

    /// What the watcher sees, for troubleshooting: ~/Library/Application Support/TouchPets/chatgpt-debug.txt
    private var lastDiagnostics = Date.distantPast
    private func writeDiagnostics(_ text: String) {
        guard Date().timeIntervalSince(lastDiagnostics) > 3 else { return }
        lastDiagnostics = Date()
        try? (text + "\nUpdated: \(Date())\n").write(
            to: Paths.support.appendingPathComponent("chatgpt-debug.txt"), atomically: true, encoding: .utf8)
    }

    private func string(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: - Codex tasks (the ChatGPT app runs Codex and logs every task)

    /// One entry per Codex session log in ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl.
    /// Only event names are read (task started / complete / approval), never the conversation.
    private var codex: [String: Source] = [:]
    private var codexOffsets: [String: UInt64] = [:]
    private let isoFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    /// Codex event -> what to say it's doing.
    private static var codexActivity: [String: String] { [
        "exec_command_begin": tr("Запускає команду", "Running a command"),
        "patch_apply_begin": tr("Редагує файли", "Editing files"),
        "web_search_begin": tr("Шукає в інтернеті", "Searching the web"),
        "mcp_tool_call_begin": tr("Користується інструментом", "Using a tool"),
        "agent_reasoning": tr("Думає", "Thinking"), "agent_reasoning_delta": tr("Думає", "Thinking"),
        "agent_message": tr("Пише відповідь", "Writing the answer"), "agent_message_delta": tr("Пише відповідь", "Writing the answer"),
    ] }

    private func pollCodex() {
        // TOUCHPETS_CODEX_DIR lets tests point at a scratch folder instead of the real logs.
        let root = ProcessInfo.processInfo.environment["TOUCHPETS_CODEX_DIR"].map { URL(fileURLWithPath: $0) }
            ?? Paths.home.appendingPathComponent(".codex/sessions")
        let cal = Calendar.current
        let now = Date()
        for back in 0...1 {
            guard let day = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: day)
            let dir = root.appendingPathComponent(String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0))
            let files = (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for url in files where url.pathExtension == "jsonl" {
                let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                guard now.timeIntervalSince(mod) < 6 * 3600 else { continue }
                readCodex(url, modified: mod)
            }
        }
        let front = runningApp?.isActive ?? false
        for (k, v) in codex {
            if v.mood == .working && now.timeIntervalSince(v.seen) > 30 * 60 { codex[k]?.mood = .idle }
            else if v.mood == .done && (now.timeIntervalSince(v.since) > 15 * 60 || (front && now.timeIntervalSince(v.since) > 8)) {
                codex[k]?.mood = .idle            // you've seen it
            }
            if now.timeIntervalSince(v.seen) > 12 * 3600 { codex[k] = nil; codexOffsets[k] = nil }
        }
    }

    /// Logs that aren't your own conversations: the app's background helpers (e.g. "guardian_review",
    /// a reviewer it starts by itself) run as child threads and would otherwise flash "done".
    private var ignoredCodex: Set<String> = []

    /// Reads the first line (session_meta) and tells whether this log is one of your own chats.
    private static func isYourConversation(_ h: FileHandle) -> Bool {
        try? h.seek(toOffset: 0)
        var head = Data()
        while head.count < 2_000_000, let chunk = try? h.read(upToCount: 65_536), !chunk.isEmpty {
            head.append(chunk)
            if let nl = head.firstIndex(of: 0x0A) { head = head[head.startIndex..<nl]; break }
        }
        guard let meta = try? JSONSerialization.jsonObject(with: head) as? [String: Any],
              let payload = meta["payload"] as? [String: Any] else { return true }
        if payload["parent_thread_id"] != nil { return false }
        if let source = payload["thread_source"] as? String, source != "user" { return false }
        return true
    }

    /// The last "started / finished / aborted" event in a log, searching back from the end in chunks
    /// (a long chat's log can be tens of MB, and the start of the current task may be far back).
    private func lastLifecycle(_ h: FileHandle, size: UInt64) -> (type: String, at: Date)? {
        let chunk: UInt64 = 1_000_000
        var end = size, carry = Data()
        while end > 0 && size - end < 200_000_000 {
            let from = end > chunk ? end - chunk : 0
            try? h.seek(toOffset: from)
            guard var data = try? h.read(upToCount: Int(end - from)) else { return nil }
            data.append(carry)
            // The first (partial) line belongs to the next chunk back.
            let firstNL = from > 0 ? (data.firstIndex(of: 0x0A) ?? data.endIndex) : data.startIndex
            carry = from > 0 ? data[data.startIndex..<firstNL] : Data()
            for line in data[firstNL...].split(separator: 0x0A).reversed() {
                let head = String(decoding: line.prefix(300), as: UTF8.self)
                guard head.contains("event_msg"),
                      head.contains("task_started") || head.contains("task_complete") || head.contains("turn_aborted"),
                      let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      let type = (obj["payload"] as? [String: Any])?["type"] as? String,
                      ["task_started", "task_complete", "turn_aborted"].contains(type) else { continue }
                let at = (obj["timestamp"] as? String).flatMap { isoFull.date(from: $0) } ?? Date.distantPast
                return (type, at)
            }
            end = from
        }
        return nil
    }

    private func readCodex(_ url: URL, modified: Date) {
        let key = url.lastPathComponent
        guard !ignoredCodex.contains(key), let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        if codexOffsets[key] == nil {
            // First time we see this log: skip background helpers; work out where your chat stands
            // from its last start/finish, then follow only what's written from now on.
            guard ChatGPTWatcher.isYourConversation(h) else { ignoredCodex.insert(key); return }
            var s = Source(mood: .idle, since: modified, seen: modified, focused: false, text: "")
            if let last = lastLifecycle(h, size: size) {
                let age = Date().timeIntervalSince(last.at)
                if last.type == "task_started" && Date().timeIntervalSince(modified) < 30 * 60 {
                    s.mood = .working; s.since = last.at; s.activity = tr("Думає", "Thinking")
                    s.text = Texts.next("chatgpt_working", fallback: tr("ChatGPT пише", "ChatGPT is writing"))
                } else if last.type == "task_complete" && age < 120 {
                    s.mood = .done; s.since = last.at
                    s.text = Texts.next("chatgpt_done", fallback: tr("ChatGPT відповів. Твоя черга", "ChatGPT answered. Your turn"))
                }
            }
            codex[key] = s
            codexOffsets[key] = size
            return
        }
        var start = codexOffsets[key] ?? 0
        if start > size { start = 0 }
        guard size > start else { return }
        try? h.seek(toOffset: start)
        guard let data = try? h.readToEnd(), let lastNewline = data.lastIndex(of: 0x0A) else { return }
        codexOffsets[key] = start + UInt64(lastNewline - data.startIndex + 1)

        var s = codex[key] ?? Source(mood: .idle, since: modified, seen: modified, focused: false, text: "")
        let before = s.mood
        for line in data[data.startIndex..<lastNewline].split(separator: 0x0A) {
            // Cheap check before parsing: event lines, plus tool calls/answers (to spot a question to you).
            let head = String(decoding: line.prefix(200), as: UTF8.self)
            let isAnswer = head.contains("\"response_item\"") && head.contains("_call_output\"")
            let isCall = head.contains("\"response_item\"") && !isAnswer
                && (head.contains("\"custom_tool_call\"") || head.contains("\"function_call\""))
            if isAnswer {
                // Waiting for you is over once a tool's answer arrives: back to cooking.
                if s.mood == .question || s.mood == .permission { s.mood = .working }
                continue
            }
            guard head.contains("event_msg") || isCall,
                  let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  let type = payload["type"] as? String else { continue }
            let when = (obj["timestamp"] as? String).flatMap { isoFull.date(from: $0) } ?? Date()
            s.seen = when
            if isCall {
                // ChatGPT asks you something (its "ask the user" tool), directly or from a script.
                let name = payload["name"] as? String ?? ""
                let input = (payload["input"] as? String ?? "") + (payload["arguments"] as? String ?? "")
                if name == "request_user_input" || input.contains("request_user_input") {
                    s.mood = .question; s.since = when
                }
                continue
            }
            switch type {
            case "task_started":
                s.mood = .working; s.since = when; s.activity = tr("Думає", "Thinking")
            case "task_complete":
                if s.mood == .working || s.mood == .permission || s.mood == .question {
                    s.took = when.timeIntervalSince(s.since)
                }
                s.mood = .done; s.since = when
            case "turn_aborted":
                s.mood = .idle; s.since = when
            case _ where type.contains("approval_request"):
                s.mood = .permission; s.since = when
            case _ where type.contains("request_user_input") || type.contains("elicitation"):
                s.mood = .question; s.since = when
            case _ where (s.mood == .permission || s.mood == .question)
                         && (type.hasSuffix("_begin") || type.hasSuffix("_started")):
                s.mood = .working                  // you answered, it carries on
            default:
                break
            }
            if let doing = ChatGPTWatcher.codexActivity[type] { s.activity = doing }
        }
        if s.mood != before || s.text.isEmpty {
            switch s.mood {
            case .working: s.text = Texts.next("chatgpt_working", fallback: tr("ChatGPT пише", "ChatGPT is writing"))
            case .done: s.text = Texts.next("chatgpt_done", fallback: tr("ChatGPT відповів. Твоя черга", "ChatGPT answered. Your turn"))
            case .permission: s.text = Texts.next("chatgpt_wait", fallback: tr("ChatGPT чекає на тебе", "ChatGPT is waiting for you"))
            case .question: s.text = Texts.next("chatgpt_question", fallback: tr("ChatGPT питає", "ChatGPT is asking"))
            default: break
            }
        }
        codex[key] = s
    }

    // MARK: - Status

    /// Everything we know about: Codex tasks and the app window.
    /// The window guess is skipped while a Codex task already tells us the same thing more precisely.
    private var allSources: [(String, Source)] {
        var all: [(String, Source)] = []
        // Codex tasks count while the ChatGPT app is open; with the app closed only a task that is
        // running right now (Codex on its own in a terminal) keeps the pet around.
        let appOpen = runningApp != nil
        let codexActive = codex.filter {
            $0.value.mood > .idle && (appOpen || ($0.value.mood == .working && Date().timeIntervalSince($0.value.seen) < 120))
        }
        all += codexActive.map { ("codex:" + $0.key, $0.value) }
        if let app, codexActive.isEmpty || app.mood <= .idle { all.append(("app", app)) }
        return all
    }

    private var top: (key: String, source: Source)? {
        allSources.max { ($0.1.mood, $0.1.since) < ($1.1.mood, $1.1.since) }.map { (key: $0.0, source: $0.1) }
    }

    /// When the answer the pet is showing started being cooked.
    var runStart: Date? { top.flatMap { $0.source.mood == .working ? $0.source.since : nil } }

    var status: PetStatus {
        guard let top else {
            return PetStatus(mood: .off, text: "", detail: tr("ChatGPT зараз не відкритий", "ChatGPT isn't open right now"), count: 0)
        }
        var detail = Texts.label(.chatgpt) + " · " + (top.key == "app" ? tr("застосунок", "app") : tr("задача Codex", "Codex task"))
        if top.key == "app" && !accessibilityAllowed {
            detail += tr(" · дай дозвіл «Універсальний доступ» у меню AI Duo", " · allow Accessibility in the AI Duo menu")
        } else if top.source.mood == .done || top.source.mood == .idle {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            detail += tr(" · остання зміна о ", " · last change at ") + f.string(from: top.source.since)
        }
        let all = allSources.map(\.1.mood)
        let count = all.filter { $0 == top.source.mood }.count
        var st = PetStatus(mood: top.source.mood, text: top.source.text, detail: detail, count: count)
        let now = Date()
        switch top.source.mood {
        case .working:
            // Same as Claude: a playful (cooking) verb that changes every few seconds, running dots,
            // then what it's doing and for how long.
            let verbs = Texts.lines("chatgpt_working")
            if !verbs.isEmpty {
                let seed = abs(top.key.hashValue) % verbs.count
                st.text = verbs[(seed + Int(now.timeIntervalSince1970 / 9) * 5) % verbs.count]   // a new verb every 9 s
            }
            st.dots = Int(now.timeIntervalSince1970 * 2.5) % 4
            let doing = doingLabel.update(top.source.activity.isEmpty ? tr("Пише відповідь", "Writing the answer") : top.source.activity)
            st.sub = doing + " · " + Words.duration(now.timeIntervalSince(top.source.since))
        case .done:
            if let t = top.source.took, t >= 1 { st.sub = tr("за ", "in ") + Words.duration(t) }
        default:
            break
        }
        return st
    }

    func appActivated(_ bundleId: String) {
        guard Self.appIds.contains(bundleId) else { return }
        if app?.mood == .done { app?.mood = .idle }
        for (k, v) in codex where v.mood == .done { codex[k]?.mood = .idle }
    }

    /// Tap on the ChatGPT pet.
    func open() {
        if let running = runningApp { running.activate(options: [.activateAllWindows]) }
        else if !Apps.activate("com.openai.chat") { Apps.activate("com.openai.codex") }
        if app?.mood == .done { app?.mood = .idle }
        for (k, v) in codex where v.mood == .done { codex[k]?.mood = .idle }
    }
}
