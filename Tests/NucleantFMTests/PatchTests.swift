import Foundation
import Testing
@testable import NucleantFM

@Suite struct PatchTests {
    @Test func aNewPatchIsTheInitVoice() {
        let patch = DX7Patch()
        #expect(patch.name == "INIT VOICE")
        #expect(patch.algorithm == 1)
        #expect(patch.feedback == 0)
        #expect(patch.oscillatorKeySync)
        #expect(patch.transpose == 0)
        #expect(patch.op1.outputLevel == 99)
        for number in 2...6 {
            #expect(patch[operator: number].outputLevel == 0)
        }
        for number in 1...6 {
            let source = patch[operator: number]
            #expect(source.isOn)
            #expect(source.mode == .ratio)
            #expect(source.coarse == 1 && source.fine == 0 && source.detune == 0)
            #expect(source.envelope == DX7Envelope(rates: 99, 99, 99, 99, levels: 99, 99, 99, 0))
        }
        #expect(patch.pitchEnvelope == DX7Envelope(rates: 99, 99, 99, 99, levels: 50, 50, 50, 50))
        #expect(patch.lfo == DX7LFO(speed: 35, delay: 0, pitchDepth: 0, amplitudeDepth: 0, keySync: true, waveform: .triangle))
    }

    @Test func operatorsAreReachedByTheirNumber() {
        var patch = DX7Patch()
        patch[operator: 4].coarse = 7
        patch.op6.fine = 31
        #expect(patch.op4.coarse == 7)
        #expect(patch[operator: 6].fine == 31)
        #expect(patch[operator: 1] == patch.op1)
    }

    @Test func anAlgorithmSaysWhichOperatorsAreHeard() {
        func carriers(_ algorithm: Int) -> [Int] {
            var patch = DX7Patch()
            patch.algorithm = algorithm
            return (1...6).filter { patch.isCarrier(operator: $0) }
        }
        #expect(carriers(1) == [1, 3])
        #expect(carriers(5) == [1, 3, 5])
        #expect(carriers(16) == [1])
        #expect(carriers(22) == [1, 3, 4, 5])
        #expect(carriers(32) == [1, 2, 3, 4, 5, 6])
    }

    @Test func anOperatorsRatioIsItsCoarseAndFine() {
        #expect(DX7Operator(coarse: 1, fine: 0).ratio == 1)
        #expect(DX7Operator(coarse: 0, fine: 0).ratio == 0.5)
        #expect(DX7Operator(coarse: 1, fine: 50).ratio == 1.5)
        #expect(DX7Operator(coarse: 14, fine: 0).ratio == 14)
    }

    @Test func aPatchIsItsParametersAndBack() throws {
        var patch = DX7Patch()
        patch.name = "TINE"
        patch.algorithm = 17
        patch.feedback = 6
        patch.oscillatorKeySync = false
        patch.transpose = -7
        patch.pitchModulationSensitivity = 5
        patch.pitchEnvelope = DX7Envelope(rates: 84, 95, 95, 60, levels: 50, 48, 52, 50)
        patch.lfo = DX7LFO(speed: 34, delay: 33, pitchDepth: 12, amplitudeDepth: 40, keySync: false, waveform: .sampleAndHold)
        for number in 1...6 {
            patch[operator: number] = DX7Operator(
                outputLevel: 60 + number,
                mode: number == 3 ? .fixed : .ratio,
                coarse: number * 3,
                fine: number * 11,
                detune: number - 4,
                envelope: DX7Envelope(rates: 90 + number, 20, 30, 40 + number, levels: 99, 80 - number, 70, number),
                levelScaling: DX7LevelScaling(
                    breakPoint: 30 + number, leftDepth: number, rightDepth: 90 + number,
                    leftCurve: .positiveExponential, rightCurve: .negativeExponential
                ),
                rateScaling: number,
                velocitySensitivity: 7 - number,
                amplitudeModulationSensitivity: number % 4
            )
        }
        let parameters = patch.parameters
        #expect(parameters.count == 155)
        #expect(DX7Patch(parameters: parameters) == patch)
        // Operator 6 comes first, its output level seventeenth.
        #expect(parameters[16] == 66)
        #expect(parameters[134] == 16)
        #expect(String(decoding: parameters[145...], as: UTF8.self) == "TINE      ")
    }

    @Test func tooFewParametersAreNoPatch() {
        #expect(DX7Patch(parameters: [UInt8](repeating: 0, count: 154)) == nil)
    }

    @Test func valuesAreHeldToTheirRanges() throws {
        var patch = DX7Patch()
        patch.algorithm = 99
        patch.feedback = -3
        patch.transpose = 60
        patch.op1.outputLevel = 250
        patch.op1.detune = -20
        patch.op1.envelope.rate1 = 1_000
        patch.lfo.speed = -1
        let held = try #require(DX7Patch(parameters: patch.parameters))
        #expect(held.algorithm == 32)
        #expect(held.feedback == 0)
        #expect(held.transpose == 24)
        #expect(held.op1.outputLevel == 99)
        #expect(held.op1.detune == -7)
        #expect(held.op1.envelope.rate1 == 99)
        #expect(held.lfo.speed == 0)
        // Out of range parameters read as the nearest in range.
        let wild = try #require(DX7Patch(parameters: [UInt8](repeating: 255, count: 155)))
        #expect(wild.algorithm == 32 && wild.op3.outputLevel == 99 && wild.op3.detune == 7)
    }

    @Test func aPatchIsCodable() throws {
        var patch = DX7Patch()
        patch.name = "BELL"
        patch.algorithm = 5
        patch.op2.levelScaling.rightCurve = .positiveLinear
        patch.lfo.waveform = .sine
        let data = try JSONEncoder().encode(patch)
        #expect(try JSONDecoder().decode(DX7Patch.self, from: data) == patch)
    }

    @Test func aVoicesParametersAreItsPatchs() {
        var voice = DX7()
        voice.algorithm = 5
        voice.feedback = 6
        voice.op2.outputLevel = 82
        voice.lfo.speed = 60
        #expect(voice.patch.algorithm == 5)
        #expect(voice.patch.feedback == 6)
        #expect(voice.patch.op2.outputLevel == 82)
        #expect(voice.lfo.speed == 60)
        voice.patch = DX7Patch()
        #expect(voice.algorithm == 1)
    }
}
