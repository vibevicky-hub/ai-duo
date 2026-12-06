// Draws the ChatGPT pet: a little blue chef ("let him cook") with his pot and spoon; when the
// answer is ready he lifts the lid and a roast turkey pops up. Pixel art on a 45x30 grid, saved at 2x as 90x60 PNGs:
// chatgpt_<idle|work|wait|done>_<n>.png plus chatgpt-animation.json with frame timings.
//
// Usage: swiftc -o /tmp/make-chef tools/make-chef.swift && /tmp/make-chef Resources/characters
import AppKit

let GW = 45, GH = 30, SCALE = 2
typealias Px = UInt32?

// Palette
let hat: UInt32 = 0xF5F3EE, hatShade: UInt32 = 0xD6D2C8
let body: UInt32 = 0x5FA8F5, bodyShade: UInt32 = 0x3D84D1
let ink: UInt32 = 0x1E2B28, cheek: UInt32 = 0xF29CA3, apron: UInt32 = 0xEDEBE5
let pot: UInt32 = 0x7D858F, potRim: UInt32 = 0xA7AFB8, potShine: UInt32 = 0x9AA2AC
let flame1: UInt32 = 0xF2C14E, flame2: UInt32 = 0xF08A3C, flame3: UInt32 = 0xE0563A
let thing: UInt32 = 0xF4B39C, thingShade: UInt32 = 0xD98C76
let steam: UInt32 = 0xDADDE1, wood: UInt32 = 0xA8733F, woodTip: UInt32 = 0xD9A46A, burner: UInt32 = 0x4A5058, clang: UInt32 = 0xF4F1EA
let carrot: UInt32 = 0xF08A3C, leaf: UInt32 = 0x6FBF4A
let lidShine: UInt32 = 0xF0F2F5
let spark: UInt32 = 0xFFF3B0, question: UInt32 = 0xF4F1EA, drop: UInt32 = 0xF2C14E

struct Grid {
    var g: [[Px]] = Array(repeating: Array(repeating: nil, count: GW), count: GH)
    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Px) {
        for yy in y..<(y + h) where yy >= 0 && yy < GH { for xx in x..<(x + w) where xx >= 0 && xx < GW { g[yy][xx] = c } }
    }
    mutating func dot(_ x: Int, _ y: Int, _ c: Px) { fill(x, y, 1, 1, c) }
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: Px) {
        var x = x0, y = y0
        let dx = abs(x1 - x0), dy = -abs(y1 - y0), sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            dot(x, y, c)
            if x == x1 && y == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x += sx }
            if e2 <= dx { err += dx; y += sy }
        }
    }
    mutating func blit(_ o: Grid, dx: Int = 0, dy: Int = 0) {
        for y in 0..<GH { for x in 0..<GW { if let c = o.g[y][x] { fill(x + dx, y + dy, 1, 1, c) } } }
    }
    /// Flipped left-right around x = axis/2 (the chef spans x 1...19, so axis 20 flips him in place).
    func mirrored(axis: Int = 20) -> Grid {
        var o = Grid()
        for y in 0..<GH { for x in 0..<GW { if let c = g[y][x] { o.fill(axis - x, y, 1, 1, c) } } }
        return o
    }
    func save(_ path: String) {
        let w = GW * SCALE, h = GH * SCALE
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<h { for x in 0..<w {
            var p = [0, 0, 0, 0]
            if let c = g[y / SCALE][x / SCALE] { p = [Int(c >> 16 & 255), Int(c >> 8 & 255), Int(c & 255), 255] }
            rep.setPixel(&p, atX: x, y: y)
        } }
        let srgb = rep.retagging(with: .sRGB) ?? rep
        try! srgb.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - The chef

enum Eyes { case open, blink, side, big, happy, shut, up }
enum Kick { case none, windUp, out, low }
enum Mouth { case small, none, open, smile }
enum RightArm { case rest, stir(handX: Int), spoonUp(Int), lift(toY: Int), toss }

/// Chef standing with feet on row 27. `dy` lifts him (hops), `hatTilt` bumps the toque up.
func chef(_ c: inout Grid, eyes: Eyes, mouth: Mouth, arm: RightArm, dy: Int = 0, hatTilt: Int = 0, footUp: Bool = false, kick: Kick = .none, rightFootUp: Bool = false) {
    let t = -dy
    // Feet
    c.fill(5, 25 + t - (footUp ? 1 : 0), 3, 2, bodyShade)
    switch kick {
    case .none: c.fill(12, 25 + t - (rightFootUp ? 1 : 0), 3, 2, bodyShade)
    case .windUp: c.fill(10, 24 + t, 3, 2, bodyShade)                  // foot pulled back
    case .low: c.fill(14, 24 + t, 6, 2, bodyShade)                     // kick along the ground
    case .out:                                                          // leg swings up into the pot
        c.fill(14, 23 + t, 3, 2, bodyShade)
        c.fill(17, 22 + t, 3, 2, bodyShade)
        c.fill(20, 21 + t, 3, 2, bodyShade)
    }
    // Body: a round dumpling
    c.fill(6, 11 + t, 8, 1, body)
    c.fill(4, 12 + t, 12, 1, body)
    c.fill(3, 13 + t, 14, 10, body)
    c.fill(4, 23 + t, 12, 1, body)
    c.fill(5, 24 + t, 10, 1, body)
    c.fill(3, 21 + t, 1, 2, bodyShade); c.fill(16, 21 + t, 1, 2, bodyShade)
    // Apron with its strap
    c.fill(6, 19 + t, 8, 5, apron)
    c.fill(5, 19 + t, 10, 1, apron)
    c.fill(9, 22 + t, 2, 1, hatShade)                        // little pocket
    // Toque (chef's hat)
    let hy = 2 + t - hatTilt
    c.fill(7, hy, 6, 1, hat)
    c.fill(5, hy + 1, 10, 1, hat)
    c.fill(4, hy + 2, 12, 3, hat)
    c.fill(5, hy + 5, 10, 1, hat)
    c.fill(8, hy + 1, 1, 4, hatShade); c.fill(12, hy + 2, 1, 3, hatShade)   // pleats
    c.fill(5, hy + 6, 10, 3, hat)                                          // band
    c.fill(5, hy + 6, 10, 1, hatShade)
    // Face
    let ey = 14 + t
    switch eyes {
    case .open: c.fill(7, ey, 2, 2, ink); c.fill(11, ey, 2, 2, ink)
    case .side: c.fill(8, ey, 2, 2, ink); c.fill(12, ey, 2, 2, ink)
    case .blink, .shut: c.fill(7, ey + 1, 2, 1, ink); c.fill(11, ey + 1, 2, 1, ink)
    case .big:
        c.fill(7, ey - 1, 2, 3, ink); c.fill(11, ey - 1, 2, 3, ink)
        c.dot(7, ey - 1, 0xFFFFFF); c.dot(11, ey - 1, 0xFFFFFF)
    case .happy:
        for x in [7, 11] { c.dot(x, ey + 1, ink); c.dot(x + 1, ey, ink); c.dot(x + 2, ey + 1, ink) }
    case .up: c.fill(8, ey - 1, 2, 2, ink); c.fill(12, ey - 1, 2, 2, ink)   // watching the stick fly
    }
    c.dot(5, ey + 2, cheek); c.dot(14, ey + 2, cheek)
    switch mouth {
    case .small: c.fill(9, ey + 3, 2, 1, ink)
    case .none: break
    case .open: c.fill(9, ey + 3, 2, 2, ink)
    case .smile: c.dot(8, ey + 3, ink); c.fill(9, ey + 4, 2, 1, ink); c.dot(11, ey + 3, ink)
    }
    // Left arm (a little nub)
    c.fill(1, 16 + t, 2, 3, body)
    // Right arm and what it holds
    switch arm {
    case .rest:
        c.fill(17, 16 + t, 2, 3, body)
    case .stir(let handX):                               // arm stretched out to the spoon
        c.fill(17, 14 + t, handX - 17, 2, body)
        c.fill(handX, 13 + t, 2, 3, body)
    case .spoonUp(let wiggle):
        c.fill(17, 13 + t, 2, 3, body)
        c.fill(19, 3 + t + wiggle, 1, 11, wood)            // handle straight up
        c.fill(18, 2 + t + wiggle, 3, 2, wood)             // the bowl of the spoon...
        c.dot(19, 2 + t + wiggle, drop)                     // ...with something to taste
    case .toss:                                          // hand up, ready to throw and catch
        c.fill(17, 12 + t, 2, 4, body)
    case .lift(let toY):                                 // arm reaching up to the pot lid's edge
        let fromY = 15 + t
        c.fill(17, fromY, 2, 3, body)
        var x = 17, y = fromY
        let dx = 21 - 17, dy = -abs(toY - fromY), sy = toY < fromY ? -1 : 1
        var err = dx + dy
        while !(x == 21 && y == toY) {
            c.fill(x, y, 2, 2, body)
            let e2 = 2 * err
            if e2 >= dy { err += dy; x += 1 }
            if e2 <= dx { err += dx; y += sy }
        }
        c.fill(21, toY, 2, 3, body)
    }
}

// MARK: - The kitchen

/// Pot on a small fire. `fire` 0 = off, 1...3 flame shapes; `stir` puts a ripple on the soup.
func kitchen(_ c: inout Grid, fire: Int, steamPhase: Int?, carrotY: Int? = nil, spoon: (top: (Int, Int), tip: Int)? = nil,
             potDX: Int = 0, potDY: Int = 0, clangSize: Int = 0) {
    // Little burner the pot stands on
    c.fill(24, 24, 2, 3, burner); c.fill(36, 24, 2, 3, burner)
    // Flames under the pot
    if fire > 0 {
        let tips: [[Int]] = [[], [1, 2, 1, 2, 1], [2, 1, 2, 1, 2], [1, 3, 1, 2, 1]]
        for (i, h) in tips[fire].enumerated() {
            let x = 25 + i * 3
            c.fill(x, 27 - h, 2, h, flame2)
            c.fill(x, 26, 2, 1, flame1)
            c.dot(x + (h % 2), 27 - h, h >= 3 ? flame3 : flame1)
        }
    }
    // Wooden spoon sticking out of the pot (its lower end disappears behind the pot)
    if let sp = spoon {
        c.line(sp.top.0, sp.top.1, sp.tip, 20, wood)
        c.line(sp.top.0 + 1, sp.top.1, sp.tip + 1, 20, wood)
    }
    // Pot (it can be knocked sideways and off the burner by a kick)
    var potLayer = Grid()
    potLayer.fill(23, 14, 16, 1, potRim)
    potLayer.fill(24, 15, 14, 8, pot)
    potLayer.fill(25, 23, 12, 1, pot)
    potLayer.fill(25, 16, 1, 5, potShine)
    potLayer.fill(21, 16, 2, 2, potRim); potLayer.fill(39, 16, 2, 2, potRim)        // handles
    c.blit(potLayer, dx: potDX, dy: -potDY)
    // "Clang!": short lines bursting off the pot
    if clangSize > 0 {
        let r = clangSize
        c.line(41 + potDX, 13 - potDY, 41 + potDX + r, 13 - potDY - r, clang)
        c.line(42 + potDX, 17 - potDY, 42 + potDX + r + 1, 17 - potDY, clang)
        c.line(41 + potDX, 21 - potDY, 41 + potDX + r, 21 - potDY + r, clang)
        c.line(30 + potDX, 12 - potDY, 30 + potDX, 12 - potDY - r, clang)
    }
    // Carrot jumping out of the soup
    if let cy = carrotY {                                    // drawn last: it's in the air
        c.fill(30, cy, 2, 3, carrot)
        c.dot(30, cy - 1, leaf); c.dot(31, cy - 1, leaf); c.dot(29, cy - 2, leaf)
    }
    // Steam puffs drifting up
    if let p = steamPhase {
        for (i, base) in [(26, 11), (31, 9), (35, 12)].enumerated() {
            let y = base.1 - ((p + i * 2) % 6)
            let x = base.0 + ((p + i) % 2)
            if y >= 0 { c.fill(x, y, 2, 2, steam) }
        }
    }
}

/// "Пинати хуї" (to slack off), taken literally: little pixel ones lying about, one gets kicked.
/// `turn` = quarter turns while it tumbles through the air.
// 'h' = head and 's' = the crease between the two balls (a shade darker), '#' = the rest.
let thingShape = ["..hhh..", ".hhhhh.", "..###..", "..###..", "..###..", ".#####.", "#######", "###s###", ".##.##."]
func thingGlyph(_ turn: Int) -> [[Character]] {
    var g = thingShape.map { Array($0) }
    for _ in 0..<(turn % 4) {                        // rotate a quarter turn clockwise
        let h = g.count, w = g[0].count
        g = (0..<w).map { x in (0..<h).map { y in g[h - 1 - y][x] } }
    }
    return g
}
func thingAt(_ c: inout Grid, x: Int, bottom: Int, turn: Int = 0) {
    let g = thingGlyph(turn)
    let top = bottom - g.count + 1
    for (y, row) in g.enumerated() { for (i, ch) in row.enumerated() where ch != "." {
        c.dot(x + i, top + y, ch == "#" ? thing : thingShade)
    } }
}

/// The little stick he tosses while waiting: 0 in hand, 1 going up, 2 at the top, 3 coming down.
func stick(_ c: inout Grid, _ pose: Int) {
    let ends: [((Int, Int), (Int, Int))] = [((19, 7), (19, 12)), ((16, 5), (22, 3)), ((19, 0), (23, 3)), ((20, 2), (21, 8))]
    let (a, b) = ends[pose]
    c.line(a.0, a.1, b.0, b.1, wood)
    c.dot(a.0, a.1, woodTip)
}

/// A small "?" next to the spoon.
func questionMark(_ c: inout Grid, x: Int, y: Int) {
    let glyph = [".###.", "#...#", "...#.", "..#..", ".....", "..#.."]
    for (r, row) in glyph.enumerated() { for (i, ch) in row.enumerated() where ch == "#" { c.dot(x + i, y + r, question) } }
}

// MARK: - Frames

func frame(_ draw: (inout Grid) -> Void) -> Grid { var c = Grid(); draw(&c); return c }

func shifted(_ draw: (inout Grid) -> Void, dx: Int) -> Grid { var c = Grid(); draw(&c); var o = Grid(); o.blit(c, dx: dx); return o }

// Idle: nothing to cook, so no pot. He "пинає хуї": one little thing lies to his left, one to his
// right. He strolls over to the left one, kicks it (it flips through the air and lands back in its
// spot), walks back; then does the same on the right. The things never move on their own, so the
// loop is seamless.
let thingL = 0, thingR = 36             // left one upright, right one on its side
let home = 11                           // where he stands between them

/// One frame of the stroll. `at` = his position; `left` = facing left.
/// `l`/`r` = where each thing is in its flip: nil = lying still, otherwise (height above ground, quarter turns).
func stroll(at dx: Int, left: Bool = false, step: Int? = nil, eyes: Eyes = .open, mouth: Mouth = .small,
            kick: Kick = .none, hatTilt: Int = 0, l: (Int, Int)? = nil, r: (Int, Int)? = nil) -> Grid {
    var c = Grid()
    thingAt(&c, x: thingL, bottom: 26 - (l?.0 ?? 0), turn: l?.1 ?? 0)
    thingAt(&c, x: thingR, bottom: 26 - (r?.0 ?? 0), turn: r?.1 ?? 1)
    var him = Grid()
    chef(&him, eyes: eyes, mouth: mouth, arm: .rest, dy: step == nil ? 0 : (step! % 2), hatTilt: hatTilt,
         footUp: step.map { $0 % 2 == 0 } ?? false, kick: kick, rightFootUp: step.map { $0 % 2 == 1 } ?? false)
    c.blit(left ? him.mirrored() : him, dx: dx)
    return c
}

/// Kick the left or the right thing: wind up, kick, it flies up in a smooth arc, spinning once,
/// lands back in its spot with a little bounce.
func kickSequence(at dx: Int, left: Bool, restTurn: Int) -> [(Grid, Int)] {
    func f(_ x: (Int, Int)?) -> ((Int, Int)?, (Int, Int)?) { left ? (x, nil) : (nil, x) }
    let steps = 10
    var out: [(Grid, Int)] = [
        (stroll(at: dx + (left ? 1 : -1), left: left, eyes: .side, mouth: .none, kick: .windUp), 320),   // leans back
    ]
    for k in 1...steps {
        let u = Double(k) / Double(steps + 1)
        let height = Int((4 * 15 * u * (1 - u)).rounded())               // parabola, peak 15 px
        let spin = restTurn + (k * 4) / (steps + 1)                     // one full turn over the flight
        let pose: Kick = k <= 2 ? .low : .none
        let face: Eyes = k <= 2 ? .shut : .open
        out.append((stroll(at: dx, left: left, eyes: face, mouth: .open, kick: pose, hatTilt: k <= 2 ? 1 : 0,
                           l: f((height, spin)).0, r: f((height, spin)).1), 70))
    }
    out.append((stroll(at: dx, left: left, eyes: .open, mouth: .open, l: f((2, restTurn)).0, r: f((2, restTurn)).1), 70))   // bounce
    out.append((stroll(at: dx, left: left, eyes: .happy, mouth: .smile), 700))     // back in its spot
    return out
}

/// Walk from one spot to another, 1 px a frame: feet take turns every two frames, a gentle bob.
func walk(from a: Int, to b: Int, left: Bool) -> [(Grid, Int)] {
    var out: [(Grid, Int)] = []
    var x = a, n = 0
    while x != b {
        x += b > x ? 1 : -1
        out.append((stroll(at: x, left: left, step: n / 2, eyes: .side), 115))
        n += 1
    }
    return out
}

// A mirrored chef's kicking foot ends at (20 - 19) + dx = dx + 1, so he stands at thingL's width + 0.
let kickL = 6                            // left thing spans 0...6 (upright)
let kickR = thingR - 20                  // his foot reaches x 19 + dx

var idle: [(Grid, Int)] = [
    (stroll(at: home), 2600),
    (stroll(at: home, eyes: .blink), 140),
    (stroll(at: home), 1600),
    (stroll(at: home, eyes: .shut, mouth: .open, hatTilt: 1), 800),     // yawn
    (stroll(at: home), 900),
    (stroll(at: home, left: true, eyes: .side), 700),                    // turns to the left one...
]
idle += walk(from: home, to: kickL, left: true)
idle += kickSequence(at: kickL, left: true, restTurn: 0)
idle.append((stroll(at: kickL), 300))                                   // turns round
idle += walk(from: kickL, to: home, left: false)
idle += [
    (stroll(at: home), 2200),
    (stroll(at: home, eyes: .blink), 140),
    (stroll(at: home), 1200),
    (stroll(at: home, eyes: .side), 700),                               // ...now the right one
]
idle += walk(from: home, to: kickR, left: false)
idle += kickSequence(at: kickR, left: false, restTurn: 1)
idle.append((stroll(at: kickR, left: true), 300))                       // turns round
idle += walk(from: kickR, to: home, left: true)
idle.append((stroll(at: home, left: true), 500))
idle.append((stroll(at: home, eyes: .open), 900))                       // "who, me?" (loop starts over)

// Work: stirring in a smooth circle (12 frames), steam rising a pixel a frame, flickering fire;
// every other round a carrot hops out of the soup in a little arc.
var work: [(Grid, Int)] = []
for k in 0..<24 {
    let a = 2 * Double.pi * Double(k % 12) / 12
    let hand = 21 + Int((1.5 * cos(a)).rounded())
    let tip = 30 + Int((3.5 * cos(a)).rounded())
    let hop = k - 14                                                    // carrot: frames 14...19
    let carrot: Int? = (0...5).contains(hop) ? [14, 11, 9, 9, 11, 14][hop] : nil
    work.append((frame {
        kitchen(&$0, fire: k % 3 + 1, steamPhase: k, carrotY: carrot, spoon: ((hand + 1, 11), tip))
        chef(&$0, eyes: .side, mouth: carrot != nil && hop <= 3 ? .open : .small, arm: .stir(handX: hand))
    }, 125))
}

/// The stick at any point of its toss: centre (cx, cy) and one of 8 angles (0 = upright).
func stickAt(_ c: inout Grid, cx: Int, cy: Int, angle: Int) {
    let dirs = [(0, 3), (2, 2), (3, 0), (2, -2), (0, -3), (-2, -2), (-3, 0), (-2, 2)]
    let (dx, dy) = dirs[((angle % 8) + 8) % 8]
    c.line(cx - dx, cy - dy, cx + dx, cy + dy, wood)
    c.dot(cx - dx, cy - dy, woodTip)
}

// Wait: tosses the stick up in a smooth arc, spinning, eyes following it, catches it,
// then waits a while looking at you; a "?" next to him all along.
var wait: [(Grid, Int)] = [
    (frame { kitchen(&$0, fire: 1, steamPhase: nil); chef(&$0, eyes: .up, mouth: .small, arm: .toss); stick(&$0, 0); questionMark(&$0, x: 25, y: 2) }, 300),
]
let tossSteps = 12
for k in 1...tossSteps {
    let u = Double(k) / Double(tossSteps + 1)
    let rise = 4 * 9 * u * (1 - u)                                       // up to 9 px above the hand
    let cy = 9 - Int(rise.rounded()), cx = 19 + Int((2 * sin(Double.pi * u)).rounded())
    wait.append((frame {
        kitchen(&$0, fire: k % 2 + 1, steamPhase: nil)
        chef(&$0, eyes: .up, mouth: k > 4 && k < 9 ? .open : .small, arm: .toss, dy: k > 3 && k < 10 ? 1 : 0)
        stickAt(&$0, cx: cx, cy: cy, angle: k)                              // one and a half spins
        questionMark(&$0, x: 25, y: k > 4 && k < 9 ? 1 : 2)
    }, 75))
}
wait += [
    (frame { kitchen(&$0, fire: 1, steamPhase: nil); chef(&$0, eyes: .big, mouth: .small, arm: .toss, footUp: true); stick(&$0, 0); questionMark(&$0, x: 25, y: 1) }, 260),
    (frame { kitchen(&$0, fire: 2, steamPhase: nil); chef(&$0, eyes: .big, mouth: .small, arm: .toss); stick(&$0, 0); questionMark(&$0, x: 25, y: 2) }, 2000),
]

// MARK: - Done: the pot with a roast turkey

let roast: UInt32 = 0xD98A3D, roastDark: UInt32 = 0xA65A27, roastLight: UInt32 = 0xF2B866
let bone: UInt32 = 0xF4F1EA, boneShade: UInt32 = 0xD6D2C8, lidKnob: UInt32 = 0x4A5058

/// A roast turkey on its back, legs up: 'W' bone, 'k' bone shade, 'R' golden skin, 'L' shine, 'd' darker crust.
let turkeyShape = [
    "...............WW.",
    "............WW.WW.",
    "............WWk...",
    "...dddddd..kdRd...",
    ".ddLLLRRRddRRRd...",
    "dLLRRRRRRRdRRd....",
    "dLRRRRRRRRRddd....",
    "dRRRRRRRRRRRRRd...",
    "dRRRRRRRRRRRRRd...",
    ".ddddddddddddd....",
]
func turkey(_ c: inout Grid, top: Int) {
    for (y, row) in turkeyShape.enumerated() where top + y < 14 { for (i, ch) in row.enumerated() where ch != "." {
        let col: UInt32 = ch == "W" ? bone : ch == "k" ? boneShade : ch == "R" ? roast : ch == "L" ? roastLight : roastDark
        c.dot(23 + i, top + y, col)
    } }
}

/// The pot from the work scene, fire out, its lid `lift` pixels up (0 = closed), a turkey inside
/// that comes up with the lid, steam puffs and sparkles. Returns the row of the lid's rim (for the hand).
@discardableResult
func potReveal(_ c: inout Grid, lift: Int, hop: Int = 0, pop: Int = 0, steamAt: [(Int, Int)] = [], sparks: Int? = nil) -> Int {
    c.fill(24, 24, 2, 3, burner); c.fill(36, 24, 2, 3, burner)
    let rim = 13 - lift - hop
    // The turkey sits under the lid and comes up with it; once the lid is high it pops up a little.
    if lift > 0 { turkey(&c, top: max(6 - pop, rim + 2)) }
    // Pot (drawn over the turkey: only what is above the rim shows)
    c.fill(23, 14, 16, 1, potRim)
    c.fill(24, 15, 14, 8, pot)
    c.fill(25, 23, 12, 1, pot)
    c.fill(25, 16, 1, 5, potShine)
    c.fill(21, 16, 2, 2, potRim); c.fill(39, 16, 2, 2, potRim)
    // Lid: knob, dome, rim
    c.fill(29, rim - 3, 4, 1, lidKnob)
    c.fill(26, rim - 2, 10, 1, potRim)
    c.fill(24, rim - 1, 14, 1, potRim)
    c.fill(26, rim - 2, 2, 1, lidShine)
    c.fill(23, rim, 16, 1, pot)
    for (x, y) in steamAt { c.fill(x, y, 2, 2, steam) }
    if let s = sparks {
        let sets: [[(Int, Int)]] = [[(42, 4), (31, 6), (43, 12)], [(41, 9), (27, 6), (43, 1)]]
        for (x, y) in sets[s % 2] {
            c.dot(x, y, spark); c.dot(x - 1, y, spark); c.dot(x + 1, y, spark); c.dot(x, y - 1, spark); c.dot(x, y + 1, spark)
        }
    }
    return rim
}

func doneFrame(lift: Int, hop: Int = 0, pop: Int = 0, steamAt: [(Int, Int)] = [], sparks: Int? = nil,
               eyes: Eyes = .happy, mouth: Mouth = .smile) -> Grid {
    frame {
        let rim = potReveal(&$0, lift: lift, hop: hop, pop: pop, steamAt: steamAt, sparks: sparks)
        chef(&$0, eyes: eyes, mouth: mouth, arm: .lift(toY: rim - 1), dy: hop)
    }
}

// Done: lifts the lid off the pot, a puff of steam, and a golden roast turkey pops up (played once)...
let doneIntro: [(Grid, Int)] = [
    (doneFrame(lift: 0, steamAt: [(39, 12), (34, 7)]), 450),
    (doneFrame(lift: 1, steamAt: [(40, 10), (35, 6)]), 70),
    (doneFrame(lift: 2, steamAt: [(20, 10), (40, 9), (25, 9)]), 70),
    (doneFrame(lift: 4, steamAt: [(20, 8), (40, 7), (24, 6), (36, 6)]), 60),
    (doneFrame(lift: 6, steamAt: [(19, 6), (41, 5), (37, 3)], mouth: .open), 60),
    (doneFrame(lift: 8, steamAt: [(19, 4), (42, 3), (38, 1)], mouth: .open), 60),
    (doneFrame(lift: 9, steamAt: [(42, 1)], eyes: .big, mouth: .open), 160),
    (doneFrame(lift: 9, pop: 1, sparks: 0, mouth: .open), 90),
]
// ...then ta-da, over and over: two happy hops, then he stands proudly while the turkey steams and twinkles.
let doneLoop: [(Grid, Int)] = [
    (doneFrame(lift: 9, hop: 1, pop: 1, sparks: 0, mouth: .open), 420),
    (doneFrame(lift: 9, steamAt: [(32, 6)], sparks: 1), 420),
    (doneFrame(lift: 9, hop: 1, pop: 1, sparks: 0, mouth: .open), 420),
    (doneFrame(lift: 9, steamAt: [(32, 6)], sparks: 1), 900),
    (doneFrame(lift: 9, steamAt: [(26, 6)], sparks: 0), 700),
    (doneFrame(lift: 9, steamAt: [(32, 6)], sparks: 1, eyes: .blink), 140),
    (doneFrame(lift: 9, steamAt: [(32, 5)], sparks: 1), 700),
    (doneFrame(lift: 9, steamAt: [(25, 5)], sparks: 0), 700),
]
let done = doneIntro + doneLoop

// MARK: - Write

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/characters"
let fm = FileManager.default
for name in (try? fm.contentsOfDirectory(atPath: out)) ?? [] where name.hasPrefix("chatgpt_") && name.hasSuffix(".png") {
    try? fm.removeItem(atPath: "\(out)/\(name)")
}
var animations: [[String: Any]] = []
for (state, frames) in [("idle", idle), ("work", work), ("wait", wait), ("done", done)] {
    var list: [[String: Any]] = []
    for (i, (grid, ms)) in frames.enumerated() {
        let file = "chatgpt_\(state)_\(i + 1).png"
        grid.save("\(out)/\(file)")
        list.append(["file": file, "duration_ms": ms])
    }
    var entry: [String: Any] = ["state": state, "frames": list]
    // The pot is opened once; after that only the celebration repeats.
    if state == "done" { entry["loop_from"] = "chatgpt_done_\(doneIntro.count + 1).png" }
    animations.append(entry)
}
let json: [String: Any] = ["character": "ChatGPT pet (blue chef, let him cook)", "note": "Drawn by tools/make-chef.swift.", "animations": animations]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    .write(to: URL(fileURLWithPath: "\(out)/chatgpt-animation.json"))
print("Chef written to \(out)")
