//
//  Note.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's dx7note.cc and controllers.h (Copyright
//  2012, 2013 Google Inc., Copyright 2016-2025 Pascal Gauthier; Apache
//  License 2.0, see Licenses/msfa.txt). Changed: it reads a `DX7Patch`
//  rather than a voice's bytes; a note can have any pitch, the nearest key
//  standing in for the scaling; a parameter changed while it plays
//  restarts only the envelopes whose values changed; a note is over once
//  the operators that reach the output are, where the original also waits
//  for modulators that add to a bus; microtuning, MTS-ESP and MPE are left
//  out.
//

import Foundation

/// What moves a note from outside its patch, for one block.
struct Modulation: Sendable {
    /// Added to every operator's pitch, the fixed ones too: the pitch bend
    /// and the tuning. Q24 octaves.
    var pitch: Int32 = 0
    /// 0…127: how far the modulation sources send the LFO to the pitch.
    var pitchDepth: Int32 = 0
    /// 0…127: how far they send it to the operators' levels.
    var amplitudeDepth: Int32 = 0
    /// 0…127: how far they open the operators that follow them, 127 fully.
    var envelopeBias: Int32 = 127
    /// How far a glide moves this block. Q24 octaves.
    var glideStep: Int32 = 0
    /// Whether a glide moves in semitones.
    var isGlissando = false

    /// Takes in a modulation source: of each thing it moves, the most any
    /// source asks for. The first to bias the envelopes takes them over
    /// from being fully open.
    mutating func add(_ source: DX7ModulationSource, isFirstBias: inout Bool) {
        let steps = Int32((min(max(source.value, 0), 1) * 127).rounded())
        let range = Float(0.01 * Double(source.range.held(to: 0...99)))
        let total = Int32(Float(steps) * range)
        if source.destinations.contains(.amplitude) {
            amplitudeDepth = max(amplitudeDepth, total)
        }
        if source.destinations.contains(.pitch) {
            pitchDepth = max(pitchDepth, total)
        }
        if source.destinations.contains(.envelopeBias) {
            envelopeBias = isFirstBias ? total : max(envelopeBias, total)
            isFirstBias = false
        }
    }
}

/// One note of a DX7 voice: its six operators, their envelopes and the
/// pitch envelope, from a key going down to the last of its release.
struct Note: Sendable {
    private struct Part: Sendable {
        var envelope = AmplitudeEnvelope()
        /// Q24 octaves, 0 at 1 Hz.
        var pitch: Int32 = 0
        /// Where a glide to `pitch` has come.
        var glide: Int32 = 0
        var amplitudeSensitivity: Int32 = 0
        var isFixed = false
    }

    private var parts = Six(repeating: Part())
    private var operators = Six(repeating: OperatorState())
    private var pitchEnvelope = PitchEnvelope()
    private var feedback = SIMD2<Int32>()
    private var feedbackShift: Int32 = 16
    /// 0…31.
    private var algorithm = 0
    private var pitchDepth: Int32 = 0
    private var pitchSensitivity: Int32 = 0
    private var amplitudeDepth: Int32 = 0
    /// A bit for each operator that is on, operator 6 the lowest.
    private var switches: UInt8 = 0x3f

    private var isStarted = false
    /// The key, 0…127, that the scaling goes by.
    private var key: Int32 = 60
    private var velocity: Int32 = 100
    /// The pitch a ratio of 1 plays. Q24 octaves, 0 at 1 Hz.
    private var pitch: Int32 = 0

    /// The pitch of MIDI note 0, and a semitone, in Q24 octaves.
    static let lowestPitch: Int32 = 50_857_777
    static let semitone: Int32 = (1 << 24) / 12

    /// Whether any operator that is heard still has a level to play.
    func isPlaying(tables: Tables) -> Bool {
        guard isStarted else { return false }
        for index in 0..<6 where tables.algorithms[algorithm * 6 + index] & 0x03 == 0 {
            if parts[index].envelope.isActive { return true }
        }
        return false
    }

    // MARK: Keys

    /// A key goes down: every envelope starts from silence. `glides` keeps
    /// the pitch the last note had come to, for this one to move on from.
    mutating func start(
        _ patch: DX7Patch, key: Int32, velocity: Int32, pitch: Int32, glides: Bool,
        tables: Tables, clock: Clock
    ) {
        let hadPitch = isStarted
        isStarted = true
        self.key = key
        self.velocity = velocity
        self.pitch = pitch
        for index in 0..<6 {
            let source = patch[operator: 6 - index]
            parts[index].envelope.start(
                rates: source.envelope.rates, levels: source.envelope.levels,
                outputLevel: Note.outputLevel(of: source, key: key, velocity: velocity, tables: tables),
                rateScaling: Note.rateScaling(key: key, sensitivity: source.rateScaling.held(to: 0...7)),
                tables: tables, clock: clock
            )
            let frequency = Note.pitch(of: source, at: pitch, tables: tables)
            parts[index].isFixed = source.mode == .fixed
            parts[index].pitch = frequency
            if !(glides && hadPitch) {
                parts[index].glide = frequency
            }
            parts[index].amplitudeSensitivity =
                tables.amplitudeModulationSensitivity[Int(source.amplitudeModulationSensitivity.held(to: 0...3))]
        }
        pitchEnvelope.start(
            rates: patch.pitchEnvelope.rates, levels: patch.pitchEnvelope.levels, tables: tables, clock: clock
        )
        setCommon(patch, tables: tables)
    }

    /// The patch changed under a note that plays: its values from the next
    /// block on. An operator's envelope is only disturbed when its own
    /// values changed.
    mutating func update(_ patch: DX7Patch, tables: Tables, clock: Clock) {
        guard isStarted else { return }
        for index in 0..<6 {
            let source = patch[operator: 6 - index]
            parts[index].pitch = Note.pitch(of: source, at: pitch, tables: tables)
            parts[index].isFixed = source.mode == .fixed
            parts[index].amplitudeSensitivity =
                tables.amplitudeModulationSensitivity[Int(source.amplitudeModulationSensitivity.held(to: 0...3))]

            let rates = source.envelope.rates
            let levels = source.envelope.levels
            let outputLevel = Note.outputLevel(of: source, key: key, velocity: velocity, tables: tables)
            let rateScaling = Note.rateScaling(key: key, sensitivity: source.rateScaling.held(to: 0...7))
            let envelope = parts[index].envelope
            if envelope.rates != rates || envelope.levels != levels
                || envelope.outputLevel != outputLevel || envelope.rateScaling != rateScaling {
                parts[index].envelope.update(
                    rates: rates, levels: levels, outputLevel: outputLevel, rateScaling: rateScaling,
                    tables: tables, clock: clock
                )
            }
        }
        pitchEnvelope.update(rates: patch.pitchEnvelope.rates, levels: patch.pitchEnvelope.levels)
        setCommon(patch, tables: tables)
    }

    /// The key goes up: every envelope makes for its last level.
    mutating func release(tables: Tables, clock: Clock) {
        for index in 0..<6 {
            parts[index].envelope.key(down: false, tables: tables, clock: clock)
        }
        pitchEnvelope.key(down: false, tables: tables, clock: clock)
    }

    /// Every operator back at the start of its cycle.
    mutating func syncOscillators() {
        for index in 0..<6 {
            operators[index].gain = 0
            operators[index].phase = 0
        }
    }

    /// Nothing sounds any more.
    mutating func stop() {
        isStarted = false
        for index in 0..<6 {
            operators[index].gain = 0
        }
    }

    private mutating func setCommon(_ patch: DX7Patch, tables: Tables) {
        algorithm = Int(patch.algorithm.held(to: 1...32)) - 1
        let amount = patch.feedback.held(to: 0...7)
        feedbackShift = amount != 0 ? 8 - amount : 16
        pitchDepth = (patch.lfo.pitchDepth.held(to: 0...99) * 165) >> 6
        pitchSensitivity = tables.pitchModulationSensitivity[Int(patch.pitchModulationSensitivity.held(to: 0...7))]
        amplitudeDepth = (patch.lfo.amplitudeDepth.held(to: 0...99) * 165) >> 6
        var switches: UInt8 = 0
        for index in 0..<6 where patch[operator: 6 - index].isOn {
            switches |= 1 << UInt8(index)
        }
        self.switches = switches
    }

    // MARK: A block

    /// The next block of the note, added to `output`. `buses` holds two
    /// blocks of scratch; `lfo` and `lfoDelay` are the LFO's place and how
    /// far it has faded in, 0…1 in Q24.
    mutating func play(
        into output: UnsafeMutablePointer<Int32>, buses: UnsafeMutablePointer<Int32>,
        lfo: Int32, lfoDelay: Int32, modulation: Modulation, tables: Tables, clock: Clock
    ) {
        // The pitch: its envelope, and the LFO as far as the patch or the
        // modulation sources send it, whichever is more.
        let depth = UInt32(truncatingIfNeeded: pitchDepth) &* UInt32(truncatingIfNeeded: lfoDelay)
        let swing = pitchSensitivity &* (lfo &- (1 << 23))
        let fromPatch = abs(Int32(truncatingIfNeeded: (Int64(depth) * Int64(swing)) >> 39))
        let fromSources = abs(Int32(truncatingIfNeeded: (Int64(modulation.pitchDepth) * Int64(swing)) >> 14))
        let vibrato = max(fromPatch, fromSources)
        let pitchModulation = pitchEnvelope.next(tables: tables, clock: clock)
            &+ (swing < 0 ? -vibrato : vibrato) &+ modulation.pitch

        // The level: the same of the LFO's other half, and how far the
        // sources hold the operators that follow them down.
        let fall = (1 << 24) &- lfo
        var tremolo = UInt32(truncatingIfNeeded: (Int64(amplitudeDepth) * Int64(lfoDelay)) >> 8)
        tremolo = UInt32(truncatingIfNeeded: (Int64(tremolo) * Int64(fall)) >> 24)
        let fromSourcesLevel = UInt32(truncatingIfNeeded: (Int64(modulation.amplitudeDepth) * Int64(fall)) >> 7)
        var amplitudeModulation = max(tremolo, fromSourcesLevel)
        let bias = UInt32(truncatingIfNeeded: (modulation.envelopeBias + 1) << 17)
        amplitudeModulation = max((1 << 24) &- bias, amplitudeModulation)

        for index in 0..<6 {
            guard switches & (1 << UInt8(index)) != 0 else {
                // Its envelope goes on, unheard.
                _ = parts[index].envelope.next(tables: tables, clock: clock)
                operators[index].level = 0
                continue
            }
            var pitch = parts[index].pitch
            if parts[index].isFixed {
                operators[index].step = tables.phaseStep(pitch &+ modulation.pitch, scale: clock.frequencyScale)
            } else {
                let glide = parts[index].glide
                if glide != pitch {
                    let destination = pitch
                    pitch = glide
                    if modulation.isGlissando {
                        pitch = Note.roundedToSemitone(pitch)
                    }
                    let isRising = glide < destination
                    var moved = glide &+ (isRising ? modulation.glideStep : -modulation.glideStep)
                    if (isRising && moved > destination) || (!isRising && moved < destination) {
                        moved = destination
                    }
                    parts[index].glide = moved
                }
                operators[index].step = tables.phaseStep(pitch &+ pitchModulation, scale: clock.frequencyScale)
            }

            var level = parts[index].envelope.next(tables: tables, clock: clock)
            let sensitivity = parts[index].amplitudeSensitivity
            if sensitivity != 0 {
                let amount = UInt32(truncatingIfNeeded: (UInt64(amplitudeModulation) * UInt64(sensitivity)) >> 24)
                let curve = UInt32(exp(Double(Float(amount) / 262_144) * 0.07 + 12.2))
                let less = UInt32(truncatingIfNeeded: (UInt64(UInt32(bitPattern: level)) * (UInt64(curve) << 4)) >> 28)
                level &-= Int32(bitPattern: less)
            }
            operators[index].level = level
        }

        operators.play(
            into: output, buses: buses, algorithm: algorithm,
            feedback: &feedback, feedbackShift: feedbackShift, tables: tables
        )
    }

    // MARK: What a key does to an operator

    /// An operator's pitch for a note whose ratio 1 is at `pitch`. Q24
    /// octaves, 0 at 1 Hz.
    private static func pitch(of source: DX7Operator, at pitch: Int32, tables: Tables) -> Int32 {
        let coarse = source.coarse.held(to: 0...31)
        let fine = source.fine.held(to: 0...99)
        let detune = source.detune.held(to: -7...7)
        switch source.mode {
        case .ratio:
            var result = pitch
            // The detune is less the higher the note, as measured from a DX7.
            let ratio = 0.0209 * exp(-0.396 * Double(Float(result) / Float(1 << 24))) / 7
            result = Int32(Double(result) + ratio * Double(result) * Double(detune))
            result &+= tables.coarse[Int(coarse)]
            if fine != 0 {
                // 2²⁴ over the logarithm of 2.
                result &+= Int32((24_204_406.323123 * log(1 + 0.01 * Double(fine)) + 0.5).rounded(.down))
            }
            return result
        case .fixed:
            // A hundredth of a decade to the step.
            var result = (4_458_616 * ((coarse & 3) * 100 + fine)) >> 3
            result += detune > 0 ? 13_457 * detune : 0
            return result
        }
    }

    /// An operator's level for a key and a velocity, in the envelope's
    /// 32nds of a step.
    private static func outputLevel(of source: DX7Operator, key: Int32, velocity: Int32, tables: Tables) -> Int32 {
        var level = AmplitudeEnvelope.scaled(source.outputLevel.held(to: 0...99), tables: tables)
        level += levelScaling(source.levelScaling, key: key, tables: tables)
        level = min(127, level)
        level = level << 5
        level += velocityScaling(velocity, sensitivity: source.velocitySensitivity.held(to: 0...7), tables: tables)
        return max(0, level)
    }

    private static func velocityScaling(_ velocity: Int32, sensitivity: Int32, tables: Tables) -> Int32 {
        let clamped = max(0, min(127, velocity))
        let value = Int32(tables.velocity[Int(clamped >> 1)]) - 239
        return ((sensitivity * value + 7) >> 3) << 4
    }

    private static func rateScaling(key: Int32, sensitivity: Int32) -> Int32 {
        let x = min(31, max(0, key / 3 - 7))
        return (sensitivity * x) >> 3
    }

    private static func levelScaling(_ scaling: DX7LevelScaling, key: Int32, tables: Tables) -> Int32 {
        let offset = key - scaling.breakPoint.held(to: 0...99) - 17
        if offset >= 0 {
            return curve(group: (offset + 1) / 3, depth: scaling.rightDepth.held(to: 0...99), scaling.rightCurve, tables: tables)
        }
        return curve(group: -(offset - 1) / 3, depth: scaling.leftDepth.held(to: 0...99), scaling.leftCurve, tables: tables)
    }

    private static func curve(group: Int32, depth: Int32, _ curve: DX7LevelScaling.Curve, tables: Tables) -> Int32 {
        var scale: Int32
        switch curve {
        case .negativeLinear, .positiveLinear:
            scale = (group * depth * 329) >> 12
        case .negativeExponential, .positiveExponential:
            let raw = Int32(tables.exponentialScaling[Int(min(group, Int32(tables.exponentialScaling.count - 1)))])
            scale = (raw * depth * 329) >> 15
        }
        if curve == .negativeLinear || curve == .negativeExponential {
            scale = -scale
        }
        return scale
    }

    private static func roundedToSemitone(_ pitch: Int32) -> Int32 {
        pitch - (pitch - lowestPitch) % semitone
    }
}

extension DX7Envelope {
    /// The four rates and the four levels as the engine takes them.
    var rates: SIMD4<Int32> {
        SIMD4(rate1.held(to: 0...99), rate2.held(to: 0...99), rate3.held(to: 0...99), rate4.held(to: 0...99))
    }

    var levels: SIMD4<Int32> {
        SIMD4(level1.held(to: 0...99), level2.held(to: 0...99), level3.held(to: 0...99), level4.held(to: 0...99))
    }
}
