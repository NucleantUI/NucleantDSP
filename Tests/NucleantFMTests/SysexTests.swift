import Foundation
import Testing
@testable import NucleantFM

private func reference(_ name: String, _ kind: String) throws -> [UInt8] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: kind, subdirectory: "Reference"))
    return [UInt8](try Data(contentsOf: url))
}

/// A voice with something in every parameter.
private func busy(_ seed: Int) -> DX7Patch {
    var patch = DX7Patch()
    patch.name = "VOICE \(seed)"
    patch.algorithm = 1 + (seed * 7) % 32
    patch.feedback = seed % 8
    patch.oscillatorKeySync = seed % 2 == 0
    patch.transpose = seed % 49 - 24
    patch.pitchModulationSensitivity = (seed * 3) % 8
    patch.pitchEnvelope = DX7Envelope(rates: 99 - seed, 50, seed, 70, levels: 50 + seed % 40, 50, 45, 50)
    patch.lfo = DX7LFO(
        speed: (seed * 13) % 100, delay: (seed * 5) % 100, pitchDepth: seed % 100, amplitudeDepth: 99 - seed % 100,
        keySync: seed % 3 == 0, waveform: DX7LFO.Waveform(rawValue: seed % 6)!
    )
    for number in 1...6 {
        let n = seed + number
        patch[operator: number] = DX7Operator(
            outputLevel: (n * 17) % 100,
            mode: n % 4 == 0 ? .fixed : .ratio,
            coarse: n % 32,
            fine: (n * 9) % 100,
            detune: n % 15 - 7,
            envelope: DX7Envelope(rates: n % 100, 99, (n * 3) % 100, 40, levels: 99, (n * 7) % 100, 60, n % 30),
            levelScaling: DX7LevelScaling(
                breakPoint: (n * 11) % 100, leftDepth: n % 100, rightDepth: (n * 2) % 100,
                leftCurve: DX7LevelScaling.Curve(rawValue: n % 4)!, rightCurve: DX7LevelScaling.Curve(rawValue: (n + 1) % 4)!
            ),
            rateScaling: n % 8,
            velocitySensitivity: (n + 3) % 8,
            amplitudeModulationSensitivity: n % 4
        )
    }
    return patch
}

@Suite struct SysexTests {
    @Test func aVoiceIsItsMessageAndBack() throws {
        for seed in [0, 1, 5, 23, 48] {
            let patch = busy(seed)
            let message = patch.sysex
            #expect(message.count == 163)
            #expect(message.prefix(6).elementsEqual([0xf0, 0x43, 0x00, 0x00, 0x01, 0x1b]))
            #expect(message.last == 0xf7)
            #expect(message.allSatisfy { $0 < 0x80 || $0 == 0xf0 || $0 == 0xf7 })
            // The data and its checksum come to 0, in seven bits.
            #expect(message[6..<162].reduce(0) { ($0 + Int($1)) & 0x7f } == 0)
            #expect(DX7Patch(sysex: message) == patch)
        }
    }

    @Test func aBankIsItsMessageAndBack() throws {
        let bank = DX7Bank((0..<32).map(busy))
        let message = bank.sysex
        #expect(message.count == 4_104)
        #expect(message.prefix(6).elementsEqual([0xf0, 0x43, 0x00, 0x09, 0x20, 0x00]))
        #expect(message[6..<4_103].reduce(0) { ($0 + Int($1)) & 0x7f } == 0)
        #expect(DX7Bank(sysex: message) == bank)
        #expect(bank[7] == busy(7))
    }

    @Test func aBankReadsAsTheOriginalUnpacksIt() throws {
        let message = try reference("bank", "syx")
        let voices = try reference("bank", "voices")
        let bank = try #require(DX7Bank(sysex: message))
        #expect(bank.patches.count == 32)
        for index in 0..<32 {
            #expect(bank[index].parameters == Array(voices[index * 155..<(index + 1) * 155]), "voice \(index)")
        }
        // And written out again it is the same message.
        #expect(bank.sysex == message)
    }

    @Test func aShortBankIsFilledWithInitVoices() throws {
        let bank = try #require(DX7Bank(sysex: DX7Bank([busy(3)]).sysex))
        #expect(bank.patches.count == 32)
        #expect(bank[0] == busy(3))
        #expect(bank[1] == DX7Patch())
        #expect(bank[31] == DX7Patch())
    }

    @Test func aWrongChecksumIsRefusedUnlessAskedNotTo() throws {
        var voice = busy(4).sysex
        voice[161] ^= 0x01
        #expect(DX7Patch(sysex: voice) == nil)
        #expect(DX7Patch(sysex: voice, verifyingChecksum: false) == busy(4))

        var bank = DX7Bank((0..<32).map(busy)).sysex
        bank[4_102] = (bank[4_102] + 1) & 0x7f
        #expect(DX7Bank(sysex: bank) == nil)
        #expect(DX7Bank(sysex: bank, verifyingChecksum: false)?.patches.count == 32)
    }

    @Test func whatIsNotTheMessageIsRefused() {
        let voice = busy(2).sysex
        let bank = DX7Bank().sysex
        #expect(DX7Patch(sysex: bank) == nil)
        #expect(DX7Bank(sysex: voice) == nil)
        #expect(DX7Patch(sysex: [UInt8]()) == nil)
        #expect(DX7Patch(sysex: Array(voice.dropLast())) == nil)
        #expect(DX7Bank(sysex: Array(bank.dropFirst())) == nil)
        // Another maker's message, and one without its end.
        var other = voice
        other[1] = 0x41
        #expect(DX7Patch(sysex: other) == nil)
        var open = bank
        open[4_103] = 0x00
        #expect(DX7Bank(sysex: open) == nil)
    }

    @Test func aMessageOnAnyChannelIsRead() {
        var voice = busy(9).sysex
        voice[2] = 0x0b
        #expect(DX7Patch(sysex: voice) == busy(9))
    }
}
