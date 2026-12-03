// Turns the 4-frame "brick joke" Claude work animation into a brick-by-brick build:
// one brick lands on every hammer strike, bottom to top, then the finished tower is shown
// for a moment and the build starts over.
//
// Usage:
//   swiftc -o /tmp/make-brick-work tools/make-brick-work.swift
//   /tmp/make-brick-work <folder with the original claude_work_1..4.png> Resources/characters
//
// Source frames: 1 = hammer coming down, 2 = wind-up (hammer high), 3 and 4 = strike with sparks.
import AppKit

typealias Px = UInt32?   // 0xRRGGBB, nil = transparent
let W = 90, H = 60

let brickBody: UInt32 = 0xD7B995, brickSeam: UInt32 = 0x8E7459, brickFresh: UInt32 = 0xF1D7B6
let brickColors: Set<UInt32> = [brickBody, brickSeam, brickFresh]

var colorSpace: NSColorSpace?

func load(_ path: String) -> [[Px]] {
    let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: path)))!
    colorSpace = colorSpace ?? rep.colorSpace
    return (0..<H).map { y in (0..<W).map { x in
        var p = [Int](repeating: 0, count: 4)
        rep.getPixel(&p, atX: x, y: y)
        return p[3] < 128 ? nil : UInt32(p[0]) << 16 | UInt32(p[1]) << 8 | UInt32(p[2])
    } }
}

func save(_ g: [[Px]], _ path: String) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for y in 0..<H { for x in 0..<W {
        var p = [0, 0, 0, 0]
        if let c = g[y][x] { p = [Int(c >> 16 & 255), Int(c >> 8 & 255), Int(c & 255), 255] }
        rep.setPixel(&p, atX: x, y: y)
    } }
    let tagged = colorSpace.flatMap { rep.retagging(with: $0) } ?? rep
    try! tagged.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let args = CommandLine.arguments
let src = args.count > 1 ? args[1] : "."
let out = args.count > 2 ? args[2] : "Resources/characters"
let f = (1...4).map { load("\(src)/claude_work_\($0).png") }

// 1. The finished tower: frame 4 has every brick; where the hammer or sparks cover it,
//    take the brick from another frame. Fresh-brick highlights become normal bricks.
var tower: [[Px]] = Array(repeating: Array(repeating: nil, count: W), count: H)
for y in 0..<H { for x in 0..<W {
    for frame in [f[3], f[1], f[2], f[0]] {
        if let c = frame[y][x], brickColors.contains(c) { tower[y][x] = c == brickFresh ? brickBody : c; break }
    }
} }

// 2. Courses: the tower is laid in horizontal rows separated by full mortar lines.
var seamRow = Array(repeating: false, count: H)
for y in 0..<H {
    let row = tower[y].compactMap { $0 }
    let seams = row.filter { $0 == brickSeam }.count
    seamRow[y] = seams >= 4 && Double(seams) >= 0.6 * Double(row.count)
}
var course = Array(repeating: -1, count: H)      // course number per pixel row (seam rows: -1)
var c = 0
for y in 0..<H where !seamRow[y] { if y > 0 && seamRow[y - 1] { c += 1 }; course[y] = c }

// Bricks = pieces of brick body inside one course, split by the vertical joints.
var label = Array(repeating: Array(repeating: -1, count: W), count: H)
var bricks: [[(Int, Int)]] = []
for y in 0..<H { for x in 0..<W where tower[y][x] == brickBody && label[y][x] < 0 && course[y] >= 0 {
    var stack = [(x, y)], cells: [(Int, Int)] = []
    label[y][x] = bricks.count
    while let (cx, cy) = stack.popLast() {
        cells.append((cx, cy))
        for (nx, ny) in [(cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)]
        where nx >= 0 && nx < W && ny >= 0 && ny < H && label[ny][nx] < 0
            && tower[ny][nx] == brickBody && course[ny] == course[cy] {
            label[ny][nx] = bricks.count
            stack.append((nx, ny))
        }
    }
    bricks.append(cells)
} }
// Tiny slivers join the brick next to them in the same course.
func courseOf(_ b: [(Int, Int)]) -> Int { course[b.map(\.1).max()!] }
for i in bricks.indices where !bricks[i].isEmpty && bricks[i].count < 8 {
    let ci = courseOf(bricks[i])
    var target: Int?
    for (x, y) in bricks[i] {
        for (nx, ny) in [(x + 1, y), (x - 1, y), (x + 2, y), (x - 2, y), (x, y + 1), (x, y - 1)]
        where nx >= 0 && nx < W && ny >= 0 && ny < H && label[ny][nx] >= 0 && label[ny][nx] != i
            && !bricks[label[ny][nx]].isEmpty && courseOf(bricks[label[ny][nx]]) == ci {
            target = label[ny][nx]; break
        }
        if target != nil { break }
    }
    if let t = target {
        for (x, y) in bricks[i] { label[y][x] = t }
        bricks[t] += bricks[i]
        bricks[i] = []
    }
}
// Mortar: a full mortar line is laid on top of the course below it; a vertical joint goes
// with the brick to its right (the one laid after it).
for y in 0..<H { for x in 0..<W where tower[y][x] == brickSeam {
    let order = seamRow[y]
        ? [(x, y + 1), (x, y + 2), (x, y - 1), (x + 1, y + 1), (x - 1, y + 1)]
        : [(x + 1, y), (x - 1, y), (x + 2, y), (x - 2, y), (x, y + 1), (x, y - 1)]
    for (nx, ny) in order where nx >= 0 && nx < W && ny >= 0 && ny < H && label[ny][nx] >= 0
        && tower[ny][nx] == brickBody && !bricks[label[ny][nx]].isEmpty {
        label[y][x] = label[ny][nx]
        bricks[label[ny][nx]].append((x, y))
        break
    }
} }
// Any leftover mortar pixel goes with a brick touching it, so nothing is lost.
for y in 0..<H { for x in 0..<W where tower[y][x] != nil && label[y][x] < 0 {
    for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1), (x - 1, y - 1), (x + 1, y - 1), (x - 1, y + 1), (x + 1, y + 1)]
    where nx >= 0 && nx < W && ny >= 0 && ny < H && label[ny][nx] >= 0 && !bricks[label[ny][nx]].isEmpty {
        label[y][x] = label[ny][nx]
        bricks[label[ny][nx]].append((x, y))
        break
    }
} }
bricks = bricks.filter { !$0.isEmpty }
// Build order: bottom course first, each course from left to right, so every brick rests
// on bricks that are already there.
let bodyOf: ([(Int, Int)]) -> [(Int, Int)] = { b in b.filter { tower[$0.1][$0.0] == brickBody } }
bricks.sort { a, b in
    let ca = courseOf(bodyOf(a)), cb = courseOf(bodyOf(b))
    return ca != cb ? ca > cb : a.map(\.0).min()! < b.map(\.0).min()!
}

// 3. Claude + hammer + sparks layer of each source frame (everything that isn't a brick).
let poses = f.map { frame in frame.map { row in row.map { c -> Px in c.flatMap { brickColors.contains($0) ? nil : $0 } } } }
let comingDown = poses[0], windUp = poses[1], hit1 = poses[2], hit2 = poses[3]

let hammerColors: Set<UInt32> = [0xA7AFB8, 0x7D858F, 0x8A5A3B, 0xF2C14E, 0xF4F1EA]

/// Draws the bricks laid so far, the new one (lifted by `lift` while it's being lowered into
/// place), then Claude on top. In strike frames the hammer and sparks move to the new brick's height.
func compose(_ pose: [[Px]], placed: Int, fresh: Int?, lift: Int = 0, hammerAt: Int? = nil) -> [[Px]] {
    var g: [[Px]] = Array(repeating: Array(repeating: nil, count: W), count: H)
    for i in 0..<placed { for (x, y) in bricks[i] {
        let c = tower[y][x]!
        g[y][x] = (i == fresh && c == brickBody) ? brickFresh : c
    } }
    if let f = fresh, f >= placed {               // still being lowered: draw it above its spot
        for (x, y) in bricks[f] where y - lift >= 0 {
            let c = tower[y][x]!
            g[y - lift][x] = c == brickBody ? brickFresh : c
        }
    }
    let strikeY = 36                              // where the hammer head hits in the source frames
    let dy = hammerAt.map { max(-16, min(6, $0 - strikeY)) } ?? 0
    for y in 0..<H { for x in 0..<W {
        guard let c = pose[y][x] else { continue }
        if dy != 0 && x >= 50 && hammerColors.contains(c) {
            let ny = y + dy
            if ny >= 0 && ny < H { g[ny][x] = c }
        } else {
            g[y][x] = c
        }
    } }
    return g
}

// 4. One strike per brick.
var frames: [([[Px]], Int)] = []          // image, milliseconds
for k in 0..<bricks.count {
    let body = bodyOf(bricks[k]).map(\.1)
    let centre = (body.min()! + body.max()!) / 2
    // The new brick sinks smoothly into place while the hammer winds up and comes down.
    for (lift, ms) in [(5, 110), (4, 100), (3, 100)] { frames.append((compose(windUp, placed: k, fresh: k, lift: lift), ms)) }
    for (lift, ms) in [(2, 60), (1, 60)] { frames.append((compose(comingDown, placed: k, fresh: k, lift: lift), ms)) }
    frames.append((compose(hit1, placed: k + 1, fresh: k, hammerAt: centre), 150))  // tap: in place
    frames.append((compose(hit2, placed: k + 1, fresh: k, hammerAt: centre), 200))
}
frames.append((compose(windUp, placed: bricks.count, fresh: nil), 1600))   // admire the result
// The tower crumbles from the top, two bricks at a time, so the next build starts from nothing
// without the tower just vanishing.
for left in stride(from: bricks.count - 2, through: 0, by: -2) {
    frames.append((compose(comingDown, placed: left, fresh: nil), 55))
}
frames.append((compose(windUp, placed: 0, fresh: nil), 500))                // a breath, then build again

// Remove older numbered frames, then write the new set and its timings.
let fm = FileManager.default
for name in (try? fm.contentsOfDirectory(atPath: out)) ?? [] where name.hasPrefix("claude_work_") && name.hasSuffix(".png") {
    try? fm.removeItem(atPath: "\(out)/\(name)")
}
var timing: [[String: Any]] = []
for (i, (g, ms)) in frames.enumerated() {
    let name = "claude_work_\(i + 1).png"
    save(g, "\(out)/\(name)")
    timing.append(["file": name, "duration_ms": ms])
}
let json: [String: Any] = [
    "character": "claude", "state": "work", "width": W, "height": H, "loop": true,
    "note": "Brick by brick: one brick per hammer strike. Generated by tools/make-brick-work.swift from the 4-frame brick joke v2.",
    "source": "https://github.com/nokzon/touchbar-claude", "frames": timing,
]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    .write(to: URL(fileURLWithPath: "\(out)/claude-work-animation.json"))
print("bricks: \(bricks.count), frames: \(frames.count), loop: \(frames.map(\.1).reduce(0, +)) ms")
print("brick sizes:", bricks.map(\.count))
