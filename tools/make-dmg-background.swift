// Draws the picture behind the AI Duo disk image window: "drag AI Duo into Applications" in both
// languages, a pixel arrow from where the app sits to where Applications sits, and the one step
// macOS may ask for on the first start. Colours come from docs/palette.md.
// Writes packaging/dmg-background.png and packaging/dmg-background@2x.png.
// Run from the project folder:  swift tools/make-dmg-background.swift
// The icon places in packaging/dmg-settings.py must match `appX`, `appsX` and `iconY` here.
import AppKit

let size = NSSize(width: 660, height: 400)
let appX: CGFloat = 170, appsX: CGFloat = 490, iconY: CGFloat = 200      // icon centres, from the top

let milk = NSColor(srgbRed: 0xF5 / 255, green: 0xF3 / 255, blue: 0xEE / 255, alpha: 1)
let plum = NSColor(srgbRed: 0x24 / 255, green: 0x21 / 255, blue: 0x2E / 255, alpha: 1)
let deepLilac = NSColor(srgbRed: 0x67 / 255, green: 0x55 / 255, blue: 0x8F / 255, alpha: 1)

/// A chunky pixel arrow: a three-row shaft and a triangular head, `unit` points per pixel.
func arrow(centre: NSPoint, unit: CGFloat) {
    let rows = 11, shaft = 11, width = 17
    let left = centre.x - CGFloat(width) * unit / 2
    let top = centre.y + CGFloat(rows) * unit / 2
    deepLilac.setFill()
    for r in 0..<rows {
        let y = top - CGFloat(r + 1) * unit
        let headEnd = shaft + min(r, rows - 1 - r)                 // the head widens to the middle row
        let start = (4...6).contains(r) ? 0 : shaft
        NSRect(x: left + CGFloat(start) * unit, y: y, width: CGFloat(headEnd - start + 1) * unit, height: unit).fill()
    }
}

func centred(_ text: String, font: NSFont, color: NSColor, fromTop y: CGFloat) {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    let s = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    let h = s.size().height
    s.draw(in: NSRect(x: 20, y: size.height - y - h / 2, width: size.width - 40, height: h))
}

func render(scale: CGFloat) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.shouldAntialias = true
    milk.setFill()
    NSRect(origin: .zero, size: size).fill()

    centred("Перетягни AI Duo в «Програми»", font: .systemFont(ofSize: 22, weight: .bold), color: plum, fromTop: 44)
    centred("Drag AI Duo to Applications", font: .systemFont(ofSize: 15, weight: .medium), color: deepLilac, fromTop: 74)

    NSGraphicsContext.current?.shouldAntialias = false                    // crisp pixel edges
    arrow(centre: NSPoint(x: (appX + appsX) / 2, y: size.height - iconY + 6), unit: 6)
    NSGraphicsContext.current?.shouldAntialias = true

    let note = NSFont.systemFont(ofSize: 11)
    let soft = plum.withAlphaComponent(0.62)
    centred("Не відкривається? «Системні параметри» → «Конфіденційність і безпека» → «Усе одно відкрити»",
            font: note, color: soft, fromTop: 352)
    centred("Won't open? System Settings → Privacy & Security → Open Anyway", font: note, color: soft, fromTop: 369)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let folder = URL(fileURLWithPath: "packaging")
for (scale, name) in [(CGFloat(1), "dmg-background.png"), (2, "dmg-background@2x.png")] {
    guard let data = render(scale: scale) else { fatalError("couldn't draw \(name)") }
    try! data.write(to: folder.appendingPathComponent(name))
    print("Wrote packaging/\(name)")
}
