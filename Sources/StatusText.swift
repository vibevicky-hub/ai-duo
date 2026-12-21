import Cocoa

/// "Мізкує…  Читає файли · 12с": a bold title (with running dots while working)
/// and a quieter subtitle, drawn the same way on the Touch Bar and in the notch.
enum StatusText {
    static let titleFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let subFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let subColor = NSColor(white: 1, alpha: 0.6)
    static let gap: CGFloat = 10

    private static func titleString(_ s: String, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: titleFont, .foregroundColor: color])
    }

    private static func subString(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: subFont, .foregroundColor: subColor])
    }

    /// Width the title takes; with dots it reserves room for "..." so centred text doesn't wobble.
    private static func titleWidth(_ title: String, dots: Int) -> CGFloat {
        ceil(titleString(title + (dots >= 0 ? "..." : ""), .white).size().width)
    }

    static func width(title: String, dots: Int, sub: String) -> CGFloat {
        let t = titleWidth(title, dots: dots)
        return sub.isEmpty ? t : t + gap + ceil(subString(sub).size().width)
    }

    /// Draws starting at `x`, vertically centred on `midY`, never wider than `maxWidth`.
    static func draw(title: String, dots: Int, sub: String, color: NSColor, x: CGFloat, midY: CGFloat, maxWidth: CGFloat,
                     alpha: CGFloat = 1) {
        guard maxWidth > 10 else { return }
        var tw = titleWidth(title, dots: dots)
        var sw = sub.isEmpty ? 0 : ceil(subString(sub).size().width)
        if tw + (sw > 0 ? gap + sw : 0) > maxWidth {
            sw = max(0, maxWidth - tw - gap)
            if sw < 40 { sw = 0 }                 // no room: drop the subtitle
            tw = min(tw, maxWidth - (sw > 0 ? sw + gap : 0))
        }
        let opts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let full = dots >= 0 ? title + String(repeating: ".", count: dots) : title
        let t = titleString(full, color.withAlphaComponent(color.alphaComponent * alpha))
        let th = t.size().height
        t.draw(with: NSRect(x: x, y: midY - th / 2, width: tw, height: th), options: opts)
        if sw > 0 {
            let s = NSAttributedString(string: sub, attributes: [.font: subFont,
                                                                 .foregroundColor: subColor.withAlphaComponent(subColor.alphaComponent * alpha)])
            let sh = s.size().height
            s.draw(with: NSRect(x: x + tw + gap, y: midY - sh / 2 + 1, width: sw, height: sh), options: opts)
        }
    }
}

/// Ukrainian wording for what Claude is busy with.
enum Words {
    static func doing(_ tool: String) -> String {
        switch tool {
        case "": return tr("Думає", "Thinking")
        case "Bash", "BashOutput", "KillShell": return tr("Запускає команду", "Running a command")
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return tr("Редагує файли", "Editing files")
        case "Read": return tr("Читає файли", "Reading files")
        case "Grep", "Glob", "LS": return tr("Шукає в коді", "Searching the code")
        case "WebFetch", "WebSearch": return tr("Шукає в інтернеті", "Searching the web")
        case "Task", "Agent": return tr("Кличе помічника", "Calling a helper")
        case "TodoWrite": return tr("Планує", "Planning")
        case "AskUserQuestion": return tr("Питає тебе", "Asking you")
        case "ChatReply": return tr("Пише відповідь", "Writing the answer")
        case "ChatReplyAway": return tr("Пише відповідь у фоні", "Writing the answer in the background")
        case "CloudThreads": return tr("Працюють гілки проєкту", "Project threads are running")
        default: return tool.hasPrefix("mcp__") ? tr("Користується інструментом", "Using a tool") : tool
        }
    }

    /// What Claude asks permission for: "хоче запустити команду".
    static func wants(_ tool: String) -> String {
        switch tool {
        case "": return ""
        case "Bash", "BashOutput", "KillShell": return tr("хоче запустити команду", "wants to run a command")
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return tr("хоче змінити файли", "wants to edit files")
        case "Read": return tr("хоче прочитати файли", "wants to read files")
        case "WebFetch", "WebSearch": return tr("хоче зайти в інтернет", "wants to go online")
        case "Task", "Agent": return tr("хоче покликати помічника", "wants to call a helper")
        default: return tool.hasPrefix("mcp__") ? tr("хоче скористатися інструментом", "wants to use a tool") : tr("хоче: \(tool)", "wants: \(tool)")
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return tr("\(s)с", "\(s)s") }
        if s < 3600 { return tr("\(s / 60)хв \(s % 60)с", "\(s / 60)m \(s % 60)s") }
        return tr("\(s / 3600)год \(s % 3600 / 60)хв", "\(s / 3600)h \(s % 3600 / 60)m")
    }
}

/// A label that changes at most every `hold` seconds, so quick back-and-forth
/// ("Думає" → "Запускає команду" → "Думає"…) doesn't flicker.
struct SteadyLabel {
    private(set) var value = ""
    private var since = Date.distantPast
    var hold: TimeInterval = 4

    mutating func update(_ new: String) -> String {
        if new != value && Date().timeIntervalSince(since) >= hold {
            value = new
            since = Date()
        }
        return value
    }
}
