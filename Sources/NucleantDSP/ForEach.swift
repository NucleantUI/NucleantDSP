//
//  ForEach.swift
//  NucleantDSP
//

import AudioProtocols

/// A block of processors once for every element of some data, as a line of
/// an ``AudioProcessorBuilder`` block.
///
///     var oscillators = Mixer(levels: [0.4, 0.1]) {
///         Oscillator(.sawtooth, frequency: 110)
///         ForEach([2, 3, 4]) { ratio in
///             Oscillator(.sine, frequency: 110 * ratio)
///         }
///     }
///
///     var equalizer = Chain {
///         ForEach([200, 800, 3_200]) { frequency in
///             Biquad(.peak(decibels: 3), frequency: frequency)
///         }
///     }
///
/// Its block is run when the ``Chain`` or ``Mixer`` it is in is made, once
/// for every element, and that is how many processors there are from then
/// on. A `Chain` runs them one after the other, and a `Mixer` mixes them
/// all in, each starting at the `ForEach`'s level in the mixer's `levels`.
///
/// They are kept as an array, at the `ForEach`'s place in the block:
/// `oscillators.inputs.1[0].level`, `equalizer.processors[2].frequency`.
/// A block of several lines makes an array of tuples:
/// `processors[0].1` is the second line's processor for the first element.
///
/// The data is any sequence: `ForEach(0..<3) { index in … }`. Numbers
/// written out in an array are Floats, as processors take them; say so for
/// another type: `ForEach([1, 2, 3] as [Int])`.
///
/// A `for` loop in a block builds a `ForEach` too.
public struct ForEach<Content: ProcessorContent>: Sendable {
    /// What the block built for each element, in the data's order.
    public let elements: [Content]

    /// `content` for every element of `data`, in order.
    ///
    /// Second to the one below, so numbers written out are that one's.
    @_disfavoredOverload
    public init<Data: Sequence>(
        _ data: Data, @AudioProcessorBuilder _ content: (Data.Element) -> Content
    ) {
        self.elements = data.map(content)
    }

    /// `content` for every one of `values`, in order. Numbers written out,
    /// as in `ForEach([200, 800, 3_200])`, are Floats: what a processor's
    /// frequencies and levels are.
    public init(_ values: [Float], @AudioProcessorBuilder _ content: (Float) -> Content) {
        self.elements = values.map(content)
    }

    public init(_ elements: [Content]) {
        self.elements = elements
    }
}
