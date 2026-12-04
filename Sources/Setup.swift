import Cocoa

/// The first start after installing: everything the pets need is asked for in one window, so
/// nobody has to look for it in the menu. It is offered once, and only for what is still missing.
/// Later the same things live in the menu ("Підключення" and "Запускати разом із Mac").
enum Setup {
    enum Step: String { case claude, codex, chats, login }

    static let offeredKey = "setupOffered"

    /// What this Mac still lacks.
    static func missing(accessibility: Bool) -> [Step] {
        var steps: [Step] = []
        if !HookInstaller.isInstalled { steps.append(.claude) }
        // Only where Codex has been used; without it the chef still shows working and done.
        if CodexHookInstaller.isAvailable, !CodexHookInstaller.isInstalled { steps.append(.codex) }
        if !accessibility { steps.append(.chats) }
        if !LoginItem.isOn { steps.append(.login) }
        return steps
    }

    static func title(_ step: Step) -> String {
        switch step {
        case .claude: return tr("Підключити Claude (невеликий скрипт у налаштуваннях Claude Code)",
                                "Connect Claude (a small script in Claude Code's settings)")
        case .codex: return tr("Підключити Codex (щоб бачити, коли він чекає на дозвіл)",
                               "Connect Codex (to see when it's waiting for your permission)")
        case .chats: return tr("Бачити звичайні чати Claude і ChatGPT (дозвіл «Доступність»)",
                               "See regular Claude and ChatGPT chats (the Accessibility permission)")
        case .login: return tr("Запускати разом із Mac", "Open at login")
        }
    }

    /// The window: one tick per step, all ticked to begin with.
    static func window(for steps: [Step]) -> (alert: NSAlert, boxes: [NSButton]) {
        let alert = NSAlert()
        alert.messageText = tr("Налаштувати AI Duo?", "Set up AI Duo?")
        var text = [tr("Щоб герої показували, що роблять Claude і ChatGPT, потрібно ось що. Зніми галочку з того, чого не хочеш.",
                       "For the pets to show what Claude and ChatGPT are doing, this is what's needed. Untick anything you don't want.")]
        if steps.contains(.chats) {
            text.append(tr("«Доступність» macOS дозволяє вмикати лише вручну: відкриється потрібна сторінка, там увімкни AI Duo.",
                           "macOS only lets you switch Accessibility on by hand: the right page will open, turn AI Duo on there."))
        }
        if steps.contains(.claude) {
            text.append(tr("Сесії Claude, які вже відкриті, після цього треба перезапустити.",
                           "Restart any Claude sessions that are already open afterwards."))
        }
        if steps.contains(.codex) {
            text.append(tr("Codex запускає новий скрипт лише після твого підтвердження: у ChatGPT відкрий «Налаштування…» → «Програмування» → «Хуки» → «Конфігурація користувача» й натисни «Довіряти». Якщо там порожньо, підказка є в меню AI Duo → «Підключення».",
                           "Codex runs a new script only after you approve it: in ChatGPT open Settings… → Coding → Hooks → User config and click Trust. If that page is empty, the AI Duo menu → Connections tells what to do."))
        }
        text.append(tr("Усе можна змінити пізніше в меню AI Duo.", "You can change all of this later in the AI Duo menu."))
        alert.informativeText = text.joined(separator: "\n\n")
        let boxes = steps.map { step -> NSButton in
            let box = NSButton(checkboxWithTitle: title(step), target: nil, action: nil)
            box.state = .on
            return box
        }
        let stack = NSStackView(views: boxes)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setFrameSize(stack.fittingSize)
        alert.accessoryView = stack
        alert.addButton(withTitle: tr("Налаштувати", "Set up"))
        alert.addButton(withTitle: tr("Не зараз", "Not now"))
        return (alert, boxes)
    }
}
