import Cocoa
import ApplicationServices

/// Looks inside an app's windows for its "Stop" button, which chat apps show while an answer is
/// being written. Used for ordinary chats in the Claude and ChatGPT apps. Needs the Accessibility
/// permission. Only the names of buttons are read, never the text of a chat.
enum StopButton {
    private static var enabledManualAX: Set<pid_t> = []
    private static let lock = NSLock()

    /// `writing`: a Stop button was found. `visited` and `labels` are for the troubleshooting files.
    static func scan(pid: pid_t) -> (writing: Bool, visited: Int, labels: [String]) {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.5)
        lock.lock()
        let firstLook = !enabledManualAX.contains(pid)
        if firstLook { enabledManualAX.insert(pid) }
        lock.unlock()
        if firstLook {
            // Electron-based apps (like Claude) only expose their UI after this.
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        let limit = 8000
        var queue: [AXUIElement] = [root]
        var head = 0
        var labels: [String] = []
        while head < queue.count && head < limit {
            let el = queue[head]
            head += 1
            if string(el, kAXRoleAttribute) == kAXButtonRole {
                let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXIdentifierAttribute]
                    .compactMap { string(el, $0) }.joined(separator: " ").lowercased()
                if labels.count < 60 && !label.isEmpty && !labels.contains(label) { labels.append(label) }
                if isStop(label) { return (true, head, labels) }
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                // Last children first: the message box with its Stop button sits at the bottom of the
                // window, after the whole conversation, so this finds it much sooner in long chats.
                queue.append(contentsOf: list.reversed())
            }
        }
        return (false, head, labels)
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
