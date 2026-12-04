import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let bar = BarController()
    let claude = ClaudeWatcher()
    let chatgpt = ChatGPTWatcher()
    private var statusItem: NSStatusItem!
    private var refreshTimer: Timer?
    private var awake: NSObjectProtocol?
    private var lastMoods: [Pet: Mood] = [:]


    let notch = NotchController()
    private var activeMode: DisplayMode?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Paths.prepare()
        LoginItem.refresh()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Brand.menuBar()
        statusItem.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let tap: (Pet) -> Void = { [weak self] pet in
            pet == .claude ? self?.claude.open() : self?.chatgpt.open()
        }
        bar.petView.onTap = tap
        notch.view.onTap = tap
        applyDisplayMode()
        claude.start()
        chatgpt.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = app.bundleIdentifier else { return }
            self?.claude.appActivated(id)
            self?.chatgpt.appActivated(id)
            if self?.activeMode == .touchbar { self?.bar.reassert() }      // something may have pushed it off
        }

        // The pets must keep up while a menu is open and while the app sits unseen in the background:
        // the timer runs in every run-loop mode, and macOS is told not to put the app to sleep
        // ("App Nap" slows a hidden app's timers down to one tick in many seconds).
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        refreshTimer = t
        awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep], reason: "Following Claude and ChatGPT as they work")
        if CommandLine.arguments.contains("--demo") { startDemo() }
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if activeMode == .touchbar { bar.teardown() }
    }

    // MARK: - Where the pets live

    private var chosenMode: DisplayMode {
        get { DisplayMode(rawValue: UserDefaults.standard.string(forKey: "display") ?? "") ?? .auto }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "display") }
    }

    private func applyDisplayMode(_ forced: DisplayMode? = nil) {
        let mode = forced ?? chosenMode.resolved
        guard mode != activeMode else { return }
        switch activeMode {
        case .touchbar: bar.teardown()
        case .notch: notch.stop()
        default: break
        }
        switch mode {
        case .touchbar: bar.setup()
        case .notch: notch.start()
        default: break
        }
        activeMode = mode
        autoHidden = false                       // the new display starts shown; the policy re-applies
        statusItem.button?.title = ""
    }

    private var demo: Demo?

    @objc private func startDemo() {
        demo?.stop()
        demo = Demo(returnTo: chosenMode.resolved)
    }

    private func refresh() {
        Timeline.tick()
        Presence.tick()
        if let d = demo {
            if let now = d.now() {
                if activeMode != now.step.mode { applyDisplayMode(now.step.mode) }
                show(now.claude, now.chatgpt, policy: false)
                return
            }
            demo = nil
            applyDisplayMode(d.returnTo)                  // back to how it was
        }
        let c = claude.status
        let g = chatgpt.status
        // Working animations run from the start of the job, not from the last little pause.
        if c.mood == .working, let start = claude.runStart { MoodClock.shared.anchor(.claude, .working, at: start) }
        if g.mood == .working, let start = chatgpt.runStart { MoodClock.shared.anchor(.chatgpt, .working, at: start) }
        show(c, g, policy: true)
        for (pet, mood) in [(Pet.claude, c.mood), (.chatgpt, g.mood)] {
            if let old = lastMoods[pet], old != mood {
                Timeline.note("\(pet.rawValue) pet: \(old) -> \(mood)")
                Sounds.moodChanged(pet, from: old, to: mood)
            }
            lastMoods[pet] = mood
        }
    }

    /// Both pets side by side, animated, for the menu bar mode.
    private func menuBarPets(_ c: PetStatus, _ g: PetStatus) -> NSImage {
        PetPainter.menuBarImage(claude: c.mood, chatgpt: g.mood)
    }

    /// Puts the two statuses on whichever display is active.
    private func show(_ c: PetStatus, _ g: PetStatus, policy: Bool) {
        let attention = c.mood.needsYou || g.mood.needsYou
        if policy { applyShowPolicy(c, g) } else if autoHidden { autoHidden = false; if activeMode == .touchbar { bar.policyHidden = false } }
        if activeMode == .touchbar, Date().timeIntervalSince(lastReassert) > 15 {
            lastReassert = Date()
            bar.reassert()
        }
        switch activeMode {
        case .touchbar:
            bar.petView.claude = c
            bar.petView.chatgpt = g
            bar.setAttention(attention)
        case .notch:
            notch.view.claude = c
            notch.view.chatgpt = g
        default:
            break
        }
        if activeMode == .menubar && !autoHidden {
            statusItem.button?.image = menuBarPets(c, g)
            let urgent = [c, g].first { $0.mood == .permission || $0.mood == .question }
            let title = urgent.map { " " + String($0.text.prefix(28)) } ?? ""
            if statusItem.button?.title != title { statusItem.button?.title = title }
        } else {
            statusItem.button?.image = Brand.menuBar(alert: attention)
        }
    }

    // MARK: - Staying out of the way

    private var autoHidden = false
    private var lastReassert = Date()
    private var fullScreenNow = false
    private var fullScreenCheckedAt = Date.distantPast
    private var doneAt: [Pet: Date] = [:]

    /// Hides the pets (or brings them back) following "Коли показувати" in the menu.
    private func applyShowPolicy(_ c: PetStatus, _ g: PetStatus) {
        let now = Date()
        for (pet, s) in [(Pet.claude, c), (.chatgpt, g)] where s.mood == .done && lastMoods[pet] != .done {
            doneAt[pet] = now
        }
        if now.timeIntervalSince(fullScreenCheckedAt) > 1 {
            fullScreenNow = FullScreen.frontAppIsFullScreen()
            fullScreenCheckedAt = now
        }
        let waiting = [c, g].contains { $0.mood == .permission || $0.mood == .question }
        let justDone = doneAt.values.contains { now.timeIntervalSince($0) < 10 }
        let hide: Bool
        switch ShowPolicy.current {
        case .always: hide = false
        case .smart: hide = fullScreenNow && !waiting && !justDone
        case .whenNeeded: hide = !(waiting || c.mood == .done || g.mood == .done)
        }
        guard hide != autoHidden else { return }
        autoHidden = hide
        Timeline.note(hide ? "pets hidden (\(ShowPolicy.current.rawValue): a video, slideshow or call is on, or nothing needs you)"
                           : "pets shown again")
        switch activeMode {
        case .touchbar:
            // Hidden = the app's own Touch Bar comes back (e.g. the video scrubber).
            bar.policyHidden = hide
        case .notch: notch.setHidden(hide)
        case .menubar:
            statusItem.button?.title = ""
            if hide { statusItem.button?.image = Brand.menuBar() }
        default: break
        }
    }

    // MARK: - Menu bar

    /// The menu: what the two are doing, then only a few everyday choices. Setup steps live under
    /// "Підключення"; your own phrases are one click away.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector?, checked: Bool = false, value: String? = nil) -> NSMenuItem {
            let it = NSMenuItem(title: title, action: action, keyEquivalent: "")
            it.target = self
            it.state = checked ? .on : .off
            it.representedObject = value
            return it
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu()
            items.forEach { m.addItem($0) }
            it.submenu = m
            return it
        }

        // What the two are up to.
        let c = claude.status, g = chatgpt.status
        for (pet, s, action) in [(Pet.claude, c, #selector(openClaude)), (.chatgpt, g, #selector(openChatGPT))] {
            let what = s.mood == .off ? tr("не відкритий", "not open") : s.mood > .idle ? s.text : tr("відпочиває", "resting")
            let it = item("\(Texts.label(pet)): \(what)", action)
            it.image = PetPainter.image(pet, mood: s.mood, height: 18)
            it.toolTip = s.detail
            menu.addItem(it)
        }
        let meme = NSMenuItem(title: tr("Мем дня: ", "Meme of the day: ") + Jokes.current(), action: nil, keyEquivalent: "")
        meme.isEnabled = false
        menu.addItem(meme)
        menu.addItem(.separator())

        // Everyday choices.
        menu.addItem(submenu(tr("Де показувати", "Where to show"), DisplayMode.allCases.map { mode in
            var title = mode == .auto ? tr("Автоматично (зараз: \(DisplayMode.auto.resolved.title))", "Automatic (now: \(DisplayMode.auto.resolved.title))") : mode.title
            if !mode.isAvailable { title += tr(" (на цьому Mac немає)", " (not on this Mac)") }
            return item(title, mode.isAvailable ? #selector(chooseDisplay(_:)) : nil,
                        checked: mode == chosenMode.resolvedChoice, value: mode.rawValue)
        }))
        menu.addItem(submenu(tr("Коли показувати", "When to show"), ShowPolicy.allCases.map { p in
            item(p.title, #selector(chooseShowPolicy(_:)), checked: p == ShowPolicy.current, value: p.rawValue)
        }))
        menu.addItem(submenu(tr("Звуки", "Sounds"), [
            item(tr("Увімкнені", "On"), #selector(setSounds(_:)), checked: Sounds.enabled, value: "on"),
            item(tr("Вимкнені", "Off"), #selector(setSounds(_:)), checked: !Sounds.enabled, value: "off"),
            .separator(),
        ] + [Pet.claude, .chatgpt].flatMap { pet in
            Sounds.Event.allCases.map { ev in
                item(tr("Послухати: ", "Play: ") + Sounds.title(pet, ev), #selector(previewSound(_:)), value: pet.rawValue + "_" + ev.rawValue)
            }
        }))
        menu.addItem(submenu("Мова · Language", Lang.allCases.map { l in
            item(l.title, #selector(chooseLanguage(_:)), checked: l == Lang.choice, value: l.rawValue)
        }))
        menu.addItem(item(tr("Запускати разом із Mac", "Open at login"), #selector(toggleLoginItem), checked: LoginItem.isOn))
        if activeMode == .touchbar {
            menu.addItem(item(bar.userHidden ? tr("Показати на Touch Bar", "Show on Touch Bar") : tr("Сховати з Touch Bar", "Hide from Touch Bar"), #selector(toggleBar)))
        }
        menu.addItem(.separator())

        // One-time setup, and your own phrases.
        menu.addItem(submenu(tr("Підключення", "Connections"), [
            item(HookInstaller.isInstalled ? tr("Claude: підключено ✓", "Claude: connected ✓") : tr("Підключити Claude…", "Connect Claude…"), #selector(toggleHooks)),
            item(chatgpt.accessibilityAllowed ? tr("Звичайні чати Claude і ChatGPT: стежу ✓", "Regular Claude and ChatGPT chats: watching ✓") : tr("Стежити за звичайними чатами Claude і ChatGPT…", "Watch regular Claude and ChatGPT chats…"),
                 #selector(askAccessibility)),
        ]))
        menu.addItem(item(demo == nil ? tr("Показати, як це працює", "Show how it works") : tr("Демо триває…", "Demo running…"), demo == nil ? #selector(startDemo) : nil))
        menu.addItem(.separator())
        menu.addItem(item(tr("Вийти з AI Duo", "Quit AI Duo"), #selector(quit)))
    }

    @objc private func toggleBar() { bar.toggle() }
    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let l = Lang(rawValue: raw) else { return }
        Lang.choice = l
    }
    @objc private func setSounds(_ sender: NSMenuItem) { Sounds.enabled = (sender.representedObject as? String) == "on" }
    @objc private func previewSound(_ sender: NSMenuItem) {
        let parts = (sender.representedObject as? String ?? "").split(separator: "_").map(String.init)
        guard parts.count == 2, let pet = Pet(rawValue: parts[0]), let ev = Sounds.Event(rawValue: parts[1]) else { return }
        Sounds.play(pet, ev, preview: true)
    }
    @objc private func chooseShowPolicy(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let p = ShowPolicy(rawValue: raw) else { return }
        ShowPolicy.current = p
    }
    @objc private func openClaude() { claude.open() }
    @objc private func openChatGPT() { chatgpt.open() }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = DisplayMode(rawValue: raw) else { return }
        chosenMode = mode
        applyDisplayMode()
    }

    @objc private func toggleHooks() {
        let installed = HookInstaller.isInstalled
        let alert = NSAlert()
        alert.messageText = installed ? tr("Відключити AI Duo від Claude?", "Disconnect AI Duo from Claude?") : tr("Підключити AI Duo до Claude?", "Connect AI Duo to Claude?")
        alert.informativeText = installed
            ? tr("Програма прибере свої записи з ~/.claude/settings.json.", "AI Duo will remove its entries from ~/.claude/settings.json.")
            : tr("Програма додасть невеликий скрипт у ~/.claude/settings.json, щоб Claude повідомляв, що він робить. " +
                 "Це працює і в застосунку Claude, і в Терміналі. Копія налаштувань збережеться поруч. " +
                 "Сесії Claude, які вже відкриті, треба перезапустити.",
                 "AI Duo will add a small script to ~/.claude/settings.json so Claude can tell it what it's doing. " +
                 "It works in the Claude app and in Terminal. A copy of your settings is saved next to it. " +
                 "Restart any Claude sessions that are already open.")
        alert.addButton(withTitle: installed ? tr("Відключити", "Disconnect") : tr("Підключити", "Connect"))
        alert.addButton(withTitle: tr("Скасувати", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            installed ? try HookInstaller.uninstall() : try HookInstaller.install()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func askAccessibility() {
        chatgpt.requestAccessibility()
        // Straight to Privacy & Security → Accessibility (the link changed in macOS 13).
        let link = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 13, minorVersion: 0, patchVersion: 0))
            ? "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
            : "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    @objc private func toggleLoginItem() {
        do {
            let on = !LoginItem.isOn
            try LoginItem.set(on)
            Timeline.note("open at login: \(on ? "on" : "off")")
        } catch {
            let alert = NSAlert()
            alert.messageText = tr("Не вдалося змінити автозапуск", "Couldn't change the login setting")
            alert.informativeText = error is LoginItem.Problem ? error.localizedDescription
                : tr("macOS не дозволила. Перевір «Системні параметри» → «Загальні» → «Елементи входу»: можливо, AI Duo там вимкнено.",
                     "macOS didn't allow it. Check System Settings → General → Login Items: AI Duo may be switched off there.")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func toggleMemeOfTheDay() { PetBarView.memeOfTheDay.toggle() }

    @objc private func openCharacters() {
        Sprites.shared.reload()
        NSWorkspace.shared.open(Paths.characters)
    }


    @objc private func quit() { NSApp.terminate(nil) }
}
