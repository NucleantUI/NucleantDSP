//
//  Chain.swift
//  NucleantDSP
//

import AudioProtocols

/// The processors of a block one after the other on the same buffer: the
/// first fills or changes it, and each one after it changes what the one
/// before left.
///
///     var voice = Chain {
///         Oscillator(.sawtooth, frequency: 110)
///         LadderFilter(cutoff: 800, resonance: 0.4)
///         Gain(decibels: -6)
///     }
///
/// It plays what `Oscillator(…).then(LadderFilter(…)).then(Gain(…))` plays.
/// Each processor is stored as it is, of its own type, and stays reachable
/// by its place in the block to change while it plays:
/// `voice.processors.1.cutoff = 1200`. A block of one processor has no
/// places: `processors` is that processor.
///
/// An `if` in the block is run through when its processors are there, and
/// a `for` runs every one of its, in order. They are reached by their
/// line's place too: an `if` as an optional, a `for` as an array, an
/// `if`-`else` as a ``ConditionalProcessors``.
///
///     var voice = Chain {
///         Oscillator(.sawtooth, frequency: 110)
///         if isWarm {
///             SoftSaturation(drive: 4)
///         }
///         for frequency in [200, 800, 3_200] as [Float] {
///             Biquad(.peak(decibels: 3), frequency: frequency)
///         }
///     }
///
///     voice.processors.1?.drive = 8
///     voice.processors.2[0].frequency = 250
public struct Chain<Content: ChainContent>: AudioProcessor {
    /// The block's processors, in the order they were written: a tuple with
    /// a place for every line.
    public var processors: Content.Processors

    public init(@AudioProcessorBuilder _ processors: () -> Content) {
        self.processors = processors()._processors
    }

    public mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        Content._process(&processors, into: &buffer, channels: channels, sampleRate: sampleRate)
    }
}

/// What a ``Chain`` can run: the processors of an ``AudioProcessorBuilder``
/// block, or of an `if` or a `for` in one. A `Chain` asks it how they are
/// stored and to run them; nothing of it is for use anywhere else.
public protocol ChainContent: Sendable {
    /// The processors as a `Chain` holds them: a tuple, each of its own
    /// type; an optional of them for an `if`, an array for a `for`.
    associatedtype Processors: Sendable

    var _processors: Processors { get }

    /// Every one of `processors` on `buffer`, in order, where it is stored.
    static func _process(
        _ processors: inout Processors, into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
    )
}

extension ProcessorTuple: ChainContent {
    public var _processors: (repeat each Processor) { value }

    public static func _process(
        _ processors: inout (repeat each Processor),
        into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
    ) {
        // A pack's elements cannot be changed through `repeat each`, and a
        // processor is changed by playing. So each is played where it lies
        // in the tuple, which is laid out as a struct of them in order.
        withUnsafeMutablePointer(to: &processors) { tuple in
            var offset = 0
            repeat processElement(
                (each Processor).self, in: UnsafeMutableRawPointer(tuple), at: &offset,
                into: &buffer, channels: channels, sampleRate: sampleRate
            )
        }
    }
}

extension ContentTuple: ChainContent {
    public var _processors: (repeat (each Content).Processors) {
        (repeat (each value)._processors)
    }

    public static func _process(
        _ processors: inout (repeat (each Content).Processors),
        into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
    ) {
        // As a `ProcessorTuple` does it: each line's processors where they
        // lie in the tuple.
        withUnsafeMutablePointer(to: &processors) { tuple in
            var offset = 0
            repeat processContent(
                (each Content).self, in: UnsafeMutableRawPointer(tuple), at: &offset,
                into: &buffer, channels: channels, sampleRate: sampleRate
            )
        }
    }
}

/// An `if`: its processors run when they are there, and the buffer left as
/// it is when they are not.
extension Optional: ChainContent where Wrapped: ChainContent {
    public var _processors: Wrapped.Processors? { self?._processors }

    public static func _process(
        _ processors: inout Wrapped.Processors?,
        into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
    ) {
        guard processors != nil else { return }
        Wrapped._process(&processors!, into: &buffer, channels: channels, sampleRate: sampleRate)
    }
}

/// An `if`-`else`: the processors of the side that was taken.
extension ConditionalProcessors: ChainContent where First: ChainContent, Second: ChainContent {
    public var _processors: ConditionalProcessors<First.Processors, Second.Processors> {
        if let first { return ConditionalProcessors<First.Processors, Second.Processors>(first: first._processors) }
        return ConditionalProcessors<First.Processors, Second.Processors>(second: second!._processors)
    }

    public static func _process(
        _ processors: inout ConditionalProcessors<First.Processors, Second.Processors>,
        into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
    ) {
        if processors.first != nil {
            First._process(&processors.first!, into: &buffer, channels: channels, sampleRate: sampleRate)
        }
        if processors.second != nil {
            Second._process(&processors.second!, into: &buffer, channels: channels, sampleRate: sampleRate)
        }
    }
}

/// A `for`: the processors of every time round, one after the other.
extension ProcessorArray: ChainContent {
    public var _processors: [Content.Processors] { elements.map(\._processors) }

    public static func _process(
        _ processors: inout [Content.Processors],
        into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
    ) {
        for index in processors.indices {
            Content._process(&processors[index], into: &buffer, channels: channels, sampleRate: sampleRate)
        }
    }
}

/// The processors of the line of type `content` in a tuple of every line's,
/// run on `buffer` where they are. `offset` is where the lines before it
/// end, and is left where this one ends.
@inline(__always)
private func processContent<Content: ChainContent>(
    _ content: Content.Type, in tuple: UnsafeMutableRawPointer, at offset: inout Int,
    into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
) {
    let alignment = MemoryLayout<Content.Processors>.alignment
    offset = (offset + alignment - 1) & ~(alignment - 1)
    Content._process(
        &tuple.advanced(by: offset).assumingMemoryBound(to: Content.Processors.self).pointee,
        into: &buffer, channels: channels, sampleRate: sampleRate
    )
    offset += MemoryLayout<Content.Processors>.size
}

/// The processor of type `type` in a tuple of them, run on `buffer` where
/// it is. `offset` is where the processors before it end, and is left where
/// this one ends.
@inline(__always)
private func processElement<Processor: AudioProcessor>(
    _ type: Processor.Type, in tuple: UnsafeMutableRawPointer, at offset: inout Int,
    into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double
) {
    let alignment = MemoryLayout<Processor>.alignment
    offset = (offset + alignment - 1) & ~(alignment - 1)
    tuple.advanced(by: offset).assumingMemoryBound(to: Processor.self).pointee
        .process(into: &buffer, channels: channels, sampleRate: sampleRate)
    offset += MemoryLayout<Processor>.size
}
