import Testing
@testable import NucleantFM

/// The six operator envelopes, which move together in the lanes of the
/// same vectors.
@Suite struct EnvelopeTests {
    private struct Setting {
        var rates: SIMD4<Int32>
        var levels: SIMD4<Int32>
        var outputLevel: Int32
        var rateScaling: Int32
    }

    /// Six that have little in common: quick and slow, rising and falling,
    /// stages that go nowhere and so wait, an attack from nothing to
    /// nothing, one that never falls silent.
    private let settings = [
        Setting(rates: SIMD4(99, 99, 99, 99), levels: SIMD4(99, 99, 99, 0), outputLevel: 4_064, rateScaling: 0),
        Setting(rates: SIMD4(45, 30, 25, 40), levels: SIMD4(99, 60, 80, 0), outputLevel: 3_600, rateScaling: 3),
        Setting(rates: SIMD4(70, 50, 50, 55), levels: SIMD4(80, 80, 80, 0), outputLevel: 3_900, rateScaling: 0),
        Setting(rates: SIMD4(60, 40, 35, 30), levels: SIMD4(0, 99, 50, 0), outputLevel: 4_064, rateScaling: 6),
        Setting(rates: SIMD4(35, 80, 38, 60), levels: SIMD4(70, 99, 30, 20), outputLevel: 2_800, rateScaling: 1),
        Setting(rates: SIMD4(90, 42, 60, 40), levels: SIMD4(99, 0, 99, 0), outputLevel: 1_200, rateScaling: 0),
    ]

    /// The levels of a note held for `held` blocks and let go, with
    /// `settings[(lane + turn) % 6]` in each lane.
    private func levels(turn: Int, held: Int, blocks: Int, sampleRate: Double) -> [AmplitudeEnvelopes.Lanes] {
        let tables = Tables.shared
        let clock = Clock(sampleRate: sampleRate)
        var envelopes = AmplitudeEnvelopes()
        for lane in 0..<6 {
            let setting = settings[(lane + turn) % 6]
            envelopes.start(
                lane, rates: setting.rates, levels: setting.levels, outputLevel: setting.outputLevel,
                rateScaling: setting.rateScaling, tables: tables, clock: clock
            )
        }
        return (0..<blocks).map { block in
            if block == held {
                envelopes.release(tables: tables, clock: clock)
            }
            return envelopes.next(tables: tables, clock: clock)
        }
    }

    @Test(arguments: [44_100.0, 48_000, 96_000])
    func anEnvelopeMovesTheSameInWhicheverLane(_ sampleRate: Double) {
        let reference = levels(turn: 0, held: 3_000, blocks: 8_000, sampleRate: sampleRate)
        for turn in 1..<6 {
            let turned = levels(turn: turn, held: 3_000, blocks: 8_000, sampleRate: sampleRate)
            for lane in 0..<6 {
                // What lane has there, the reference has `turn` lanes on.
                let other = (lane + turn) % 6
                let differing = reference.indices.first { turned[$0][lane] != reference[$0][other] }
                #expect(differing == nil, "Setting \(other) in lane \(lane) differs at block \(differing ?? 0)")
            }
        }
    }

    @Test func theSixAreNotTheSame() {
        let all = levels(turn: 0, held: 3_000, blocks: 8_000, sampleRate: 44_100)
        for first in 0..<6 {
            for second in (first + 1)..<6 {
                #expect(all.contains { $0[first] != $0[second] }, "Lanes \(first) and \(second)")
            }
        }
    }

    @Test func theSpareLanesStayEmpty() {
        let all = levels(turn: 0, held: 3_000, blocks: 8_000, sampleRate: 44_100)
        #expect(all.allSatisfy { $0[6] == 0 && $0[7] == 0 })
    }

    @Test func aHeldNoteRestsAtItsThirdLevelAndAReleasedOneAtItsLast() {
        let tables = Tables.shared
        let clock = Clock()
        var envelopes = AmplitudeEnvelopes()
        for lane in 0..<6 {
            let setting = settings[lane]
            envelopes.start(
                lane, rates: setting.rates, levels: setting.levels, outputLevel: setting.outputLevel,
                rateScaling: setting.rateScaling, tables: tables, clock: clock
            )
        }
        // The level an envelope makes for, as the DX7 has it: Q24, a
        // doubling to the unit.
        func target(_ level: Int32, of setting: Setting) -> Int32 {
            let scaled = AmplitudeEnvelopes.scaled(level, tables: tables) >> 1
            return max((scaled << 6) + setting.outputLevel - 4_256, 16) << 16
        }
        var held = AmplitudeEnvelopes.Lanes()
        for _ in 0..<40_000 {
            held = envelopes.next(tables: tables, clock: clock)
        }
        for lane in 0..<6 {
            #expect(held[lane] == target(settings[lane].levels[2], of: settings[lane]), "Lane \(lane), held")
            #expect(envelopes.isActive(lane))
        }
        envelopes.release(tables: tables, clock: clock)
        var released = AmplitudeEnvelopes.Lanes()
        for _ in 0..<40_000 {
            released = envelopes.next(tables: tables, clock: clock)
        }
        for lane in 0..<6 {
            #expect(released[lane] == target(settings[lane].levels[3], of: settings[lane]), "Lane \(lane), released")
            // Only the one whose last level is above 0 goes on sounding.
            #expect(envelopes.isActive(lane) == (settings[lane].levels[3] > 0))
        }
    }
}
