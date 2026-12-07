import Cocoa
import ApplicationServices

/// Follows ChatGPT on this Mac in two ways:
///  1. the log that Codex keeps for every conversation it runs (the new ChatGPT app is built on
///     Codex): a turn started / asks you / the answer is out / finished / was stopped;
///  2. the "Stop" button in the ChatGPT window (needs Accessibility), for conversations that have
///     no log on this Mac: your older ChatGPT chats live on ChatGPT's servers.
/// Only the kind of each log line and the names of buttons are read, never a word of a chat.
final class ChatGPTWatcher {
    static let appIds = ["com.openai.chat", "com.openai.codex"]

    private struct Source {
        var mood: Mood
        var since: Date
        var seen: Date                    // a log: when it last grew; the window: when it was last looked at
        var focused: Bool
        var text: String
        var activity = ""                 // what it's busy with right now (Codex tells us)
        var took: TimeInterval? = nil     // how long the last answer took
        // Codex logs only:
        var thread = ""                   // the conversation's id (the end of the log's name)
        var desktop = false               // run by the ChatGPT app itself (not Codex in a terminal)
        var turnStart: Date? = nil        // when the running (or last) turn began
        var turnOpen = false              // a turn began and has neither finished nor been stopped
        var answered = false              // the final answer of the open turn is already out
        var lockFreeSince: Date? = nil    // since when nothing holds the conversation open
        var noticed = Date()              // when AI Duo itself put it into this mood (a line can be read late)
        var asked = false                 // it asked you something and carries on meanwhile; no answer from you yet
        var failed = false                // the turn ended with an error (a limit, the network), not with an answer
        var dropped = false               // given up on as dead; if it writes again after all, it comes back
        var autoReview = false            // its permission questions go to the app's automatic reviewer, not to you
        // The app window only:
        var away = false                  // the chat being written isn't the one on screen

        var isBusy: Bool { !failed && (mood == .working || mood == .question || mood == .permission) }
        /// Something you are being told about (an answer, an error) that goes away once you've seen it.
        var isNotice: Bool { mood == .done || failed }
    }

    /// How long a conversation that has just finished is shown even while another is still cooking.
    private static let flash: TimeInterval = 10

    private var app: Source?
    private var doingLabel = SteadyLabel()
    private var timer: Timer?
    private var ticks = 0
    private let axQueue = DispatchQueue(label: "touchpets.ax")
    private var scanning = false

    var accessibilityAllowed: Bool { AXIsProcessTrusted() }

    func start() {
        // Four looks a second. A look only asks the size of the few logs being followed, so a new
        // line is noticed within a quarter of a second; folders and the window are checked once a second.
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)          // keeps going while a menu is open
        timer = t
        watchFolder()
        // The moment ChatGPT is closed, its pet goes too (no waiting for the next check).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let quit = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = quit.bundleIdentifier else { return }
            if ChatGPTWatcher.appIds.contains(id) { self?.app = nil; self?.forgetChats() }
        }
    }

    private func tick() {
        ticks += 1
        pollCodex(lookForNew: ticks % 4 == 1)
        readCodexEvents(Date())
        if ticks % 4 == 3 { pollApp() }
    }

    // MARK: - The ChatGPT window

    private var runningApp: NSRunningApplication? {
        Self.appIds.lazy.compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }.first
    }

    private var lastWindowAnswer = Date()         // the last time the window could be read at all
    private var windowNote = ""

    // The chats in the window. The app keeps several chats going at once and you can switch between
    // them while one is being written, so the Stop button going away isn't enough to say "done":
    // the list of chats at the side says which ones are still being written (ChatList). Chats are told
    // apart by a number made from the window title; the title itself isn't kept, nothing is written down.
    private var writingChat: Int?                 // the chat last seen with its Stop button
    private var runningList: ChatList.Marks?      // the chat list as last seen with a chat being written in it
    private var lastRunning = 0                   // chats being written at the last look
    private var awaySince: Date?
    private static let unseenLimit: TimeInterval = 10 * 60

    private func forgetChats() {
        writingChat = nil; runningList = nil; lastRunning = 0; awaySince = nil
    }

    private func pollApp() {
        guard let running = runningApp else { app = nil; forgetChats(); writeDiagnostics("ChatGPT app: not running"); return }
        if app == nil { app = Source(mood: .idle, since: Date(), seen: Date(), focused: false, text: "") }
        let bundle = running.bundleIdentifier ?? "?"
        guard accessibilityAllowed else {
            app?.mood = .idle
            writeDiagnostics("ChatGPT app: running (\(bundle))\nAccessibility: NOT allowed (only conversations with a Codex log are followed)")
            return
        }
        guard !scanning else { return }
        scanning = true
        let pid = running.processIdentifier
        let frontmost = running.isActive
        let wasWriting = app?.mood == .working
        axQueue.async { [weak self] in
            guard self != nil else { return }
            let began = Date()
            var scan = StopButton.scan(pid: pid)
            let took = Date().timeIntervalSince(began)
            if wasWriting, scan.writing == false {
                // "It stopped writing" plays a sound, so make sure: look once more before saying so.
                Thread.sleep(forTimeInterval: 0.3)
                let again = StopButton.scan(pid: pid)
                if again.writing != false { scan = again }
            }
            let marks = ChatList.marks(pid: pid)
            let chat = ChatList.chatOnScreen(pid: pid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanning = false
                self.updateApp(writing: scan.writing, frontmost: frontmost, marks: marks, chat: chat)
                let list = marks.map { "\($0.rows) chats, being written: \($0.running), unread: \($0.unread)" } ?? "not found"
                let onScreen = chat == nil ? "can't tell" : self.writingChat == nil ? "a chat" : chat == self.writingChat ? "the chat last seen writing" : "another chat"
                self.windowNote = "ChatGPT app: running (\(bundle))\nAccessibility: allowed\n\(scan.note)\n"
                    + "Elements seen: \(scan.visited) in \(String(format: "%.2f", took)) s\nWriting: \(scan.writing.map { "\($0)" } ?? "can't tell")\n"
                    + "List of chats: \(list)\nOn screen: \(onScreen)\(self.app?.away == true ? " (the chat being written is out of sight)" : "")\nButtons:\n"
                    + scan.labels.joined(separator: "\n")
                self.writeDiagnostics(self.windowNote)
            }
        }
    }

    /// A conversation Codex is running shows a Stop button too. Its log knows better, so while one
    /// is under way (or changed a moment ago) the window isn't counted a second time.
    private var codexOwnsTheWindow: Bool {
        // (Only a conversation the app itself runs can put a Stop button into its window; a task
        // run in a terminal never does, so it must not hide an ordinary chat's answer.)
        codex.values.contains { $0.desktop && ($0.isBusy || $0.turnOpen) } || Date().timeIntervalSince(lastCodexChange) < 6
    }

    private func updateApp(writing: Bool?, frontmost: Bool, marks: ChatList.Marks?, chat: Int?) {
        let now = Date()
        var s = app ?? Source(mood: .idle, since: now, seen: now, focused: frontmost, text: "")
        s.seen = now
        s.focused = frontmost
        let before = s.mood, wasAway = s.away
        var why = ""
        let running = marks?.running ?? 0
        let newRunning = running > lastRunning             // a chat started being written since the last look
        lastRunning = running
        defer {
            if !s.away { awaySince = nil } else if awaySince == nil { awaySince = now }
            app = s
            if s.mood != before || s.away != wasAway {
                Timeline.note("chatgpt window: \(before) -> \(s.mood)" + (s.away ? ", out of sight" : "") + (why.isEmpty ? "" : " (\(why))"))
            }
        }
        if writing != nil { lastWindowAnswer = now }
        if running > 0 { runningList = marks }

        func startWorking(away: Bool) {
            s = Source(mood: .working, since: now, seen: now, focused: frontmost,
                       text: Texts.next("chatgpt_working", fallback: tr("ChatGPT пише", "ChatGPT is writing")))
            setAway(away)
            clearNotices()                                // a new question: the old answer is seen
        }
        func setAway(_ away: Bool) {
            s.away = away
            s.activity = away ? Words.doing("ChatReplyAway") : ""
        }
        func finish() {
            let started = s.since
            s = Source(mood: .done, since: now, seen: now, focused: frontmost,
                       text: Texts.next("chatgpt_done", fallback: tr("ChatGPT відповів. Твоя черга", "ChatGPT answered. Your turn")))
            s.took = now.timeIntervalSince(started)
            runningList = nil
        }

        if writing == true {
            // The Stop button is on screen: the chat on screen is being written.
            writingChat = chat
            if codexOwnsTheWindow {
                if s.mood == .working { s.mood = .idle; setAway(false) }
            } else if s.mood != .working {
                startWorking(away: false)
            } else if s.away {
                setAway(false); why = "back on screen, still writing"
            }
            return
        }

        guard s.mood == .working else {
            // A chat started being written without its Stop button being seen (sent, then another
            // chat opened at once; or the window is minimized).
            if newRunning && !codexOwnsTheWindow {
                startWorking(away: true); why = "a chat in the list is being written"
            } else if s.mood == .done, (frontmost && Presence.watched(since: s.since, now) > 8) || Presence.present(since: s.since, now) > 15 * 60 {
                s.mood = .idle   // you are looking at it already (or it was long ago)
            }
            return
        }

        // Working, and no Stop button on screen (another chat is open, or it has finished), or no
        // window to look at (minimized, closed).
        // (A conversation whose log has just said "done" was that same answer, whoever started it:
        // it isn't announced a second time.)
        if codexOwnsTheWindow || now.timeIntervalSince(lastCodexDone) < 15 {
            s.mood = .idle; setAway(false); return
        }
        let sameChat = writing == false && chat != nil && chat == writingChat
        if running > 0 {
            // A chat in the list is still being written: whatever is on screen, it isn't done.
            if writing == nil, now.timeIntervalSince(lastWindowAnswer) > Self.unseenLimit {
                s.mood = .idle; setAway(false); why = "window out of sight for 10 min"; return
            }
            if s.away == sameChat { setAway(!sameChat); why = sameChat ? "back on screen, still writing" : "another chat on screen, still writing" }
            return
        }
        // Nothing in the list is being written now.
        let finishedInList = marks != nil && runningList.map { $0.list == marks!.list } == true
        if sameChat || finishedInList {
            finish()                                      // the chat is on screen without its Stop button, or its mark went away
            why = sameChat ? "the Stop button went away" : "its mark in the list of chats went away"
        } else if writing == false && chat == nil && marks == nil {
            finish()                                      // nothing else to go by: as before, the Stop button going away is "done"
        } else if writing == nil {
            // The window can't be read right now (minimized, closed, on another desktop). An answer
            // that was being written is given two minutes; after that nobody knows, so say nothing.
            if now.timeIntervalSince(lastWindowAnswer) > 120 { s.mood = .idle; setAway(false) }
        } else if !s.away {
            setAway(true); why = "another chat on screen, can't tell yet"
        } else if let since = awaySince, now.timeIntervalSince(since) > Self.unseenLimit {
            s.mood = .idle; setAway(false); why = "out of sight for 10 min, nobody knows"
        }
    }

    /// The answers and errors you've been told about are seen now.
    private func clearNotices(except key: String? = nil) {
        for (k, v) in codex where k != key && v.isNotice { codex[k]?.mood = .idle; codex[k]?.failed = false }
    }

    /// What the watcher sees, for troubleshooting: ~/Library/Application Support/TouchPets/chatgpt-debug.txt
    private var lastDiagnostics = Date.distantPast
    private func writeDiagnostics(_ text: String) {
        guard Date().timeIntervalSince(lastDiagnostics) > 3 else { return }
        lastDiagnostics = Date()
        let logs = codex.map { "\($0.key.prefix(36)): \($0.value.mood)" + ($0.value.turnOpen ? " (turn open)" : "") }
            .sorted().joined(separator: "\n")
        let locks = locksStayHeld ? "yes" : "not known yet"
        let hook = !CodexHookInstaller.isInstalled ? "not connected (AI Duo menu, Connections)"
            : !CodexHookInstaller.isApproved ? "connected, but not approved in Codex yet (it doesn't run until then)"
            : CodexHookInstaller.isSwitchedOff ? "connected and approved, but switched off in Codex (it doesn't run until it is switched on again)"
            : "connected and approved; last signal: " + (lastCodexEvent.map { Timeline.clock($0) } ?? "none since AI Duo started")
        try? (text + "\nCodex logs followed: \(codex.count)\n" + logs
              + "\nCan tell a live conversation from a dead one: \(locks)"
              + "\nCodex tells when it waits for your permission: \(hook)\nUpdated: \(Date())\n").write(
            to: Paths.support.appendingPathComponent("chatgpt-debug.txt"), atomically: true, encoding: .utf8)
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: - Codex logs (the ChatGPT app runs Codex and logs every conversation it runs)

    /// One entry per log in ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl.
    private var codex: [String: Source] = [:]
    private var codexOffsets: [String: UInt64] = [:]
    private var tracked: [(key: String, url: URL)] = []
    private var lastCodexChange = Date.distantPast
    private var lastCodexDone = Date.distantPast       // when any followed log last turned "done"
    private let isoFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()

    /// TOUCHPETS_CODEX_DIR lets tests point at a scratch folder instead of the real logs.
    private let codexRoot: URL = ProcessInfo.processInfo.environment["TOUCHPETS_CODEX_DIR"].map { URL(fileURLWithPath: $0) }
        ?? Paths.home.appendingPathComponent(".codex/sessions")

    private static let thinking = { tr("Думає", "Thinking") }
    private static let writing = { tr("Пише відповідь", "Writing the answer") }
    private static let command = { tr("Запускає команду", "Running a command") }
    private static let tool = { tr("Користується інструментом", "Using a tool") }

    /// Older Codex event names -> what to say it's doing.
    private static var oldActivity: [String: String] { [
        "exec_command_begin": command(),
        "patch_apply_begin": tr("Редагує файли", "Editing files"),
        "web_search_begin": tr("Шукає в інтернеті", "Searching the web"),
        "mcp_tool_call_begin": tool(),
        "agent_reasoning": thinking(), "agent_reasoning_delta": thinking(),
        "agent_message": writing(), "agent_message_delta": writing(),
    ] }

    /// What Codex has just finished doing (newer logs note each finished step) -> what to say.
    private static func activity(afterItem item: String) -> String? {
        switch item {
        case "FileChange": return tr("Редагує файли", "Editing files")
        case "WebSearch": return tr("Шукає в інтернеті", "Searching the web")
        case "ImageView", "ImageGeneration": return tr("Працює з картинкою", "Working on a picture")
        case "McpToolCall", "Extension", "DynamicToolCall", "CollabAgentToolCall": return tool()
        case "Reasoning", "CommandExecution", "UserMessage": return thinking()
        default: return nil
        }
    }

    private func pollCodex(lookForNew: Bool) {
        let now = Date()
        if lookForNew { findLogs(now) }
        for (key, url) in tracked {
            var st = stat()
            guard stat(url.path, &st) == 0 else { continue }
            let size = UInt64(max(0, st.st_size))
            if let offset = codexOffsets[key], offset == size { continue }
            let modified = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1e9)
            readCodex(url, size: size, modified: modified)
        }
        if lookForNew { tidyCodex(now) }
    }

    private var lastCodexSweep = Date.distantPast
    private var olderCodexDirs: [URL] = []

    /// Which logs to follow: those written in the last 6 hours. A log lives in the folder of the
    /// day its conversation began. Today's and yesterday's folders are listed every second; every
    /// 20 s all the others are swept too, because a conversation picked up again days later keeps
    /// writing into its old file.
    private func findLogs(_ now: Date) {
        let cal = Calendar.current
        let dirs: [URL] = (0...1).compactMap { back in
            guard let day = cal.date(byAdding: .day, value: -back, to: now) else { return nil }
            let c = cal.dateComponents([.year, .month, .day], from: day)
            return codexRoot.appendingPathComponent(String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0))
        }
        if now.timeIntervalSince(lastCodexSweep) > 20 {
            lastCodexSweep = now
            olderCodexDirs = Self.dayFolders(under: codexRoot).filter { !dirs.contains($0) }
        }
        var files: [(key: String, url: URL)] = []
        var liveDirs: Set<URL> = []
        for dir in dirs + olderCodexDirs {
            let list = (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for url in list where url.pathExtension == "jsonl" && !ignoredCodex.contains(url.lastPathComponent) {
                let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if now.timeIntervalSince(mod) < 6 * 3600 { files.append((url.lastPathComponent, url)); liveDirs.insert(dir) }
            }
        }
        // Older folders only matter while one of their files is being written.
        olderCodexDirs = olderCodexDirs.filter { liveDirs.contains($0) }
        // Plus every log the folder watch saw being written, wherever it lives.
        for (key, url) in changedLogs where !files.contains(where: { $0.key == key }) {
            let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(mod) < 6 * 3600, !ignoredCodex.contains(key) { files.append((key, url)) } else { changedLogs[key] = nil }
        }
        tracked = files
        if folderWatch == nil { watchFolder() }
    }

    // MARK: Being told the moment a log is written

    private var folderWatch: FSEventStreamRef?
    private var changedLogs: [String: URL] = [:]

    /// macOS tells us which file under ~/.codex/sessions was just written. A conversation picked up
    /// again after days or weeks keeps writing into its old file in an old folder, so looking only
    /// at today's folder would notice it late. (The regular looks stay as a safety net.)
    private func watchFolder() {
        guard folderWatch == nil, FileManager.default.fileExists(atPath: codexRoot.path) else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info else { return }
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            Unmanaged<ChatGPTWatcher>.fromOpaque(info).takeUnretainedValue().logsChanged(list)
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, [codexRoot.path] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, flags) else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        if FSEventStreamStart(stream) { folderWatch = stream } else { FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }

    private func logsChanged(_ paths: [String]) {
        var any = false
        for path in paths where path.hasSuffix(".jsonl") {
            let url = URL(fileURLWithPath: path)
            let key = url.lastPathComponent
            guard key.hasPrefix("rollout-"), !ignoredCodex.contains(key) else { continue }
            any = true
            changedLogs[key] = url
            if !tracked.contains(where: { $0.key == key }) { tracked.append((key, url)) }
        }
        if any { pollCodex(lookForNew: false) }
    }

    /// Every sessions/YYYY/MM/DD folder. (A folder's own date doesn't change when a file inside it
    /// grows, so the files themselves are checked by the caller.)
    private static func dayFolders(under root: URL) -> [URL] {
        let fm = FileManager.default
        func subfolders(_ url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        }
        return subfolders(root).flatMap(subfolders).flatMap(subfolders)
    }

    // MARK: Is the conversation still alive?

    /// Codex holds a lock on ~/.codex/thread-writer-locks/<conversation>.lock for as long as some
    /// program has the conversation open. Asking who holds it (without touching it) tells a task
    /// that is still running from one whose app was quit or crashed half-way.
    /// true = held, false = nobody holds it, nil = this Codex keeps no such locks.
    private func lockHeld(_ thread: String) -> Bool? {
        guard !thread.isEmpty else { return nil }
        let dir = codexRoot.deletingLastPathComponent().appendingPathComponent("thread-writer-locks")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        let fd = Darwin.open(dir.appendingPathComponent(thread + ".lock").path, O_RDONLY)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var probe = flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(F_WRLCK), l_whence: Int16(SEEK_SET))
        guard fcntl(fd, F_GETLK, &probe) == 0 else { return nil }
        return probe.l_type != Int16(F_UNLCK)
    }

    /// Seen once: a lock held on a conversation whose log was quiet. That proves this Codex keeps
    /// the lock for as long as the conversation is open (not just while writing a line), so a
    /// free lock really means "nobody is running this any more".
    private var locksStayHeld = false

    private func tidyCodex(_ now: Date) {
        let front = runningApp?.isActive ?? false
        let appRuns = runningApp != nil
        for (k, v) in codex {
            let quiet = now.timeIntervalSince(v.seen)
            // It is waiting for you to answer (silence is normal then).
            let waiting = !v.failed && (v.mood == .question || v.mood == .permission)
            // Long quiet: forgotten, unless it still shows something you haven't seen, or still
            // waits for your answer in a conversation that is provably open.
            if quiet > 6 * 3600, !v.isNotice, !(waiting && lockHeld(v.thread) == true) {
                codex[k] = nil; codexOffsets[k] = nil; continue
            }
            if v.isNotice {
                // Counted from when the pet started showing it, not from when Codex wrote it: a line
                // read late must not be over before it was shown. A task run in a terminal has no
                // ChatGPT window to look at, so its "done" simply fades after two minutes.
                // In the app it waits for you: the time you are away from the Mac doesn't count.
                let over = v.desktop
                    ? (front && Presence.watched(since: v.noticed, now) > 8) || Presence.present(since: v.noticed, now) > 15 * 60
                    : now.timeIntervalSince(v.noticed) > 120
                if over {
                    codex[k]?.mood = .idle; codex[k]?.failed = false          // you've seen it
                    Timeline.note("codex log \(k.dropLast(6).suffix(12)): \(v.failed ? "error" : "done") -> idle (shown long enough)")
                }
            }
            guard v.isBusy || v.turnOpen else {
                if !locksStayHeld, quiet > 10, lockHeld(v.thread) == true { locksStayHeld = true }
                continue
            }
            let held = lockHeld(v.thread)
            if held == true {
                codex[k]?.lockFreeSince = nil
                if quiet > 10 { locksStayHeld = true }
                if quiet > 60 * 60, !waiting { dropTurn(k, why: "silent for an hour") }
                continue
            }
            // Nobody holds the conversation open (and this Codex is known to keep its locks), or it
            // was the ChatGPT app's own conversation and the app is closed: the task is gone.
            let gone = quiet > 3 && ((held == false && locksStayHeld) || (v.desktop && !appRuns))
            if gone {
                let since = v.lockFreeSince ?? now
                codex[k]?.lockFreeSince = since
                if now.timeIntervalSince(since) >= 3 { dropTurn(k, why: "nothing is running it any more") }
            } else {
                codex[k]?.lockFreeSince = nil
                if quiet > 30 * 60 { dropTurn(k, why: "silent for 30 minutes") }
            }
        }
    }

    private func dropTurn(_ key: String, why: String) {
        guard let v = codex[key] else { return }
        if v.isBusy { Timeline.note("codex log \(key.dropLast(6).suffix(12)): \(v.mood) -> idle (\(why))") }
        codex[key]?.turnOpen = false
        codex[key]?.answered = false
        codex[key]?.asked = false
        codex[key]?.lockFreeSince = nil
        codex[key]?.dropped = true                 // if it writes again after all, it comes back
        if v.isBusy {
            let now = Date()
            codex[key]?.mood = .idle; codex[key]?.since = now; codex[key]?.noticed = now
            if v.desktop { lastCodexChange = now }
            forgetShownAnswers(except: key, now)
        }
    }

    /// When a task stops or disappears, an answer from another conversation that was already
    /// announced while this one was cooking must not pop up again as if it had just arrived.
    private func forgetShownAnswers(except key: String, _ now: Date) {
        for (k, v) in codex where k != key && v.mood == .done && now.timeIntervalSince(v.noticed) > Self.flash {
            codex[k]?.mood = .idle
        }
    }

    // MARK: Codex asks for your permission

    /// TOUCHPETS_CODEX_EVENTS lets tests point at a scratch folder.
    private let codexEvents: URL = ProcessInfo.processInfo.environment["TOUCHPETS_CODEX_EVENTS"].map { URL(fileURLWithPath: $0) }
        ?? Paths.codexEvents
    private var lastCodexEvent: Date?
    private var codexParents: [String: String] = [:]      // a helper conversation's id -> the conversation it works for

    /// Codex's log doesn't say when a conversation stops to ask for your permission, but Codex can
    /// run a script at that very moment (see CodexHookInstaller). Ours leaves a small file holding
    /// the conversation's id and nothing else. The wait is over when the log shows that the tool
    /// it was about has answered (or the turn ends).
    private func readCodexEvents(_ now: Date) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: codexEvents.path), !names.isEmpty else { return }
        for name in names.sorted() {
            let url = codexEvents.appendingPathComponent(name)
            let written = min(now, ((try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date) ?? now)
            let age = now.timeIntervalSince(written)
            guard name.hasSuffix(".txt") else {
                if age > 60 { try? fm.removeItem(at: url) }            // something half-written and left behind
                continue
            }
            var id = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            for _ in 0..<4 { if let above = codexParents[id] { id = above } else { break } }
            let key = id.count == 36 ? codex.first { $0.value.thread.lowercased() == id }?.key : nil
            guard let key, var s = codex[key], (s.turnOpen && !s.answered && !s.failed) || s.dropped else {
                // About a conversation that isn't followed (yet): its log may only just have
                // appeared, so the note is kept for a few seconds.
                if age > 5 || id.count != 36 { try? fm.removeItem(at: url) }
                continue
            }
            try? fm.removeItem(at: url)
            lastCodexEvent = now
            if s.dropped {                                             // given up on as dead, but it is asking
                s.dropped = false; s.turnOpen = true; s.answered = false; s.failed = false; s.mood = .working
            }
            // In ChatGPT's "Approve for me" mode Codex runs the script too, but the question goes to
            // the app's automatic reviewer, which answers by itself in a few seconds: you aren't asked.
            if s.autoReview {
                codex[key] = s
                Timeline.note("codex log \(key.dropLast(6).suffix(12)): permission signal ignored (the app's automatic reviewer answers it, not you)")
                continue
            }
            // A question it has put to you meanwhile stays up; asking twice changes nothing.
            guard s.mood == .working else { codex[key] = s; continue }
            s.mood = .permission; s.since = written; s.seen = now; s.noticed = now; s.lockFreeSince = nil
            s.text = Texts.next("chatgpt_wait", fallback: tr("ChatGPT чекає на тебе", "ChatGPT is waiting for you"))
            if s.desktop { lastCodexChange = now }
            codex[key] = s
            Timeline.note("codex log \(key.dropLast(6).suffix(12)): working -> permission (Codex said it is waiting for you), written \(Timeline.clock(written)), noticed "
                + String(format: "%.1f s later", age))
        }
    }

    // MARK: Reading a log

    /// Logs that aren't your own conversations: the app's background helpers (e.g. "guardian_review",
    /// a reviewer it starts by itself) run as child threads and would otherwise flash "done".
    private var ignoredCodex: Set<String> = []

    /// The value of "key":"…" in the first few hundred bytes of a line.
    private static func field(_ key: String, in head: String, after start: String.Index? = nil) -> String? {
        guard let r = head.range(of: "\"\(key)\":\"", range: (start ?? head.startIndex)..<head.endIndex),
              let end = head[r.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(head[r.upperBound..<end])
    }

    /// Who answers this conversation's permission questions, from a "turn_context" line: true when
    /// it is the app's automatic reviewer (ChatGPT's "Approve for me"), false when it is you, nil
    /// when the line doesn't say (older Codex versions: then it is you).
    private static func autoReviewer(_ line: Data.SubSequence) -> Bool? {
        let head = String(decoding: line.prefix(4000), as: UTF8.self)
        guard let who = field("approvals_reviewer", in: head) else { return nil }
        return who != "user"
    }

    /// A line's kind and its payload's kind, read from the start of the line. Lines can be several
    /// megabytes (pictures, tool output), so they are never parsed whole.
    private static func kinds(_ head: String) -> (kind: String, payload: String, payloadAt: String.Index?) {
        let kind = field("type", in: head) ?? ""
        guard let p = head.range(of: "\"payload\":{") else { return (kind, "", nil) }
        return (kind, field("type", in: head, after: p.upperBound) ?? "", p.upperBound)
    }

    private func time(_ head: String) -> Date? {
        guard let t = Self.field("timestamp", in: head) else { return nil }
        return isoFull.date(from: t) ?? isoPlain.date(from: t)
    }

    /// The first line of a log says whose conversation it is. nil = the line isn't fully written yet.
    private static func firstLine(_ h: FileHandle) -> (yours: Bool, desktop: Bool, parent: String?)? {
        try? h.seek(toOffset: 0)
        var head = Data()
        var complete = false
        while head.count < 4_000_000, let chunk = try? h.read(upToCount: 65_536), !chunk.isEmpty {
            head.append(chunk)
            if let nl = head.firstIndex(of: 0x0A) { head = head[head.startIndex..<nl]; complete = true; break }
        }
        guard complete else { return head.count >= 4_000_000 ? (true, false, nil) : nil }
        guard let meta = try? JSONSerialization.jsonObject(with: head) as? [String: Any],
              let payload = meta["payload"] as? [String: Any] else { return (true, false, nil) }
        let desktop = (payload["originator"] as? String ?? "").lowercased().contains("desktop")
        let parent = payload["parent_thread_id"] as? String
        if !(payload["parent_thread_id"] is NSNull), payload["parent_thread_id"] != nil { return (false, desktop, parent) }
        if let source = payload["thread_source"] as? String, source != "user" { return (false, desktop, parent) }
        // Helpers the app starts by itself (reviewers, sub-agents) are marked as such.
        if let source = payload["source"] as? [String: Any], source["subagent"] != nil { return (false, desktop, parent) }
        return (true, desktop, nil)
    }

    /// The last "started / finished / stopped" mark in a log, searching back from the end in chunks
    /// (a long chat's log can be 100 MB, and the start of the current turn may be far back).
    private func lastLifecycle(_ h: FileHandle, size: UInt64) -> (type: String, at: Date, autoReview: Bool?)? {
        let chunk: UInt64 = 1_000_000
        var end = size, carry = Data()
        var reviewer: Bool?
        while end > 0 && size - end < 200_000_000 {
            let from = end > chunk ? end - chunk : 0
            try? h.seek(toOffset: from)
            guard var data = try? h.read(upToCount: Int(end - from)) else { return nil }
            data.append(carry)
            // The first (partial) line belongs to the next chunk back.
            let firstNL = from > 0 ? (data.firstIndex(of: 0x0A) ?? data.endIndex) : data.startIndex
            carry = from > 0 ? data[data.startIndex..<firstNL] : Data()
            for line in data[firstNL...].split(separator: 0x0A).reversed() {
                let head = String(decoding: line.prefix(600), as: UTF8.self)
                let k = Self.kinds(head)
                if k.kind == "turn_context", reviewer == nil { reviewer = Self.autoReviewer(line) }
                guard k.kind == "event_msg", let type = Self.lifecycle[k.payload] else { continue }
                return (type, time(head) ?? .distantPast, reviewer)
            }
            end = from
        }
        return nil
    }

    private static let lifecycle = [
        "task_started": "started", "turn_started": "started",
        "task_complete": "complete", "turn_complete": "complete",
        "turn_aborted": "aborted",
    ]

    private func readCodex(_ url: URL, size: UInt64, modified: Date) {
        let key = url.lastPathComponent
        guard !ignoredCodex.contains(key), let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        let now = Date()
        if codexOffsets[key] == nil {
            // First time we see this log: skip background helpers; work out where your chat stands
            // from its last start / finish, then follow only what's written from now on.
            guard let first = ChatGPTWatcher.firstLine(h) else { return }          // not written yet: next time
            guard first.yours else {
                ignoredCodex.insert(key)
                // A helper of one of your conversations: if it ever asks for permission, that
                // conversation is the one waiting for you.
                if let parent = first.parent { codexParents[String(key.dropLast(6).suffix(36)).lowercased()] = parent.lowercased() }
                return
            }
            var s = Source(mood: .idle, since: modified, seen: modified, focused: false, text: "")
            s.desktop = first.desktop
            s.thread = String(key.dropLast(6).suffix(36))
            if let last = lastLifecycle(h, size: size) {
                s.autoReview = last.autoReview ?? false
                if last.type == "started" {
                    s.turnStart = last.at
                    // Still running? Not if the log has been silent for half an hour, nor if the
                    // ChatGPT app that was running it has been closed or restarted since.
                    var alive = now.timeIntervalSince(modified) < 30 * 60
                    if alive, s.desktop {
                        if let launched = runningApp?.launchDate { alive = launched < last.at.addingTimeInterval(5) }
                        else if runningApp == nil { alive = false }
                    }
                    if alive, locksStayHeld, lockHeld(s.thread) == false { alive = false }
                    if alive {
                        s.mood = .working; s.since = last.at; s.turnOpen = true; s.activity = Self.thinking()
                        s.text = Texts.next("chatgpt_working", fallback: tr("ChatGPT пише", "ChatGPT is writing"))
                    }
                } else if last.type == "complete" && now.timeIntervalSince(last.at) < 120 {
                    s.mood = .done; s.since = last.at
                    s.text = Texts.next("chatgpt_done", fallback: tr("ChatGPT відповів. Твоя черга", "ChatGPT answered. Your turn"))
                }
            }
            codex[key] = s
            codexOffsets[key] = size
            if s.mood != .idle, s.desktop { lastCodexChange = now }
            Timeline.note("codex log \(key.dropLast(6).suffix(12)): first seen as \(s.mood)")
            if s.mood == .working, let began = s.turnStart, now.timeIntervalSince(began) < 30 {
                // A brand-new conversation: you've just asked something, so the earlier answers are seen.
                clearNotices(except: key)
                if app?.mood == .done || (s.desktop && app?.mood == .working) { app?.mood = .idle }
            }
            return
        }
        let start = codexOffsets[key] ?? 0
        if start > size {
            // The file got shorter (rewritten): forget it and read it as new next time.
            codexOffsets[key] = nil; codex[key] = nil
            return
        }
        guard size > start else { return }
        try? h.seek(toOffset: start)
        guard let data = try? h.readToEnd(), let lastNewline = data.lastIndex(of: 0x0A) else { return }
        codexOffsets[key] = start + UInt64(lastNewline - data.startIndex + 1)

        var s = codex[key] ?? Source(mood: .idle, since: modified, seen: modified, focused: false, text: "")
        let before = s.mood, failedBefore = s.failed
        var newTurn = false, stopped = false
        s.seen = now
        for line in data[data.startIndex..<lastNewline].split(separator: 0x0A) {
            let head = String(decoding: line.prefix(600), as: UTF8.self)
            let k = Self.kinds(head)
            let when = time(head) ?? now
            switch k.kind {
            case "turn_context":
                s.autoReview = Self.autoReviewer(line) ?? false
            case "event_msg":
                if let life = Self.lifecycle[k.payload] {
                    switch life {
                    case "started":
                        s.mood = .working; s.since = when; s.turnStart = when; s.turnOpen = true
                        s.answered = false; s.asked = false; s.failed = false; s.dropped = false
                        s.took = nil; s.activity = Self.thinking(); s.lockFreeSince = nil
                        newTurn = true
                    case "complete":
                        // The answer itself already said "done"; this only closes the turn. With no
                        // answer seen, finishing is the "done", unless it finished with an error
                        // (a usage limit, the network): then there is no answer to announce.
                        if !s.answered {
                            if Self.endedWithError(line) {
                                s.mood = .question; s.failed = true; s.took = nil
                            } else {
                                if s.isBusy || s.turnOpen { s.took = positive(when.timeIntervalSince(s.turnStart ?? s.since)) }
                                s.mood = .done; s.failed = false
                            }
                            s.since = when
                        }
                        s.turnOpen = false; s.answered = false; s.asked = false; s.dropped = false
                    default:                            // stopped by you
                        s.mood = .idle; s.since = when; s.turnOpen = false; s.took = nil
                        s.answered = false; s.asked = false; s.failed = false; s.dropped = false
                        stopped = true
                    }
                } else if k.payload == "item_completed" {
                    let type = k.payloadAt.flatMap { at in
                        head.range(of: "\"item\":{", range: at..<head.endIndex).flatMap { Self.field("type", in: head, after: $0.upperBound) }
                    } ?? ""
                    if type == "AgentMessage", s.turnOpen, line.count < 300_000,
                       line.range(of: Self.asyncMark) != nil, line.range(of: Self.questionsMark) != nil {
                        s.asked = true                 // a question for you, shown while it keeps cooking
                    } else if s.mood == .working, let doing = Self.activity(afterItem: type) {
                        s.activity = doing
                    }
                } else if k.payload.contains("approval_request") {
                    s.mood = .permission; s.since = when          // older Codex versions wrote these
                } else if k.payload.contains("request_user_input") || k.payload.contains("elicitation") {
                    s.mood = .question; s.since = when
                } else if (s.mood == .permission || s.mood == .question) && !s.asked && !s.failed
                            && (k.payload.hasSuffix("_begin") || k.payload.hasSuffix("_started")) {
                    s.mood = .working; s.since = s.turnStart ?? s.since       // you answered, it carries on
                }
                if s.mood == .working, let doing = Self.oldActivity[k.payload] { s.activity = doing }
            case "response_item":
                if k.payload.hasSuffix("_call_output") {
                    // Waiting for you is over once the tool it was waiting on answers: back to cooking.
                    if (s.mood == .question || s.mood == .permission), !s.asked, !s.failed {
                        s.mood = .working; s.since = s.turnStart ?? s.since
                    }
                    if s.mood == .working { s.activity = Self.thinking() }
                } else if k.payload.hasSuffix("_call") {
                    revive(&s, when)
                    let name = k.payloadAt.flatMap { Self.field("name", in: head, after: $0) } ?? ""
                    if name.hasPrefix("request_user_input") {
                        // ChatGPT asks you something. One kind waits for your answer; the other
                        // ("async") shows the question and carries on until you answer.
                        if name.hasSuffix("_async") { s.asked = true }
                        else if s.turnOpen { s.mood = .question; s.since = when }
                    } else if s.mood == .working, name != "wait" {
                        if ["exec", "exec_command", "shell", "local_shell", ""].contains(name) {
                            let script = line.prefix(4096)
                            if script.range(of: Self.drawMark) != nil { s.activity = tr("Малює картинку", "Drawing a picture") }
                            else if script.range(of: Self.patchMark) != nil { s.activity = tr("Редагує файли", "Editing files") }
                            else { s.activity = Self.command() }
                        } else {
                            s.activity = Self.tool()
                        }
                    }
                } else if k.payload == "reasoning" {
                    revive(&s, when)
                    if s.mood == .working { s.activity = Self.thinking() }
                } else if k.payload == "message" {
                    // Who wrote it. The role usually sits at the very start, but some lines carry a
                    // long encrypted block before it, so a longer piece is looked through then.
                    var role = k.payloadAt.flatMap { Self.field("role", in: head, after: $0) }
                    if role == nil, line.count > 600 {
                        let wide = String(decoding: line.prefix(16_384), as: UTF8.self)
                        if let p = wide.range(of: "\"payload\":{") { role = Self.field("role", in: wide, after: p.upperBound) }
                    }
                    // The mark of a final answer. Only ChatGPT's own messages carry it, and it can't
                    // occur inside the text of a message (quotes are escaped there).
                    let final = role != "user" && line.range(of: Self.finalPhase, options: .backwards) != nil
                    if role == nil, final { role = "assistant" }
                    if role == "assistant" {
                        // ChatGPT's final answer is out: it's done now, even if the turn is only marked
                        // complete later. Only the "phase" mark is read, not the text.
                        if final {
                            if s.turnOpen, !s.answered, s.isBusy {
                                s.took = positive(when.timeIntervalSince(s.turnStart ?? s.since))
                                s.mood = .done; s.since = when; s.asked = false
                            }
                            if s.turnOpen { s.answered = true }
                        } else {
                            revive(&s, when)
                            if s.mood == .working { s.activity = Self.writing() }
                        }
                    } else if role == "user" {
                        // You wrote something: a question it asked is answered, and a turn that
                        // looked finished goes on with what you added.
                        if s.asked {
                            s.asked = false
                            if s.mood == .question, s.turnOpen, !s.failed { s.mood = .working; s.since = s.turnStart ?? when }
                        }
                        revive(&s, when)
                    }
                }
            default:
                break
            }
            // A question it asked stays up over whatever it does meanwhile, until you answer.
            if s.asked, s.turnOpen, s.mood == .working { s.mood = .question; s.since = when }
        }
        if s.mood != before || s.failed != failedBefore || s.text.isEmpty {
            switch s.mood {
            case .working: s.text = Texts.next("chatgpt_working", fallback: tr("ChatGPT пише", "ChatGPT is writing"))
            case .done: s.text = Texts.next("chatgpt_done", fallback: tr("ChatGPT відповів. Твоя черга", "ChatGPT answered. Your turn"))
            case .permission: s.text = Texts.next("chatgpt_wait", fallback: tr("ChatGPT чекає на тебе", "ChatGPT is waiting for you"))
            case .question:
                s.text = s.failed ? tr("ChatGPT зупинився через помилку", "ChatGPT stopped with an error")
                    : Texts.next("chatgpt_question", fallback: tr("ChatGPT питає", "ChatGPT is asking"))
            default: break
            }
        }
        if s.mood != before || s.failed != failedBefore {
            s.noticed = now
            if s.desktop { lastCodexChange = now }
            if s.mood == .done { lastCodexDone = now }
            Timeline.note("codex log \(key.dropLast(6).suffix(12)): \(before) -> \(s.mood)\(s.failed ? " (ended with an error)" : ""), written \(Timeline.clock(s.since)), noticed "
                + String(format: "%.1f s later", now.timeIntervalSince(s.since)))
        }
        codex[key] = s
        if newTurn {
            // You asked something new, so the earlier answers are seen: an old "done" must not pop
            // up again when this turn ends or is stopped.
            if s.desktop { lastCodexChange = now }
            clearNotices(except: key)
            if app?.mood == .done || (s.desktop && app?.mood == .working) { app?.mood = .idle }
        }
        if stopped { forgetShownAnswers(except: key, now) }
    }

    /// More work after "the final answer" (you added something, or it wasn't the last word), or
    /// after the conversation was given up on as dead: it is cooking again.
    private func revive(_ s: inout Source, _ when: Date) {
        guard (s.turnOpen && s.answered) || s.dropped else { return }
        s.answered = false; s.dropped = false; s.failed = false; s.turnOpen = true
        s.mood = .working; s.since = s.turnStart ?? when; s.took = nil
    }

    /// A turn can finish with an error instead of an answer (a usage limit, a lost connection).
    /// Its closing line is small; only whether it carries an error is read.
    private static func endedWithError(_ line: Data) -> Bool {
        guard line.count < 300_000, let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = obj["payload"] as? [String: Any], let error = payload["error"] else { return false }
        return !(error is NSNull)
    }

    private static let asyncMark = Data("\"delivery\":\"async\"".utf8)
    private static let questionsMark = Data("\"questions\":[".utf8)
    private static let drawMark = Data("image_gen".utf8)
    private static let patchMark = Data("apply_patch".utf8)
    private static let finalPhase = Data("\"phase\":\"final_answer\"".utf8)

    private func positive(_ t: TimeInterval) -> TimeInterval? { t >= 0 && t < 24 * 3600 ? t : nil }

    // MARK: - Status

    /// Everything we know about: Codex conversations and the app window.
    private var allSources: [(String, Source)] {
        var all: [(String, Source)] = []
        // With the ChatGPT app closed only Codex run on its own (in a terminal) counts: the app's
        // own conversations can't be running, and their old answers have nowhere to be read.
        let appOpen = runningApp != nil
        let codexActive = codex.filter { $0.value.mood > .idle && (appOpen || !$0.value.desktop) }
        all += codexActive.map { ("codex:" + $0.key, $0.value) }
        if let app { all.append(("app", app)) }
        return all
    }

    /// Which conversation the pet shows: the one that needs you most. One that has just finished
    /// wins over one still cooking for a few seconds, so its "done" isn't hidden (and silent)
    /// until the last conversation ends.
    private func rank(_ s: Source, _ now: Date) -> Int {
        if s.mood == .done, now.timeIntervalSince(s.noticed) < Self.flash { return Mood.working.rawValue * 2 + 1 }
        return s.mood.rawValue * 2
    }

    private var top: (key: String, source: Source)? {
        let now = Date()
        return allSources.max { (rank($0.1, now), $0.1.since) < (rank($1.1, now), $1.1.since) }.map { (key: $0.0, source: $0.1) }
    }

    /// When the answer the pet is showing started being cooked.
    var runStart: Date? { top.flatMap { $0.source.mood == .working ? $0.source.since : nil } }

    var status: PetStatus {
        guard let top else {
            return PetStatus(mood: .off, text: "", detail: tr("ChatGPT зараз не відкритий", "ChatGPT isn't open right now"), count: 0)
        }
        var detail = Texts.label(.chatgpt) + " · " + (top.key == "app" ? tr("застосунок", "app") : tr("задача Codex", "Codex task"))
        if top.key == "app" && !accessibilityAllowed {
            detail += tr(" · дай дозвіл «Доступність» у меню AI Duo", " · allow Accessibility in the AI Duo menu")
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
            let doing = doingLabel.update(top.source.activity.isEmpty ? Self.writing() : top.source.activity)
            st.sub = doing + " · " + Words.duration(max(0, now.timeIntervalSince(top.source.since)))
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
        clearNotices()
    }

    /// Tap on the ChatGPT pet.
    func open() {
        if let running = runningApp { running.activate(options: [.activateAllWindows]) }
        else if !Apps.activate("com.openai.chat") { Apps.activate("com.openai.codex") }
        if app?.mood == .done { app?.mood = .idle }
        clearNotices()
    }
}
