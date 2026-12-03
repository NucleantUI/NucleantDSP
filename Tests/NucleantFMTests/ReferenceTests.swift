import Foundation
import Testing
@testable import NucleantFM

/// A case from Reference/: patches, what happens to a voice block by block,
/// and a hash of every block as the original engine played it
/// (Reference/README.md).
struct ReferenceCase {
    struct Event {
        var block: Int
        var kind: UInt8
        var a: UInt8
        var b: UInt8
        var c: UInt8
    }

    var sampleRate: Double
    var events: [Event]
    var patches: [DX7Patch]
    var hashes: [UInt32]

    init(named name: String) throws {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "fmref", subdirectory: "Reference"))
        let bytes = [UInt8](try Data(contentsOf: url))
        var at = 4
        func word() -> Int {
            defer { at += 4 }
            return Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
        }
        try #require(bytes.count > 20 && bytes.prefix(4).elementsEqual("FMR1".utf8))
        sampleRate = Double(word())
        let blockCount = word()
        let eventCount = word()
        events = (0..<eventCount).map { _ in
            let block = word()
            defer { at += 4 }
            return Event(block: block, kind: bytes[at], a: bytes[at + 1], b: bytes[at + 2], c: bytes[at + 3])
        }
        let patchCount = word()
        patches = try (0..<patchCount).map { _ in
            defer { at += 156 }
            var patch = try #require(DX7Patch(parameters: bytes[at..<at + 155]))
            // The 156th byte: a bit for each operator that is on, operator
            // 6 the lowest.
            for index in 0..<6 {
                patch[operator: 6 - index].isOn = bytes[at + 155] & (1 << UInt8(index)) != 0
            }
            return patch
        }
        hashes = (0..<blockCount).map { _ in UInt32(truncatingIfNeeded: word()) }
        try #require(at == bytes.count)
    }

    /// The blocks `voice` plays differently from the original, as it goes
    /// through the case.
    func differences(playing voice: inout DX7) -> [Int] {
        var blocks = [Int32](repeating: 0, count: 3 * Tables.block)
        var differing: [Int] = []
        var next = 0
        for block in hashes.indices {
            while next < events.count, events[next].block == block {
                let event = events[next]
                switch event.kind {
                case 0: voice.open(note: Int(event.a), velocity: Int(event.b))
                case 1: voice.close()
                case 2: voice.patch = patches[Int(event.a)]
                // Fourteen bits around 8192, over a range of two semitones.
                case 3: voice.pitchBend = Float((Int(event.a) | Int(event.b) << 7) - 8192) / 8192 * 2
                case 4: voice.modulationWheel.value = Float(event.a) / 127
                case 5: voice.aftertouch.value = Float(event.a) / 127
                case 6: voice.breathController.value = Float(event.a) / 127
                case 7: voice.footController.value = Float(event.a) / 127
                case 8:
                    let destinations = DX7ModulationSource.Destinations(rawValue: Int(event.c))
                    switch event.a {
                    case 0: (voice.modulationWheel.range, voice.modulationWheel.destinations) = (Int(event.b), destinations)
                    case 1: (voice.footController.range, voice.footController.destinations) = (Int(event.b), destinations)
                    case 2: (voice.breathController.range, voice.breathController.destinations) = (Int(event.b), destinations)
                    default: (voice.aftertouch.range, voice.aftertouch.destinations) = (Int(event.b), destinations)
                    }
                case 9:
                    // The time whose place on the glide's curve is `b`.
                    let time = (0...99).first { Int((Double($0) * 127 / 99).rounded()) == Int(event.b) } ?? 0
                    voice.portamento = DX7Portamento(time: event.a != 0 ? time : 0, isGlissando: event.c != 0)
                case 10:
                    // 24 bits, signed, of an octave in 2²⁴.
                    let units = Int(Int8(bitPattern: event.a)) << 16 | Int(event.b) << 8 | Int(event.c)
                    voice.tune = Float(units) * 1_200 / Float(1 << 24)
                default: Issue.record("An event this test does not know: \(event.kind)")
                }
                next += 1
            }
            blocks.withUnsafeMutableBufferPointer { blocks in
                voice.play(into: blocks.baseAddress!)
            }
            if ReferenceCase.hash(blocks.prefix(Tables.block)) != hashes[block] {
                differing.append(block)
            }
        }
        return differing
    }

    /// FNV-1a over a block's samples, low byte first.
    static func hash(_ samples: some Sequence<Int32>) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for sample in samples {
            let value = UInt32(bitPattern: sample)
            for byte in 0..<4 {
                hash ^= (value >> UInt32(8 * byte)) & 0xff
                hash = hash &* 16_777_619
            }
        }
        return hash
    }
}

/// The engine against the one it is rewritten from: every block of every
/// case, sample for sample.
@Suite struct ReferenceTests {
    @Test(arguments: [
        "init", "algorithms", "feedback", "pitches", "scaling", "envelopes", "pitch-envelope",
        "lfo", "free-running", "switches", "transpose", "pitch-bend", "live-change", "random",
        "modulation-sources", "portamento", "tune",
    ])
    func playsAsTheOriginalDoes(_ name: String) throws {
        let reference = try ReferenceCase(named: name)
        #expect(reference.sampleRate == 44_100)
        let silence = ReferenceCase.hash(repeatElement(0, count: Tables.block))
        #expect(reference.hashes.contains { $0 != silence }, "The case plays something")
        var voice = DX7(reference.patches[0])
        let differing = reference.differences(playing: &voice)
        #expect(
            differing.isEmpty,
            "\(differing.count) of \(reference.hashes.count) blocks differ, the first at \(differing.prefix(8))"
        )
    }
}
