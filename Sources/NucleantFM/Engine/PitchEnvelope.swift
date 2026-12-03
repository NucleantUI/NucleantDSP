//
//  PitchEnvelope.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's pitchenv.cc (Copyright 2012 Google Inc.;
//  Apache License 2.0, see Licenses/msfa.txt). Changed: the rate comes
//  with each call rather than from a global.
//

/// A voice's pitch over a note, once a block.
struct PitchEnvelope: Sendable {
    private var rates = SIMD4<Int32>()
    private var levels = SIMD4<Int32>(repeating: 50)
    /// Q24 octaves from the note's pitch.
    private var level: Int32 = 0
    private var target: Int32 = 0
    private var isRising = false
    private var stage: Int32 = 4
    private var step: Int32 = 0
    private var isDown = false

    /// A new note: from the level a released one ends at.
    mutating func start(rates: SIMD4<Int32>, levels: SIMD4<Int32>, tables: Tables, clock: Clock) {
        self.rates = rates
        self.levels = levels
        level = Int32(tables.pitchEnvelopeLevels[Int(levels[3])]) << 19
        isDown = true
        advance(to: 0, tables: tables, clock: clock)
    }

    /// Other values for the stages still to come.
    mutating func update(rates: SIMD4<Int32>, levels: SIMD4<Int32>) {
        self.rates = rates
        self.levels = levels
    }

    /// The pitch for the next block.
    mutating func next(tables: Tables, clock: Clock) -> Int32 {
        if stage < 3 || (stage < 4 && !isDown) {
            if isRising {
                level &+= step
                if level >= target {
                    level = target
                    advance(to: stage + 1, tables: tables, clock: clock)
                }
            } else {
                level &-= step
                if level <= target {
                    level = target
                    advance(to: stage + 1, tables: tables, clock: clock)
                }
            }
        }
        return level
    }

    mutating func key(down: Bool, tables: Tables, clock: Clock) {
        if isDown != down {
            isDown = down
            advance(to: down ? 0 : 3, tables: tables, clock: clock)
        }
    }

    private mutating func advance(to newStage: Int32, tables: Tables, clock: Clock) {
        stage = newStage
        guard stage < 4 else { return }
        let index = Int(stage)
        target = Int32(tables.pitchEnvelopeLevels[Int(levels[index])]) << 19
        isRising = target > level
        step = Int32(tables.pitchEnvelopeRates[Int(rates[index])]) &* clock.pitchEnvelopeUnit
    }
}
