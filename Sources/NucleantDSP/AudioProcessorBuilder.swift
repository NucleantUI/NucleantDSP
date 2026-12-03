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
@resultBuilder
public struct AudioProcessorBuilder {
    /// A parameter pack covers any number of processors, each kept as the
    /// type it is.
    public static func buildBlock<each Processor: AudioProcessor>(
        _ processor: repeat each Processor
    ) -> ProcessorTuple<repeat each Processor> {
        ProcessorTuple((repeat each processor))
    }
}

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
