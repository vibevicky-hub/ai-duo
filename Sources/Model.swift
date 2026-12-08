import Cocoa

/// The app's language: Ukrainian or English (phrases of the day, the pets' phrases and the menus).
/// By default it follows the Mac's language: Ukrainian on a Ukrainian Mac, English everywhere else.
enum Lang: String, CaseIterable {
    case auto, uk, en

    static var choice: Lang {
        get { Lang(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .auto }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "language") }
    }

    static var current: Lang {
        switch choice {
        case .uk, .en: return choice
        case .auto: return (Locale.preferredLanguages.first ?? "").hasPrefix("uk") ? .uk : .en
        }
    }

    var title: String {
        switch self {
        case .auto: return "Як у системі · Same as the Mac"
        case .uk: return "Українська"
        case .en: return "English"
        }
    }

    /// The phrases file for this language.
    var textsFile: String { self == .en ? "texts-en.txt" : "texts.txt" }
}

/// Ukrainian or English text, following the chosen language.
func tr(_ uk: String, _ en: String) -> String { Lang.current == .uk ? uk : en }

enum Pet: String {
    case claude, chatgpt
}

/// What a pet is doing. Higher rank wins when several sessions are combined.
enum Mood: Int, Comparable {
    case off = 0, idle, done, working, question, permission

    static func < (a: Mood, b: Mood) -> Bool { a.rawValue < b.rawValue }

    /// Which sprite animation to play.
    var spriteState: String {
        switch self {
        case .off, .idle: return "idle"
        case .working: return "work"
        case .question, .permission: return "wait"
        case .done: return "done"
        }
    }

    var needsYou: Bool { self == .question || self == .permission || self == .done }
}

struct PetStatus: Equatable {
    var mood: Mood = .off
    var text: String = ""      // main phrase (title)
    var sub: String = ""       // quieter second part: what it's doing, how long
    var dots: Int = -1         // 0...3 running dots after the title while working, -1 = none
    var detail: String = ""    // shown when the pet is held
    var count: Int = 0         // sessions in this mood
}

/// Where the pets live. Auto picks Touch Bar, then notch, then the menu bar.
enum DisplayMode: String, CaseIterable {
    case auto, touchbar, notch, menubar

    var title: String {
        switch self {
        case .auto: return tr("Автоматично", "Automatic")
        case .touchbar: return "Touch Bar"
        case .notch: return tr("Біля чубчика", "Around the notch")
        case .menubar: return tr("У рядку меню", "In the menu bar")
        }
    }

    /// Whether this Mac has it: a Touch Bar, a real notch (the menu bar is everywhere).
    var isAvailable: Bool {
        switch self {
        case .touchbar: return Self.hasTouchBar
        case .notch: return NotchGeometry.mainScreenHasNotch
        default: return true
        }
    }

    /// The menu tick: the choice itself, or "automatic" when the choice isn't on this Mac.
    var resolvedChoice: DisplayMode { isAvailable ? self : .auto }

    /// What to actually use. A choice this Mac doesn't have (say, the notch on a Mac without one,
    /// where a drawn island would sit on top of other apps' menus) falls back to automatic.
    var resolved: DisplayMode {
        if self != .auto && isAvailable { return self }
        if Self.hasTouchBar { return .touchbar }
        if NotchGeometry.mainScreenHasNotch { return .notch }
        return .menubar
    }

    static let hasTouchBar: Bool = {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-x", "TouchBarServer"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }()
}

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let support = home.appendingPathComponent("Library/Application Support/TouchPets")
    static let characters = support.appendingPathComponent("characters")
    static let claudeDir = home.appendingPathComponent(".claude/touchpets")
    static let events = claudeDir.appendingPathComponent("events")
    static let hookScript = claudeDir.appendingPathComponent("hook.sh")
    static let claudeSettings = home.appendingPathComponent(".claude/settings.json")
    // Codex (the ChatGPT app and Codex in a terminal): its own folder, and our hook for it.
    static let codexHome = home.appendingPathComponent(".codex")
    static let codexHooks = codexHome.appendingPathComponent("hooks.json")
    static let codexConfig = codexHome.appendingPathComponent("config.toml")
    static let codexHookScript = claudeDir.appendingPathComponent("codex-hook.sh")
    static let codexEvents = claudeDir.appendingPathComponent("codex-events")

    static func resource(_ name: String) -> URL? {
        Bundle.main.resourceURL?.appendingPathComponent(name)
    }

    static func prepare() {
        let fm = FileManager.default
        // Only you can read these (the Claude events can contain what you asked Claude).
        for dir in [support, characters, claudeDir, events, codexEvents] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        }
        // Keep the installed Claude hook script in step with this version of the app.
        if HookInstaller.isInstalled, let src = resource("hook.sh") {
            try? fm.removeItem(at: hookScript)
            try? fm.copyItem(at: src, to: hookScript)
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: hookScript.path)
        }
        // The same for the Codex one.
        if CodexHookInstaller.isInstalled { try? CodexHookInstaller.copyScript() }
    }
}

enum Apps {
    static func name(for bundleId: String) -> String {
        switch bundleId {
        case "com.anthropic.claudefordesktop": return tr("застосунок Claude", "Claude app")
        case "com.apple.Terminal": return tr("Термінал", "Terminal")
        case "com.googlecode.iterm2": return "iTerm"
        case "com.microsoft.VSCode": return "VS Code"
        case "com.todesktop.230313mzl4w4u92": return "Cursor"
        case "dev.warp.Warp-Stable": return "Warp"
        case "com.mitchellh.ghostty": return "Ghostty"
        case "com.google.Chrome": return "Chrome"
        case "com.openai.chat", "com.openai.codex": return tr("застосунок ChatGPT", "ChatGPT app")
        default: return bundleId.isEmpty ? tr("невідомо де", "somewhere") : bundleId
        }
    }

    @discardableResult
    static func activate(_ bundleId: String) -> Bool {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
            running.unhide()
            return running.activate(options: [.activateAllWindows])
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
