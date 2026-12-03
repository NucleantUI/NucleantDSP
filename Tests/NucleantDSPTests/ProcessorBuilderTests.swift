import Foundation
import NucleantDSP
import Testing

// MARK: - Helpers

/// `processor` run over `input` (interleaved, `channels` per frame) in
/// blocks of 512 frames, as an output would ask for it.
private func render<P: AudioProcessor>(
    _ processor: inout P, _ input: [Float], channels: Int = 1, sampleRate: Double = 48_000
) -> [Float] {
    var samples = ContiguousArray(input)
    let block = 512 * channels
    var start = 0
    while start < samples.count {
        let end = min(start + block, samples.count)
        samples[start..<end].withUnsafeMutableBufferPointer { pointer in
            var span = pointer.mutableSpan
            processor.process(into: &span, channels: channels, sampleRate: sampleRate)
        }
        start = end
    }
    return Array(samples)
}

private func silence(_ frames: Int, channels: Int = 1) -> [Float] {
    [Float](repeating: 0, count: frames * channels)
}

private func sine(_ frequency: Double, frames: Int, amplitude: Float = 0.25, sampleRate: Double = 48_000) -> [Float] {
    (0..<frames).map { amplitude * Float(sin(2 * .pi * frequency * Double($0) / sampleRate)) }
}

/// Fills the buffer with `value`.
private struct Constant: AudioProcessor {
    var value: Float

    mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        for index in 0..<buffer.count { buffer[index] = value }
    }
}

/// Adds `amount` to every sample, and counts the buffers it was handed. One
/// byte and eight of them: with `Flip` between two, the tuple they are in
/// has padding to step over.
private struct Offset: AudioProcessor {
    var amount: Float
    var buffers = 0

    mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        for index in 0..<buffer.count { buffer[index] += amount }
        buffers += 1
    }
}

/// Turns the sound upside down every other buffer; a single byte of state.
private struct Flip: AudioProcessor {
    var isFlipped = false

    mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        if isFlipped {
            for index in 0..<buffer.count { buffer[index] = -buffer[index] }
        }
        isFlipped.toggle()
    }
}

/// Counts up a sample at a time, and keeps what it has played: state on the
/// heap, which a copy would share.
private struct Counter: AudioProcessor {
    var next: Float = 0
    var played: [Float] = []

    init(capacity: Int) {
        played.reserveCapacity(capacity)
    }

    mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        for index in 0..<buffer.count {
            buffer[index] = next
            played.append(next)
            next += 1
        }
    }
}

// MARK: - Chain

@Suite struct ChainTests {
    @Test func runsItsProcessorsOneAfterTheOther() {
        var chain = Chain {
            Oscillator(.square, frequency: 100)
            LadderFilter(cutoff: 2_000, resonance: 0.2)
            Gain(level: 0.25)
        }
        var then = Oscillator(.square, frequency: 100)
            .then(LadderFilter(cutoff: 2_000, resonance: 0.2))
            .then(Gain(level: 0.25))
        let output = render(&chain, silence(4_800))
        #expect(output == render(&then, silence(4_800)))
        #expect(output.contains { $0 != 0 })
    }

    @Test func keepsEachProcessorReachableByItsPlace() {
        var chain = Chain {
            Oscillator(.square, frequency: 100)
            Gain(level: 0.25)
        }
        #expect(chain.processors.0.frequency == 100)
        #expect(abs(render(&chain, silence(4_800)).map(abs).max()! - 0.25) < 0.01)

        chain.processors.1.level = 1
        chain.processors.0.frequency = 200
        #expect(chain.processors.1.level == 1)
        #expect(chain.processors.0.frequency == 200)
        // Past the gain's few milliseconds of smoothing.
        #expect(abs(render(&chain, silence(4_800)).suffix(2_400).map(abs).max()! - 1) < 0.01)
    }

    @Test func playsEachProcessorWhereItIsStored() {
        // Different sizes and alignments side by side: each one's own state
        // moves on, and no other's.
        var chain = Chain {
            Flip()
            Offset(amount: 1)
            Flip()
            Constant(value: 0.5)
            Flip()
            Offset(amount: 2)
        }
        let first = render(&chain, silence(512))
        #expect(first.allSatisfy { $0 == 2.5 })
        #expect(chain.processors.0.isFlipped)
        #expect(chain.processors.1.buffers == 1)
        #expect(chain.processors.2.isFlipped)
        #expect(chain.processors.4.isFlipped)
        #expect(chain.processors.5.buffers == 1)

        // The second buffer: every Flip is on, the last after the constant.
        let second = render(&chain, silence(512))
        #expect(second.allSatisfy { $0 == 1.5 })
        #expect(!chain.processors.0.isFlipped)
        #expect(chain.processors.1.buffers == 2)
        #expect(chain.processors.3.value == 0.5)
        #expect(chain.processors.5.buffers == 2)
    }

    @Test func tupleIsLaidOutAsItIsWalked() {
        // What `Chain` steps over between processors is what the compiler
        // put there.
        typealias Processors = (Flip, Offset, Flip, Constant, Flip, Offset)
        var offset = 0
        func place<P>(_ type: P.Type) -> Int {
            let alignment = MemoryLayout<P>.alignment
            offset = (offset + alignment - 1) & ~(alignment - 1)
            defer { offset += MemoryLayout<P>.size }
            return offset
        }
        #expect(place(Flip.self) == MemoryLayout<Processors>.offset(of: \.0))
        #expect(place(Offset.self) == MemoryLayout<Processors>.offset(of: \.1))
        #expect(place(Flip.self) == MemoryLayout<Processors>.offset(of: \.2))
        #expect(place(Constant.self) == MemoryLayout<Processors>.offset(of: \.3))
        #expect(place(Flip.self) == MemoryLayout<Processors>.offset(of: \.4))
        #expect(place(Offset.self) == MemoryLayout<Processors>.offset(of: \.5))
    }

    @Test func carriesOnFromOneBufferToTheNext() {
        var chain = Chain {
            Counter(capacity: 2_048)
            Gain(level: 1)
        }
        let output = render(&chain, silence(2_048))
        #expect(output == (0..<2_048).map { Float($0) })
        // Its own array, appended to in place over four buffers.
        #expect(chain.processors.0.played == output)
    }

    @Test func ofOneProcessorIsThatProcessor() {
        var chain = Chain {
            Constant(value: 0.75)
        }
        chain.processors.value = 0.5
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 0.5 })
    }

    @Test func ofNoneLeavesTheBuffer() {
        var chain = Chain {}
        let input = sine(440, frames: 1_024)
        #expect(render(&chain, input) == input)
    }
}

// MARK: - Mixer

@Suite struct MixerBlockTests {
    @Test func addsInputsOfDifferentTypesAtTheirLevels() {
        var mixer = Mixer(levels: [1, 2, 0.5]) {
            Constant(value: 0.5)
            Offset(amount: 0.25)
            Constant(value: 1)
        }
        // 1 × 0.5, 2 × (silence + 0.25), 0.5 × 1.
        let output = render(&mixer, silence(1_000, channels: 2), channels: 2)
        #expect(output.allSatisfy { $0 == 1.5 })
    }

    @Test func playsWhatAnArrayOfTheSameSourcesPlays() {
        var block = Mixer(levels: [0.4, 0.4, 0.3]) {
            Oscillator(.sawtooth, frequency: 110)
            Oscillator(.sawtooth, frequency: 110.64)
            Oscillator(.square, frequency: 55)
        }
        var array = Mixer([
            Oscillator(.sawtooth, frequency: 110),
            Oscillator(.sawtooth, frequency: 110.64),
            Oscillator(.square, frequency: 55),
        ], levels: [0.4, 0.4, 0.3])
        let output = render(&block, silence(4_800))
        #expect(output == render(&array, silence(4_800)))
        #expect(output.contains { $0 != 0 })
    }

    @Test func mixesOscillatorsOfThreeKinds() {
        var mixer = Mixer(levels: [0.4, 0.4, 0.3]) {
            Oscillator(.sawtooth, frequency: 110)
            PulseOscillator(frequency: 110.64)
            Supersaw(frequency: 55)
        }
        var saw = Oscillator(.sawtooth, frequency: 110)
        var pulse = PulseOscillator(frequency: 110.64)
        var supersaw = Supersaw(frequency: 55)
        let parts = [render(&saw, silence(4_800)), render(&pulse, silence(4_800)), render(&supersaw, silence(4_800))]
        let output = render(&mixer, silence(4_800))
        for index in output.indices {
            let sum = 0.4 * parts[0][index] + 0.4 * parts[1][index] + 0.3 * parts[2][index]
            #expect(abs(output[index] - sum) < 1e-5)
        }

        mixer.inputs.1.source.frequency = 220
        mixer.inputs.2.source.detune = 0.2
        #expect(mixer.inputs.1.source.frequency == 220)
        #expect(mixer.inputs.2.source.detune == 0.2)
        #expect(mixer.inputs.0.source.frequency == 110)
    }

    @Test func handsEachInputTheBufferAsItCame() {
        // The same signal through two inputs in parallel, at half each, adds
        // back up to itself.
        var mixer = Mixer(levels: [0.5, 0.5]) {
            Gain(level: 1)
            Offset(amount: 0)
        }
        let input = sine(440, frames: 4_800)
        #expect(render(&mixer, input) == input)
    }

    @Test func levelsPastTheEndAreOne() {
        var mixer = Mixer(levels: [0.5]) {
            Constant(value: 1)
            Constant(value: 1)
            Offset(amount: 1)
        }
        #expect(mixer.inputs.0.level == 0.5)
        #expect(mixer.inputs.1.level == 1)
        #expect(mixer.inputs.2.level == 1)
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 2.5 })

        var plain = Mixer {
            Constant(value: 0.25)
            Offset(amount: 0.5)
        }
        #expect(render(&plain, silence(512)).allSatisfy { $0 == 0.75 })
    }

    @Test func spreadsALevelChangeOverTheNextBuffer() {
        var mixer = Mixer {
            Offset(amount: 0)
            Constant(value: 1)
        }
        mixer.inputs.1.level = 0
        let ramp = render(&mixer, silence(512))
        // Down a step each frame, to 0 at the buffer's end.
        #expect(abs(ramp[0] - (1 - 1.0 / 512)) < 1e-6)
        #expect(abs(ramp[255] - 0.5) < 1e-6)
        #expect(ramp[511] == 0)
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 0 })
    }

    @Test func takesABufferLongerThanItsScratchAPartAtATime() {
        var mixer = Mixer {
            Constant(value: 0.5)
            Offset(amount: 0.5)
        }
        mixer.inputs.1.level = 0
        // 10 000 frames of stereo in one call, five times what it mixes at
        // a time; the level's ramp still runs over the whole of it.
        var samples = ContiguousArray(silence(10_000, channels: 2))
        samples.withUnsafeMutableBufferPointer { pointer in
            var span = pointer.mutableSpan
            mixer.process(into: &span, channels: 2, sampleRate: 48_000)
        }
        #expect(abs(samples[0] - (1 - 0.5 / 10_000)) < 1e-6)
        #expect(abs(samples[2 * 4_999] - 0.75) < 1e-4)
        #expect(samples[2 * 9_999] == 0.5)
        #expect(samples[2 * 9_999 + 1] == 0.5)
        // The second input was handed every part once: five of them.
        #expect(mixer.inputs.1.source.buffers == 5)
    }

    @Test func playsEachInputWhereItIsStored() {
        var mixer = Mixer {
            Flip()
            Counter(capacity: 2_048)
            Flip()
            Offset(amount: 1)
        }
        let output = render(&mixer, silence(2_048))
        // The flips leave silence; the counter and the offset add up.
        #expect(output == (0..<2_048).map { Float($0) + 1 })
        #expect(mixer.inputs.1.source.played == (0..<2_048).map { Float($0) })
        #expect(mixer.inputs.3.source.buffers == 4)
        #expect(!mixer.inputs.0.source.isFlipped)
        #expect(!mixer.inputs.2.source.isFlipped)
    }

    @Test func ofOneSourceIsThatInput() {
        var mixer = Mixer(levels: [0.5]) {
            Constant(value: 1)
        }
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 0.5 })
        mixer.inputs.source.value = 0.5
        mixer.inputs.level = 1
        #expect(mixer.inputs.level == 1)
        #expect(render(&mixer, silence(512)).last == 0.5)
    }

    @Test func ofNoneLeavesSilence() {
        var mixer = Mixer {}
        #expect(render(&mixer, sine(440, frames: 1_024)).allSatisfy { $0 == 0 })
    }

    @Test func goesInAChainAndAChainInIt() {
        var voice = Chain {
            Mixer(levels: [0.5, 0.5]) {
                Constant(value: 1)
                Chain {
                    Constant(value: 0.5)
                    Offset(amount: 0.5)
                }
            }
            Gain(level: 0.5)
        }
        #expect(render(&voice, silence(512)).allSatisfy { $0 == 0.5 })

        voice.processors.0.inputs.1.source.processors.1.amount = 1.5
        voice.processors.0.inputs.0.level = 1
        // The level's ramp over one buffer, then where it lands: (1 + 2 × 0.5) × 0.5.
        _ = render(&voice, silence(512))
        #expect(render(&voice, silence(512)).allSatisfy { $0 == 1 })
        #expect(voice.processors.0.inputs.1.source.processors.1.buffers == 3)
    }

    @Test func fromAnArrayStillTakesInputs() {
        var mixer = Mixer([MixerInput(Constant(value: 1), level: 0.25), MixerInput(Constant(value: 2))])
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 2.25 })
        mixer.inputs.append(MixerInput(Constant(value: 4), level: 0.5))
        #expect(mixer.inputs.count == 3)
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 4.25 })
    }
}

// MARK: - if and for in a Chain

@Suite struct ChainControlFlowTests {
    @Test(arguments: [true, false]) func ifRunsItsProcessorsWhenTheyAreThere(_ isThere: Bool) {
        var chain = Chain {
            Constant(value: 1)
            if isThere {
                Offset(amount: 0.5)
            }
            Gain(level: 0.5)
        }
        #expect(render(&chain, silence(512)).allSatisfy { $0 == (isThere ? 0.75 : 0.5) })
        #expect((chain.processors.1 != nil) == isThere)

        chain.processors.1?.amount = 1
        #expect(render(&chain, silence(512)).allSatisfy { $0 == (isThere ? 1 : 0.5) })
        #expect(chain.processors.1?.buffers == (isThere ? 2 : nil))
        #expect(chain.processors.0.value == 1)
        #expect(chain.processors.2.level == 0.5)
    }

    @Test(arguments: [true, false]) func ifElseRunsTheSideTaken(_ isFirst: Bool) {
        var chain = Chain {
            Constant(value: 1)
            if isFirst {
                Offset(amount: 1)
            } else {
                Flip(isFlipped: true)
                Offset(amount: -1)
            }
        }
        // 1 + 1, or 1 upside down and 1 less.
        #expect(render(&chain, silence(512)).allSatisfy { $0 == (isFirst ? 2 : -2) })
        #expect((chain.processors.1.first != nil) == isFirst)
        #expect((chain.processors.1.second != nil) == !isFirst)

        chain.processors.1.first?.amount = 2
        chain.processors.1.second?.1.amount = -2
        // The flip is off for its second buffer.
        #expect(render(&chain, silence(512)).allSatisfy { $0 == (isFirst ? 3 : -1) })
        #expect(chain.processors.1.first?.buffers == (isFirst ? 2 : nil))
        #expect(chain.processors.1.second?.0.isFlipped == (isFirst ? nil : true))
        #expect(chain.processors.1.second?.1.buffers == (isFirst ? nil : 2))
    }

    @Test(arguments: [0, 1, 2]) func elseIfRunsTheOneTaken(_ choice: Int) {
        var chain = Chain {
            if choice == 0 {
                Constant(value: 1)
            } else if choice == 1 {
                Constant(value: 2)
            } else {
                Constant(value: 3)
            }
            Gain(level: 2)
        }
        #expect(render(&chain, silence(512)).allSatisfy { $0 == Float(2 * (choice + 1)) })
        // Three sides are an `if`-`else` of the first two, and the third.
        #expect((chain.processors.0.first?.first != nil) == (choice == 0))
        #expect((chain.processors.0.first?.second != nil) == (choice == 1))
        #expect((chain.processors.0.second != nil) == (choice == 2))
    }

    @Test func forRunsEveryOneInOrder() {
        var chain = Chain {
            Constant(value: 1)
            for amount in [1, 2, 3] as [Float] {
                Offset(amount: amount)
                Gain(level: 2)
            }
        }
        // ((1 + 1) × 2 + 2) × 2 + 3) × 2.
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 30 })
        #expect(chain.processors.1.count == 3)
        #expect(chain.processors.1[1].0.amount == 2)

        chain.processors.1[2].0.amount = 0
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 24 })
        #expect(chain.processors.1.allSatisfy { $0.0.buffers == 2 })
    }

    @Test func forOfOneProcessorIsAnArrayOfIt() {
        var chain = Chain {
            Constant(value: 1)
            for amount in [1, 2, 3] as [Float] {
                Offset(amount: amount)
            }
        }
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 7 })
        chain.processors.1[0].amount = 10
        chain.processors.1.removeLast()
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 13 })
    }

    @Test func forOfNoneLeavesTheBuffer() {
        let none: [Float] = []
        var chain = Chain {
            for amount in none {
                Offset(amount: amount)
            }
        }
        let input = sine(440, frames: 1_024)
        #expect(render(&chain, input) == input)
        #expect(chain.processors.isEmpty)
    }

    @Test(arguments: [true, false]) func aBlockCanStartWithAnIf(_ isThere: Bool) {
        var chain = Chain {
            if isThere {
                Constant(value: 2)
            }
            for _ in 0..<2 {
                Gain(level: 0.5)
            }
            if !isThere {
                Offset(amount: 1)
            }
        }
        #expect(render(&chain, silence(512)).allSatisfy { $0 == (isThere ? 0.5 : 1) })
    }

    @Test func ifsAndForsGoInsideEachOther() {
        var chain = Chain {
            Constant(value: 0)
            for step in 0..<4 {
                if step.isMultiple(of: 2) {
                    Offset(amount: 1)
                } else {
                    for _ in 0..<step {
                        Offset(amount: 10)
                    }
                }
            }
        }
        // 1, 10, 1, three tens.
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 42 })
        #expect(chain.processors.1.count == 4)
        #expect(chain.processors.1[3].second?.count == 3)
        chain.processors.1[3].second?[1].amount = 0
        chain.processors.1[0].first?.amount = 0
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 31 })
    }

    @Test func playsEveryLineWhereItIsStored() {
        // A byte, an optional, a byte, an array, a byte, the other side of
        // an `if`-`else`: each one's own state moves on over four buffers.
        let isThere = true
        var chain = Chain {
            Flip()
            if isThere {
                Counter(capacity: 2_048)
            }
            Flip()
            for _ in 0..<2 {
                Offset(amount: 1)
                Flip()
            }
            Flip()
            if !isThere {
                Constant(value: 0)
            } else {
                Offset(amount: 1)
            }
        }
        let output = render(&chain, silence(2_048))
        // The counter and three more. On every other buffer the flips are
        // on, and the two offsets between them cancel each other: one more.
        #expect(output == (0..<2_048).map { Float($0) + (($0 / 512).isMultiple(of: 2) ? 3 : 1) })
        #expect(chain.processors.1?.played == (0..<2_048).map { Float($0) })
        #expect(chain.processors.3.map(\.0.buffers) == [4, 4])
        #expect(chain.processors.5.second?.buffers == 4)
        #expect(chain.processors.5.first == nil)
        #expect(!chain.processors.0.isFlipped)
        #expect(!chain.processors.4.isFlipped)
    }
}

// MARK: - if and for in a Mixer

@Suite struct MixerControlFlowTests {
    @Test(arguments: [true, false]) func ifMixesItsInputsInWhenTheyAreThere(_ isThere: Bool) {
        var mixer = Mixer(levels: [1, 0.5]) {
            Gain(level: 1)
            if isThere {
                Gain(level: 1)
                Offset(amount: 0)
            }
        }
        // Not there, it adds nothing: not even the sound as it came.
        let input = sine(440, frames: 4_800)
        let output = render(&mixer, input)
        for index in input.indices {
            #expect(abs(output[index] - (isThere ? 2 : 1) * input[index]) < 1e-6)
        }
        // Both of the `if`'s inputs at its line's level.
        #expect(mixer.inputs.0.level == 1)
        #expect(mixer.inputs.1?.0.level == (isThere ? 0.5 : nil))
        #expect(mixer.inputs.1?.1.level == (isThere ? 0.5 : nil))
    }

    @Test(arguments: [true, false]) func ifElseMixesInTheSideTaken(_ isFirst: Bool) {
        var mixer = Mixer(levels: [1, 2]) {
            Constant(value: 1)
            if isFirst {
                Constant(value: 0.5)
            } else {
                Offset(amount: 0.25)
                Constant(value: 1)
            }
        }
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == (isFirst ? 2 : 3.5) })
        #expect(mixer.inputs.1.first?.level == (isFirst ? 2 : nil))
        #expect(mixer.inputs.1.second?.1.level == (isFirst ? nil : 2))

        mixer.inputs.1.first?.source.value = 1
        mixer.inputs.1.second?.0.source.amount = 0.75
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == (isFirst ? 3 : 4.5) })
    }

    @Test func forMixesInEveryOne() {
        var mixer = Mixer(levels: [1, 0.5]) {
            Constant(value: 1)
            for value in [1, 2, 3] as [Float] {
                Constant(value: value)
            }
            Offset(amount: 0.25)
        }
        // 1, half of 1 + 2 + 3, and 0.25 at the 1 past the levels' end.
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 4.25 })
        #expect(mixer.inputs.1.count == 3)
        #expect(mixer.inputs.1.allSatisfy { $0.level == 0.5 })
        #expect(mixer.inputs.2.level == 1)

        // One of them down to nothing, over the next buffer.
        mixer.inputs.1[2].level = 0
        mixer.inputs.1[0].source.value = 3
        let ramp = render(&mixer, silence(512))
        #expect(abs(ramp[255] - 4.5) < 1e-5)
        #expect(ramp[511] == 3.75)
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 3.75 })
    }

    @Test func forOfSeveralProcessorsMixesThemAll() {
        var mixer = Mixer(levels: [2]) {
            for value in [1, 2] as [Float] {
                Constant(value: value)
                Offset(amount: value / 4)
            }
        }
        // Twice 1 + 0.25 + 2 + 0.5.
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 7.5 })
        #expect(mixer.inputs[1].0.source.value == 2)
        #expect(mixer.inputs[1].1.level == 2)
    }

    @Test func forOfNoneLeavesSilence() {
        var mixer = Mixer {
            for value in [Float]() {
                Constant(value: value)
            }
        }
        #expect(render(&mixer, sine(440, frames: 1_024)).allSatisfy { $0 == 0 })
    }

    @Test func playsEveryLineWhereItIsStored() {
        let isThere = true
        var mixer = Mixer {
            Flip()
            if isThere {
                Counter(capacity: 2_048)
            }
            Flip()
            for _ in 0..<2 {
                Offset(amount: 1)
            }
            if !isThere {
                Constant(value: 0)
            } else {
                Offset(amount: 1)
            }
        }
        let output = render(&mixer, silence(2_048))
        // The flips leave silence; the counter and three offsets add up.
        #expect(output == (0..<2_048).map { Float($0) + 3 })
        #expect(mixer.inputs.1?.source.played == (0..<2_048).map { Float($0) })
        #expect(mixer.inputs.3.map(\.source.buffers) == [4, 4])
        #expect(mixer.inputs.4.second?.source.buffers == 4)
        #expect(!mixer.inputs.0.source.isFlipped)
        #expect(!mixer.inputs.2.source.isFlipped)
    }

    @Test func aVoiceWithIfsAndForEaches() {
        let hasSub = true
        var voice = Chain {
            Mixer(levels: [0.4, 0.2, 0.1]) {
                Oscillator(.sawtooth, frequency: 110)
                if hasSub {
                    Oscillator(.square, frequency: 55)
                }
                ForEach([2, 3, 4]) { ratio in
                    Oscillator(.sine, frequency: 110 * ratio)
                }
            }
            ForEach([200, 800, 3_200]) { frequency in
                Biquad(.peak(decibels: 3), frequency: frequency)
            }
            if hasSub {
                SoftSaturation(drive: 4)
            } else {
                CubicClipper(drive: 2)
            }
            Gain(level: 0.5)
        }
        let output = render(&voice, silence(4_800))
        #expect(output.contains { $0 != 0 })
        #expect(output.allSatisfy { $0.isFinite })

        voice.processors.0.inputs.1?.level = 0.3
        voice.processors.0.inputs.2[0].source.frequency = 221
        voice.processors.1[0].frequency = 250
        voice.processors.2.first?.drive = 8
        #expect(voice.processors.2.first?.drive == 8)
        #expect(voice.processors.2.second == nil)
        #expect(voice.processors.0.inputs.1?.level == 0.3)
        #expect(voice.processors.0.inputs.2[0].source.frequency == 221)
        #expect(voice.processors.1[0].frequency == 250)
        #expect(render(&voice, silence(4_800)).allSatisfy { $0.isFinite })
    }
}

// MARK: - ForEach

@Suite struct ForEachTests {
    @Test func inAChainRunsEveryOneInOrder() {
        var chain = Chain {
            Constant(value: 1)
            ForEach([1, 2, 3]) { amount in
                Offset(amount: amount)
                Gain(level: 2)
            }
        }
        // ((1 + 1) × 2 + 2) × 2 + 3) × 2.
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 30 })
        #expect(chain.processors.1.count == 3)
        #expect(chain.processors.1[1].0.amount == 2)

        chain.processors.1[2].0.amount = 0
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 24 })
        #expect(chain.processors.1.allSatisfy { $0.0.buffers == 2 })
    }

    @Test func inAMixerMixesInEveryOneAtItsLinesLevel() {
        var mixer = Mixer(levels: [1, 0.5]) {
            Constant(value: 1)
            ForEach([1, 2, 3]) { value in
                Constant(value: value)
            }
        }
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 4 })
        #expect(mixer.inputs.1.count == 3)
        #expect(mixer.inputs.1.allSatisfy { $0.level == 0.5 })

        mixer.inputs.1[2].level = 0
        mixer.inputs.1[0].source.value = 3
        _ = render(&mixer, silence(512))
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 3.5 })
    }

    @Test func playsWhatAForLoopPlays() {
        var each = Chain {
            Oscillator(.sawtooth, frequency: 110)
            ForEach([200, 800, 3_200]) { frequency in
                Biquad(.peak(decibels: 3), frequency: frequency)
            }
        }
        var loop = Chain {
            Oscillator(.sawtooth, frequency: 110)
            for frequency in [200, 800, 3_200] as [Float] {
                Biquad(.peak(decibels: 3), frequency: frequency)
            }
        }
        let output = render(&each, silence(4_800))
        #expect(output == render(&loop, silence(4_800)))
        #expect(output.contains { $0 != 0 })
        // The same type, either way.
        loop = each
        #expect(loop.processors.1[1].frequency == 800)
    }

    @Test func numbersWrittenOutAreFloats() {
        var mixer = Mixer {
            ForEach([1, 2.5, 3]) { value in
                Constant(value: value)
            }
            // Another type when it is said, or is what the data is.
            ForEach([1, 2] as [Int]) { index in
                Constant(value: Float(index * 10))
            }
            ForEach(["4", "5"]) { text in
                Constant(value: Float(text) ?? 0)
            }
        }
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 45.5 })
        #expect(mixer.inputs.0[1].source.value == 2.5)
    }

    @Test func takesAnySequence() {
        var chain = Chain {
            Constant(value: 0)
            ForEach(0..<4) { _ in
                Offset(amount: 1)
            }
            ForEach(stride(from: 10, through: 30, by: 10)) { amount in
                Offset(amount: Float(amount))
            }
            ForEach([Float]()) { amount in
                Offset(amount: amount)
            }
        }
        #expect(render(&chain, silence(512)).allSatisfy { $0 == 64 })
        #expect(chain.processors.1.count == 4)
        #expect(chain.processors.2.map(\.amount) == [10, 20, 30])
        #expect(chain.processors.3.isEmpty)
    }

    @Test func aloneInABlockIsTheArray() {
        var mixer = Mixer(levels: [0.5]) {
            ForEach(0..<3) { index in
                Constant(value: Float(index))
            }
        }
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 1.5 })
        #expect(mixer.inputs.count == 3)
        for index in mixer.inputs.indices { mixer.inputs[index].source.value = 1 }
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 1.5 })
    }

    @Test func takesIfsAndForEachesInItsBlock() {
        var mixer = Mixer {
            ForEach(0..<4) { step in
                if step.isMultiple(of: 2) {
                    Constant(value: 1)
                } else {
                    ForEach(0..<step) { _ in
                        Constant(value: 10)
                    }
                }
            }
        }
        // 1, 10, 1, three tens.
        #expect(render(&mixer, silence(512)).allSatisfy { $0 == 42 })
        #expect(mixer.inputs[3].second?.count == 3)
        #expect(mixer.inputs[0].first?.source.value == 1)
    }

    @Test func carriesOnWhereItIsStored() {
        var chain = Chain {
            ForEach(0..<1) { _ in
                Counter(capacity: 2_048)
            }
            ForEach(0..<2) { _ in
                Offset(amount: 1)
                Flip()
            }
        }
        _ = render(&chain, silence(2_048))
        #expect(chain.processors.0[0].played == (0..<2_048).map { Float($0) })
        #expect(chain.processors.1.map(\.0.buffers) == [4, 4])
        #expect(chain.processors.1.allSatisfy { !$0.1.isFlipped })
    }
}
