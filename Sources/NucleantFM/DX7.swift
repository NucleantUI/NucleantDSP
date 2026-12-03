//
//  DX7.swift
//  NucleantFM
//
//  The voice around msfa's note, as its synth_unit.cc drives one
//  (Copyright 2012 Google Inc.; Apache License 2.0, see Licenses/msfa.txt):
//  the LFO, the key going down and up, the blocks of 64 samples and how
//  their integers become samples. Changed: it is one voice with its own
//  LFO, its samples are not cut to 16 bits, and it plays at any rate.
//

import Foundation

/// A DX7 voice: six sine operators that modulate each other, wired by one
/// of 32 algorithms, each with its own envelope. One note at a time, in
/// every channel, wherever an oscillator goes.
///
///     var voice = DX7(.electricPiano)
///     voice.open(note: 60, velocity: 100)
///     // …
///     voice.close()
///
/// `open` starts a note and `close` releases it; the patch's envelopes do
/// the rest, so it needs no `Envelope` after it. `isActive` is true until
/// the release has run out, which is when a voice can be given the next
/// note. Polyphony is several of them.
///
/// Every parameter of the patch is the voice's own, to read and to change
/// while it plays:
///
///     voice.algorithm = 5
///     voice.feedback = 6
///     voice.op2.outputLevel = 82
///
/// A change is heard from the next block of 64 samples on, without the
/// note starting again. `voice.patch` is all of them at once, to swap one
/// sound for another.
///
/// It plays at the engine's own level: one operator at full output peaks
/// near 1/8, so that several voices can be added together.
@dynamicMemberLookup
public struct DX7: AudioProcessor {
    /// What the voice sounds like: the next note's, and the playing one's
    /// from the next block on.
    public var patch: DX7Patch {
        didSet { isChanged = true }
    }

    /// The level: 1 is the engine's own.
    public var amplitude: Float = 1
    /// In semitones, up or down: moves the note that plays, and the ones
    /// after it.
    public var pitchBend: Float = 0
    /// In cents, up or down: the voice's tuning against the others.
    public var tune: Float = 0
    /// A glide into each note from the one this voice played before.
    public var portamento = DX7Portamento()

    /// What a player moves while the voice sounds. Each does nothing until
    /// it is given a range and a destination.
    public var modulationWheel = DX7ModulationSource()
    public var footController = DX7ModulationSource()
    public var breathController = DX7ModulationSource()
    public var aftertouch = DX7ModulationSource()

    private let tables = Tables.shared
    private var clock = Clock()
    private var note = Note()
    private var lfo = LFO()

    /// A key to put down at the next block.
    private struct Key: Sendable {
        var key: Int32
        var pitch: Int32
        var velocity: Int32
    }

    private var starting: Key?
    /// The key goes up at the next block.
    private var isClosing = false
    /// The patch has changed since the engine last took it.
    private var isChanged = false
    /// The portamento the glide's step was worked out for, and the step.
    private var glide: (portamento: DX7Portamento, sampleRate: Double, step: Int32)?

    /// Three blocks: the one that plays, and the two the operators
    /// modulate each other through.
    private var blocks = ContiguousArray<Int32>(repeating: 0, count: 3 * Tables.block)
    /// How many samples at the end of the playing block are still to be
    /// handed out.
    private var pending = 0

    /// A voice that plays `patch`: the init voice, a plain sine, unless
    /// one is given.
    public init(_ patch: DX7Patch = DX7Patch()) {
        self.patch = patch
        lfo.set(patch.lfo, tables: tables, clock: clock)
    }

    /// The patch's parameters as the voice's own: `voice.feedback` is
    /// `voice.patch.feedback`.
    @inlinable
    public subscript<Value>(dynamicMember keyPath: WritableKeyPath<DX7Patch, Value>) -> Value {
        get { patch[keyPath: keyPath] }
        set { patch[keyPath: keyPath] = newValue }
    }

    /// Whether a note still sounds: from `open` until the release has run
    /// out. An operator whose envelope ends above 0 never does.
    public var isActive: Bool {
        starting != nil || note.isPlaying(tables: tables)
    }

    /// Starts a note: a MIDI note, 60 middle C, and how hard it is played,
    /// 1…127. The patch's `transpose` moves it.
    public mutating func open(note: Int, velocity: Int = 100) {
        let key = (note + Int(patch.transpose.held(to: -24...24))).held(to: 0...127)
        starting = Key(key: key, pitch: Note.lowestPitch + Note.semitone * key, velocity: velocity.held(to: 0...127))
        isClosing = false
    }

    /// Starts a note at exactly `frequency`, in hertz, whatever tuning
    /// that belongs to. The nearest key stands in where the patch scales
    /// by key.
    public mutating func open(frequency: Float, velocity: Int = 100) {
        let transpose = Double(patch.transpose.held(to: -24...24)) / 12
        let octaves = min(max(log2(Double(max(frequency, 0.01))) + transpose, 0), 20)
        let key = Int((69 + 12 * (octaves - log2(440))).rounded()).held(to: 0...127)
        starting = Key(key: key, pitch: Int32(octaves * Double(1 << 24)), velocity: velocity.held(to: 0...127))
        isClosing = false
    }

    /// Releases the note: its envelopes fall to their last level.
    public mutating func close() {
        isClosing = true
    }

    /// Silent at once, the note cut off.
    public mutating func reset() {
        note.stop()
        starting = nil
        isClosing = false
        pending = 0
    }

    public mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        guard channels > 0, sampleRate > 0 else { return }
        if sampleRate != clock.sampleRate {
            clock = Clock(sampleRate: sampleRate)
            isChanged = true
        }
        let frames = buffer.count / channels
        let gain = amplitude / Float(1 << 28)

        // Out of `self` while it is pointed into, and back after: an empty
        // array is not allocated.
        var blocks = ContiguousArray<Int32>()
        swap(&blocks, &self.blocks)
        blocks.withUnsafeMutableBufferPointer { blocks in
            guard let block = blocks.baseAddress else { return }
            buffer.withUnsafeMutableBufferPointer { samples in
                guard let samples = samples.baseAddress else { return }
                var frame = 0
                while frame < frames {
                    if pending == 0 {
                        play(into: block)
                        pending = Tables.block
                    }
                    let count = min(pending, frames - frame)
                    let source = block + (Tables.block - pending)
                    let destination = samples + frame * channels
                    if channels == 1 {
                        var index = 0
                        let gains = SIMD4<Float>(repeating: gain)
                        while index + 4 <= count {
                            let four = UnsafeRawPointer(source + index).loadUnaligned(as: SIMD4<Int32>.self)
                            UnsafeMutableRawPointer(destination + index)
                                .storeBytes(of: SIMD4<Float>(four) * gains, as: SIMD4<Float>.self)
                            index += 4
                        }
                        while index < count {
                            destination[index] = Float(source[index]) * gain
                            index += 1
                        }
                    } else {
                        for index in 0..<count {
                            let sample = Float(source[index]) * gain
                            for channel in 0..<channels {
                                destination[index * channels + channel] = sample
                            }
                        }
                    }
                    pending -= count
                    frame += count
                }
            }
        }
        swap(&blocks, &self.blocks)
    }

    /// How far a glide moves in a block, worked out again only when the
    /// portamento or the rate has changed.
    private mutating func glideStep() -> Int32 {
        if let glide, glide.portamento == portamento, glide.sampleRate == clock.sampleRate {
            return glide.step
        }
        var step = clock.quickestGlide
        if portamento.time > 0 {
            // The DX7's 0…99 over the 0…127 the glide's curve is written in.
            let time = Int32((Double(portamento.time.held(to: 0...99)) * 127 / 99).rounded())
            step = clock.glideStep(time: time, isGlissando: portamento.isGlissando)
        }
        glide = (portamento, clock.sampleRate, step)
        return step
    }

    /// The next block: the keys that went down or up since the last, the
    /// patch if it changed, then the LFO and the note.
    ///
    /// `block` is three blocks long: the sound in the first, as the
    /// engine's integers, 2²⁸ to the unit; the rest is scratch.
    mutating func play(into block: UnsafeMutablePointer<Int32>) {
        if isChanged {
            lfo.set(patch.lfo, tables: tables, clock: clock)
            if starting == nil {
                note.update(patch, tables: tables, clock: clock)
            }
            isChanged = false
        }
        if let key = starting {
            lfo.keyDown()
            note.start(
                patch, key: key.key, velocity: key.velocity, pitch: key.pitch, glides: portamento.time > 0,
                tables: tables, clock: clock
            )
            if patch.oscillatorKeySync {
                note.syncOscillators()
            }
            starting = nil
        }
        if isClosing {
            note.release(tables: tables, clock: clock)
            isClosing = false
        }

        // The LFO runs whether or not a note does, as the DX7's.
        let lfoValue = lfo.next(tables: tables)
        let lfoDelay = lfo.nextDelay()
        block.update(repeating: 0, count: Tables.block)
        guard note.isPlaying(tables: tables) else { return }

        var modulation = Modulation()
        modulation.pitch = Int32(Double(pitchBend) * Double(1 << 24) / 12)
            &+ Int32(Double(tune) * Double(1 << 24) / 1_200)
        var isFirstBias = true
        modulation.add(modulationWheel, isFirstBias: &isFirstBias)
        modulation.add(breathController, isFirstBias: &isFirstBias)
        modulation.add(footController, isFirstBias: &isFirstBias)
        modulation.add(aftertouch, isFirstBias: &isFirstBias)
        modulation.glideStep = glideStep()
        modulation.isGlissando = portamento.time > 0 && portamento.isGlissando
        note.play(
            into: block, buses: block + Tables.block,
            lfo: lfoValue, lfoDelay: lfoDelay, modulation: modulation, tables: tables, clock: clock
        )
    }
}
