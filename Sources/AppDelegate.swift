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
        // A newer AI Duo is already running: this one leaves before touching anything (an older
        // copy must not put its older scripts back in place of the newer ones).
        guard SingleCopy.settle() else { exit(0) }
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
        notch.ownIcon = { [weak self] in self?.statusItem.button?.window?.frame }
        applyDisplayMode()
        claude.start()
        chatgpt.start()
        Updater.shared.start()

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
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.offerSetup() }
    }

    /// The first start: ask for everything the pets need in one window (see Setup). A copy still
    /// running from the disk image waits until it is in Applications.
    private func offerSetup() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Setup.offeredKey), LoginItem.isInstalled, demo == nil else { return }
        defaults.set(true, forKey: Setup.offeredKey)
        let steps = Setup.missing(accessibility: chatgpt.accessibilityAllowed)
        guard !steps.isEmpty else { return }
        let (alert, boxes) = Setup.window(for: steps)
        let chosen: [Setup.Step]
        if let answer = ProcessInfo.processInfo.environment["TOUCHPETS_SETUP_ANSWER"] {
            // For tests: the answer comes from outside and no window is shown ("" means "not now").
            chosen = steps.filter { answer.components(separatedBy: ",").contains($0.rawValue) }
        } else {
            NSApp.activate(ignoringOtherApps: true)
            chosen = alert.runModal() == .alertFirstButtonReturn ? zip(steps, boxes).filter { $0.1.state == .on }.map { $0.0 } : []
        }
        Timeline.note("setup offered: \(steps.map { $0.rawValue }.joined(separator: ", ")); chosen: \(chosen.isEmpty ? "nothing" : chosen.map { $0.rawValue }.joined(separator: ", "))")
        var problems: [String] = []
        if chosen.contains(.claude) {
            do { try HookInstaller.install() } catch { problems.append("Claude: " + error.localizedDescription) }
        }
        if chosen.contains(.codex) {
            do { try CodexHookInstaller.install() } catch { problems.append("Codex: " + error.localizedDescription) }
        }
        if chosen.contains(.login) {
            do { try LoginItem.set(true) } catch { problems.append(tr("Запуск разом із Mac: ", "Open at login: ") + error.localizedDescription) }
        }
        if chosen.contains(.chats) { askAccessibility() }
        guard !problems.isEmpty else { return }
        Timeline.note("setup problems: " + problems.joined(separator: "; "))
        let failed = NSAlert()
        failed.messageText = tr("Не все вдалося налаштувати", "Not everything could be set up")
        failed.informativeText = problems.joined(separator: "\n") + "\n\n" + tr("Спробуй ще раз із меню AI Duo.", "Try again from the AI Duo menu.")
        NSApp.activate(ignoringOtherApps: true)
        failed.runModal()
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
        let picture: NSImage
        if activeMode == .menubar && !autoHidden {
            picture = menuBarPets(c, g)
            let urgent = [c, g].first { $0.mood == .permission || $0.mood == .question }
            let title = urgent.map { " " + String($0.text.prefix(28)) } ?? ""
            if statusItem.button?.title != title { statusItem.button?.title = title }
        } else {
            picture = Brand.menuBar(alert: attention)
        }
        statusItem.button?.image = Updater.shared.available != nil ? Brand.withUpdateBadge(picture) : picture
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

        // A new version, first of all.
        let updater = Updater.shared
        if let busy = updater.busy {
            let it = item(busy, nil)
            it.isEnabled = false
            menu.addItem(it)
            menu.addItem(.separator())
        } else if let r = updater.available {
            let it = item(tr("Оновити AI Duo до \(r.version)", "Update AI Duo to \(r.version)"), #selector(offerUpdate))
            if let arrow = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil) {
                if #available(macOS 12.0, *) {
                    it.image = arrow.withSymbolConfiguration(.init(paletteColors: [.white, .systemBlue])) ?? arrow
                } else {
                    it.image = arrow
                }
            }
            menu.addItem(it)
            menu.addItem(.separator())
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
        let meme = NSMenuItem(title: tr("Фраза дня: ", "Phrase of the day: ") + Jokes.current(), action: nil, keyEquivalent: "")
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
            item(!CodexHookInstaller.isInstalled ? tr("Підключити Codex…", "Connect Codex…")
                 : !CodexHookInstaller.isApproved ? tr("Codex: лишилося дозволити в ChatGPT…", "Codex: approve it in ChatGPT…")
                 : CodexHookInstaller.isSwitchedOff ? tr("Codex: вимкнено в ChatGPT…", "Codex: switched off in ChatGPT…")
                 : tr("Codex: підключено ✓", "Codex: connected ✓"), #selector(toggleCodexHook)),
            item(chatgpt.accessibilityAllowed ? tr("Звичайні чати Claude і ChatGPT: стежу ✓", "Regular Claude and ChatGPT chats: watching ✓") : tr("Стежити за звичайними чатами Claude і ChatGPT…", "Watch regular Claude and ChatGPT chats…"),
                 #selector(askAccessibility)),
        ]))
        menu.addItem(item(demo == nil ? tr("Показати, як це працює", "Show how it works") : tr("Демо триває…", "Demo running…"), demo == nil ? #selector(startDemo) : nil))
        menu.addItem(item(tr("Перевірити оновлення", "Check for updates"), updater.busy == nil ? #selector(checkForUpdates) : nil))
        menu.addItem(.separator())
        menu.addItem(item(tr("Вийти з AI Duo", "Quit AI Duo"), #selector(quit)))
    }

    @objc private func toggleBar() { bar.toggle() }
    @objc private func offerUpdate() { Updater.shared.offer() }
    @objc private func checkForUpdates() { Updater.shared.checkByHand() }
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

    /// How to approve the hook inside Codex (AI Duo can't, and shouldn't, do it for you).
    /// The ChatGPT app lists hooks only while it has at least one folder (a local project):
    /// with ordinary chats alone its Hooks page stays empty and no review button shows.
    private var codexApprovalHelp: String {
        tr("Codex запускає новий скрипт лише після твого підтвердження. У застосунку ChatGPT відкрий меню «ChatGPT» → «Налаштування…» → " +
           "розділ «Програмування» → «Хуки», натисни рядок «Конфігурація користувача» і кнопку «Довіряти» біля хука " +
           "(якщо його розгорнути, у полі «Команда» буде codex-hook.sh).\n\n",
           "Codex runs a new script only after you approve it. In the ChatGPT app open ChatGPT → Settings… → Coding → Hooks, " +
           "click the \"User config\" row and then Trust next to the hook (expand it to see codex-hook.sh as its command).\n\n")
        + codexNoHooksHelp + "\n\n"
        + tr("Codex у Терміналі сам питає про це під час запуску (або команда /hooks).",
             "Codex in Terminal asks about it by itself when it starts (or use /hooks).")
    }

    /// The hook is approved but its switch on ChatGPT's Hooks page is off: Codex skips it.
    private var codexSwitchedOffHelp: String {
        tr("Скрипт AI Duo дозволено, але в ChatGPT він вимкнений, тож Codex його не запускає. " +
           "Тому кухар показує «працює», коли Codex насправді чекає твого дозволу.\n\n" +
           "Щоб увімкнути: у застосунку ChatGPT відкрий меню «ChatGPT» → «Налаштування…» → розділ «Програмування» → «Хуки», " +
           "натисни рядок «Конфігурація користувача» й увімкни перемикач праворуч від хука " +
           "(якщо його розгорнути, у полі «Команда» буде codex-hook.sh).\n\n" +
           "Кухар показує «?», лише коли ChatGPT питає саме тебе: у режимі «Запитувати схвалення» (кнопка під полем для повідомлення). " +
           "У режимі «Схвалювати за мене» дії перевіряє автоматичний перевіряльник ChatGPT, і тебе не питають.\n\n",
           "The AI Duo script is approved, but it is switched off in ChatGPT, so Codex doesn't run it. " +
           "That's why the chef shows \"working\" while Codex is in fact waiting for your permission.\n\n" +
           "To switch it on: in the ChatGPT app open ChatGPT → Settings… → Coding → Hooks, " +
           "click the \"User config\" row and turn on the switch to the right of the hook " +
           "(expand it to see codex-hook.sh as its command).\n\n" +
           "The chef shows \"?\" only when ChatGPT asks you: in the \"Ask for approval\" mode (the button under the message box). " +
           "In \"Approve for me\" ChatGPT's automatic reviewer checks the actions and you aren't asked.\n\n")
        + codexNoHooksHelp
    }

    private var codexNoHooksHelp: String {
        tr("Якщо там написано «Хуків не знайдено»: ChatGPT показує хуки, лише коли в ньому відкрито хоч одну папку. " +
           "Вибери «Файл» → «Відкрити папку…», вкажи будь-яку папку (можна нову порожню; ChatGPT може спитати, чи довіряти їй) " +
           "і зайди на сторінку «Хуки» ще раз.",
           "If it says \"No hooks found\": ChatGPT lists hooks only when at least one folder is open in it. " +
           "Choose File → Open Folder…, pick any folder (a new empty one is fine; ChatGPT may ask whether to trust it) " +
           "and open the Hooks page again.")
    }

    @objc private func toggleCodexHook() {
        let installed = CodexHookInstaller.isInstalled
        let approved = installed && CodexHookInstaller.isApproved
        let off = approved && CodexHookInstaller.isSwitchedOff
        let alert = NSAlert()
        if !installed {
            alert.messageText = tr("Підключити AI Duo до Codex?", "Connect AI Duo to Codex?")
            alert.informativeText = tr(
                "Тоді кухар покаже, коли Codex (у застосунку ChatGPT чи в Терміналі) зупинився й чекає твого дозволу. Без цього він у такі хвилини показує «працює».\n\n" +
                "Програма додасть невеликий скрипт у ~/.codex/hooks.json (копія файлу збережеться поруч). Скрипт передає лише те, яка розмова чекає. " +
                "Що саме Codex хоче запустити, він не читає.\n\n",
                "The chef will then show when Codex (in the ChatGPT app or in Terminal) has stopped and is waiting for your permission. Without this it shows \"working\" at such moments.\n\n" +
                "AI Duo will add a small script to ~/.codex/hooks.json (a copy of the file is saved next to it). The script only passes on which conversation is waiting. " +
                "It doesn't read what Codex wants to run.\n\n") + codexApprovalHelp
            alert.addButton(withTitle: tr("Підключити", "Connect"))
            alert.addButton(withTitle: tr("Скасувати", "Cancel"))
        } else if !approved {
            alert.messageText = tr("Лишився один крок у ChatGPT", "One step left in ChatGPT")
            alert.informativeText = codexApprovalHelp
            alert.addButton(withTitle: tr("Зрозуміло", "Got it"))
            alert.addButton(withTitle: tr("Відключити", "Disconnect"))
        } else if off {
            alert.messageText = tr("Скрипт AI Duo вимкнено в ChatGPT", "The AI Duo script is switched off in ChatGPT")
            alert.informativeText = codexSwitchedOffHelp
            alert.addButton(withTitle: tr("Зрозуміло", "Got it"))
            alert.addButton(withTitle: tr("Відключити", "Disconnect"))
        } else {
            alert.messageText = tr("Відключити AI Duo від Codex?", "Disconnect AI Duo from Codex?")
            alert.informativeText = tr("Програма прибере свій запис із ~/.codex/hooks.json.", "AI Duo will remove its entry from ~/.codex/hooks.json.")
            alert.addButton(withTitle: tr("Відключити", "Disconnect"))
            alert.addButton(withTitle: tr("Скасувати", "Cancel"))
        }
        NSApp.activate(ignoringOtherApps: true)
        let first = alert.runModal() == .alertFirstButtonReturn
        do {
            if !installed {
                if first { try CodexHookInstaller.install() }
            } else if approved && !off ? first : !first {
                try CodexHookInstaller.uninstall()
            }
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
