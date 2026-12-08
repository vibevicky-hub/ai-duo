import Cocoa
import ImageIO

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

// Command-line helper for scripts and tests: --codex-hook on | off | status
if let i = CommandLine.arguments.firstIndex(of: "--codex-hook") {
    let what = i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1] : "status"
    do {
        if what == "on" { try CodexHookInstaller.install() } else if what == "off" { try CodexHookInstaller.uninstall() }
        let state = !CodexHookInstaller.isInstalled ? "not connected"
            : !CodexHookInstaller.isApproved ? "connected, not approved in Codex yet"
            : CodexHookInstaller.isSwitchedOff ? "connected and approved, but switched off in Codex" : "connected and approved in Codex"
        print("AI Duo and Codex: \(state) (\(Paths.codexHooks.path))")
        exit(0)
    } catch {
        print("Error: \(error.localizedDescription)")
        exit(1)
    }
}

// Command-line helper for scripts and tests: --login-item on | off | status
if let i = CommandLine.arguments.firstIndex(of: "--login-item") {
    let what = i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1] : "status"
    do {
        if what == "on" { try LoginItem.set(true) } else if what == "off" { try LoginItem.set(false) }
        print("AI Duo opens at login: \(LoginItem.isOn ? "yes" : "no")")
        exit(0)
    } catch {
        print("Error: \(error.localizedDescription)")
        exit(1)
    }
}

// Developer helper: draws the first-start window into setup.png (add "-language en" or "-language uk").
if let i = CommandLine.arguments.firstIndex(of: "--render-setup"), i + 1 < CommandLine.arguments.count {
    _ = NSApplication.shared
    let (alert, _) = Setup.window(for: [.claude, .codex, .chats, .login])
    alert.layout()
    if let view = alert.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent("setup.png"))
    }
    exit(0)
}

// Developer helper: draws the update question into update-alert.png and the menu bar icon with
// its "update ready" arrow on a light and a dark menu bar into update-menubar.png.
if let i = CommandLine.arguments.firstIndex(of: "--render-update"), i + 1 < CommandLine.arguments.count {
    _ = NSApplication.shared
    let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let alert = Updater.question(version: "0.2.9", current: "0.2.8", way: .diskImage)
    alert.icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)     // as in the running app
    alert.layout()
    if let view = alert.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("update-alert.png"))
    }
    let w: CGFloat = 260, h: CGFloat = 24, gap: CGFloat = 8
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * 2), pixelsHigh: Int((h * 2 + gap) * 2), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w, height: h * 2 + gap)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    for (row, dark) in [false, true].enumerated() {
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            let y = row == 0 ? h + gap : 0
            (dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: y, width: w, height: h), xRadius: 6, yRadius: 6).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: NSColor.labelColor]
            let clock = NSAttributedString(string: tr("Пн 7 груд.  12:40", "Mon Dec 7  12:40 PM"), attributes: attrs)
            let cx = w - 12 - clock.size().width
            clock.draw(at: NSPoint(x: cx, y: y + (h - clock.size().height) / 2))
            let icon = Brand.withUpdateBadge(Brand.menuBar())
            icon.draw(in: NSRect(x: cx - 18 - icon.size.width, y: y + (h - icon.size.height) / 2, width: icon.size.width, height: icon.size.height))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("update-menubar.png"))
    exit(0)
}

// Developer helper: draws the Touch Bar strip in the main states into floating.png, with real
// phrases in the app's language (add "-language en" or "-language uk" to pick one).
if let i = CommandLine.arguments.firstIndex(of: "--render-floating"), i + 1 < CommandLine.arguments.count {
    let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    func pick(_ key: String, _ n: Int) -> String { let l = Texts.lines(key); return l.isEmpty ? "" : l[n % l.count] }
    let off = PetStatus(mood: .off)
    let cw = PetStatus(mood: .working, text: pick("claude_working", 0), sub: Words.doing("Read") + " · " + Words.duration(12), dots: 3)
    let gw = PetStatus(mood: .working, text: pick("chatgpt_working", 1),
                       sub: tr("Пише відповідь", "Writing the answer") + " · " + Words.duration(8), dots: 2)
    let cases: [(PetStatus, Double, PetStatus)] = [
        (PetStatus(mood: .idle), 4.6, PetStatus(mood: .idle)),                     // both idle: meme of the day
        (cw, 4.5, off),                                                             // only Claude working
        (off, 0, gw),                                                               // only ChatGPT working
        (cw, 4.5, gw),                                                              // both working
        (PetStatus(mood: .permission, text: pick("claude_permission", 0), sub: Words.wants("Bash")), 0.3, off),
        (off, 0, PetStatus(mood: .question, text: pick("chatgpt_question", 1))),
        (PetStatus(mood: .question, text: pick("claude_question", 8)), 0.3, PetStatus(mood: .permission, text: pick("chatgpt_wait", 0))),
        (PetStatus(mood: .done, text: pick("claude_done", 1), sub: tr("за ", "in ") + Words.duration(21)), 1.0, off),
        (off, 0, PetStatus(mood: .done, text: pick("chatgpt_done", 1), sub: tr("за ", "in ") + Words.duration(125))),
    ]
    let bar = NSSize(width: 600, height: 30), pad: CGFloat = 8, gap: CGFloat = 10
    let size = NSSize(width: bar.width + 2 * pad, height: bar.height + 2 * pad)
    let total = NSSize(width: size.width + 2 * gap, height: (size.height + gap) * CGFloat(cases.count) + gap)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(total.width * 2), pixelsHigh: Int(total.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = total
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(calibratedRed: 0.55, green: 0.62, blue: 0.72, alpha: 1).setFill()
    NSRect(origin: .zero, size: total).fill()
    NSGraphicsContext.restoreGraphicsState()
    for (n, (c, t, g)) in cases.enumerated() {
        MoodClock.shared.pretend(.claude, c.mood.mascot, elapsed: t)
        MoodClock.shared.pretend(.chatgpt, g.mood.mascot, elapsed: 0.6)
        let v = PetBarView(frame: NSRect(origin: .zero, size: bar))
        v.claude = c
        v.chatgpt = g
        let barRep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: barRep)            // phrases start fading in…
        Thread.sleep(forTimeInterval: 0.9)                  // …so draw again once they're fully shown
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: barRep)
        NSColor.black.setFill()
        v.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        v.cacheDisplay(in: v.bounds, to: barRep)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let y = total.height - CGFloat(n + 1) * (size.height + gap)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: gap, y: y, width: size.width, height: size.height), xRadius: 10, yRadius: 10).fill()
        barRep.draw(in: NSRect(x: gap + pad, y: y + pad, width: bar.width, height: bar.height))
        NSGraphicsContext.restoreGraphicsState()
    }
    try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("floating.png"))
    exit(0)
}

// Developer helper: pictures for the README in the app's language (add "-language en" or "-language uk"):
// menubar-<lang>.png (the pair next to the clock, light and dark), menu-<lang>.png (the menu with
// "When to show" open) and touchbar-<lang>.gif (the Touch Bar going through resting, working,
// calling you and done).
if let i = CommandLine.arguments.firstIndex(of: "--render-readme"), i + 1 < CommandLine.arguments.count {
    let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let lang = Lang.current == .uk ? "uk" : "en"
    func pick(_ key: String, _ n: Int) -> String { let l = Texts.lines(key); return l.isEmpty ? "" : l[n % l.count] }
    func bitmap(_ size: NSSize, _ draw: () -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    func symbol(_ name: String, _ color: NSColor, _ pt: CGFloat) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pt, weight: .regular)) else { return nil }
        return NSImage(size: base.size, flipped: false) { r in
            base.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
    }

    // 1. The pair in the menu bar, on a light and on a dark menu bar.
    MoodClock.shared.pretend(.claude, Mood.working.mascot, elapsed: 4.5)
    MoodClock.shared.pretend(.chatgpt, Mood.working.mascot, elapsed: 0.6)
    let pets = PetPainter.menuBarImage(claude: .working, chatgpt: .working)
    let stripW: CGFloat = 420, stripH: CGFloat = 24, gapY: CGFloat = 8
    let clockText = tr("Ср 3 груд.  15:42", "Wed Dec 3  3:42 PM")
    let menubar = bitmap(NSSize(width: stripW, height: stripH * 2 + gapY)) {
        for (row, dark) in [false, true].enumerated() {
            let y = row == 0 ? stripH + gapY : 0
            let bg = dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.95, alpha: 1)
            let fg = dark ? NSColor(white: 0.95, alpha: 1) : NSColor(white: 0.1, alpha: 1)
            bg.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: y, width: stripW, height: stripH), xRadius: 6, yRadius: 6).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: fg]
            let clock = NSAttributedString(string: clockText, attributes: attrs)
            var x = stripW - 12 - clock.size().width
            clock.draw(at: NSPoint(x: x, y: y + (stripH - clock.size().height) / 2))
            for name in ["switch.2", "wifi", "battery.75"] {
                guard let img = symbol(name, fg, 13) else { continue }
                x -= img.size.width + 14
                img.draw(in: NSRect(x: x, y: y + (stripH - img.size.height) / 2, width: img.size.width, height: img.size.height))
            }
            x -= pets.size.width + 18
            pets.draw(in: NSRect(x: x, y: y + (stripH - pets.size.height) / 2, width: pets.size.width, height: pets.size.height))
        }
    }
    try? menubar.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("menubar-\(lang).png"))

    // 2. The menu, with "When to show" open.
    enum Row { case pet(Pet, Mood, String), dim(String), sep, item(String), sub(String), open(String), update(String) }
    // "-renderUpdate 0.2.9" adds the update offer at the top (for previews, not for the README).
    let updateTo = UserDefaults.standard.string(forKey: "renderUpdate")
    let rows: [Row] = (updateTo.map { [Row.update(tr("Оновити AI Duo до \($0)", "Update AI Duo to \($0)")), .sep] } ?? []) + [
        .pet(.claude, .working, "Claude: " + pick("claude_working", 0)),
        .pet(.chatgpt, .working, "ChatGPT: " + pick("chatgpt_working", 1)),
        .dim(tr("Фраза дня: ", "Phrase of the day: ") + pick("idle", 0)), .sep,
        .sub(tr("Де показувати", "Where to show")), .open(tr("Коли показувати", "When to show")),
        .sub(tr("Звуки", "Sounds")), .sub("Мова · Language"), .item(tr("Запускати разом із Mac", "Open at login")),
        .item(tr("Сховати з Touch Bar", "Hide from Touch Bar")), .sep,
        .sub(tr("Підключення", "Connections")), .item(tr("Показати, як це працює", "Show how it works")),
        .item(tr("Перевірити оновлення", "Check for updates")), .sep,
        .item(tr("Вийти з AI Duo", "Quit AI Duo")),
    ]
    let options = ShowPolicy.allCases.map { $0.title }
    let font = NSFont.menuFont(ofSize: 13)
    let rowH: CGFloat = 22, sepH: CGFloat = 11, pad: CGFloat = 6, mainW: CGFloat = 300, margin: CGFloat = 18
    let mainH = rows.reduce(pad * 2) { h, r in if case .sep = r { return h + sepH } else { return h + rowH } }
    let subW = (options.map { NSAttributedString(string: $0, attributes: [.font: font]).size().width }.max() ?? 200) + 52
    let subH = CGFloat(options.count) * rowH + pad * 2
    let canvas = NSSize(width: margin * 2 + mainW + subW - 8, height: margin * 2 + mainH)
    let text = NSColor(white: 0.1, alpha: 0.88), dimText = NSColor(white: 0.1, alpha: 0.35)
    func panel(_ r: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowColor = NSColor(white: 0, alpha: 0.22)
        sh.shadowBlurRadius = 14
        sh.shadowOffset = NSSize(width: 0, height: -4)
        sh.set()
        NSColor(white: 0.975, alpha: 1).setFill()
        NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 0, alpha: 0.14).setStroke()
        let border = NSBezierPath(roundedRect: r.insetBy(dx: 0.25, dy: 0.25), xRadius: 10, yRadius: 10)
        border.lineWidth = 0.5
        border.stroke()
    }
    func label(_ s: String, _ color: NSColor, x: CGFloat, rowY: CGFloat) {
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        a.draw(at: NSPoint(x: x, y: rowY + (rowH - a.size().height) / 2))
    }
    let menuPic = bitmap(canvas) {
        let main = NSRect(x: margin, y: margin, width: mainW, height: mainH)
        panel(main)
        var y = main.maxY - pad
        var openY: CGFloat = 0
        for r in rows {
            if case .sep = r {
                y -= sepH
                NSColor(white: 0, alpha: 0.1).setFill()
                NSRect(x: main.minX + 10, y: y + sepH / 2, width: mainW - 20, height: 0.5).fill()
                continue
            }
            y -= rowH
            let textX = main.minX + 34
            switch r {
            case let .pet(pet, mood, s):
                let img = PetPainter.image(pet, mood: mood, height: 16)
                img.draw(in: NSRect(x: main.minX + 10, y: y + 3, width: min(22, img.size.width), height: 16))
                label(s, text, x: textX, rowY: y)
            case let .dim(s):
                label(s, dimText, x: textX, rowY: y)
            case let .update(s):
                if let a = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)), let blue = symbol("arrow.down.circle.fill", .systemBlue, 14) {
                    blue.draw(in: NSRect(x: main.minX + 12, y: y + (rowH - a.size.height) / 2, width: a.size.width, height: a.size.height))
                }
                label(s, text, x: textX, rowY: y)
            case let .item(s):
                label(s, text, x: textX, rowY: y)
            case let .sub(s), let .open(s):
                var color = text
                if case .open = r {
                    NSColor.controlAccentColor.setFill()
                    NSBezierPath(roundedRect: NSRect(x: main.minX + 5, y: y, width: mainW - 10, height: rowH), xRadius: 5, yRadius: 5).fill()
                    color = .white
                    openY = y
                }
                label(s, color, x: textX, rowY: y)
                if let chev = symbol("chevron.right", color, 10) {
                    chev.draw(in: NSRect(x: main.maxX - 18, y: y + (rowH - chev.size.height) / 2, width: chev.size.width, height: chev.size.height))
                }
            case .sep:
                break
            }
        }
        // The open submenu, next to its row.
        let sub = NSRect(x: main.maxX - 8, y: openY + rowH + pad - subH, width: subW, height: subH)
        panel(sub)
        var sy = sub.maxY - pad
        for (n, o) in options.enumerated() {
            sy -= rowH
            if n == 0, let check = symbol("checkmark", text, 11) {
                check.draw(in: NSRect(x: sub.minX + 12, y: sy + (rowH - check.size.height) / 2, width: check.size.width, height: check.size.height))
            }
            label(o, text, x: sub.minX + 32, rowY: sy)
        }
    }
    try? menuPic.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("menu-\(lang).png"))

    // 3. The Touch Bar as an animation, drawn in real time so the phrases fade in as in the app.
    let barSize = NSSize(width: 600, height: 30), framePad: CGFloat = 8
    let frameSize = NSSize(width: barSize.width + framePad * 2, height: barSize.height + framePad * 2)
    let gifURL = folder.appendingPathComponent("touchbar-\(lang).gif") as CFURL
    let fps = 10.0
    let segments: [(Double, (Double) -> (PetStatus, PetStatus))] = [
        (3.2, { _ in (PetStatus(mood: .idle), PetStatus(mood: .idle)) }),
        (4.0, { t in
            let dots = Int(t * 2.5) % 4
            return (PetStatus(mood: .working, text: pick("claude_working", 0), sub: Words.doing("Read") + " · " + Words.duration(12 + t), dots: dots),
                    PetStatus(mood: .working, text: pick("chatgpt_working", 1),
                              sub: tr("Пише відповідь", "Writing the answer") + " · " + Words.duration(8 + t), dots: dots)) }),
        (3.4, { t in
            (PetStatus(mood: .permission, text: pick("claude_permission", 0), sub: Words.wants("Bash")),
             PetStatus(mood: .working, text: pick("chatgpt_working", 1),
                       sub: tr("Пише відповідь", "Writing the answer") + " · " + Words.duration(12 + t), dots: Int(t * 2.5) % 4)) }),
        (3.6, { _ in (PetStatus(mood: .done, text: pick("claude_done", 1), sub: tr("за ", "in ") + Words.duration(21)),
                      PetStatus(mood: .done, text: pick("chatgpt_done", 1), sub: tr("за ", "in ") + Words.duration(125))) }),
    ]
    let frameCount = segments.reduce(0) { $0 + Int($1.0 * fps) }
    guard let gif = CGImageDestinationCreateWithURL(gifURL, "com.compuserve.gif" as CFString, frameCount, nil) else { exit(1) }
    CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
    let view = PetBarView(frame: NSRect(origin: .zero, size: barSize))
    for (length, statuses) in segments {
        let frames = Int(length * fps)
        for f in 0..<frames {
            let t = Double(f) / fps
            let (c, g) = statuses(t)
            MoodClock.shared.pretend(.claude, c.mood.mascot, elapsed: t + (c.mood == .working ? 4 : 0))
            MoodClock.shared.pretend(.chatgpt, g.mood.mascot, elapsed: t)
            view.claude = c
            view.chatgpt = g
            let barRep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: barRep)
            NSColor.black.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: barRep)
            let frame = bitmap(frameSize) {
                NSColor.black.setFill()
                NSRect(origin: .zero, size: frameSize).fill()
                barRep.draw(in: NSRect(x: framePad, y: framePad, width: barSize.width, height: barSize.height))
            }
            if let cg = frame.cgImage { CGImageDestinationAddImage(gif, cg, frameProps) }
            Thread.sleep(forTimeInterval: 1 / fps)
        }
    }
    CGImageDestinationFinalize(gif)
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
    // The last number is how close the menus and icons come to the notch (in points).
    let cases: [(String, PetStatus, PetStatus, Bool, CGFloat)] = [
        ("idle", PetStatus(mood: .idle), PetStatus(mood: .idle), false, 60),
        ("hover", PetStatus(mood: .idle), PetStatus(mood: .idle), true, 60),
        ("working", cw, gw, false, 60),
        ("working-hover", cw, gw, true, 60),
        ("claude-only", cw, PetStatus(mood: .off), false, 60),
        ("both", PetStatus(mood: .permission, text: "Колеги, підсвічу моментик", sub: "хоче запустити команду"),
         PetStatus(mood: .done, text: "Подано! Твоя черга", sub: "за 2хв 5с"), true, 60),
        ("full-menubar", cw, gw, false, 8),
    ]
    for (name, c, g, hover, gap) in cases {
        // A MacBook Pro's notch, with a pretend menu bar behind it to show what the island covers.
        let v = NotchView(frame: NSRect(x: 0, y: 0, width: 560, height: 32 + 28 + 2 * 30 + 24))
        v.notchHeight = 32
        v.notchWidth = 185
        v.claude = c
        v.chatgpt = g
        v.hovering = hover
        v.room = (left: gap, right: gap)
        for _ in 0..<120 { v.step() }
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.93, alpha: 1).setFill()
        v.bounds.fill()
        let bar = NSRect(x: 0, y: v.bounds.height - v.notchHeight, width: v.bounds.width, height: v.notchHeight)
        NSColor(white: 0.80, alpha: 1).setFill()
        bar.fill()
        let menuFont: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(white: 0.15, alpha: 1)]
        let menus = "Файл   Редагування   Перегляд   Вікно   Довідка" as NSString, clock = "100 %    Пт 14:20" as NSString
        let notchLeft = (v.bounds.width - v.notchWidth) / 2
        menus.draw(at: NSPoint(x: notchLeft - gap - menus.size(withAttributes: menuFont).width, y: bar.midY - 8), withAttributes: menuFont)
        clock.draw(at: NSPoint(x: notchLeft + v.notchWidth + gap, y: bar.midY - 8), withAttributes: menuFont)
        NSColor.black.setFill()
        NSRect(x: notchLeft, y: bar.minY, width: v.notchWidth, height: v.notchHeight).fill()      // the notch itself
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
