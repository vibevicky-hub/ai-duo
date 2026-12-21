import Cocoa
import ApplicationServices

/// Looks inside an app's windows for its "Stop" button, which chat apps show while an answer is
/// being written. Used for ordinary chats in the Claude and ChatGPT apps. Needs the Accessibility
/// permission. Only the names of the buttons next to the message box are read, never the text of
/// a chat nor the names of your chats.
enum StopButton {
    struct Scan {
        /// true = a Stop button is showing, false = none, nil = couldn't tell this time
        /// (no window in reach, or the app was too slow to answer).
        var writing: Bool?
        var visited = 0
        var labels: [String] = []
        var note = ""          // what was looked at and why it couldn't tell, for the troubleshooting files
        /// The address (path only) of the web page the message box sits in. The Claude app is one
        /// web page whose address says what is on screen: a chat, the Code tab, a new chat. It
        /// tells chats apart; it is kept in memory only and never written anywhere.
        var page: String?
        /// No open window at all (closed, or minimized to the Dock): nothing can be seen.
        var noWindow = false
        /// Every message box that was read through: the page it sits in, whether its Stop button
        /// shows, and whether its window is the one in front. With more than one window (a Code
        /// session in a window of its own, a chat in the main one) each tells its own story.
        var views: [View] = []
    }

    struct View {
        var page: String?
        var writing: Bool
        var focused: Bool
    }

    private static let lock = NSLock()
    private static var opened: Set<pid_t> = []              // asked to expose its window contents
    private static var enhanced: Set<pid_t> = []            // asked the stronger way (Chromium apps)
    private static var boxes: [pid_t: [AXUIElement]] = [:]  // the message boxes (with their buttons), once found
    private static var lastFullLook: [pid_t: Date] = [:]

    static func scan(pid: pid_t) -> Scan {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        lock.lock()
        let firstLook = !opened.contains(pid)
        if firstLook { opened.insert(pid) }
        let known = boxes[pid] ?? []
        let lastFull = lastFullLook[pid] ?? .distantPast
        lock.unlock()
        if firstLook {
            // Electron apps (like Claude) only expose their window contents after this.
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }

        let all = windows(root)
        let open = all.filter { !$0.minimized }
        let seen = "windows: \(all.count)" + (all.isEmpty ? "" : " (" + all.map { $0.how + ($0.minimized ? ", minimized" : "") }.joined(separator: "; ") + ")")
        guard !open.isEmpty else {
            // Nothing to look at: a minimized window shows nothing, and a closed one isn't there.
            lock.lock(); boxes[pid] = nil; lock.unlock()
            return Scan(writing: nil, note: seen + "\nno open window to look at", noWindow: true)
        }
        var frontValue: CFTypeRef?
        let front: AXUIElement? = AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &frontValue) == .success
            && frontValue.map({ CFGetTypeID($0) == AXUIElementGetTypeID() }) == true ? (frontValue as! AXUIElement) : nil
        /// What one message box says. A box that couldn't be read to the end says nothing, unless
        /// its Stop button was reached anyway.
        func view(_ box: AXUIElement, _ r: Box) -> View? {
            guard r.stop || !r.timedOut else { return nil }
            let inFront = front.map { f in window(of: box).map { CFEqual($0, f) } ?? false } ?? false
            return View(page: Self.pageAddress(of: box), writing: r.stop, focused: inFront)
        }

        // 1. A quick look at the message boxes found last time: a few dozen elements instead of the
        //    whole window. Every few seconds the whole window is walked anyway, because switching to
        //    another chat or opening another window makes a new message box.
        /// The remembered message boxes only. nil = can't tell from them (one is gone, or the app is slow).
        func quickLook(_ why: String) -> Scan? {
            var visited = 0, labels: [String] = [], alive = 0, slow = false, views: [View] = []
            for box in known where string(box, kAXRoleAttribute) != nil && inOpenWindow(box) {
                alive += 1
                let r = buttons(in: box, limit: boxLimit, deadline: 0.5)
                visited += r.visited
                slow = slow || r.timedOut
                for l in r.labels where !labels.contains(l) { labels.append(l) }
                if let v = view(box, r) { views.append(v) }
            }
            if let w = views.first(where: { $0.writing }) {
                return Scan(writing: true, visited: visited, labels: labels, note: seen + "\nfound: by the message box (\(why))", page: w.page, views: views)
            }
            if alive == known.count && !slow {
                return Scan(writing: false, visited: visited, labels: labels, note: seen + "\n\(why): no Stop button by the message box",
                            page: known.first.flatMap(Self.pageAddress(of:)), views: views)
            }
            return nil
        }
        if !known.isEmpty, Date().timeIntervalSince(lastFull) < 6 {
            if let answer = quickLook("quick look") { return answer }
            // A box is gone (another chat was opened, a window closed) or the app was slow: look properly.
        }

        // 2. Every open window, top to bottom: find the message boxes, then the buttons around them.
        let page = walk(open.map(\.el), limit: 8000, deadline: 3)
        var found: [AXUIElement] = []
        var shapes: [String] = []
        var cut = false               // the app answered too slowly while a box was being measured
        for area in page.textAreas.prefix(6) {
            let c = composer(around: area)
            cut = cut || c.cut
            if let box = c.box, !found.contains(where: { CFEqual($0, box) }) { found.append(box); shapes.append(c.shape) }
        }
        let boxNote = "\nmessage boxes: \(found.count)" + (shapes.isEmpty ? "" : " (" + shapes.joined(separator: "; ") + ")")
        // The walk ran out of time before reaching any typing area (a very long conversation): the
        // boxes known from before are kept, so the next looks can still answer from them.
        let ranOut = found.isEmpty && page.timedOut && !known.isEmpty
        lock.lock()
        lastFullLook[pid] = Date()
        if !ranOut { boxes[pid] = cut ? [] : found }      // a box measured in a hurry may be too small: not remembered
        let tryHarder = !page.sawPage && !enhanced.contains(pid)
        if tryHarder { enhanced.insert(pid) }
        lock.unlock()
        if tryHarder {
            // Some Chromium-based apps (like ChatGPT) keep their contents closed until asked this way.
            AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        var visited = page.visited
        if ranOut {
            if var answer = quickLook("the window was too big to walk, the known message box was checked") {
                answer.visited += visited
                return answer
            }
            return Scan(writing: nil, visited: visited, note: seen + "\nmessage boxes: 0\nthe app was too slow to answer")
        }
        if !found.isEmpty {
            var labels: [String] = [], slow = page.timedOut || cut, views: [View] = []
            for box in found {
                let r = buttons(in: box, limit: boxLimit, deadline: 0.5)
                visited += r.visited
                slow = slow || r.timedOut
                for l in r.labels where !labels.contains(l) { labels.append(l) }
                if let v = view(box, r) { views.append(v) }
            }
            if let w = views.first(where: { $0.writing }) {
                return Scan(writing: true, visited: visited, labels: labels, note: seen + boxNote + "\nfound: by the message box", page: w.page, views: views)
            }
            if slow { return Scan(writing: nil, visited: visited, labels: labels, note: seen + boxNote + "\nthe app was too slow to answer") }
            return Scan(writing: false, visited: visited, labels: labels, note: seen + boxNote + "\nfull look: no Stop button by the message box",
                        page: Self.pageAddress(of: found[0]), views: views)
        }
        // No message box anywhere (an app built differently): any button in the window whose name is
        // plainly "Stop …" counts. Other buttons' names are not kept: they may be the names of chats.
        let pagePath = page.webArea.flatMap(Self.address(of:))
        if page.stop { return Scan(writing: true, visited: visited, labels: page.stopLabels, note: seen + "\nmessage boxes: 0\nfound: in the window", page: pagePath) }
        if page.timedOut { return Scan(writing: nil, visited: visited, note: seen + "\nmessage boxes: 0\nthe app was too slow to answer") }
        if !page.sawPage && page.visited < 40 {
            // Only the window frame came back: its contents aren't readable (yet), so this says nothing.
            return Scan(writing: nil, visited: visited, note: seen + "\nthe window's contents aren't readable")
        }
        return Scan(writing: false, visited: visited, note: seen + "\nmessage boxes: 0\nfull look: no Stop button (\(page.buttons) buttons in the window)", page: pagePath)
    }

    /// The window an element belongs to.
    private static func window(of el: AXUIElement) -> AXUIElement? {
        var w: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXWindowAttribute as CFString, &w) == .success,
              let w, CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
        return (w as! AXUIElement)
    }

    /// The app's windows: the usual list plus its main and focused window. (The usual list only has
    /// the windows of the desktop you are on; the main window is handed over wherever it is.)
    private static func windows(_ app: AXUIElement) -> [(el: AXUIElement, minimized: Bool, how: String)] {
        var found: [(el: AXUIElement, minimized: Bool, how: String)] = []
        func add(_ el: AXUIElement, _ how: String) {
            guard !found.contains(where: { CFEqual($0.el, el) }) else { return }
            var mini: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXMinimizedAttribute as CFString, &mini)
            found.append((el, (mini as? Bool) == true, how))
        }
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
           let list = value as? [AXUIElement] {
            for w in list { add(w, "on this desktop") }
        }
        for (attr, how) in [(kAXMainWindowAttribute, "main window"), (kAXFocusedWindowAttribute, "focused window")] {
            var one: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attr as CFString, &one) == .success,
               let w = one, CFGetTypeID(w) == AXUIElementGetTypeID() {
                add(w as! AXUIElement, how)
            }
        }
        return found
    }

    // MARK: - Walking the window

    private struct Page {
        var textAreas: [AXUIElement] = []
        var webArea: AXUIElement?
        var stop = false, stopLabels: [String] = [], buttons = 0
        var visited = 0, sawPage = false, timedOut = false
    }

    /// The whole window: where the message boxes are and (as a fallback) whether any button is "Stop".
    private static func walk(_ starts: [AXUIElement], limit: Int, deadline: TimeInterval) -> Page {
        var p = Page()
        let until = Date().addingTimeInterval(deadline)
        var queue: [AXUIElement] = starts
        var head = 0
        while head < queue.count && head < limit {
            if head % 25 == 0 && Date() > until { p.timedOut = true; break }
            let el = queue[head]
            head += 1
            let role = string(el, kAXRoleAttribute)
            if role == "AXWebArea" { p.sawPage = true; if p.webArea == nil { p.webArea = el } }
            if role == kAXTextAreaRole { p.textAreas.append(el) }
            if role == kAXButtonRole {
                p.buttons += 1
                if let label = stopLabel(of: el) { p.stop = true; if p.stopLabels.count < 5 { p.stopLabels.append(label) } }
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                // Last children first: the message box sits at the bottom of the window, after the
                // whole conversation, so it is reached much sooner in long chats.
                queue.append(contentsOf: list.reversed())
            }
        }
        if head >= limit && head < queue.count { p.timedOut = true }    // ran out of budget: not a "no"
        p.visited = head
        return p
    }

    private static let boxLimit = 220
    private static let maxButtons = 14

    /// The message box with everything that belongs to it (attach, dictate, send or stop): the
    /// biggest block around the typing area that is still small. A block that holds the whole
    /// conversation or the list of chats has hundreds of elements and is never taken.
    private static func composer(around area: AXUIElement) -> (box: AXUIElement?, shape: String, cut: Bool) {
        var best: AXUIElement?
        var shape = ""
        var cut = false
        var current = area
        for level in 1...7 {
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let p = parent, CFGetTypeID(p) == AXUIElementGetTypeID() else { break }
            current = p as! AXUIElement
            let role = string(current, kAXRoleAttribute)
            if role == kAXWindowRole || role == "AXWebArea" || role == kAXApplicationRole { break }
            let r = buttons(in: current, limit: boxLimit, deadline: 1)
            if r.slow { cut = true; break }                    // the app is slow right now: can't measure
            if r.timedOut || r.count > maxButtons { break }   // too big: the block before it was the one
            if r.count > 0 { best = current; shape = "\(level) up, \(r.visited) elements, \(r.count) buttons" }
        }
        return (best, shape, cut)
    }

    private struct Box { var stop = false, labels: [String] = [], count = 0, visited = 0, timedOut = false, slow = false }

    /// The buttons inside one block. `timedOut` = not all of it was read: it has more than `limit`
    /// elements, or (`slow`) the app took too long to answer.
    private static func buttons(in box: AXUIElement, limit: Int, deadline: TimeInterval) -> Box {
        var b = Box()
        let until = Date().addingTimeInterval(deadline)
        var queue: [AXUIElement] = [box]
        var head = 0
        while head < queue.count && head < limit {
            if head % 25 == 0 && Date() > until { b.timedOut = true; b.slow = true; break }
            let el = queue[head]
            head += 1
            if string(el, kAXRoleAttribute) == kAXButtonRole {
                b.count += 1
                if stopLabel(of: el) != nil { b.stop = true }
                if let name = names(of: el).first, b.labels.count < 30, !b.labels.contains(name) { b.labels.append(name) }
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                queue.append(contentsOf: list)
            }
        }
        if head >= limit && head < queue.count { b.timedOut = true }
        b.visited = head
        return b
    }

    /// The element belongs to a window that is open (not closed, not minimized).
    private static func inOpenWindow(_ el: AXUIElement) -> Bool {
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXWindowAttribute as CFString, &window) == .success,
              let w = window, CFGetTypeID(w) == AXUIElementGetTypeID() else { return false }
        var mini: CFTypeRef?
        AXUIElementCopyAttributeValue(w as! AXUIElement, kAXMinimizedAttribute as CFString, &mini)
        return (mini as? Bool) != true
    }

    // MARK: - Which page

    /// The address of the web page an element sits in (path only, like "/chat/…" or "/epitaxy/…").
    private static func pageAddress(of el: AXUIElement) -> String? {
        var current = el
        for _ in 0..<60 {
            if string(current, kAXRoleAttribute) == "AXWebArea" { return address(of: current) }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let p = parent, CFGetTypeID(p) == AXUIElementGetTypeID() else { return nil }
            current = p as! AXUIElement
        }
        return nil
    }

    private static func address(of webArea: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(webArea, "AXURL" as CFString, &value) == .success, let value else { return nil }
        let text: String?
        if CFGetTypeID(value) == CFURLGetTypeID() { text = (value as! URL).absoluteString } else { text = value as? String }
        guard let text, let url = URL(string: text) else { return nil }
        return url.path.isEmpty ? "/" : url.path
    }

    // MARK: - Is this the Stop button?

    /// A button's names (it can have several: a description, a title, a tooltip, an id), lowercased.
    private static func names(of el: AXUIElement) -> [String] {
        var out: [String] = []
        for attr in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXIdentifierAttribute] {
            guard let s = string(el, attr)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty, !out.contains(s) else { continue }
            out.append(String(s.prefix(60)))
        }
        return out
    }

    private static func stopLabel(of el: AXUIElement) -> String? { names(of: el).first(where: isStop) }

    private static let stopWords: Set<String> = ["stop", "stopp", "stoppen", "зупинити", "зупини", "стоп", "припинити", "перервати",
                                                  "остановить", "останови", "прервать", "arrêter", "detener", "parar", "interrompi", "zatrzymaj"]
    private static let notStop = ["record", "voice", "dictat", "shar", "запис", "голос", "диктув", "диктов", "демонстр", "спільн"]

    /// "Stop", "Stop generating", "Зупинити відповідь", "stop-button": a short name that starts with
    /// the word. Not a file called stopwatch.py, not "Christopher's notes", not the voice buttons.
    static func isStop(_ label: String) -> Bool {
        let label = label.lowercased()
        guard label.count <= 40, !label.contains(".") else { return false }
        let words = label.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let first = words.first, words.count <= 4, stopWords.contains(first) else { return false }
        return !notStop.contains(where: label.contains)
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
