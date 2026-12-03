import Foundation
import NucleantFM
import Testing

/// `seconds` of `voice` at 44.1 kHz.
private func render(_ voice: inout DX7, seconds: Double) -> [Float] {
    var samples = ContiguousArray<Float>(repeating: 0, count: Int(seconds * 44_100))
    var start = 0
    while start < samples.count {
        let end = min(start + 512, samples.count)
        samples[start..<end].withUnsafeMutableBufferPointer { pointer in
            var span = pointer.mutableSpan
            voice.process(into: &span, channels: 1, sampleRate: 44_100)
        }
        start = end
    }
    return Array(samples)
}

private func peak(_ samples: some Sequence<Float>) -> Float {
    samples.reduce(0) { max($0, abs($1)) }
}

@Suite struct LibraryTests {
    @Test func hasItsPatchesUnderTheirNames() {
        #expect(DX7Patch.library.map(\.name) == ["E.PIANO", "BASS", "BELL", "BRASS", "ORGAN", "PAD"])
        #expect(DX7Patch.library[0] == .electricPiano)
        #expect(DX7Patch.library.allSatisfy { $0.name.count <= 10 })
        #expect(DX7(.bell).patch == .bell)
    }

    @Test func everyPatchIsADX7Voice() {
        // In a bank and out again it is the same, so every value is in range.
        let bank = DX7Bank(DX7Patch.library)
        let read = DX7Bank(sysex: bank.sysex)
        for (index, patch) in DX7Patch.library.enumerated() {
            #expect(read?[index] == patch, "\(patch.name)")
            #expect(DX7Patch(sysex: patch.sysex) == patch, "\(patch.name)")
        }
    }

    @Test(arguments: DX7Patch.library)
    func playsAndEnds(_ patch: DX7Patch) {
        for note in [36, 60, 84] {
            var voice = DX7(patch)
            voice.open(note: note)
            let held = render(&voice, seconds: 1.5)
            // Heard, and with room for more voices beside it.
            #expect(peak(held) > 0.05, "\(patch.name) at \(note)")
            #expect(peak(held) < 0.5, "\(patch.name) at \(note)")
            #expect(voice.isActive)

            voice.close()
            let released = render(&voice, seconds: 8)
            #expect(!voice.isActive, "\(patch.name) at \(note)")
            #expect(peak(released.suffix(4_410)) == 0)
        }
    }

    @Test func whatHoldsAndWhatDiesAway() {
        // After three seconds of a held key, against its first tenth.
        func kept(_ patch: DX7Patch) -> Float {
            var voice = DX7(patch)
            voice.open(note: 60)
            let samples = render(&voice, seconds: 3.5)
            return peak(samples[132_300...]) / peak(samples[..<4_410])
        }
        #expect(kept(.organ) > 0.9)
        #expect(kept(.bass) > 0.5)
        #expect(kept(.electricPiano) < 0.3)
        #expect(kept(.bell) < 0.3)
    }

    @Test func thePadComesInSlowly() {
        var pad = DX7(.pad)
        pad.open(note: 60)
        let samples = render(&pad, seconds: 2)
        #expect(peak(samples[..<2_205]) < 0.2 * peak(samples))

        var organ = DX7(.organ)
        organ.open(note: 60)
        let sharp = render(&organ, seconds: 2)
        #expect(peak(sharp[..<2_205]) > 0.8 * peak(sharp))
    }
}
