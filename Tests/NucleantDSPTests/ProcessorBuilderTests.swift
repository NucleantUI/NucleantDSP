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
