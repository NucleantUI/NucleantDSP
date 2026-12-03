//
//  AmplitudeEnvelope.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's env.cc (Copyright 2012 Google Inc.,
//  Copyright 2017 Pascal Gauthier; Apache License 2.0, see
//  Licenses/msfa.txt). Changed: the rate comes with each call rather than
//  from a global, and a wait is as long at every rate (the original
//  shortens it above 44.1 kHz where it should lengthen it).
//

/// An operator's level over a note, as the DX7 moves it: in the DX7's
/// logarithmic steps, and once a block.
struct AmplitudeEnvelope: Sendable {
    private(set) var rates = SIMD4<Int32>()
    private(set) var levels = SIMD4<Int32>()
    /// The operator's level, in the DX7's 32nds of a step: its output
    /// level with the key's scaling and the velocity in it.
    private(set) var outputLevel: Int32 = 0
    /// How much faster the key makes the rates.
    private(set) var rateScaling: Int32 = 0

    /// Q24, a doubling to the unit.
    private var level: Int32 = 0
    private var target: Int32 = 0
    private var isRising = false
    /// 0…3 on the way to that level, 4 once the last is reached.
    private var stage: Int32 = 4
    private var step: Int32 = 0
    /// Samples at 44.1 kHz left to wait where a stage has nowhere to go.
    private var wait: Int32 = 0
    private var isDown = false
    private var isStarted = false

    /// Whether it still has somewhere to go, or rests at a level that
    /// sounds.
    var isActive: Bool { isStarted && (stage < 4 || levels[3] > 0) }

    /// A new note: from silence.
    mutating func start(
        rates: SIMD4<Int32>, levels: SIMD4<Int32>, outputLevel: Int32, rateScaling: Int32,
        tables: Tables, clock: Clock
    ) {
        isStarted = true
        self.rates = rates
        self.levels = levels
        self.outputLevel = outputLevel
        self.rateScaling = rateScaling
        level = 0
        isDown = true
        advance(to: 0, tables: tables, clock: clock)
    }

    /// The same note with other values: a held one makes for its third
    /// level again.
    mutating func update(
        rates: SIMD4<Int32>, levels: SIMD4<Int32>, outputLevel: Int32, rateScaling: Int32,
        tables: Tables, clock: Clock
    ) {
        self.rates = rates
        self.levels = levels
        self.outputLevel = outputLevel
        self.rateScaling = rateScaling
        if isDown {
            advance(to: 2, tables: tables, clock: clock)
        }
    }

    /// The level for the next block.
    mutating func next(tables: Tables, clock: Clock) -> Int32 {
        if wait != 0 {
            wait -= Int32(Tables.block)
            if wait <= 0 {
                wait = 0
                advance(to: stage + 1, tables: tables, clock: clock)
            }
        }
        if stage < 3 || (stage < 4 && !isDown) {
            if wait != 0 {
                // Nowhere to go yet.
            } else if isRising {
                // An attack starts with a jump, then closes in on its level.
                let jump: Int32 = 1716 << 16
                if level < jump {
                    level = jump
                }
                level &+= (((17 << 24) &- level) >> 24) &* step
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

    /// An output level 0…99 in the DX7's own steps: a straight line from
    /// 20 up, a curve below.
    static func scaled(_ outputLevel: Int32, tables: Tables) -> Int32 {
        outputLevel >= 20 ? 28 + outputLevel : tables.lowLevels[Int(outputLevel)]
    }

    private mutating func advance(to newStage: Int32, tables: Tables, clock: Clock) {
        stage = newStage
        guard stage < 4 else { return }
        let index = Int(stage)
        let newLevel = levels[index]
        var actual = AmplitudeEnvelope.scaled(newLevel, tables: tables) >> 1
        actual = (actual << 6) + outputLevel - 4256
        actual = max(actual, 16)
        target = actual << 16
        isRising = target > level

        var rate = (rates[index] * 41) >> 6
        rate += rateScaling
        rate = min(rate, 63)

        if target == level || (stage == 0 && newLevel == 0) {
            // How long the instrument takes over a stage that goes nowhere.
            let waitRate = min(rates[index] + rateScaling, 99)
            wait = waitRate < 77 ? tables.waits[Int(waitRate)] : 20 * (99 - waitRate)
            if waitRate < 77 && stage == 0 && newLevel == 0 {
                // An attack from nothing to nothing is quicker.
                wait /= 20
            }
            wait = Int32(truncatingIfNeeded: (Int64(wait) * clock.waitScale) >> 24)
        } else {
            wait = 0
        }
        step = (4 + (rate & 3)) << (2 + Tables.blockShift + (rate >> 2))
        step = Int32(truncatingIfNeeded: (Int64(step) * clock.envelopeScale) >> 24)
    }
}
