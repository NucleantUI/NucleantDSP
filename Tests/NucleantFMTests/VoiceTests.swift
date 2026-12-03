import Foundation
import NucleantDSP
import NucleantFM
import Testing

// MARK: - Helpers

/// `frames` of `processor`, asked for `chunk` frames at a time.
private func render<P: AudioProcessor>(
    _ processor: inout P, frames: Int, chunk: Int = 512, channels: Int = 1, sampleRate: Double = 44_100
) -> [Float] {
    var samples = ContiguousArray<Float>(repeating: 0, count: frames * channels)
    var start = 0
    while start < samples.count {
        let end = min(start + chunk * channels, samples.count)
        samples[start..<end].withUnsafeMutableBufferPointer { pointer in
            var span = pointer.mutableSpan
            processor.process(into: &span, channels: channels, sampleRate: sampleRate)
        }
        start = end
    }
    return Array(samples)
}

/// The pitch of a steady tone, from where it crosses zero going up.
private func frequency(of samples: [Float], sampleRate: Double) -> Double {
    var crossings: [Double] = []
    for index in 1..<samples.count where samples[index - 1] < 0 && samples[index] >= 0 {
        let fraction = Double(-samples[index - 1]) / Double(samples[index] - samples[index - 1])
        crossings.append(Double(index - 1) + fraction)
    }
    guard let first = crossings.first, let last = crossings.last, crossings.count > 1 else { return 0 }
    return Double(crossings.count - 1) / (last - first) * sampleRate
}

private func peak(_ samples: some Sequence<Float>) -> Float {
    samples.reduce(0) { max($0, abs($1)) }
}

/// One operator alone, with the envelope given.
private func single(_ envelope: DX7Envelope) -> DX7Patch {
    var patch = DX7Patch()
    patch.op1.envelope = envelope
    return patch
}

/// How long until the sound first reaches half its loudest, in seconds.
private func timeToHalf(_ patch: DX7Patch, sampleRate: Double) -> Double {
    var voice = DX7(patch)
    voice.open(note: 69)
    let samples = render(&voice, frames: Int(sampleRate * 4), sampleRate: sampleRate)
    let half = peak(samples) / 2
    return Double(samples.firstIndex { abs($0) >= half } ?? 0) / sampleRate
}

// MARK: - Tests

@Suite struct VoiceTests {
    @Test func isSilentUntilANoteIsOpened() {
        var voice = DX7()
        #expect(!voice.isActive)
        #expect(render(&voice, frames: 2_000).allSatisfy { $0 == 0 })
        #expect(!voice.isActive)
    }

    @Test func playsUntilItsReleaseHasRunOut() {
        var voice = DX7()
        voice.open(note: 69)
        #expect(voice.isActive)
        let held = render(&voice, frames: 22_050)
        #expect(voice.isActive)
        #expect(peak(held.suffix(4_000)) > 0.1)

        voice.close()
        let released = render(&voice, frames: 22_050)
        #expect(!voice.isActive)
        #expect(peak(released.suffix(4_000)) == 0)
        // And it plays again.
        voice.open(note: 57)
        #expect(voice.isActive)
        #expect(peak(render(&voice, frames: 4_000)) > 0.1)
    }

    @Test func aNoteNeverHeldStillEnds() {
        var voice = DX7()
        voice.open(note: 60)
        voice.close()
        #expect(voice.isActive)
        _ = render(&voice, frames: 44_100)
        #expect(!voice.isActive)
    }

    @Test(arguments: [44_100.0, 48_000, 96_000, 22_050])
    func isInTuneAtEveryRate(_ sampleRate: Double) {
        var voice = DX7()
        voice.open(note: 69)
        let samples = render(&voice, frames: Int(sampleRate), sampleRate: sampleRate)
        #expect(abs(frequency(of: Array(samples.dropFirst(2_000)), sampleRate: sampleRate) - 440) < 0.05)
    }

    @Test func aNoteAtAFrequencyPlaysThatFrequency() {
        for hertz in [440.0, 450, 261.63, 1_000] {
            var voice = DX7()
            voice.open(frequency: Float(hertz))
            let samples = render(&voice, frames: 44_100)
            #expect(abs(frequency(of: Array(samples.dropFirst(2_000)), sampleRate: 44_100) - hertz) < 0.05)
        }
    }

    @Test func transposeAndPitchBendMoveTheNote() {
        var transposed = DX7()
        transposed.transpose = 12
        transposed.open(note: 69)
        #expect(abs(frequency(of: Array(render(&transposed, frames: 44_100).dropFirst(2_000)), sampleRate: 44_100) - 880) < 0.1)

        var bent = DX7()
        bent.pitchBend = -12
        bent.open(note: 69)
        #expect(abs(frequency(of: Array(render(&bent, frames: 44_100).dropFirst(2_000)), sampleRate: 44_100) - 220) < 0.05)

        // Bent while it plays, too.
        bent.pitchBend = 7
        _ = render(&bent, frames: 4_410)
        #expect(abs(frequency(of: render(&bent, frames: 44_100), sampleRate: 44_100) - 440 * pow(2, 7.0 / 12)) < 0.1)
    }

    @Test func oneOperatorAtFullLevelPeaksAtAnEighth() {
        var voice = DX7()
        voice.open(note: 69)
        #expect(abs(peak(render(&voice, frames: 22_050)) - 0.125) < 0.001)

        var louder = DX7()
        louder.amplitude = 4
        louder.open(note: 69)
        #expect(abs(peak(render(&louder, frames: 22_050)) - 0.5) < 0.004)
    }

    @Test func playsTheSameWhateverTheBufferLength() {
        var patch = DX7Patch()
        patch.algorithm = 5
        patch.feedback = 6
        patch.op2 = DX7Operator(outputLevel: 85, coarse: 3, envelope: DX7Envelope(rates: 80, 50, 40, 60, levels: 99, 80, 60, 0))
        patch.lfo.pitchDepth = 30

        func play(chunk: Int) -> [Float] {
            var voice = DX7(patch)
            voice.open(note: 52)
            return render(&voice, frames: 30_000, chunk: chunk)
        }
        let whole = play(chunk: 30_000)
        #expect(peak(whole) > 0.05)
        for chunk in [1, 7, 63, 64, 65, 100, 480, 512] {
            #expect(play(chunk: chunk) == whole, "in buffers of \(chunk)")
        }
    }

    @Test func fillsEveryChannelWithTheSame() {
        var mono = DX7()
        mono.open(note: 64)
        let one = render(&mono, frames: 3_000)
        var wide = DX7()
        wide.open(note: 64)
        let three = render(&wide, frames: 3_000, channels: 3)
        for frame in 0..<3_000 {
            #expect(three[frame * 3] == one[frame] && three[frame * 3 + 1] == one[frame] && three[frame * 3 + 2] == one[frame])
        }
    }

    @Test func aCopyCarriesOnByItself() {
        var original = DX7()
        original.open(note: 60)
        _ = render(&original, frames: 5_000)
        var copy = original
        var alone = original

        // The same from where they were.
        #expect(render(&copy, frames: 5_000, chunk: 100) == render(&alone, frames: 5_000, chunk: 100))
        // And each its own way after.
        copy.close()
        alone.feedback = 7
        alone.algorithm = 32
        _ = render(&copy, frames: 44_100)
        #expect(!copy.isActive)
        #expect(alone.isActive)
        #expect(original.isActive)
        #expect(original.algorithm == 1)
        #expect(peak(render(&original, frames: 2_000)) > 0.1)
    }

    @Test func resetCutsTheNoteOff() {
        var voice = DX7()
        voice.open(note: 60)
        _ = render(&voice, frames: 1_000)
        voice.reset()
        #expect(!voice.isActive)
        #expect(render(&voice, frames: 1_000).allSatisfy { $0 == 0 })
    }

    @Test func aHarderKeyIsLouderWhereTheOperatorSaysSo() {
        func level(velocity: Int, sensitivity: Int) -> Float {
            var voice = DX7()
            voice.op1.velocitySensitivity = sensitivity
            voice.open(note: 60, velocity: velocity)
            return peak(render(&voice, frames: 8_000))
        }
        #expect(level(velocity: 127, sensitivity: 7) > 4 * level(velocity: 20, sensitivity: 7))
        #expect(level(velocity: 127, sensitivity: 0) == level(velocity: 20, sensitivity: 0))
    }

    @Test func aModulatorChangesTheTone() {
        // Two operators, the second into the first: more of it, more
        // harmonics, so more of the sound lies away from a plain sine.
        func roughness(level: Int) -> Float {
            var voice = DX7()
            voice.op2 = DX7Operator(outputLevel: level, coarse: 2)
            voice.open(note: 57)
            let samples = Array(render(&voice, frames: 20_000).dropFirst(4_000))
            // The mean change between samples, against the mean level.
            let change = zip(samples, samples.dropFirst()).reduce(Float(0)) { $0 + abs($1.1 - $1.0) }
            return change / samples.reduce(0) { $0 + abs($1) }
        }
        #expect(roughness(level: 90) > 2 * roughness(level: 0))
    }

    @Test(arguments: [48_000.0, 96_000])
    func envelopesTakeTheSameTimeAtEveryRate(_ sampleRate: Double) {
        // A slow attack, and an attack that has to wait first.
        let attack = single(DX7Envelope(rates: 40, 99, 99, 99, levels: 99, 99, 99, 0))
        let wait = single(DX7Envelope(rates: 45, 60, 99, 99, levels: 0, 99, 99, 0))
        for patch in [attack, wait] {
            let reference = timeToHalf(patch, sampleRate: 44_100)
            let here = timeToHalf(patch, sampleRate: sampleRate)
            #expect(reference > 0.05)
            #expect(abs(here - reference) < 0.03 * reference + 0.004, "\(here) s against \(reference) s")
        }
    }

    @Test func aChangeIsHeardWithoutTheNoteStartingAgain() {
        var voice = DX7()
        voice.open(note: 69)
        _ = render(&voice, frames: 8_820)
        voice.op1.outputLevel = 80
        let after = render(&voice, frames: 22_050)
        // Quieter, by the 19 steps of about 0.75 dB, and never silent on the way.
        let settled = peak(after.suffix(4_000))
        #expect(settled < 0.035 && settled > 0.015)
        for start in stride(from: 0, to: after.count - 200, by: 200) {
            #expect(peak(after[start..<start + 200]) > 0.015)
        }
    }

    @Test func aChangeLeavesTheOtherEnvelopesAlone() {
        // One operator on a slow attack. Changing what does not reach its
        // envelope, while it rises, must not change how it rises.
        var patch = single(DX7Envelope(rates: 35, 99, 99, 60, levels: 99, 99, 99, 0))
        patch.algorithm = 32

        var untouched = DX7(patch)
        untouched.open(note: 60)
        let expected = render(&untouched, frames: 40_000, chunk: 64)

        var changed = DX7(patch)
        changed.open(note: 60)
        var played = render(&changed, frames: 6_400, chunk: 64)
        changed.feedback = 7
        changed.op6.coarse = 9
        changed.lfo.speed = 80
        changed.pitchEnvelope.rate1 = 50
        played += render(&changed, frames: 33_600, chunk: 64)
        #expect(played == expected)
    }

    @Test func tuneMovesThePitchInCents() {
        var voice = DX7()
        voice.tune = 50
        voice.open(note: 69)
        let samples = render(&voice, frames: 44_100)
        #expect(abs(frequency(of: Array(samples.dropFirst(2_000)), sampleRate: 44_100) - 440 * pow(2, 0.5 / 12)) < 0.05)
    }

    @Test func aModulationSourceDoesNothingUntilItIsSetUp() {
        var plain = DX7()
        plain.open(note: 60)
        let expected = render(&plain, frames: 8_000)

        var moved = DX7()
        moved.modulationWheel.value = 1
        moved.aftertouch = DX7ModulationSource(value: 1, range: 99)
        moved.breathController = DX7ModulationSource(value: 1, range: 0, destinations: [.pitch, .amplitude])
        moved.open(note: 60)
        #expect(render(&moved, frames: 8_000) == expected)
    }

    @Test func theModulationWheelBringsInVibrato() {
        // How far the time between upward crossings swings.
        func swing(wheel: Float) -> Double {
            var voice = DX7()
            voice.lfo = DX7LFO(speed: 60, waveform: .sine)
            voice.pitchModulationSensitivity = 5
            voice.modulationWheel = DX7ModulationSource(value: wheel, range: 99, destinations: .pitch)
            voice.open(note: 69)
            let samples = render(&voice, frames: 44_100)
            var crossings: [Int] = []
            for index in 1..<samples.count where samples[index - 1] < 0 && samples[index] >= 0 {
                crossings.append(index)
            }
            let periods = zip(crossings.dropFirst(), crossings).map { $0 - $1 }
            return Double(periods.max()! - periods.min()!)
        }
        #expect(swing(wheel: 0) <= 1)
        #expect(swing(wheel: 1) > 5)
        #expect(swing(wheel: 1) > swing(wheel: 0.3))
    }

    @Test func anEnvelopeBiasHoldsAnOperatorDownUntilItIsOpened() {
        func level(breath: Float) -> Float {
            var voice = DX7()
            voice.op1.amplitudeModulationSensitivity = 3
            voice.breathController = DX7ModulationSource(value: breath, range: 99, destinations: .envelopeBias)
            voice.open(note: 60)
            return peak(render(&voice, frames: 8_000))
        }
        // Nearly its full eighth: a range of 99 stops just short of open.
        #expect(level(breath: 1) > 0.1)
        #expect(level(breath: 0.5) < level(breath: 1))
        #expect(level(breath: 0) < level(breath: 0.5) / 4)
    }

    @Test func portamentoGlidesFromTheLastNote() {
        func pitches(_ portamento: DX7Portamento) -> (early: Double, late: Double) {
            var voice = DX7()
            voice.portamento = portamento
            voice.open(note: 45)
            _ = render(&voice, frames: 8_000)
            voice.open(note: 69)
            let early = frequency(of: render(&voice, frames: 2_000), sampleRate: 44_100)
            _ = render(&voice, frames: 80_000)
            let late = frequency(of: render(&voice, frames: 8_000), sampleRate: 44_100)
            return (early, late)
        }
        // Without it the new note is there at once; with it, it starts out
        // near the old one, and gets there in the end.
        let direct = pitches(DX7Portamento())
        #expect(abs(direct.early - 440) < 3)
        let glided = pitches(DX7Portamento(time: 60))
        #expect(glided.early < 300 && glided.early > 105)
        #expect(abs(glided.late - 440) < 0.1)
        let stepped = pitches(DX7Portamento(time: 60, isGlissando: true))
        #expect(stepped.early < 300)
        #expect(abs(stepped.late - 440) < 0.1)
    }

    @Test func goesWhereverAnOscillatorGoes() {
        var plain = DX7()
        plain.open(note: 60)
        let alone = render(&plain, frames: 4_000)

        var chain = Chain {
            DX7()
            Gain(decibels: -6.0206)
        }
        chain.processors.0.open(note: 60)
        let chained = render(&chain, frames: 4_000)
        #expect(abs(peak(chained) - peak(alone) / 2) < 0.001)

        var mixer = Mixer {
            DX7()
            DX7()
        }
        mixer.inputs.0.source.open(note: 60)
        mixer.inputs.1.source.open(note: 60)
        let mixed = render(&mixer, frames: 4_000)
        #expect(peak(mixed) > 0.05)

        var then = DX7().then(Gain(decibels: -6.0206))
        then.first.open(note: 60)
        #expect(render(&then, frames: 4_000) == chained)
    }
}
