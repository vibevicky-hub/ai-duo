import Cocoa
import ApplicationServices

/// Marks of work still going on that the Claude app shows on its page: the threads of a project
/// coordinator, which run in the background (mostly in the cloud) and so never report to AI Duo
/// through hooks. Looked at: roles, the "busy" flag, the class names of the page's own code,
/// a few status words and running clocks ("9s"). The names of chats and the text of a chat are
/// never kept: only how many of each mark there are, and the seconds a clock shows.
enum RunningSigns {
    struct Look {
        var spinning = 0               // spinners, progress marks
        var words = 0                  // status words like "Running"
        var busy = 0                   // parts of the page marked busy (aria-busy)
        var clocks: [Int] = []         // clocks in seconds ("9s", "1m 5s"); a running one counts up
        var ticking = false            // a clock counted up since the last look (set by the watcher)
        var percents: [Int] = []       // short labels that are only a percentage ("37%")
        var progress: [Int] = []       // the ones set in even-width digits, as a progress counter is
        var compacting = false         // the chat is compacting its conversation (set by the watcher)
        var kinds: Set<String> = []    // what was found, for the troubleshooting file
        var visited = 0
        var timedOut = false
        /// Only marks that move count: a spinner or a clock that counts up. Status words and the
        /// "busy" flag are only noted: a finished answer can hold the word "Running" (a table of
        /// statuses), and parts of the page stay marked busy for reasons of their own.
        var running: Bool { spinning > 0 || ticking }
        var note: String {
            "\(spinning) spinning, \(words) status words, \(busy) busy, \(clocks.count) clocks" +
                (ticking ? " (counting up)" : "") +
                (percents.isEmpty ? "" : ", percents " + percents.prefix(6).map { progress.contains($0) ? "\($0)%p" : "\($0)%" }.joined(separator: " ")) +
                (compacting ? " (compacting)" : "") +
                (kinds.isEmpty ? "" : " [" + kinds.sorted().joined(separator: ", ") + "]") +
                " in \(visited) elements" + (timedOut ? ", not the whole page" : "")
        }
    }

    /// Status words the app puts on work in progress (English and Ukrainian).
    private static let runningWords: Set<String> = ["running", "running now", "working",
        "працює", "працює зараз", "виконується", "виконується зараз", "запущено"]

    /// A class name that always applies to its element. Names with a condition in front of them,
    /// such as "has-[[data-cds=spinner]]:opacity-100" or "group-hover:…", only say how the element
    /// would look if something were there: they are on the page whether anything runs or not.
    static func plainClass(_ c: String) -> String? {
        if c.contains("[") || c.contains("(") { return nil }
        let parts = c.split(separator: ":", omittingEmptySubsequences: false)
        guard let last = parts.last, !last.isEmpty else { return nil }
        for variant in parts.dropLast() where variant != "motion-safe" { return nil }
        return String(last)
    }
    /// Class names that mean "this is moving": a spinner, a loading mark.
    static func isSpinClass(_ c: String) -> Bool {
        guard let b = plainClass(c) else { return false }
        return b.hasPrefix("animate-spin") || b == "spinner" || b.hasSuffix("-spinner") || b.hasSuffix("_spinner")
            || b == "loading-dots" || b.hasSuffix("-loading-dots")
    }
    /// Other moving class names, only noted for the troubleshooting file.
    private static func isMotionClass(_ c: String) -> Bool {
        c.contains("animate-") || c.contains("spin") || c.contains("pulse") || c.contains("shimmer")
            || c.contains("loading") || c.contains("progress") || c.contains("busy")
    }
    /// A one-character mark that may turn: braille dots (⠋⠙⠹…) or Claude's star (✢✳✶✻✽).
    /// Only noted: the star also stays next to finished work.
    private static func isSpinGlyph(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 2 else { return false }
        return t.unicodeScalars.allSatisfy { (0x2801...0x28FF).contains($0.value) || "✢✳✶✻✽".unicodeScalars.contains($0) }
    }

    /// A clock with seconds, the whole label and nothing else: "9s", "9 с", "1m 5s", "1 хв 5 с",
    /// "2h 1m 5s". Labels like "5s ago" or a time of day are not clocks that run.
    private static let clockPattern = try! NSRegularExpression(pattern:
        #"^(?:(\d{1,3})\s*(?:h|hr|г|год)\.?\s*)?(?:(\d{1,3})\s*(?:m|min|хв)\.?\s*)?(\d{1,3})\s*(?:s|sec|с|сек)\.?$"#)
    static func clockSeconds(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty, t.count <= 16,
              let m = clockPattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func part(_ i: Int) -> Int {
            guard let r = Range(m.range(at: i), in: t) else { return 0 }
            return Int(t[r]) ?? 0
        }
        return part(1) * 3600 + part(2) * 60 + part(3)
    }

    /// A label that is a percentage and nothing else: "37%", "37 %". While a chat compacts its
    /// conversation, Claude shows one that counts up to 95 and has no Stop button meanwhile.
    private static let percentPattern = try! NSRegularExpression(pattern: #"^(\d{1,3})\s?%$"#)
    static func percentValue(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 5,
              let m = percentPattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let r = Range(m.range(at: 1), in: t), let v = Int(t[r]), v <= 100 else { return nil }
        return v
    }

    /// A clock counted up between two looks `gap` seconds apart: a value that wasn't there before
    /// is a little ahead of one that was. Clocks of finished work stay the same and don't count.
    static func ticking(old: [Int], new: [Int], gap: TimeInterval) -> Bool {
        guard !old.isEmpty, !new.isEmpty, gap > 0, gap < 30 else { return false }
        let fresh = Set(new).subtracting(old)
        guard !fresh.isEmpty else { return false }
        let window = Int(gap.rounded(.up)) + 2
        return fresh.contains { v in old.contains { u in v > u && v - u <= window } }
    }

    /// The page in the app's open windows, bottom first (the newest threads sit at the bottom of a
    /// conversation, the list of chats comes last).
    static func look(pid: pid_t, limit: Int = 4000, deadline: TimeInterval = 0.4) -> Look {
        var out = Look()
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        // The window in front only (the main one if none is): what it shows is the page the marks
        // belong to. Another window of the app (a Code session in a window of its own) is not mixed in.
        var stack: [(el: AXUIElement, even: Bool)] = []      // even: inside a part set in even-width digits
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] where stack.isEmpty {
            var one: CFTypeRef?
            if AXUIElementCopyAttributeValue(root, attr as CFString, &one) == .success, let w = one,
               CFGetTypeID(w) == AXUIElementGetTypeID() {
                let win = w as! AXUIElement
                var mini: CFTypeRef?
                AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &mini)
                if (mini as? Bool) != true { stack.append((win, false)) }
            }
        }
        let until = Date().addingTimeInterval(deadline)
        while let item = stack.popLast() {
            let el = item.el
            var even = item.even
            if out.visited >= limit { out.timedOut = true; break }
            if out.visited % 25 == 0 && Date() > until { out.timedOut = true; break }
            out.visited += 1
            let role = string(el, kAXRoleAttribute) ?? ""
            if role == "AXBusyIndicator" {
                out.spinning += 1; out.kinds.insert(role)
            } else if role == "AXProgressIndicator" {
                out.kinds.insert("(" + role + ")")    // only noted: a bar that shows how full something is doesn't move
            }
            var busy: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, "AXElementBusy" as CFString, &busy) == .success, (busy as? Bool) == true {
                out.busy += 1; out.kinds.insert("busy " + role)
            }
            var classes: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, "AXDOMClassList" as CFString, &classes) == .success,
               let list = classes as? [String] {
                if list.contains("tabular-nums") { even = true }
                for c in list.map({ $0.lowercased() }) {
                    if isSpinClass(c) { out.spinning += 1; out.kinds.insert(c); break }
                    if isMotionClass(c), plainClass(c) != nil, out.kinds.count < 16 { out.kinds.insert("(" + c + ")") }
                }
            }
            if role == kAXStaticTextRole || role == kAXImageRole || role == kAXGroupRole {
                // Short labels only: their length is asked first, so longer text is never read.
                var n: CFTypeRef?
                let short = role != kAXStaticTextRole
                    || (AXUIElementCopyAttributeValue(el, kAXNumberOfCharactersAttribute as CFString, &n) == .success && ((n as? Int) ?? 99) <= 24)
                if short {
                    for attr in [kAXValueAttribute, kAXDescriptionAttribute] {
                        guard let s = string(el, attr), s.count <= 24 else { continue }
                        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if isSpinGlyph(t) { out.kinds.insert("(turning mark)"); break }
                        if runningWords.contains(t) { out.words += 1; out.kinds.insert("\"" + t + "\""); break }
                        if let secs = clockSeconds(t) { out.clocks.append(secs); break }
                        if let v = percentValue(t) {
                            out.percents.append(v)
                            if even { out.progress.append(v) }
                            break
                        }
                    }
                }
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                stack.append(contentsOf: list.map { ($0, even) })   // the last child is taken first: bottom of the page first
            }
        }
        return out
    }

    /// The chats in the side list, each with what its row says beyond the chat's name. Claude adds
    /// a few words to a chat's row while it is writing ("Running"), waiting for you ("Awaiting
    /// input") or has an answer you haven't read yet ("Unread response", the blue dot). The words
    /// are read from the row's label: the chat's name, a space, then the words. Names of chats are
    /// only compared here and never kept.
    static func chatRows(pid: pid_t, limit: Int = 3000, deadline: TimeInterval = 0.5) -> (rows: [String: String], cut: Bool) {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        var stack: [AXUIElement] = []
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] where stack.isEmpty {
            var one: CFTypeRef?
            if AXUIElementCopyAttributeValue(root, attr as CFString, &one) == .success, let w = one,
               CFGetTypeID(w) == AXUIElementGetTypeID() { stack.append(w as! AXUIElement) }
        }
        var rows: [String: String] = [:]
        var visited = 0
        let until = Date().addingTimeInterval(deadline)
        while let el = stack.popLast() {
            if visited >= limit || (visited % 25 == 0 && Date() > until) { return (rows, true) }
            visited += 1
            if string(el, kAXRoleAttribute) == "AXLink", let path = linkPath(el), path.hasPrefix("/chat/") {
                if rows[path] == nil { rows[path] = rowWords(el) }
                continue                                   // what is inside a row is read by rowWords
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                stack.append(contentsOf: list.reversed())  // first child first: the side list comes early
            }
        }
        return (rows, false)
    }

    private static func linkPath(_ el: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, "AXURL" as CFString, &value) == .success, let value else { return nil }
        let text = CFGetTypeID(value) == CFURLGetTypeID() ? (value as! URL).absoluteString : (value as? String ?? "")
        return URL(string: text)?.path
    }

    /// The words a chat's row adds after the chat's name, or "" when it adds none.
    static func rowWords(_ link: AXUIElement) -> String {
        let label = [kAXDescriptionAttribute, kAXTitleAttribute].lazy.compactMap { string(link, $0) }
            .first { !$0.isEmpty } ?? ""
        guard !label.isEmpty else { return "" }
        var shown = "", stack = [link], n = 0
        while let el = stack.popLast(), n < 30 {
            n += 1
            if string(el, kAXRoleAttribute) == kAXStaticTextRole, let t = string(el, kAXValueAttribute) { shown += t }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] { stack.append(contentsOf: list.reversed()) }
        }
        return extraWords(label: label, shown: shown)
    }

    /// "Plan for Monday Unread response" with the name "Plan for Monday" shown gives "Unread response".
    static func extraWords(label: String, shown: String) -> String {
        let name = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, label.count > name.count, label.hasPrefix(name) else { return "" }
        let rest = label.dropFirst(name.count).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return rest.count <= 40 ? rest : ""
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
