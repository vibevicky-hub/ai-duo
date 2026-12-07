import Cocoa
import ApplicationServices

/// The list of chats at the side of the ChatGPT app's window. Next to a chat whose answer is being
/// written the app shows a small mark ("Виконується", "Running"), and a chat that finished while you
/// weren't looking gets an "Unread" note. Counting those marks tells whether a chat that isn't on
/// screen is still being written, so switching chats doesn't look like "the answer is done".
/// Only these status words are compared; the names of your chats are never kept or written anywhere.
enum ChatList {
    struct Marks {
        var running = 0      // chats whose answer is being written right now
        var unread = 0       // chats that finished while you weren't looking
        var rows = 0         // chats in the list (the ones the app has drawn)
        var list = 0         // which list this is: another number when the side bar shows another list
    }

    private static let lock = NSLock()
    private static var lists: [pid_t: AXUIElement] = [:]
    private static var lastSearch: [pid_t: Date] = [:]

    /// The marks in the list of chats, nil = no list of chats in reach (closed side bar, another kind of app).
    static func marks(pid: pid_t) -> Marks? {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        lock.lock()
        let known = lists[pid]
        let last = lastSearch[pid] ?? .distantPast
        lock.unlock()
        // The list found before is looked at again (a few hundred elements). Every 15 s it is looked
        // for anew, because the side bar can show another list (a project, Codex) in the same place.
        if let known, Date().timeIntervalSince(last) < 15, let m = count(in: known), m.rows > 0 { return m }
        let found = find(root)
        lock.lock()
        lists[pid] = found
        lastSearch[pid] = Date()
        lock.unlock()
        guard let found else { return nil }
        if let m = count(in: found), m.rows > 0 { return m }
        return nil
    }

    /// A number for the chat on screen, made from the window's title (the title itself is not kept).
    /// nil = no window to look at.
    static func chatOnScreen(pid: pid_t) -> Int? {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        var window: CFTypeRef?
        for attr in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            if AXUIElementCopyAttributeValue(root, attr as CFString, &window) == .success, let w = window,
               CFGetTypeID(w) == AXUIElementGetTypeID() { break }
            window = nil
        }
        guard let w = window else { return nil }
        let el = w as! AXUIElement
        guard let title = string(el, kAXTitleAttribute) else { return nil }
        var h = Hasher()
        h.combine(title)
        return h.finalize()
    }

    // MARK: - Finding the list

    private static func rowClass(_ classes: [String]) -> Bool { classes.contains("sidebar-item") }

    /// Every window (a minimized one too: its list still says which chats are being written), walked
    /// until the rows of the chat list are found; the list is the smallest block that holds them all.
    private static func find(_ root: AXUIElement) -> AXUIElement? {
        var starts: [AXUIElement] = []
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value) == .success,
           let list = value as? [AXUIElement] { starts = list }
        guard !starts.isEmpty else { return nil }
        var rows: [AXUIElement] = []
        let until = Date().addingTimeInterval(2)
        var queue = starts
        var head = 0
        while head < queue.count && head < 8000 && rows.count < 40 {
            if head % 25 == 0 && Date() > until { break }
            let el = queue[head]
            head += 1
            if rowClass(classes(el)) { rows.append(el); continue }      // a row: nothing more to see inside
            queue.append(contentsOf: children(el))
        }
        guard rows.count >= 2 else { return nil }
        // The smallest block that holds every row found.
        var common = ancestors(rows[0])
        for row in rows.dropFirst() {
            let mine = ancestors(row)
            common = common.filter { a in mine.contains { CFEqual($0, a) } }
        }
        return common.first
    }

    /// From the element itself up to the window, nearest first.
    private static func ancestors(_ el: AXUIElement) -> [AXUIElement] {
        var out: [AXUIElement] = []
        var current = el
        for _ in 0..<60 {
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let p = parent, CFGetTypeID(p) == AXUIElementGetTypeID() else { break }
            current = p as! AXUIElement
            if string(current, kAXRoleAttribute) == kAXWindowRole { break }
            out.append(current)
        }
        return out
    }

    // MARK: - Counting the marks

    /// The words the app puts next to a chat. Compared whole, lowercased; nothing else is read.
    private static let runningWords: Set<String> = [
        "виконується", "running", "in progress", "generating", "выполняется", "läuft", "en cours", "en curso",
        "em andamento", "in corso", "w toku", "probíhá", "wordt uitgevoerd", "実行中", "进行中", "실행 중"]
    private static let unreadWords: Set<String> = [
        "непрочитано", "непрочитане", "unread", "непрочитанное", "ungelesen", "non lu", "no leído", "não lido",
        "non letto", "nieprzeczytane", "nepřečteno", "ongelezen", "未読", "未读", "읽지 않음"]

    private static func count(in list: AXUIElement) -> Marks? {
        guard string(list, kAXRoleAttribute) != nil else { return nil }     // gone (the page changed)
        var m = Marks()
        var kind = ""
        let until = Date().addingTimeInterval(0.6)
        var queue: [AXUIElement] = [list]
        var head = 0
        while head < queue.count && head < 1500 {
            if head % 25 == 0 && Date() > until { return nil }
            let el = queue[head]
            head += 1
            let role = string(el, kAXRoleAttribute) ?? ""
            let cls = classes(el)
            if rowClass(cls) {
                m.rows += 1
                if kind.isEmpty { kind = role }
            } else if cls.contains("sr-only") {
                // A note for screen readers next to a chat: "Unread".
                for child in children(el) {
                    if let t = string(child, kAXValueAttribute) ?? string(child, kAXTitleAttribute), unreadWords.contains(normal(t)) { m.unread += 1 }
                }
            } else if role == "AXGroup", let d = string(el, kAXDescriptionAttribute), d.count <= 30, runningWords.contains(normal(d)) {
                m.running += 1          // the small "being written" mark next to a chat
            }
            queue.append(contentsOf: children(el))
        }
        var h = Hasher()
        h.combine(CFHash(list))
        h.combine(kind)
        m.list = h.finalize()
        return m
    }

    private static func normal(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func classes(_ el: AXUIElement) -> [String] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, "AXDOMClassList" as CFString, &value) == .success else { return [] }
        return (value as? [String]) ?? []
    }

    private static func children(_ el: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return (value as? [AXUIElement]) ?? []
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
