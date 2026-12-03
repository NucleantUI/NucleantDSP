//
//  DX7Patch+Parameters.swift
//  NucleantFM
//

extension DX7Patch {
    /// How many parameters a DX7 voice has, its name's ten characters among
    /// them.
    static let parameterCount = 155

    /// A voice from its 155 parameters, in the order the DX7 keeps and
    /// sends them: operator 6 first, 21 values each, then the pitch
    /// envelope, the algorithm and the rest, the name last. A value
    /// outside its range is taken as the nearest inside. Nil unless there
    /// are at least 155.
    init?(parameters: some Collection<UInt8>) {
        guard parameters.count >= DX7Patch.parameterCount else { return nil }
        let bytes = Array(parameters.prefix(DX7Patch.parameterCount))
        func value(_ index: Int, _ range: ClosedRange<Int>) -> Int {
            Swift.min(Swift.max(Int(bytes[index]), range.lowerBound), range.upperBound)
        }
        func envelope(at offset: Int) -> DX7Envelope {
            DX7Envelope(
                rates: value(offset, 0...99), value(offset + 1, 0...99), value(offset + 2, 0...99), value(offset + 3, 0...99),
                levels: value(offset + 4, 0...99), value(offset + 5, 0...99), value(offset + 6, 0...99), value(offset + 7, 0...99)
            )
        }

        self.init()
        for index in 0..<6 {
            let offset = index * 21
            self[operator: 6 - index] = DX7Operator(
                outputLevel: value(offset + 16, 0...99),
                mode: DX7Operator.Mode(rawValue: value(offset + 17, 0...1)) ?? .ratio,
                coarse: value(offset + 18, 0...31),
                fine: value(offset + 19, 0...99),
                detune: value(offset + 20, 0...14) - 7,
                envelope: envelope(at: offset),
                levelScaling: DX7LevelScaling(
                    breakPoint: value(offset + 8, 0...99),
                    leftDepth: value(offset + 9, 0...99),
                    rightDepth: value(offset + 10, 0...99),
                    leftCurve: DX7LevelScaling.Curve(rawValue: value(offset + 11, 0...3)) ?? .negativeLinear,
                    rightCurve: DX7LevelScaling.Curve(rawValue: value(offset + 12, 0...3)) ?? .negativeLinear
                ),
                rateScaling: value(offset + 13, 0...7),
                velocitySensitivity: value(offset + 15, 0...7),
                amplitudeModulationSensitivity: value(offset + 14, 0...3)
            )
        }
        pitchEnvelope = envelope(at: 126)
        algorithm = value(134, 0...31) + 1
        feedback = value(135, 0...7)
        oscillatorKeySync = value(136, 0...1) == 1
        lfo = DX7LFO(
            speed: value(137, 0...99),
            delay: value(138, 0...99),
            pitchDepth: value(139, 0...99),
            amplitudeDepth: value(140, 0...99),
            keySync: value(141, 0...1) == 1,
            waveform: DX7LFO.Waveform(rawValue: value(142, 0...5)) ?? .triangle
        )
        pitchModulationSensitivity = value(143, 0...7)
        transpose = value(144, 0...48) - 24
        // The name is ASCII, padded with spaces.
        var characters = bytes[145..<155].map { byte in
            Character(UnicodeScalar(byte >= 32 && byte < 127 ? byte : 32))
        }
        while characters.last == " " { characters.removeLast() }
        name = String(characters)
    }

    /// The voice as its 155 parameters, each held to its range. Whether an
    /// operator is on is not one of them.
    var parameters: [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(DX7Patch.parameterCount)
        func add(_ value: Int, _ range: ClosedRange<Int>) {
            bytes.append(UInt8(value.held(to: range)))
        }
        func add(_ envelope: DX7Envelope) {
            add(envelope.rate1, 0...99)
            add(envelope.rate2, 0...99)
            add(envelope.rate3, 0...99)
            add(envelope.rate4, 0...99)
            add(envelope.level1, 0...99)
            add(envelope.level2, 0...99)
            add(envelope.level3, 0...99)
            add(envelope.level4, 0...99)
        }
        for index in 0..<6 {
            let source = self[operator: 6 - index]
            add(source.envelope)
            add(source.levelScaling.breakPoint, 0...99)
            add(source.levelScaling.leftDepth, 0...99)
            add(source.levelScaling.rightDepth, 0...99)
            add(source.levelScaling.leftCurve.rawValue, 0...3)
            add(source.levelScaling.rightCurve.rawValue, 0...3)
            add(source.rateScaling, 0...7)
            add(source.amplitudeModulationSensitivity, 0...3)
            add(source.velocitySensitivity, 0...7)
            add(source.outputLevel, 0...99)
            add(source.mode.rawValue, 0...1)
            add(source.coarse, 0...31)
            add(source.fine, 0...99)
            add(source.detune + 7, 0...14)
        }
        add(pitchEnvelope)
        add(algorithm - 1, 0...31)
        add(feedback, 0...7)
        add(oscillatorKeySync ? 1 : 0, 0...1)
        add(lfo.speed, 0...99)
        add(lfo.delay, 0...99)
        add(lfo.pitchDepth, 0...99)
        add(lfo.amplitudeDepth, 0...99)
        add(lfo.keySync ? 1 : 0, 0...1)
        add(lfo.waveform.rawValue, 0...5)
        add(pitchModulationSensitivity, 0...7)
        add(transpose + 24, 0...48)
        var written = 0
        for scalar in name.unicodeScalars where written < 10 {
            bytes.append(scalar.value >= 32 && scalar.value < 127 ? UInt8(scalar.value) : UInt8(ascii: "?"))
            written += 1
        }
        while written < 10 {
            bytes.append(UInt8(ascii: " "))
            written += 1
        }
        return bytes
    }
}
