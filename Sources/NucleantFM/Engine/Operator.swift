//
//  Operator.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's fm_op_kernel.cc and fm_core.cc
//  (Copyright 2012 Google Inc.; Apache License 2.0, see Licenses/msfa.txt).
//  Changed: the buses are handed in rather than kept by a core object.
//

/// One operator's sound from block to block.
struct OperatorState: Sendable {
    /// The level for this block, as its envelope gives it: Q24, a doubling
    /// to the unit.
    var level: Int32 = 0
    /// The gain the last block ended at, which this one starts from.
    var gain: Int32 = 0
    /// The phase step a sample, where 2²⁴ is a cycle.
    var step: Int32 = 0
    var phase: Int32 = 0
}

/// A block of an operator that nothing modulates.
@inline(__always)
func playOperator(
    into output: UnsafeMutablePointer<Int32>, phase: Int32, step: Int32, from gain1: Int32, to gain2: Int32,
    adding: Bool, sine: UnsafePointer<Int32>
) {
    let gainStep = (gain2 &- gain1 &+ Int32(Tables.block >> 1)) >> Tables.blockShift
    var gain = gain1
    var phase = phase
    if adding {
        for index in 0..<Tables.block {
            gain &+= gainStep
            let y = Tables.sine(phase, sine)
            output[index] &+= Int32(truncatingIfNeeded: (Int64(y) &* Int64(gain)) &>> 24)
            phase &+= step
        }
    } else {
        for index in 0..<Tables.block {
            gain &+= gainStep
            let y = Tables.sine(phase, sine)
            output[index] = Int32(truncatingIfNeeded: (Int64(y) &* Int64(gain)) &>> 24)
            phase &+= step
        }
    }
}

/// A block of an operator whose phase `input` modulates.
@inline(__always)
func playOperator(
    into output: UnsafeMutablePointer<Int32>, modulatedBy input: UnsafePointer<Int32>,
    phase: Int32, step: Int32, from gain1: Int32, to gain2: Int32,
    adding: Bool, sine: UnsafePointer<Int32>
) {
    let gainStep = (gain2 &- gain1 &+ Int32(Tables.block >> 1)) >> Tables.blockShift
    var gain = gain1
    var phase = phase
    if adding {
        for index in 0..<Tables.block {
            gain &+= gainStep
            let y = Tables.sine(phase &+ input[index], sine)
            output[index] &+= Int32(truncatingIfNeeded: (Int64(y) &* Int64(gain)) &>> 24)
            phase &+= step
        }
    } else {
        for index in 0..<Tables.block {
            gain &+= gainStep
            let y = Tables.sine(phase &+ input[index], sine)
            output[index] = Int32(truncatingIfNeeded: (Int64(y) &* Int64(gain)) &>> 24)
            phase &+= step
        }
    }
}

/// A block of an operator that modulates itself: by the mean of its last
/// two samples, which `feedback` carries from block to block.
@inline(__always)
func playOperator(
    into output: UnsafeMutablePointer<Int32>, phase: Int32, step: Int32, from gain1: Int32, to gain2: Int32,
    feedback: inout SIMD2<Int32>, shift: Int32, adding: Bool, sine: UnsafePointer<Int32>
) {
    let gainStep = (gain2 &- gain1 &+ Int32(Tables.block >> 1)) >> Tables.blockShift
    var gain = gain1
    var phase = phase
    var y0 = feedback[0]
    var y = feedback[1]
    if adding {
        for index in 0..<Tables.block {
            gain &+= gainStep
            let scaled = (y0 &+ y) >> (shift + 1)
            y0 = y
            y = Tables.sine(phase &+ scaled, sine)
            y = Int32(truncatingIfNeeded: (Int64(y) &* Int64(gain)) &>> 24)
            output[index] &+= y
            phase &+= step
        }
    } else {
        for index in 0..<Tables.block {
            gain &+= gainStep
            let scaled = (y0 &+ y) >> (shift + 1)
            y0 = y
            y = Tables.sine(phase &+ scaled, sine)
            y = Int32(truncatingIfNeeded: (Int64(y) &* Int64(gain)) &>> 24)
            output[index] = y
            phase &+= step
        }
    }
    feedback = SIMD2(y0, y)
}

extension Six<OperatorState> {
    /// A block of all six, wired as `algorithm` (0…31) says. `output` is
    /// added to; `buses` holds two blocks of scratch.
    mutating func play(
        into output: UnsafeMutablePointer<Int32>, buses: UnsafeMutablePointer<Int32>,
        algorithm: Int, feedback: inout SIMD2<Int32>, feedbackShift: Int32, tables: Tables
    ) {
        // Below this gain an operator is not worth playing.
        let threshold: Int32 = 1120
        let sine = tables.sine
        var hasContents = SIMD3<Int32>(1, 0, 0)
        for index in 0..<6 {
            let flags = Int32(tables.algorithms[algorithm * 6 + index])
            var adding = flags & 0x04 != 0
            let inBus = Int((flags >> 4) & 3)
            let outBus = Int(flags & 3)
            let out = outBus == 0 ? output : buses + (outBus - 1) * Tables.block
            let gain1 = self[index].gain
            let gain2 = tables.exponential(self[index].level &- (14 << 24))
            self[index].gain = gain2
            let phase = self[index].phase
            let step = self[index].step

            if gain1 >= threshold || gain2 >= threshold {
                if hasContents[outBus] == 0 {
                    adding = false
                }
                if inBus == 0 || hasContents[inBus] == 0 {
                    if flags & 0xc0 == 0xc0 && feedbackShift < 16 {
                        playOperator(
                            into: out, phase: phase, step: step, from: gain1, to: gain2,
                            feedback: &feedback, shift: feedbackShift, adding: adding, sine: sine
                        )
                    } else {
                        playOperator(
                            into: out, phase: phase, step: step, from: gain1, to: gain2,
                            adding: adding, sine: sine
                        )
                    }
                } else {
                    playOperator(
                        into: out, modulatedBy: buses + (inBus - 1) * Tables.block,
                        phase: phase, step: step, from: gain1, to: gain2, adding: adding, sine: sine
                    )
                }
                hasContents[outBus] = 1
            } else if !adding {
                hasContents[outBus] = 0
            }
            self[index].phase = phase &+ (step &<< Tables.blockShift)
        }
    }
}
