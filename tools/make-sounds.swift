// Makes AI Duo's little pixel melodies as WAV files in Resources/sounds.
// All of them are original, written note by note below.
// Run from the project folder:  swift tools/make-sounds.swift
import Foundation

enum Wave { case sine, square, triangle, bell, glide(Double, Double) }
struct Note { let midi: Double; let start: Double; let length: Double; let wave: Wave }

func n(_ m: Double, _ t: Double, _ d: Double, _ w: Wave) -> Note { Note(midi: m, start: t, length: d, wave: w) }

// name: (title, notes). MIDI note numbers: 60 = C4, 72 = C5, 84 = C6.
let melodies: [(String, String, [Note])] = [
    ("tuk", "Тук-тук", [n(67, 0, 0.09, .triangle), n(67, 0.13, 0.09, .triangle), n(74, 0.30, 0.25, .triangle)]),
    ("pyt", "Питаннячко", [n(72, 0, 0.12, .square), n(79, 0.14, 0.12, .square), n(81, 0.30, 0.30, .square)]),
    ("hei", "Гей, шеф!", [n(76, 0, 0.16, .triangle), n(84, 0.20, 0.35, .triangle)]),
    ("dzy", "Дзинь-дзинь", [n(83, 0, 0.5, .bell), n(88, 0.16, 0.8, .bell)]),
    ("mia", "М'яке нагадування", [n(81, 0, 0.45, .bell), n(77, 0.20, 0.70, .bell)]),
    ("tse", "Цеглинка", [n(60, 0, 0.06, .square), n(60, 0.10, 0.06, .square), n(60, 0.20, 0.06, .square),
                         n(72, 0.34, 0.40, .square), n(76, 0.38, 0.40, .square), n(79, 0.42, 0.40, .square),
                         n(84, 0.46, 0.50, .square)]),
    ("tad", "Та-да!", [n(67, 0, 0.10, .square), n(72, 0.12, 0.10, .square), n(76, 0.24, 0.10, .square),
                       n(79, 0.36, 0.40, .square)]),
    ("kry", "Кришечка", [n(96, 0, 0.07, .sine), n(91, 0.05, 0.07, .sine), n(88, 0.10, 0.07, .sine),
                         n(84, 0.15, 0.07, .sine), n(84, 0.25, 0.80, .bell)]),
    ("bul", "Бульк", [n(0, 0, 0.12, .glide(400, 900)), n(0, 0.18, 0.12, .glide(500, 1100))]),
]

let rate = 44_100.0

func hz(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }

/// Soft, band-limited waves (like a browser's oscillators): no harsh buzz.
func sample(_ wave: Wave, phase: Double, freq: Double) -> Double {
    switch wave {
    case .square:
        var v = 0.0, k = 1.0
        while k * freq < rate / 2 && k < 40 { v += sin(phase * k) / k; k += 2 }
        return v * 4 / .pi
    case .triangle:
        var v = 0.0, k = 1.0, sign = 1.0
        while k * freq < rate / 2 && k < 40 { v += sign * sin(phase * k) / (k * k); k += 2; sign = -sign }
        return v * 8 / (.pi * .pi)
    default:
        return sin(phase)
    }
}

/// One tone: 5 ms fade-in, then a smooth fade-out over its length.
func tone(_ out: inout [Double], from f0: Double, to f1: Double, start: Double, length: Double, wave: Wave, peak: Double) {
    let first = Int(start * rate), count = Int((length + 0.02) * rate)
    var phase = 0.0
    for i in 0..<count {
        let t = Double(i) / rate
        guard first + i < out.count else { break }
        let freq = f0 + (f1 - f0) * min(1, t / length)
        let env: Double
        if t < 0.005 { env = 0.0001 + (peak - 0.0001) * t / 0.005 }
        else if t < length { env = peak * pow(0.0001 / peak, (t - 0.005) / (length - 0.005)) }
        else { env = 0 }
        out[first + i] += env * sample(wave, phase: phase, freq: freq)
        phase += 2 * .pi * freq / rate
    }
}

func render(_ notes: [Note]) -> [Double] {
    let end = notes.map { $0.start + $0.length }.max() ?? 0
    var out = [Double](repeating: 0, count: Int((end + 0.1) * rate))
    for note in notes {
        switch note.wave {
        case .bell:
            tone(&out, from: hz(note.midi), to: hz(note.midi), start: note.start, length: note.length, wave: .sine, peak: 0.18)
            tone(&out, from: hz(note.midi) * 2.76, to: hz(note.midi) * 2.76, start: note.start, length: note.length * 0.4, wave: .sine, peak: 0.06)
        case .glide(let a, let b):
            tone(&out, from: a, to: b, start: note.start, length: note.length, wave: .sine, peak: 0.2)
        case .square:
            tone(&out, from: hz(note.midi), to: hz(note.midi), start: note.start, length: note.length, wave: .square, peak: 0.07)
        default:
            tone(&out, from: hz(note.midi), to: hz(note.midi), start: note.start, length: note.length, wave: note.wave, peak: 0.2)
        }
    }
    return out
}

func wav(_ samples: [Double]) -> Data {
    var d = Data()
    func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    let bytes = UInt32(samples.count * 2)
    d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); d.append(contentsOf: Array("WAVE".utf8))
    d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
    d.append(contentsOf: Array("data".utf8)); u32(bytes)
    for s in samples { u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32767))) }
    return d
}

let folder = URL(fileURLWithPath: "Resources/sounds")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (name, title, notes) in melodies {
    // Each melody brought up to the same clear level, loud enough for laptop speakers.
    let raw = render(notes)
    let peak = raw.map(abs).max() ?? 1
    try wav(raw.map { $0 * 0.85 / peak }).write(to: folder.appendingPathComponent(name + ".wav"))
    print("\(name).wav  \(title)")
}
