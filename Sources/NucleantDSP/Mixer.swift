//
//  Mixer.swift
//  NucleantDSP
//

import AudioProtocols

/// Several processors side by side on the same sound: each is handed the
/// buffer as it came, and what they leave is added together, each at its
/// own level.
///
/// Inputs that make sound (oscillators) are mixed; inputs that change it
/// (filters, effects) run in parallel on the same signal.
///
/// Written as a block, every input is of its own type, and is reached by
/// its place in the block:
///
///     var oscillators = Mixer(levels: [0.4, 0.4, 0.3]) {
///         Oscillator(.sawtooth, frequency: 110)
///         PulseOscillator(frequency: 110.64)         // 10 cents up
///         Supersaw(frequency: 55)                    // an octave down
///     }
///
///     oscillators.inputs.2.level = 0.5
///     oscillators.inputs.1.source.frequency = 111
///
/// From an array the inputs are all of one type, any number of them, and
/// reached by their index:
///
///     var oscillators = Mixer([
///         Oscillator(.sawtooth, frequency: 110),
///         Oscillator(.sawtooth, frequency: 110.64),
///         Oscillator(.square, frequency: 55),
///     ], levels: [0.4, 0.4, 0.3])
///
///     oscillators.inputs[2].level = 0.5
///     oscillators.inputs[1].source.frequency = 111
///
/// A change of level is spread over the next buffer, so it does not click.
public struct Mixer<Sources: MixerSources>: AudioProcessor {
    /// The sources, each with its level: an array of ``MixerInput`` from an
    /// array, a tuple of them from a block. A block of one source has no
    /// places: `inputs` is that one input.
    public var inputs: Sources.Inputs

    /// Two halves: the sum of the inputs so far, and the input being
    /// rendered. A buffer longer than a half is mixed a half at a time, so
    /// nothing is allocated on the audio thread.
    private var scratch = ContiguousArray<Float>(repeating: 0, count: 2 * Mixer.chunk)

    /// Samples mixed at a time: 2048 frames of stereo.
    static var chunk: Int { 4_096 }

    /// The processors of `sources`, each at the level at its place in
    /// `levels`, or 1 past its end.
    public init(levels: [Float] = [], @AudioProcessorBuilder _ sources: () -> Sources) {
        self.inputs = sources()._inputs(levels: levels)
    }

    public init<Source: AudioProcessor>(_ inputs: [MixerInput<Source>]) where Sources == [Source] {
        self.inputs = inputs
    }

    /// `sources`, each at the level at its place in `levels`, or 1 past its
    /// end.
    public init<Source: AudioProcessor>(_ sources: [Source], levels: [Float] = []) where Sources == [Source] {
        self.inputs = sources._inputs(levels: levels)
    }

    public mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        let frames = buffer.count / channels
        let chunkFrames = Mixer.chunk / channels
        guard frames > 0, chunkFrames > 0 else { return }
        var start = 0
        while start < frames {
            let count = min(chunkFrames, frames - start)
            mix(into: &buffer, from: start, frames: count, of: frames, channels: channels, sampleRate: sampleRate)
            start += count
        }
    }

    /// The inputs over `frames` frames of `buffer` from frame `first`, of
    /// the `total` it has.
    private mutating func mix(
        into buffer: inout MutableSpan<Float>, from first: Int, frames: Int, of total: Int,
        channels: Int, sampleRate: Double
    ) {
        let samples = frames * channels
        let chunk = Mixer.chunk
        buffer.withUnsafeMutableBufferPointer { buffer in
            scratch.withUnsafeMutableBufferPointer { scratch in
                guard let sum = scratch.baseAddress, let start = buffer.baseAddress else { return }
                let sound = start + first * channels
                for index in 0..<samples { sum[index] = 0 }
                Sources._mix(&inputs, MixerPass(
                    sound: sound, sum: sum, part: sum + chunk,
                    frames: frames, channels: channels, sampleRate: sampleRate,
                    first: Float(first), total: Float(total), isLast: first + frames == total
                ))
                for index in 0..<samples { sound[index] = sum[index] }
            }
        }
    }
}

/// One processor in a ``Mixer``'s mix, and how loud it is in it.
public struct MixerInput<Source: AudioProcessor>: Sendable {
    public var source: Source
    /// The factor what it leaves is added at: 1 as it is, 0 not at all.
    public var level: Float
    /// The level the last buffer ended at.
    fileprivate var reached: Float

    public init(_ source: Source, level: Float = 1) {
        self.source = source
        self.level = level
        self.reached = level
    }

    /// What `source` leaves of `pass`'s sound, added to its sum at this
    /// input's level.
    fileprivate mutating func mix(_ pass: MixerPass) {
        let samples = pass.frames * pass.channels
        for index in 0..<samples { pass.part[index] = pass.sound[index] }
        var part = UnsafeMutableBufferPointer(start: pass.part, count: samples).mutableSpan
        source.process(into: &part, channels: pass.channels, sampleRate: pass.sampleRate)

        // The level goes from where the last buffer left it to its own over
        // the whole buffer, this part of it included.
        let from = reached
        let to = level
        for frame in 0..<pass.frames {
            let level = from == to ? to : from + (to - from) * (pass.first + Float(frame + 1)) / pass.total
            for channel in 0..<pass.channels {
                let index = frame * pass.channels + channel
                pass.sum[index] += level * pass.part[index]
            }
        }
        if pass.isLast { reached = level }
    }
}

/// A part of a buffer on its way through a ``Mixer``: what the mixer hands
/// its ``MixerSources`` to mix their inputs into. Nothing of it is for use
/// anywhere else.
public struct MixerPass {
    /// The part of the buffer being mixed, as it came.
    fileprivate let sound: UnsafeMutablePointer<Float>
    /// What the inputs so far have left, added together.
    fileprivate let sum: UnsafeMutablePointer<Float>
    /// Room for one input to render into.
    fileprivate let part: UnsafeMutablePointer<Float>
    fileprivate let frames: Int
    fileprivate let channels: Int
    fileprivate let sampleRate: Double
    /// The frames of the buffer before this part, and all it has.
    fileprivate let first: Float
    fileprivate let total: Float
    /// Whether the buffer ends with this part.
    fileprivate let isLast: Bool
}

/// What a ``Mixer`` can mix: an array of processors of one type, or the
/// processors of an ``AudioProcessorBuilder`` block, each of its own type.
/// A `Mixer` asks it how its inputs are stored and to mix them; nothing of
/// it is for use anywhere else.
public protocol MixerSources: Sendable {
    /// The sources as a `Mixer` holds them, each in a ``MixerInput`` with
    /// its level: an array of them, or a tuple.
    associatedtype Inputs: Sendable

    /// Each source at the level at its place in `levels`, or 1 past its end.
    func _inputs(levels: [Float]) -> Inputs

    /// Every one of `inputs` mixed into `pass`, where it is stored.
    static func _mix(_ inputs: inout Inputs, _ pass: MixerPass)
}

extension Array: MixerSources where Element: AudioProcessor {
    public func _inputs(levels: [Float]) -> [MixerInput<Element>] {
        indices.map { MixerInput(self[$0], level: $0 < levels.count ? levels[$0] : 1) }
    }

    public static func _mix(_ inputs: inout [MixerInput<Element>], _ pass: MixerPass) {
        for index in inputs.indices { inputs[index].mix(pass) }
    }
}

extension ProcessorTuple: MixerSources {
    public func _inputs(levels: [Float]) -> (repeat MixerInput<each Processor>) {
        var place = 0
        return (repeat makeInput(each value, levels: levels, at: &place))
    }

    public static func _mix(_ inputs: inout (repeat MixerInput<each Processor>), _ pass: MixerPass) {
        // A pack's elements cannot be changed through `repeat each`, and an
        // input is changed by playing. So each is mixed where it lies in the
        // tuple, which is laid out as a struct of them in order.
        withUnsafeMutablePointer(to: &inputs) { tuple in
            var offset = 0
            repeat mixElement((each Processor).self, in: UnsafeMutableRawPointer(tuple), at: &offset, pass)
        }
    }
}

/// `source` as an input at the level at `place` in `levels`, or 1 past its
/// end; `place` is left at the next.
private func makeInput<Source: AudioProcessor>(
    _ source: Source, levels: [Float], at place: inout Int
) -> MixerInput<Source> {
    defer { place += 1 }
    return MixerInput(source, level: place < levels.count ? levels[place] : 1)
}

/// The input whose source is of type `source` in a tuple of inputs, mixed
/// into `pass` where it is. `offset` is where the inputs before it end, and
/// is left where this one ends.
@inline(__always)
private func mixElement<Source: AudioProcessor>(
    _ source: Source.Type, in tuple: UnsafeMutableRawPointer, at offset: inout Int, _ pass: MixerPass
) {
    let alignment = MemoryLayout<MixerInput<Source>>.alignment
    offset = (offset + alignment - 1) & ~(alignment - 1)
    tuple.advanced(by: offset).assumingMemoryBound(to: MixerInput<Source>.self).pointee.mix(pass)
    offset += MemoryLayout<MixerInput<Source>>.size
}
