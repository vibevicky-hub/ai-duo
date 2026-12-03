import Cocoa
import ApplicationServices

/// Looks inside an app's windows for its "Stop" button, which chat apps show while an answer is
/// being written. Used for ordinary chats in the Claude and ChatGPT apps. Needs the Accessibility
/// permission. Only the names of buttons are read, never the text of a chat.
enum StopButton {
    private static let lock = NSLock()
    private static var opened: Set<pid_t> = []              // asked to expose its window contents
    private static var enhanced: Set<pid_t> = []            // asked the stronger way (Chromium apps)
    private static var spot: [pid_t: AXUIElement] = [:]     // the box around the Stop button, once found
    private static var lastFullLook: [pid_t: Date] = [:]

    /// `writing`: true = a Stop button is showing, false = none, nil = couldn't tell this time
    /// (the app was too slow to answer). `visited` and `labels` are for the troubleshooting files.
    static func scan(pid: pid_t) -> (writing: Bool?, visited: Int, labels: [String]) {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        lock.lock()
        let firstLook = !opened.contains(pid)
        if firstLook { opened.insert(pid) }
        let box = spot[pid]
        let lastFull = lastFullLook[pid] ?? .distantPast
        lock.unlock()
        if firstLook {
            // Electron apps (like Claude) only expose their window contents after this.
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }

        // 1. A quick look where the Stop button was last time. When it's gone from there, the answer is
        //    finished, without walking a long conversation again. Every few seconds the whole window is
        //    checked anyway, in case an answer is being written somewhere else.
        if let box {
            let r = search(box, limit: 400, deadline: 0.5)
            if r.found, let button = r.button, inOpenWindow(button) { return (true, r.visited, r.labels) }
            if r.found {
                // A leftover of a closed or minimized window: forget that place.
                lock.lock(); spot[pid] = nil; lock.unlock()
                return (false, r.visited, r.labels)
            }
            if r.boxAlive && Date().timeIntervalSince(lastFull) < 6 { return (false, r.visited, r.labels) }
            if !r.boxAlive { lock.lock(); spot[pid] = nil; lock.unlock() }
        }

        // 2. The whole window.
        let r = search(root, limit: 8000, deadline: 3)
        lock.lock()
        lastFullLook[pid] = Date()
        if let button = r.button, let box = ancestor(of: button, levels: 3) { spot[pid] = box }
        // (Only when a window is actually open: a minimized window shows nothing anyway.)
        let tryHarder = !r.sawPage && !enhanced.contains(pid) && hasOpenWindow(pid)
        if tryHarder { enhanced.insert(pid) }
        lock.unlock()
        if tryHarder {
            // Some Chromium-based apps (like ChatGPT) keep their contents closed until asked this way.
            AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        if r.found { return (true, r.visited, r.labels) }
        return (r.timedOut ? nil : false, r.visited, r.labels)
    }

    private struct Result {
        var found = false, button: AXUIElement? = nil, visited = 0, labels: [String] = []
        var sawPage = false, timedOut = false, boxAlive = false
    }

    private static func search(_ start: AXUIElement, limit: Int, deadline: TimeInterval) -> Result {
        var r = Result()
        r.boxAlive = string(start, kAXRoleAttribute) != nil
        let until = Date().addingTimeInterval(deadline)
        var queue: [AXUIElement] = [start]
        var head = 0
        while head < queue.count && head < limit {
            if head % 50 == 0 && Date() > until { r.timedOut = true; break }
            let el = queue[head]
            head += 1
            let role = string(el, kAXRoleAttribute)
            if role == "AXWebArea" { r.sawPage = true }
            if role == kAXButtonRole {
                let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXIdentifierAttribute]
                    .compactMap { string(el, $0) }.joined(separator: " ").lowercased()
                if r.labels.count < 60 && !label.isEmpty && !r.labels.contains(label) { r.labels.append(label) }
                if isStop(label) { r.found = true; r.button = el; break }
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                // Last children first: the message box with its Stop button sits at the bottom of the
                // window, after the whole conversation, so this finds it much sooner in long chats.
                queue.append(contentsOf: list.reversed())
            }
        }
        r.visited = head
        return r
    }

    private static func ancestor(of el: AXUIElement, levels: Int) -> AXUIElement? {
        var current = el
        for _ in 0..<levels {
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let p = parent, CFGetTypeID(p) == AXUIElementGetTypeID() else { break }
            current = p as! AXUIElement
        }
        return current
    }

    /// The button belongs to a window that is open (not closed, not minimized).
    private static func inOpenWindow(_ el: AXUIElement) -> Bool {
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXWindowAttribute as CFString, &window) == .success,
              let w = window, CFGetTypeID(w) == AXUIElementGetTypeID() else { return false }
        var mini: CFTypeRef?
        AXUIElementCopyAttributeValue(w as! AXUIElement, kAXMinimizedAttribute as CFString, &mini)
        return (mini as? Bool) != true
    }

    private static func hasOpenWindow(_ pid: pid_t) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        return windows.contains { w in
            var mini: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &mini)
            return (mini as? Bool) != true
        }
    }

    /// Window titles and whether each is minimized, for the troubleshooting files.
    static func windowsSummary(pid: pid_t) -> String {
        let root = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return "windows: ?" }
        let parts = windows.map { w -> String in
            var mini: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &mini)
            let title = string(w, kAXTitleAttribute) ?? ""
            return "\"\(title.prefix(30))\"" + ((mini as? Bool) == true ? " (minimized)" : "")
        }
        return "windows: \(windows.count) " + parts.joined(separator: ", ")
    }

    static func isStop(_ label: String) -> Bool {
        guard label.contains("stop") || label.contains("зупин") || label.contains("останов") else { return false }
        // Not the voice or dictation buttons.
        return !label.contains("record") && !label.contains("voice") && !label.contains("dictat")
            && !label.contains("запис") && !label.contains("голос")
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
