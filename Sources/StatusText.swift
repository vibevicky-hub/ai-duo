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
        case "": return "Думає"
        case "Bash", "BashOutput", "KillShell": return "Запускає команду"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Редагує файли"
        case "Read": return "Читає файли"
        case "Grep", "Glob", "LS": return "Шукає в коді"
        case "WebFetch", "WebSearch": return "Шукає в інтернеті"
        case "Task", "Agent": return "Кличе помічника"
        case "TodoWrite": return "Планує"
        case "AskUserQuestion": return "Питає тебе"
        default: return tool.hasPrefix("mcp__") ? "Користується інструментом" : tool
        }
    }

    /// What Claude asks permission for: "хоче запустити команду".
    static func wants(_ tool: String) -> String {
        switch tool {
        case "": return ""
        case "Bash", "BashOutput", "KillShell": return "хоче запустити команду"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "хоче змінити файли"
        case "Read": return "хоче прочитати файли"
        case "WebFetch", "WebSearch": return "хоче зайти в інтернет"
        case "Task", "Agent": return "хоче покликати помічника"
        default: return tool.hasPrefix("mcp__") ? "хоче скористатися інструментом" : "хоче: \(tool)"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)с" }
        if s < 3600 { return "\(s / 60)хв \(s % 60)с" }
        return "\(s / 3600)год \(s % 3600 / 60)хв"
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
