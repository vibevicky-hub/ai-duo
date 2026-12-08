import Cocoa

/// "Показати, як це працює": walks through every place the pets can live (notch, menu bar,
/// Touch Bar) and in each one plays every state with made-up statuses, with a caption
/// at the bottom of the screen saying what you're looking at. Then puts everything back.
final class Demo {
    struct Step { let mode: DisplayMode; let modeName: String; let hint: String }
    /// Only the places this Mac has (no drawn notch on a Mac without one).
    static var steps: [Step] { allSteps.filter { $0.mode.isAvailable } }
    static var allSteps: [Step] { [
        Step(mode: .notch, modeName: tr("Біля чубчика", "Around the notch"), hint: tr("Наведи мишку на чорний виступ угорі, щоб побачити текст", "Hover over the black island at the top to see the text")),
        Step(mode: .menubar, modeName: tr("У рядку меню", "In the menu bar"), hint: tr("Дивись угору праворуч, біля годинника", "Look at the top right, next to the clock")),
        Step(mode: .touchbar, modeName: "Touch Bar", hint: tr("Дивись на Touch Bar над клавіатурою", "Look at the Touch Bar above the keyboard")),
    ] }
    /// Each mode shows: resting, both working, Claude needs you, both done.
    static var phases: [(name: String, seconds: Double)] { [
        (tr("Обидва відпочивають: посередині фраза дня", "Both resting: phrase of the day in the middle"), 6),
        (tr("Обидва працюють", "Both working"), 7),
        (tr("Claude просить дозволу, ChatGPT ще варить", "Claude asks permission, ChatGPT is still cooking"), 6),
        (tr("Обидва закінчили", "Both done"), 6),
    ] }
    static var stepLength: Double { phases.map(\.seconds).reduce(0, +) }

    private let start = Date()
    let returnTo: DisplayMode
    private let caption = Caption()

    init(returnTo: DisplayMode) { self.returnTo = returnTo }

    /// Where the demo is now, or nil when it's over.
    func now() -> (step: Step, phase: Int, phaseTime: Double, claude: PetStatus, chatgpt: PetStatus)? {
        let t = Date().timeIntervalSince(start)
        let stepIndex = Int(t / Demo.stepLength)
        guard stepIndex < Demo.steps.count else { caption.hide(); return nil }
        var inStep = t - Double(stepIndex) * Demo.stepLength
        var phase = 0
        while phase < Demo.phases.count - 1 && inStep >= Demo.phases[phase].seconds {
            inStep -= Demo.phases[phase].seconds
            phase += 1
        }
        let step = Demo.steps[stepIndex]
        caption.show(tr("Демо \(stepIndex + 1)/\(Demo.steps.count) · \(step.modeName)", "Demo \(stepIndex + 1)/\(Demo.steps.count) · \(step.modeName)"),
                     "\(Demo.phases[phase].name). \(step.hint)")
        let dots = Int(Date().timeIntervalSince1970 * 2.5) % 4
        let secs = Int(inStep) + 3
        let c: PetStatus, g: PetStatus
        switch phase {
        case 0:
            c = PetStatus(mood: .idle); g = PetStatus(mood: .idle)
        case 1:
            c = PetStatus(mood: .working, text: tr("Мізкує", "Pondering"), sub: tr("Редагує файли · \(secs)с", "Editing files · \(secs)s"), dots: dots)
            g = PetStatus(mood: .working, text: tr("Помішує", "Stirring"), sub: tr("Пише відповідь · \(secs)с", "Writing the answer · \(secs)s"), dots: dots)
        case 2:
            c = PetStatus(mood: .permission, text: tr("Колеги, підсвічу моментик", "Colleagues, quick heads-up"), sub: tr("хоче запустити команду", "wants to run a command"))
            g = PetStatus(mood: .working, text: tr("Солить на око", "Salting by eye"), sub: tr("Пише відповідь · \(secs + 7)с", "Writing the answer · \(secs + 7)s"), dots: dots)
        default:
            c = PetStatus(mood: .done, text: tr("Готово, приймай роботу", "Done, come check it out"), sub: tr("за 21с", "in 21s"))
            g = PetStatus(mood: .done, text: tr("Подано! Твоя черга", "Served! Your turn"), sub: tr("за 14с", "in 14s"))
        }
        return (step, phase, inStep, c, g)
    }

    func stop() { caption.hide() }
}

/// A small dark caption in the lower middle of the screen.
private final class Caption {
    private var panel: NSPanel?
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    func show(_ head: String, _ body: String) {
        if panel == nil { build() }
        if title.stringValue != head { title.stringValue = head }
        if detail.stringValue != body { detail.stringValue = body }
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil); panel = nil }

    private func build() {
        let size = NSSize(width: 560, height: 64)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.92).cgColor
        box.layer?.cornerRadius = 14
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .white
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = NSColor(white: 1, alpha: 0.75)
        for (label, y) in [(title, 36.0), (detail, 12.0)] {
            label.frame = NSRect(x: 18, y: y, width: size.width - 36, height: 20)
            label.lineBreakMode = .byTruncatingTail
            box.addSubview(label)
        }
        p.contentView = box
        let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + 40))
        panel = p
    }
}
