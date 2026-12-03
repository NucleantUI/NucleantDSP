//
//  AudioProcessorBuilder.swift
//  NucleantDSP
//

import AudioProtocols

/// Builds the processors of a block: one processor a line, each of its own
/// type, in the order they are written.
///
///     var voice = Chain {
///         Mixer(levels: [0.4, 0.4, 0.3]) {
///             Oscillator(.sawtooth, frequency: 110)
///             PulseOscillator(frequency: 110.64)
///             Supersaw(frequency: 55)
///         }
///         LadderFilter(cutoff: 800, resonance: 0.4)
///         Gain(decibels: -6)
///     }
///
/// What the block is for is up to who takes it: a ``Chain`` runs its
/// processors one after the other, a ``Mixer`` adds them together.
///
/// A line can also be an `if`, an `if`-`else` or a `for`, with a block of
/// its own:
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
/// The block is run once, when the `Chain` or `Mixer` is made: an `if` says
/// whether its processors are there at all, a `for` how many there are.
/// They are reached the same way, by the line's place: an `if` as an
/// optional (`voice.processors.1?.drive`), a `for` as an array
/// (`voice.processors.2[0].frequency`), and an `if`-`else` as a
/// ``ConditionalProcessors``.
@resultBuilder
public struct AudioProcessorBuilder {
    public static func buildBlock() -> ProcessorTuple< > {
        ProcessorTuple(())
    }

    // A block is built a line at a time. While every line is a processor it
    // is a `ProcessorTuple` of them, a parameter pack one longer with each:
    // any number of processors, each kept as the type it is.

    public static func buildPartialBlock<Processor: AudioProcessor>(
        first: Processor
    ) -> ProcessorTuple<Processor> {
        ProcessorTuple(first)
    }

    public static func buildPartialBlock<each Processor: AudioProcessor, Next: AudioProcessor>(
        accumulated: ProcessorTuple<repeat each Processor>, next: Next
    ) -> ProcessorTuple<repeat each Processor, Next> {
        ProcessorTuple((repeat each accumulated.value, next))
    }

    // From its first `if` or `for` on, a block is a `ContentTuple`: a part
    // for every line, a processor alone being a `ProcessorTuple` of one.

    public static func buildPartialBlock<Content: ProcessorContent>(
        first: Content
    ) -> ContentTuple<Content> {
        ContentTuple(first)
    }

    // Not optimized: Swift 6.3.3's optimizer gets the metadata of
    // `repeat ProcessorTuple<each Processor>` wrong here, and the block
    // crashes as it is built. It runs once, when the block is made.
    @_optimize(none)
    public static func buildPartialBlock<each Processor: AudioProcessor, Next: ProcessorContent>(
        accumulated: ProcessorTuple<repeat each Processor>, next: Next
    ) -> ContentTuple<repeat ProcessorTuple<each Processor>, Next> {
        ContentTuple((repeat ProcessorTuple(each accumulated.value), next))
    }

    public static func buildPartialBlock<each Content: ProcessorContent, Next: AudioProcessor>(
        accumulated: ContentTuple<repeat each Content>, next: Next
    ) -> ContentTuple<repeat each Content, ProcessorTuple<Next>> {
        ContentTuple((repeat each accumulated.value, ProcessorTuple(next)))
    }

    public static func buildPartialBlock<each Content: ProcessorContent, Next: ProcessorContent>(
        accumulated: ContentTuple<repeat each Content>, next: Next
    ) -> ContentTuple<repeat each Content, Next> {
        ContentTuple((repeat each accumulated.value, next))
    }

    /// An `if` without an `else`: its block, or nothing.
    public static func buildOptional<Content: ProcessorContent>(_ content: Content?) -> Content? {
        content
    }

    /// The `if` side of an `if`-`else`.
    public static func buildEither<First: ProcessorContent, Second: ProcessorContent>(
        first: First
    ) -> ConditionalProcessors<First, Second> {
        ConditionalProcessors(first: first)
    }

    /// The `else` side of an `if`-`else`.
    public static func buildEither<First: ProcessorContent, Second: ProcessorContent>(
        second: Second
    ) -> ConditionalProcessors<First, Second> {
        ConditionalProcessors(second: second)
    }

    /// A `for`: its block, once for every time round.
    public static func buildArray<Content: ProcessorContent>(_ contents: [Content]) -> ProcessorArray<Content> {
        ProcessorArray(contents)
    }
}

/// What an ``AudioProcessorBuilder`` block builds, and what each of its
/// `if`s and `for`s builds of its own block: something a ``Chain`` can run
/// and a ``Mixer`` can mix.
public typealias ProcessorContent = ChainContent & MixerSources

/// The processors written in an ``AudioProcessorBuilder`` block, in the order
/// they were written, each of its own type.
///
/// It is what a block hands to a ``Chain`` or a ``Mixer``, which keeps the
/// processors from then on; it plays nothing itself.
public struct ProcessorTuple<each Processor: AudioProcessor>: Sendable {
    public let value: (repeat each Processor)

    public init(_ value: (repeat each Processor)) {
        self.value = (repeat each value)
    }
}

/// The lines of an ``AudioProcessorBuilder`` block that has an `if` or a
/// `for` in it, in the order they were written: a ``ProcessorTuple`` of one
/// for a processor, an optional for an `if`, a ``ConditionalProcessors``
/// for an `if`-`else`, a ``ProcessorArray`` for a `for`.
///
/// Like `ProcessorTuple`, it is what the block hands to a ``Chain`` or a
/// ``Mixer``, and plays nothing itself.
public struct ContentTuple<each Content: ProcessorContent>: Sendable {
    public let value: (repeat each Content)

    public init(_ value: (repeat each Content)) {
        self.value = (repeat each value)
    }
}

/// What a `for` in an ``AudioProcessorBuilder`` block builds: its block, once
/// for every time round. A ``Chain`` and a ``Mixer`` keep it as an array.
public struct ProcessorArray<Content: ProcessorContent>: Sendable {
    public let elements: [Content]

    public init(_ elements: [Content]) {
        self.elements = elements
    }
}

/// One of two, by an `if`-`else` in an ``AudioProcessorBuilder`` block:
/// `first` is the `if`'s side, `second` the `else`'s, and the side not
/// taken is nil.
///
/// The builder makes one of the two blocks, and a ``Chain`` or a ``Mixer``
/// keeps one of what it holds of them, the processors or the inputs:
/// `chain.processors.1.first?.cutoff = 800`.
public struct ConditionalProcessors<First, Second> {
    public var first: First?
    public var second: Second?

    public init(first: First) {
        self.first = first
    }

    public init(second: Second) {
        self.second = second
    }
}

extension ConditionalProcessors: Sendable where First: Sendable, Second: Sendable {}
