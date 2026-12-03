//
//  AmplitudeEnvelopes.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's env.cc (Copyright 2012 Google Inc.,
//  Copyright 2017 Pascal Gauthier; Apache License 2.0, see
//  Licenses/msfa.txt). Changed: the six envelopes of a note are kept
//  together and move in one step, the rate comes with each call rather
//  than from a global, and a wait is as long at every rate (the original
//  shortens it above 44.1 kHz where it should lengthen it).
//

/// The six operators' levels over a note, as the DX7 moves them: in the
/// DX7's logarithmic steps, and once a block.
///
/// The six are one envelope each in the lanes of the same vectors, so a
/// block moves them all at once. Only what happens now and then, an
/// envelope arriving at a level and setting out for the next, is done for
/// one envelope at a time. The last two lanes are not used.
struct AmplitudeEnvelopes: Sendable {
    typealias Lanes = SIMD8<Int32>

    /// Each envelope's four rates and four levels.
    private var rates = Six(repeating: SIMD4<Int32>())
    private var levels = Six(repeating: SIMD4<Int32>())
    /// The operators' levels, in the DX7's 32nds of a step: their output
    /// levels with the key's scaling and the velocity in them.
    private var outputLevel = Lanes()
    /// How much faster the key makes the rates.
    private var rateScaling = Lanes()

    /// Q24, a doubling to the unit.
    private var level = Lanes()
    private var target = Lanes()
    private var step = Lanes()
    /// Samples at 44.1 kHz left to wait where a stage has nowhere to go.
    private var wait = Lanes()
    /// 0…3 on the way to that level, 4 once the last is reached.
    private var stage = Lanes(repeating: 4)
    /// All bits of a lane whose envelope is on its way up.
    private var rising = Lanes()
    private var isDown = false
    private var isStarted = false

    /// Whether the envelope at `index` still has somewhere to go, or rests
    /// at a level that sounds.
    func isActive(_ index: Int) -> Bool {
        isStarted && (stage[index] < 4 || levels[index][3] > 0)
    }

    /// Whether the envelope at `index` has other values than these.
    func differs(
        _ index: Int, rates: SIMD4<Int32>, levels: SIMD4<Int32>, outputLevel: Int32, rateScaling: Int32
    ) -> Bool {
        self.rates[index] != rates || self.levels[index] != levels
            || self.outputLevel[index] != outputLevel || self.rateScaling[index] != rateScaling
    }

    /// A new note for the envelope at `index`: from silence. A key puts
    /// all six down together.
    mutating func start(
        _ index: Int, rates: SIMD4<Int32>, levels: SIMD4<Int32>, outputLevel: Int32, rateScaling: Int32,
        tables: Tables, clock: Clock
    ) {
        isStarted = true
        isDown = true
        self.rates[index] = rates
        self.levels[index] = levels
        self.outputLevel[index] = outputLevel
        self.rateScaling[index] = rateScaling
        level[index] = 0
        advance(index, to: 0, tables: tables, clock: clock)
    }

    /// The same note with other values for the envelope at `index`: held,
    /// it makes for its third level again.
    mutating func update(
        _ index: Int, rates: SIMD4<Int32>, levels: SIMD4<Int32>, outputLevel: Int32, rateScaling: Int32,
        tables: Tables, clock: Clock
    ) {
        self.rates[index] = rates
        self.levels[index] = levels
        self.outputLevel[index] = outputLevel
        self.rateScaling[index] = rateScaling
        if isDown {
            advance(index, to: 2, tables: tables, clock: clock)
        }
    }

    /// The key goes up: every envelope makes for its last level.
    mutating func release(tables: Tables, clock: Clock) {
        guard isDown else { return }
        isDown = false
        for index in 0..<6 {
            advance(index, to: 3, tables: tables, clock: clock)
        }
    }

    /// The six levels for the next block, in the first six lanes.
    mutating func next(tables: Tables, clock: Clock) -> Lanes {
        let zero = Lanes()
        let waiting = wait .!= zero
        if any(waiting) {
            wait = AmplitudeEnvelopes.pick(wait &- Int32(Tables.block), over: wait, where: lanes(waiting))
            let over = waiting .& (wait .<= zero)
            if any(over) {
                wait = AmplitudeEnvelopes.pick(zero, over: wait, where: lanes(over))
                for index in 0..<6 where over[index] {
                    advance(index, to: stage[index] + 1, tables: tables, clock: clock)
                }
            }
        }

        // A held note stays at its third level.
        let moving = lanes((stage .< Lanes(repeating: isDown ? 3 : 4)) .& (wait .== zero))
        guard moving != zero else { return level }
        let up = moving & rising
        let down = moving & ~rising
        // An attack starts with a jump, then closes in on its level.
        let jumped = pointwiseMax(level, Lanes(repeating: 1716 << 16))
        let risen = jumped &+ ((Lanes(repeating: 17 << 24) &- jumped) &>> 24) &* step
        var moved = AmplitudeEnvelopes.pick(risen, over: level &- step, where: up)
        let arrived = (up & lanes(moved .>= target)) | (down & lanes(moved .<= target))
        moved = AmplitudeEnvelopes.pick(target, over: moved, where: arrived)
        level = AmplitudeEnvelopes.pick(moved, over: level, where: moving)
        if arrived != zero {
            for index in 0..<6 where arrived[index] != 0 {
                advance(index, to: stage[index] + 1, tables: tables, clock: clock)
            }
        }
        return level
    }

    /// An output level 0…99 in the DX7's own steps: a straight line from
    /// 20 up, a curve below.
    static func scaled(_ outputLevel: Int32, tables: Tables) -> Int32 {
        outputLevel >= 20 ? 28 + outputLevel : tables.lowLevels[Int(outputLevel)]
    }

    /// A mask as lanes: all of a lane's bits where it holds.
    @inline(__always)
    private func lanes(_ mask: SIMDMask<Lanes>) -> Lanes {
        unsafeBitCast(mask, to: Lanes.self)
    }

    /// `values` in the lanes whose bits are all set in `mask`, `others` in
    /// the rest.
    @inline(__always)
    private static func pick(_ values: Lanes, over others: Lanes, where mask: Lanes) -> Lanes {
        (values & mask) | (others & ~mask)
    }

    /// The envelope at `index` sets out for the level of `newStage`.
    private mutating func advance(_ index: Int, to newStage: Int32, tables: Tables, clock: Clock) {
        stage[index] = newStage
        guard newStage < 4 else { return }
        let rates = rates[index]
        let at = Int(newStage)
        let newLevel = levels[index][at]
        var actual = AmplitudeEnvelopes.scaled(newLevel, tables: tables) >> 1
        actual = (actual << 6) + outputLevel[index] - 4256
        actual = max(actual, 16)
        let target = actual << 16
        let level = level[index]
        self.target[index] = target
        rising[index] = target > level ? -1 : 0

        var rate = (rates[at] * 41) >> 6
        rate += rateScaling[index]
        rate = min(rate, 63)

        var wait: Int32 = 0
        if target == level || (newStage == 0 && newLevel == 0) {
            // How long the instrument takes over a stage that goes nowhere.
            let waitRate = min(rates[at] + rateScaling[index], 99)
            wait = waitRate < 77 ? tables.waits[Int(waitRate)] : 20 * (99 - waitRate)
            if waitRate < 77 && newStage == 0 && newLevel == 0 {
                // An attack from nothing to nothing is quicker.
                wait /= 20
            }
            wait = Int32(truncatingIfNeeded: (Int64(wait) * clock.waitScale) >> 24)
        }
        self.wait[index] = wait
        let step: Int32 = (4 + (rate & 3)) << (2 + Tables.blockShift + (rate >> 2))
        self.step[index] = Int32(truncatingIfNeeded: (Int64(step) * clock.envelopeScale) >> 24)
    }
}
