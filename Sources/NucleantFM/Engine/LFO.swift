//
//  LFO.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's lfo.cc (Copyright 2013 Google Inc.;
//  Apache License 2.0, see Licenses/msfa.txt). Changed: the rate comes
//  with each call rather than from a global, and every voice has its own.
//

/// The DX7's low frequency oscillator, once a block.
struct LFO: Sendable {
    /// Q32: 2³² is a cycle.
    private var phase: UInt32 = 0
    private var step: UInt32 = 0
    private var waveform: Int32 = 0
    private var random: UInt8 = 0
    private var isSynced = false
    private var delayState: UInt32 = 0
    private var delayStep: UInt32 = 0
    private var delayStep2: UInt32 = 0

    /// Its speed, delay, key sync and waveform, from now on. Where it is
    /// in its cycle stays.
    mutating func set(_ lfo: DX7LFO, tables: Tables, clock: Clock) {
        step = UInt32(tables.lfoSpeeds[Int(lfo.speed.held(to: 0...99))] * Double(clock.lfoRatio))
        var a = 99 - lfo.delay.held(to: 0...99)
        if a == 99 {
            delayStep = ~0
            delayStep2 = ~0
        } else {
            a = (16 + (a & 15)) << (1 + (a >> 4))
            delayStep = clock.lfoDelayUnit &* UInt32(a)
            a &= 0xff80
            a = max(0x80, a)
            delayStep2 = clock.lfoDelayUnit &* UInt32(a)
        }
        waveform = Int32(lfo.waveform.rawValue)
        isSynced = lfo.keySync
    }

    /// Where it is for the next block: 0…1 in Q24.
    mutating func next(tables: Tables) -> Int32 {
        phase &+= step
        switch waveform {
        case 0:
            var x = Int32(truncatingIfNeeded: phase >> 7)
            x ^= Int32(truncatingIfNeeded: 0 &- (phase >> 31))
            x &= (1 << 24) - 1
            return x
        case 1:
            return Int32(truncatingIfNeeded: (~phase ^ (1 << 31)) >> 8)
        case 2:
            return Int32(truncatingIfNeeded: (phase ^ (1 << 31)) >> 8)
        case 3:
            return Int32(truncatingIfNeeded: (~phase >> 7) & (1 << 24))
        case 4:
            return (1 << 23) + (Tables.sine(Int32(truncatingIfNeeded: phase >> 8), tables.sine) >> 1)
        case 5:
            if phase < step {
                random = UInt8(truncatingIfNeeded: (Int32(random) * 179 + 17) & 0xff)
            }
            let x = Int32(random ^ 0x80)
            return (x + 1) << 16
        default:
            return 1 << 23
        }
    }

    /// How far it has faded in after its delay, for the next block: 0…1
    /// in Q24.
    mutating func nextDelay() -> Int32 {
        let delta = delayState < (1 << 31) ? delayStep : delayStep2
        let d = UInt64(delayState) + UInt64(delta)
        if d > UInt64(UInt32.max) {
            return 1 << 24
        }
        delayState = UInt32(d)
        if d < (1 << 31) {
            return 0
        }
        return Int32(truncatingIfNeeded: (d >> 7) & ((1 << 24) - 1))
    }

    /// A note starts: the delay runs again, and with key sync the cycle
    /// does too.
    mutating func keyDown() {
        if isSynced {
            phase = (1 << 31) - 1
        }
        delayState = 0
    }
}
