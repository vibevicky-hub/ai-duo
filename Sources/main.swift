import Cocoa

// Command-line helpers for install scripts: --install-hooks / --uninstall-hooks
if CommandLine.arguments.contains("--install-hooks") || CommandLine.arguments.contains("--uninstall-hooks") {
    do {
        if CommandLine.arguments.contains("--install-hooks") { try HookInstaller.install() } else { try HookInstaller.uninstall() }
        print(HookInstaller.isInstalled ? "AI Duo hooks: installed" : "AI Duo hooks: not installed")
        exit(0)
    } catch {
        print("Error: \(error)")
        exit(1)
    }
}

// Developer helper: draws the bar (as on the Touch Bar) in a few states into floating.png.
if let i = CommandLine.arguments.firstIndex(of: "--render-floating"), i + 1 < CommandLine.arguments.count {
    let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let cw = PetStatus(mood: .working, text: "Мізкує", sub: "Редагує файли · 12с", dots: 3)
    let gw = PetStatus(mood: .working, text: "Помішує", sub: "Запускає команду · 8с", dots: 2)
    let cases: [(PetStatus, Double, PetStatus)] = [
        (PetStatus(mood: .idle), 4.6, PetStatus(mood: .idle)),                     // both idle: meme in the middle
        (cw, 4.5, PetStatus(mood: .off)),                                           // only Claude in use
        (PetStatus(mood: .off), 0, gw),                                             // only ChatGPT in use
        (cw, 4.5, gw),                                                              // both busy: each talks on its side
        (PetStatus(mood: .permission, text: "Колеги, підсвічу моментик", sub: "хоче запустити команду"), 0.3,
         PetStatus(mood: .done, text: "Подано! Твоя черга", sub: "за 2хв 5с")),
    ]
    let size = NSSize(width: 560, height: 44), gap: CGFloat = 10
    let total = NSSize(width: size.width + 2 * gap, height: (size.height + gap) * CGFloat(cases.count) + gap)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(total.width * 2), pixelsHigh: Int(total.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = total
    for (n, (c, t, g)) in cases.enumerated() {
        MoodClock.shared.pretend(.claude, c.mood.mascot, elapsed: t)
        MoodClock.shared.pretend(.chatgpt, g.mood.mascot, elapsed: 0.6)
        let v = PetBarView(frame: NSRect(x: 0, y: 0, width: size.width - 16, height: size.height - 10))
        v.claude = c
        v.chatgpt = g
        let barRep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: barRep)
        NSColor.black.setFill()
        v.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        v.cacheDisplay(in: v.bounds, to: barRep)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        if n == 0 { NSColor(calibratedRed: 0.55, green: 0.62, blue: 0.72, alpha: 1).setFill(); NSRect(origin: .zero, size: total).fill() }
        let y = total.height - CGFloat(n + 1) * (size.height + gap)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: gap, y: y, width: size.width, height: size.height), xRadius: 12, yRadius: 12).fill()
        barRep.draw(in: NSRect(x: gap + 8, y: y + 5, width: size.width - 16, height: size.height - 10))
        NSGraphicsContext.restoreGraphicsState()
    }
    try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("floating.png"))
    exit(0)
}

// Developer helper: draws the menu bar mode on a light and a dark menu bar into menubar.png.
if let i = CommandLine.arguments.firstIndex(of: "--render-menubar"), i + 1 < CommandLine.arguments.count {
    let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let cases: [(Mood, Double, Mood, String)] = [
        (.idle, 0.3, .idle, ""),
        (.working, 0.3, .working, ""),
        (.permission, 0.3, .idle, " Колеги, підсвічу моментик"),
        (.done, 1.0, .done, ""),
        (.working, 0.3, .off, ""),
    ]
    let w: CGFloat = 420, rowH: CGFloat = 24
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * 2), pixelsHigh: Int(rowH * 2 * 10 + 16),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w, height: rowH * 10 + 8)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: 0.5, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: rowH * 10 + 8).fill()
    var y = rowH * 10 + 8
    for dark in [false, true] {
        for (c, t, g, title) in cases {
            y -= rowH
            MoodClock.shared.pretend(.claude, c.mascot, elapsed: t)
            MoodClock.shared.pretend(.chatgpt, g.mascot, elapsed: t)
            let bg = dark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.93, alpha: 1)
            let fg = dark ? NSColor.white : NSColor.black
            bg.setFill()
            NSRect(x: 0, y: y, width: w, height: rowH - 1).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: fg]
            let clock = NSAttributedString(string: "Ср 3 груд.  15:42", attributes: attrs)
            clock.draw(at: NSPoint(x: w - clock.size().width - 10, y: y + (rowH - clock.size().height) / 2))
            let titleStr = NSAttributedString(string: title, attributes: attrs)
            let pets = PetPainter.menuBarImage(claude: c, chatgpt: g)
            var x = w - clock.size().width - 26 - pets.size.width - titleStr.size().width
            pets.draw(in: NSRect(x: x, y: y + 3, width: pets.size.width, height: pets.size.height))
            x += pets.size.width
            titleStr.draw(at: NSPoint(x: x, y: y + (rowH - titleStr.size().height) / 2))
        }
        y -= 8
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("menubar.png"))
    exit(0)
}

// Developer helper: draws the notch island in a few states into PNG files in the given folder.
if let i = CommandLine.arguments.firstIndex(of: "--render-notch"), i + 1 < CommandLine.arguments.count {
    let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let cw = PetStatus(mood: .working, text: "Мізкує", sub: "Читає файли · 12с", dots: 3)
    let gw = PetStatus(mood: .working, text: "Помішує", sub: "Пише відповідь · 8с", dots: 2)
    let cases: [(String, PetStatus, PetStatus, Bool)] = [
        ("idle", PetStatus(mood: .idle), PetStatus(mood: .idle), false),
        ("hover", PetStatus(mood: .idle), PetStatus(mood: .idle), true),
        ("working", cw, gw, false),
        ("working-hover", cw, gw, true),
        ("claude-only", cw, PetStatus(mood: .off), false),
        ("both", PetStatus(mood: .permission, text: "Колеги, підсвічу моментик", sub: "хоче запустити команду"),
         PetStatus(mood: .done, text: "Подано! Твоя черга", sub: "за 2хв 5с"), true),
    ]
    for (name, c, g, hover) in cases {
        let v = NotchView(frame: NSRect(x: 0, y: 0, width: 560, height: 24 + 2 * 30 + 24))
        v.notchHeight = 24
        v.claude = c
        v.chatgpt = g
        v.hovering = hover
        for _ in 0..<120 { v.step() }
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.93, alpha: 1).setFill()
        v.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("notch-\(name).png"))
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
