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
        var lastSeenWriting = Date.distantPast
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
    /// nothing in the app says when it finishes until it is on screen again (the app takes a chat
    /// that isn't shown out of the window). A minute was too short: long answers kept going after
    /// the pet had stopped. Almost every answer is written within five.
    private static let unseenLimit: TimeInterval = 5 * 60
    /// A chat starts counting as writing once its Stop button has been seen for this long: while
    /// switching chats the window can show a Stop button for a moment that isn't the chat's.
    static var startConfirm: TimeInterval = 1.5
    private var firstSeenWriting: [String: Date] = [:]
    /// Chats that went out of sight while writing and were no longer counted after `unseenLimit`:
    /// once one is on screen again and has finished, it is shown as done. (Addresses in memory only.)
    private var quietChats: [String: Date] = [:]

    private static func isChat(_ id: String) -> Bool { id.hasPrefix(chatPrefix) }
    /// Work in the Claude app that doesn't report through hooks and isn't an ordinary chat: a
    /// project coordinator and its threads (they run in the background, mostly in the cloud). It is
    /// seen only in the window: the Stop button on the Code tab, or the moving marks of threads on
    /// the coordinator's own page.
    private static let cloudId = "app-cloud"
    private var lastSignsLook = Date.distantPast
    private var cloudSeen = 0, cloudQuiet = 0          // looks in a row that saw / didn't see it running
    private var scanTrace: [String] = []               // each change in what the window shows, for the troubleshooting file
    private var lastTraceKey = ""
    private var listMarks: [String] = []               // what the side list's rows said, for the troubleshooting file
    private var lastListLook = Date.distantPast
    /// What each chat's row in the side list said last (by page), and the words seen on the row of
    /// the chat on screen while it was writing ("Running" in the app's language).
    private(set) var rowWords: [String: String] = [:]
    var runningWords: Set<String> = ["running", "виконується", "працює", "генерується"]
    private var rowWhileWriting: [String: String] = [:] // what the row of a chat out of sight said while it was writing
    private var learnedFromScreen = false              // the words of a writing chat's row were seen on screen
    /// The page the window showed before the one it shows now, and when that changed: just after
    /// switching chats, the Stop button of the chat left behind can still be on screen.
    var lastFront: String?
    var lastFrontWriting = false
    var prevFront: String?
    var prevFrontWriting = false
    var frontChangedAt = Date.distantPast
    private var looks: [(first: Date, last: Date, count: Int, what: String)] = []   // recent looks, for the troubleshooting file
    private var signsHistory: [String] {
        looks.map { l in
            Timeline.clock(l.first) + (l.count > 1 ? " to " + Timeline.clock(l.last) + " (\(l.count) looks)" : "") + ", " + l.what
        }
    }
    private var lastClocks: [Int] = []                 // the clocks the last look saw, and on which page
    private var lastClocksPage: String?
    private var lastClocksAt = Date.distantPast
    private var lastPercents: [Int] = []               // the percentages the last look saw, and on which page
    private var lastPercentsPage: String?
    private var lastPercentsAt = Date.distantPast
    /// A chat compacting its conversation. When a conversation gets too long, Claude shows
    /// "Compacting our conversation…" with a percentage that counts up to 95, and no Stop button
    /// meanwhile; the answer goes on afterwards. The chat counts as writing all that time.
    private var compactPage: String?
    private var compactStart = Date.distantPast
    private var compactSeen = Date.distantPast          // the last look that saw it going on
    private var compactValue = 0                        // how far its counter got
    private var compactSure = false                     // seen counting up, not only a fresh percentage
    private var cloudPage: String?                     // where the background work was seen running
    private var cloudLookPage: String?                 // where the looks counted in cloudSeen / cloudQuiet were made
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
        // The marks of running threads are looked for every few seconds, and only while nothing on
        // this Mac reports through hooks from the app (then its marks can't be told from the cloud's);
        // a chat page is looked at anyway, for a conversation being compacted. When a chat's Stop
        // button goes, one look at once tells a finished answer from one that stopped to compact.
        let due = Date().timeIntervalSince(lastSignsLook) >= 3
        let localBusy = localCodeBusy(Date())
        let chatWriting = sessions.values.contains { Self.isChat($0.id) && $0.mood == .working && !$0.away }
        let waiting = !quietChats.isEmpty || sessions.contains { Self.isChat($0.key) && ($0.value.mood == .working || ($0.value.away && $0.value.mood == .question)) }
        let wantList = Date().timeIntervalSince(lastListLook) >= (waiting ? 3 : 10)
        if wantList { lastListLook = Date() }
        axQueue.async { [weak self] in
            let began = Date()
            let scan = StopButton.scan(pid: pid)
            let front = Self.front(of: scan)
            var found: RunningSigns.Look?
            if scan.writing == false, let page = front.page, Self.mayShowThreads(page),
               (due && (!localBusy || Self.isChatPage(page))) || (chatWriting && Self.isChatPage(page)) {
                found = RunningSigns.look(pid: pid)
            }
            let took = Date().timeIntervalSince(began)
            var rows: (rows: [String: String], cut: Bool)?
            if wantList, scan.writing != nil {
                rows = RunningSigns.chatRows(pid: pid)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.chatScanning = false
                var signs = found
                if signs != nil { self.noteLook(&signs!, page: front.page) }
                self.updateWindows(scan, signs: signs)
                self.noteTrace(scan, front: front, took: took)
                if let rows {
                    self.applyRows(rows.rows, front: front)
                    var said: [String: Int] = [:]
                    for w in rows.rows.values where !w.isEmpty { said[w, default: 0] += 1 }
                    let list = "\(rows.rows.count) chats" + (rows.cut ? " (not the whole list)" : "") + "; rows that say more: " +
                        (said.isEmpty ? "none" : said.sorted { $0.key < $1.key }.map { "\"\($0.key)\"×\($0.value)" }.joined(separator: " "))
                    let line = Timeline.clock(Date()) + " " + list
                    if self.listMarks.last.map({ String($0.dropFirst(13)) }) != list { self.listMarks.append(line) }
                    if self.listMarks.count > 12 { self.listMarks.removeFirst(self.listMarks.count - 12) }
                }
                let away = self.sessions.values.filter { (Self.isChat($0.id) || $0.id == Self.cloudId) && $0.away }.count
                let others = scan.views.filter { $0.page != front.page }
                    .map { Self.view($0.page) + ($0.writing ? " (writing)" : "") }
                self.writeDiagnostics("Claude app: running\nAccessibility: allowed\n\(scan.note)\nOn screen: \(Self.view(front.page))\n" +
                    (others.isEmpty ? "" : "In the other windows: " + others.joined(separator: "; ") + "\n") +
                    "Looks for running marks (newest last):\n" +
                    (self.signsHistory.isEmpty ? "  not looked yet" : self.signsHistory.map { "  " + $0 }.joined(separator: "\n")) + "\n" +
                    "What the window showed, each change (newest last; chats as short codes):\n" +
                    (self.scanTrace.isEmpty ? "  nothing yet" : self.scanTrace.map { "  " + $0 }.joined(separator: "\n")) + "\n" +
                    "The side list of chats (newest last):\n" +
                    (self.listMarks.isEmpty ? "  not looked yet" : self.listMarks.map { "  " + $0 }.joined(separator: "\n")) + "\n" +
                    "Work in the background (not through hooks): \(self.sessions[Self.cloudId].map { "\($0.mood)" } ?? "none")\n" +
                    "Chats writing out of sight: \(away)\nElements seen: \(scan.visited) in \(String(format: "%.2f", took)) s\n" +
                    "Writing: \(scan.writing.map { "\($0)" } ?? "can't tell")\nButtons:\n" + scan.labels.joined(separator: "\n"))
            }
        }
    }

    /// What a row's words say: writing, waiting for you, or done (an answer not read yet).
    enum RowSays { case nothing, running, awaiting, finished, unknown }
    func rowSays(_ words: String) -> RowSays {
        let w = words.lowercased()
        if w.isEmpty { return .nothing }
        if runningWords.contains(w) { return .running }
        if w.contains("awaiting") || w.contains("очіку") || w.contains("чекає") { return .awaiting }
        if w.contains("unread") || w.contains("непрочит") || w.contains("не прочит") || w.contains("нова відповідь") { return .finished }
        return .unknown
    }

    /// The side list tells about chats that aren't on screen: a chat out of sight that was writing
    /// is done once its row says so (the blue dot), and still writing while its row says "Running".
    func applyRows(_ rows: [String: String], front: (page: String?, writing: Bool?), now: Date = Date()) {
        rowWords = rows
        if let p = front.page, front.writing == true, let w = rows[p], !w.isEmpty, rowSays(w) != .finished, rowSays(w) != .awaiting {
            runningWords.insert(w.lowercased())            // learned: the words the row of a writing chat shows
            learnedFromScreen = true
        }
        for (id, s) in sessions where Self.isChat(id) && s.away && (s.mood == .working || s.mood == .question) {
            let page = String(id.dropFirst(Self.chatPrefix.count))
            guard let words = rows[page] else { continue }  // not in the list just now
            let says = rowSays(words)
            if s.mood == .question {
                if says == .finished || says == .nothing { finishAway(id, now, "its row in the side list says the answer is ready") }
                else if says == .running { sessions[id]?.mood = .working; sessions[id]?.updated = now; sessions[id]?.text = phrase(for: .working) }
                continue
            }
            switch says {
            case .running:
                rowWhileWriting[page] = words
                sessions[id]?.updated = now                 // its row says it is still writing: keep counting it
            case .finished:
                finishAway(id, now, "its row in the side list says the answer is ready")
            case .awaiting:
                sessions[id]?.mood = .question; sessions[id]?.since = now
                sessions[id]?.text = phrase(for: .question)
                Timeline.note("claude chat: out of sight, its row says it is waiting for you")
            case .nothing:
                if rowWhileWriting[page] != nil {
                    finishAway(id, now, "its row in the side list doesn't say it is writing any more")
                } else if learnedFromScreen, let start = s.workStart, s.lastSeenWriting.timeIntervalSince(start) < 3 {
                    finishAway(id, now, "its row in the side list never said it was writing")   // ends quietly
                }
            case .unknown:
                if learnedFromScreen {
                    finishAway(id, now, "its row in the side list doesn't say it is writing")
                } else if let before = rowWhileWriting[page] {
                    if before.lowercased() != words.lowercased() { finishAway(id, now, "its row in the side list changed from what it said while writing") }
                } else {
                    rowWhileWriting[page] = words           // the first words seen while it writes: most likely its "Running"
                    sessions[id]?.updated = now
                }
            }
        }
        for (id, _) in quietChats {
            let page = String(id.dropFirst(Self.chatPrefix.count))
            guard let words = rows[page], rowSays(words) == .finished else { continue }
            quietChats[id] = nil
            var s = Session(id: id)
            s.host = Self.appId; s.updated = now; s.away = true
            s.mood = .done; s.since = now; s.text = phrase(for: .done)
            sessions[id] = s
            Timeline.note("claude chat: out of sight, its row in the side list says the answer is ready")
        }
        rowWhileWriting = rowWhileWriting.filter { sessions[Self.chatPrefix + $0.key]?.mood == .working }
    }

    private func finishAway(_ id: String, _ now: Date, _ why: String) {
        guard var s = sessions[id] else { return }
        if let start = s.workStart, s.lastSeenWriting.timeIntervalSince(start) < 3 {
            // It was seen writing only for a moment before it went out of sight, most likely a Stop
            // button left over from switching chats: it ends quietly, without a "done".
            sessions[id] = nil
            Timeline.note("claude chat: out of sight, " + why + "; it wrote only a moment, so no \"done\"")
            return
        }
        s.finishedIn = s.workStart.map { now.timeIntervalSince($0) }
        s.workStart = nil
        s.mood = .done; s.since = now; s.updated = now
        s.text = phrase(for: .done)
        sessions[id] = s
        Timeline.note("claude chat: out of sight, " + why)
    }

    /// Keeps each change in what the window shows (the page as a short code, whether its Stop button
    /// shows, how the look went), so a late "done" can be traced afterwards.
    private func noteTrace(_ scan: StopButton.Scan, front: (page: String?, writing: Bool?), took: TimeInterval) {
        let how = scan.note.split(separator: "\n").last.map(String.init) ?? ""
        let chats = sessions.filter { Self.isChat($0.key) }.map { Self.code($0.key) + "=" + "\($0.value.mood)" + ($0.value.away ? "(away)" : "") }.sorted()
        let key = Self.view(front.page) + " " + (front.page.map(Self.code) ?? "-") + ", writing " + (front.writing.map { "\($0)" } ?? "?") +
            ", " + how + (scan.views.count > 1 ? ", \(scan.views.count) boxes" : "") + "; chats: " + (chats.isEmpty ? "none" : chats.joined(separator: " "))
        guard key != lastTraceKey else { return }
        lastTraceKey = key
        scanTrace.append(Timeline.clock(Date()) + " " + key + " (\(scan.visited) el, " + String(format: "%.2f", took) + " s)")
        if scanTrace.count > 40 { scanTrace.removeFirst(scanTrace.count - 40) }
    }

    /// A short code for a page or chat, the same each time, so the troubleshooting file can tell
    /// chats apart without their addresses.
    static func code(_ s: String) -> String {
        var h: UInt32 = 2166136261
        for b in s.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return String(h % 0xFFFF, radix: 16)
    }

    /// The window in front decides what is "on screen" (its Stop button, the chat it shows). With
    /// more than one window of the app, the other windows' message boxes still say what they say.
    static func front(of scan: StopButton.Scan) -> (page: String?, writing: Bool?) {
        guard let writing = scan.writing else { return (scan.page, nil) }
        let inFront = scan.views.filter { $0.focused }
        if let v = inFront.first(where: { $0.writing }) ?? inFront.first { return (v.page, v.writing) }
        return (scan.page, writing)
    }

    /// One look at the app's windows. A chat shown in another window (say the Code tab has a window
    /// of its own and the chat stays in the main one) is on screen too: its Stop button is read, so
    /// its answer is seen to finish even while you work in the other window.
    func updateWindows(_ scan: StopButton.Scan, signs: RunningSigns.Look?) {
        let front = Self.front(of: scan)
        guard let writing = front.writing else {
            if scan.noWindow { markAway(except: nil) }            // nothing can be seen (a minimized or closed window)
            return
        }
        if front.page != lastFront {
            prevFront = lastFront; prevFrontWriting = lastFrontWriting; frontChangedAt = Date()
            lastFront = front.page
        }
        lastFrontWriting = writing
        var others: [String: Bool] = [:]                           // chats in the other windows: writing or not
        for v in scan.views {
            guard let p = v.page, p != front.page, Self.isChatPage(p) else { continue }
            others[p] = (others[p] ?? false) || v.writing
        }
        updateChats(writing: writing, page: front.page, signs: signs, alsoVisible: Set(others.keys.map { Self.chatPrefix + $0 }))
        for (p, w) in others.sorted(by: { $0.key < $1.key }) { updateChat(id: Self.chatPrefix + p, writing: w, pageKnown: true) }
    }

    /// What the window shows decides which chat the Stop button belongs to. Chats that are not on
    /// screen keep what they were doing: switching to the Code tab or to another chat doesn't
    /// finish an answer that is still being written. `alsoVisible`: chats shown in other windows.
    private func updateChats(writing: Bool, page: String?, signs: RunningSigns.Look? = nil, alsoVisible: Set<String> = []) {
        guard let page else {
            // The page can't be told (an older app): one chat, as before.
            markAway(except: Self.chatPrefix)
            updateChat(id: Self.chatPrefix, writing: writing, pageKnown: false)
            return
        }
        if Self.isCodePage(page) {
            // The Code tab is on screen and every chat is out of sight. Its Stop button belongs to
            // Claude Code, which reports through hooks, unless nothing on this Mac does: then it is a
            // project coordinator (or a thread) working in the background.
            markAway(except: nil, cloudToo: false, alsoVisible: alsoVisible)
            updateCloud(stop: writing, signs: nil, page: page)     // only its Stop button counts there
            return
        }
        if signs != nil {
            updateCloud(stop: false, signs: signs, page: page)
        } else if !Self.mayShowThreads(page) || (cloudPage != nil && Self.threadsPage(page) != cloudPage) {
            cloudAway()                       // the page the background work runs on isn't on screen
        }
        let id = Self.chatPrefix + page
        var writing = writing
        if writing, prevFrontWriting, let prev = prevFront, prev != page, Date().timeIntervalSince(frontChangedAt) < 4,
           sessions[id]?.mood != .working {
            // Just switched here from a page that was writing: for a moment the Stop button still on
            // screen is the one left behind, not this chat's.
            writing = false
        }
        let busy = writing || compacting(page, Date())          // compacting the conversation is writing too
        if busy, sessions[id] == nil,
           let begun = sessions.first(where: { Self.isChat($0.key) && $0.key != id && $0.value.mood == .working
                                                && !Self.isChatPage(String($0.key.dropFirst(Self.chatPrefix.count))) })?.key {
            // A chat started on the "new chat" page gets its own address once the answer begins.
            sessions[id] = sessions[begun]
            sessions[id]?.id = id
            sessions[begun] = nil
        }
        markAway(except: id, alsoVisible: alsoVisible)
        updateChat(id: id, writing: busy, pageKnown: true)
    }

    /// Chats that were writing and can't be seen now are still counted as writing (see `unseenLimit`).
    private func markAway(except id: String?, cloudToo: Bool = true, alsoVisible: Set<String> = []) {
        for (k, s) in sessions where Self.isChat(k) && k != id && !alsoVisible.contains(k) && s.mood == .working && !s.away {
            sessions[k]?.away = true
            Timeline.note("claude chat: out of sight while writing, still counted as working")
        }
        if id == nil && cloudToo { cloudAway() }
    }

    /// Tells whether a clock on the page counted up since the last look at the same page, and keeps
    /// what the look found for the troubleshooting file (looks that found the same are put together).
    func noteLook(_ signs: inout RunningSigns.Look, page: String?, now: Date = Date()) {
        if page == lastClocksPage {
            signs.ticking = RunningSigns.ticking(old: lastClocks, new: signs.clocks, gap: now.timeIntervalSince(lastClocksAt))
            if signs.ticking { signs.kinds.insert("clock counting up") }
        }
        lastClocks = signs.clocks; lastClocksPage = page; lastClocksAt = now
        lastSignsLook = now
        noteCompaction(&signs, page: page, now: now)
        let what = Self.view(page) + ": " + signs.note
        if let l = looks.last, l.what == what {
            looks[looks.count - 1] = (l.first, now, l.count + 1, what)
        } else {
            looks.append((now, now, 1, what))
            if looks.count > 40 { looks.removeFirst(looks.count - 40) }
        }
    }

    /// Tells whether the chat on screen is compacting its conversation (see `compactPage`): its
    /// counter is a percentage that counts up from one look to the next, then waits at 95 until done.
    func noteCompaction(_ signs: inout RunningSigns.Look, page: String?, now: Date) {
        defer { lastPercents = signs.percents; lastPercentsPage = page; lastPercentsAt = now }
        guard let page, Self.isChatPage(page) else { return }
        let same = page == lastPercentsPage && now.timeIntervalSince(lastPercentsAt) < 30
        let before = same ? lastPercents : []
        // Counting up: a value that wasn't there before, a little ahead of one that was.
        let up = signs.percents.filter { v in v <= 99 && !before.contains(v) && before.contains { u in v > u && v - u <= 40 } }
        let chat = sessions[Self.chatPrefix + page]
        let justWrote = chat.map { $0.mood == .working || ($0.mood == .done && now.timeIntervalSince($0.since) < 15) } ?? false
        let counter = signs.progress.filter { (1...99).contains($0) }.max()      // set like a progress counter
        let going = compactPage == page && now.timeIntervalSince(compactSeen) < 30 && now.timeIntervalSince(compactStart) < 300
        if !up.isEmpty || (counter != nil && justWrote) {
            if !going || !compactSure { Timeline.note("claude chat: compacting the conversation") }
            if !going { compactStart = now; compactValue = 0 }
            compactPage = page; compactSeen = now; compactSure = true
            compactValue = max(compactValue, up.max() ?? 0, counter ?? 0)
        } else if going, compactSure, signs.percents.contains(where: { $0 >= compactValue && $0 <= 99 }) {
            compactSeen = now                                   // its counter waits at 95 until it is done
        } else if !going, chat?.mood == .working, let v = signs.percents.filter({ $0 <= 30 && !before.contains($0) }).min() {
            // The Stop button has just gone and a small percentage has appeared: most likely the
            // counter starting. The next look tells (an answer can hold a percentage too).
            compactPage = page; compactStart = now; compactSeen = now; compactSure = false; compactValue = v
        } else if compactPage == page {
            if compactSure { Timeline.note("claude chat: compacting over") }
            compactPage = nil; compactSure = false
        }
        if compactPage == page { signs.compacting = true }
    }

    /// The chat on this page is compacting its conversation, as the last looks saw.
    private func compacting(_ page: String, _ now: Date) -> Bool {
        compactPage == page && now.timeIntervalSince(compactSeen) < 8
    }

    /// Pages looked at for a coordinator's threads: every page but the "new chat" one and the Code
    /// tab. A project coordinator is a chat of its own, with its threads in it. The Code tab's marks
    /// are Claude Code's own: a task it left running in the background shows "Running" and a clock
    /// there long after the session's turn has ended.
    private static func mayShowThreads(_ page: String) -> Bool {
        !(page == "/" || page.hasPrefix("/new") || isCodePage(page))
    }
    /// The page background work belongs to: any page of the Code tab, or one particular chat.
    private static func threadsPage(_ page: String) -> String { isCodePage(page) ? "code" : page }

    /// Claude Code in the app is busy on this Mac (it reports through hooks), or has just finished:
    /// its Stop button can stay on screen a moment longer than its last event.
    private func localCodeBusy(_ now: Date) -> Bool {
        sessions.values.contains {
            !Self.isChat($0.id) && $0.id != Self.cloudId && $0.host == Self.appId
                && ((now.timeIntervalSince($0.updated) < 30 * 60 && ($0.mood == .working || $0.mood == .permission || $0.mood == .question))
                    || now.timeIntervalSince($0.since) < 10)
        }
    }

    private func cloudAway() {
        guard let s = sessions[Self.cloudId], s.mood == .working, !s.away else { return }
        sessions[Self.cloudId]?.away = true
        cloudSeen = 0; cloudQuiet = 0
        Timeline.note("claude: background work out of sight, still counted as working")
    }

    /// Work that doesn't report through hooks (a project coordinator, its threads): working while
    /// the Stop button or the marks of running threads show, done once two looks in a row see none.
    private func updateCloud(stop: Bool, signs: RunningSigns.Look?, page: String) {
        let now = Date()
        if localCodeBusy(now) {
            // Claude Code on this Mac is busy: the Stop button and the marks are its own, so nothing new
            // is learned now. Work that was taken from the Stop button only a moment before the
            // session's first event was that session all along. (Marks of running threads need two
            // looks three seconds apart, by which time a session of this Mac has long reported.)
            if let s = sessions[Self.cloudId], s.mood == .working, s.tool == "ChatReply",
               let start = s.workStart, now.timeIntervalSince(start) < 15 {
                sessions[Self.cloudId] = nil
                Timeline.note("claude: the Stop button was a session of this Mac after all")
            }
            return
        }
        // Work seen on one page (a coordinator's chat, the Code tab) isn't over because another page
        // shows nothing: it is out of sight there, and the looks start counting again.
        let here = Self.threadsPage(page)
        if here != cloudLookPage { cloudSeen = 0; cloudQuiet = 0; cloudLookPage = here }
        if let s = sessions[Self.cloudId], s.mood == .working, let home = cloudPage, home != here {
            cloudAway()
            return
        }
        let running: Bool
        if stop { running = true }
        else if let signs { running = signs.running }
        else if Self.isCodePage(page) { running = false }      // the Code tab: no Stop button is a quiet look
        else { return }                                         // nothing new this time
        if running { cloudSeen += 1; cloudQuiet = 0 } else { cloudQuiet += 1; cloudSeen = 0 }
        var s = sessions[Self.cloudId] ?? Session(id: Self.cloudId)
        s.host = Self.appId
        if s.away { Timeline.note("claude: background work back on screen, \(running ? "still running" : "finished meanwhile")") }
        s.away = false
        if running {
            s.updated = now
            s.tool = stop ? "ChatReply" : "CloudThreads"; s.toolEndedAt = nil
            if s.mood != .working && cloudSeen >= 2 {
                s.mood = .working; s.since = now; s.workStart = now
                cloudPage = here
                s.text = phrase(for: .working)
                Timeline.note("claude: work that doesn't report through hooks is running (" +
                              (stop ? "Stop button on the Code tab" : "marks of running threads: " + (signs?.kinds.sorted().joined(separator: ", ") ?? "")) + ")")
            }
        } else if s.mood == .working && cloudQuiet >= 2 {
            let took = s.workStart.map { now.timeIntervalSince($0) } ?? 0
            if took >= 5 {
                s.mood = .done; s.since = now; s.finishedIn = took
                s.text = phrase(for: .done)
                Timeline.note("claude: background work finished")
            } else {
                s.mood = .idle
            }
            s.workStart = nil
            s.updated = now
        }
        sessions[Self.cloudId] = s.mood == .idle ? nil : s
    }

    private func updateChat(id: String, writing: Bool, pageKnown: Bool) {
        let now = Date()
        // Without the page, a Stop button in the Code tab can't be told from a chat's. While a
        // Claude Code session in the app is busy (it reports through hooks), the window doesn't
        // count it a second time.
        let codeBusy = !pageKnown && sessions.values.contains {
            !Self.isChat($0.id) && $0.id != Self.cloudId && $0.host == Self.appId && now.timeIntervalSince($0.updated) < 120
                && ($0.mood == .working || $0.mood == .permission || $0.mood == .question)
        }
        var s = sessions[id] ?? Session(id: id)
        s.host = Self.appId
        s.updated = now
        if sessions[id] == nil, quietChats.removeValue(forKey: id) != nil {
            // It went out of sight while writing and stopped being counted: now it can be seen again.
            Timeline.note("claude chat: back on screen, \(writing ? "still writing" : "finished meanwhile")")
            if !writing {
                s.mood = .done; s.since = now
                s.text = phrase(for: .done)
                sessions[id] = s
                return
            }
        }
        if s.away { Timeline.note("claude chat: back on screen, \(writing ? "still writing" : "finished meanwhile")") }
        s.away = false
        if !writing { firstSeenWriting[id] = nil }
        if writing && !codeBusy {
            if s.mood != .working, Self.startConfirm > 0, pageKnown {
                let first = firstSeenWriting[id].flatMap { now.timeIntervalSince($0) < 6 ? $0 : nil } ?? now
                firstSeenWriting[id] = first
                if now.timeIntervalSince(first) < Self.startConfirm {
                    if s.mood != .idle || sessions[id] != nil { sessions[id] = s }
                    return                                     // seen once: wait for the next look
                }
            }
            firstSeenWriting[id] = nil
            s.lastSeenWriting = now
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
        quietChats = quietChats.filter { now.timeIntervalSince($0.value) < 12 * 3600 }
        for (id, s) in sessions {
            let age = now.timeIntervalSince(s.updated)
            let busy = !s.failed && (s.mood == .working || s.mood == .permission || s.mood == .question)
            let notice = s.mood == .done || s.failed
            let hostUp = s.host.isEmpty || running(s.host, &hostRuns)
            if hostUp && !s.hostSeen { sessions[id]?.hostSeen = true }
            if age > 12 * 3600 {
                sessions[id] = nil
            } else if Self.isChat(id), s.mood == .working, s.away, age > Self.unseenLimit {
                // Out of sight for a while: it has most likely finished. It isn't counted any more,
                // and is shown as done once it is on screen again and has finished.
                Timeline.note("claude chat: out of sight for \(Int(Self.unseenLimit)) s, not counted as working any more")
                quietChats[id] = now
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
            let awayLabel = top.id == Self.cloudId ? "CloudThreads" : "ChatReplyAway"
            var sub = doingLabel.update(Words.doing(top.away ? awayLabel : toolFresh ? top.tool : ""))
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
