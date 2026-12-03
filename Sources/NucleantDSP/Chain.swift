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
public struct Chain<Content: ChainContent>: AudioProcessor {
    /// The block's processors, in the order they were written: a tuple of
    /// them.
    public var processors: Content.Processors

    public init(@AudioProcessorBuilder _ processors: () -> Content) {
        self.processors = processors()._processors
    }

    public mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        Content._process(&processors, into: &buffer, channels: channels, sampleRate: sampleRate)
    }
}

/// What a ``Chain`` can run: the processors of an ``AudioProcessorBuilder``
/// block. A `Chain` asks it how they are stored and to run them; nothing of
/// it is for use anywhere else.
public protocol ChainContent: Sendable {
    /// The processors as a `Chain` holds them: a tuple, each of its own
    /// type.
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
