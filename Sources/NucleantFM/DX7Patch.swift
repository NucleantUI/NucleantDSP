//
//  DX7Patch.swift
//  NucleantFM
//

/// A DX7 voice: everything that makes one sound, as plain data. Its values
/// are the DX7's own, the numbers a patch sheet has; one outside its range
/// is played as the nearest one inside.
///
///     var patch = DX7Patch()
///     patch.algorithm = 5
///     patch.op2.outputLevel = 82
///     patch.op2.coarse = 14
///
/// A new patch is the DX7's init voice: operator 1 alone, a plain sine.
public struct DX7Patch: Sendable, Equatable, Codable {
    /// The six operators, as the DX7 numbers them. Which of them are heard
    /// and which change the others' tone is up to `algorithm`.
    public var op1 = DX7Operator(outputLevel: 99)
    public var op2 = DX7Operator()
    public var op3 = DX7Operator()
    public var op4 = DX7Operator()
    public var op5 = DX7Operator()
    public var op6 = DX7Operator()

    /// 1…32: how the operators are wired, as drawn on the DX7's panel.
    public var algorithm = 1
    /// 0…7: how much the algorithm's feedback operator modulates itself.
    public var feedback = 0
    /// Whether every operator starts its cycle anew with each note. Off,
    /// they run on from wherever the last note left them.
    public var oscillatorKeySync = true

    /// The pitch over a note: its levels are 0…99 with 50 the note's own
    /// pitch, up to four octaves either way.
    public var pitchEnvelope = DX7Envelope(rates: 99, 99, 99, 99, levels: 50, 50, 50, 50)
    public var lfo = DX7LFO()
    /// 0…7: how far the LFO and the modulation sources bend the pitch.
    public var pitchModulationSensitivity = 3
    /// −24…24 semitones: every note played this much higher or lower.
    public var transpose = 0
    /// Up to ten characters, as the DX7 shows it.
    public var name = "INIT VOICE"

    public init() {}

    public init(
        name: String,
        algorithm: Int,
        feedback: Int = 0,
        oscillatorKeySync: Bool = true,
        op1: DX7Operator,
        op2: DX7Operator = DX7Operator(),
        op3: DX7Operator = DX7Operator(),
        op4: DX7Operator = DX7Operator(),
        op5: DX7Operator = DX7Operator(),
        op6: DX7Operator = DX7Operator(),
        pitchEnvelope: DX7Envelope = DX7Envelope(rates: 99, 99, 99, 99, levels: 50, 50, 50, 50),
        lfo: DX7LFO = DX7LFO(),
        pitchModulationSensitivity: Int = 3,
        transpose: Int = 0
    ) {
        self.name = name
        self.algorithm = algorithm
        self.feedback = feedback
        self.oscillatorKeySync = oscillatorKeySync
        self.op1 = op1
        self.op2 = op2
        self.op3 = op3
        self.op4 = op4
        self.op5 = op5
        self.op6 = op6
        self.pitchEnvelope = pitchEnvelope
        self.lfo = lfo
        self.pitchModulationSensitivity = pitchModulationSensitivity
        self.transpose = transpose
    }

    /// Whether the operator numbered `number`, 1…6, is heard in this
    /// patch's algorithm: a carrier. The others are modulators, which only
    /// change the tone of the operators they feed.
    public func isCarrier(operator number: Int) -> Bool {
        let index = Int(algorithm.held(to: 1...32) - 1) * 6 + 6 - Swift.min(Swift.max(number, 1), 6)
        // Its sound goes to the output, not to a bus another operator reads.
        return Tables.shared.algorithms[index] & 0x03 == 0
    }

    /// The operator the DX7 numbers `number`, 1…6: `patch[operator: 3]` is
    /// `patch.op3`.
    public subscript(operator number: Int) -> DX7Operator {
        get {
            switch number {
            case ...1: op1
            case 2: op2
            case 3: op3
            case 4: op4
            case 5: op5
            default: op6
            }
        }
        set {
            switch number {
            case ...1: op1 = newValue
            case 2: op2 = newValue
            case 3: op3 = newValue
            case 4: op4 = newValue
            case 5: op5 = newValue
            default: op6 = newValue
            }
        }
    }
}

/// One of a DX7 voice's six operators: a sine with its own envelope. A
/// carrier is heard; a modulator changes the tone of the operator it feeds,
/// more the louder it is.
public struct DX7Operator: Sendable, Equatable, Codable {
    /// How an operator's pitch is set.
    public enum Mode: Int, Sendable, Codable, CaseIterable {
        /// A multiple of the note's pitch.
        case ratio = 0
        /// The same pitch whatever the note.
        case fixed = 1
    }

    /// Off, the operator is silent and feeds nothing; its envelope still
    /// runs.
    public var isOn = true
    /// 0…99: how loud a carrier is, or how much a modulator changes the
    /// tone. About 0.75 dB a step.
    public var outputLevel = 0
    public var mode = Mode.ratio
    /// 0…31. As a ratio: the multiple of the note's pitch, 0 standing for a
    /// half. Fixed: 1, 10, 100 or 1000 Hz for 0…3.
    public var coarse = 1
    /// 0…99. As a ratio: up to 99% more, so `coarse` 1 and `fine` 50 is
    /// 1.5. Fixed: up to almost ten times the coarse frequency.
    public var fine = 0
    /// −7…7: a few cents either way, which makes two operators beat.
    public var detune = 0
    /// The operator's level over a note. Its last level is where a
    /// released note falls to.
    public var envelope = DX7Envelope(rates: 99, 99, 99, 99, levels: 99, 99, 99, 0)
    /// How the level changes along the keyboard.
    public var levelScaling = DX7LevelScaling()
    /// 0…7: how much faster the envelope runs for higher notes.
    public var rateScaling = 0
    /// 0…7: how much a harder played note raises the level.
    public var velocitySensitivity = 0
    /// 0…3: how much the LFO's and the modulation sources' amplitude
    /// modulation reaches this operator.
    public var amplitudeModulationSensitivity = 0

    public init(
        outputLevel: Int = 0,
        mode: Mode = .ratio,
        coarse: Int = 1,
        fine: Int = 0,
        detune: Int = 0,
        envelope: DX7Envelope = DX7Envelope(rates: 99, 99, 99, 99, levels: 99, 99, 99, 0),
        levelScaling: DX7LevelScaling = DX7LevelScaling(),
        rateScaling: Int = 0,
        velocitySensitivity: Int = 0,
        amplitudeModulationSensitivity: Int = 0,
        isOn: Bool = true
    ) {
        self.outputLevel = outputLevel
        self.mode = mode
        self.coarse = coarse
        self.fine = fine
        self.detune = detune
        self.envelope = envelope
        self.levelScaling = levelScaling
        self.rateScaling = rateScaling
        self.velocitySensitivity = velocitySensitivity
        self.amplitudeModulationSensitivity = amplitudeModulationSensitivity
        self.isOn = isOn
    }

    /// The operator's pitch as a multiple of the note's, in `ratio` mode:
    /// 1.5 for `coarse` 1 and `fine` 50.
    public var ratio: Double {
        (coarse.held(to: 0...31) == 0 ? 0.5 : Double(coarse.held(to: 0...31))) * (1 + Double(fine.held(to: 0...99)) / 100)
    }
}

/// A DX7 envelope: four rates and four levels, all 0…99. A note moves to
/// level 1 at rate 1, on to level 2 at rate 2, to level 3 at rate 3, and
/// stays there while it is held. Released, it moves to level 4 at rate 4.
/// A higher rate is faster.
public struct DX7Envelope: Sendable, Equatable, Codable {
    public var rate1: Int
    public var rate2: Int
    public var rate3: Int
    public var rate4: Int
    public var level1: Int
    public var level2: Int
    public var level3: Int
    public var level4: Int

    public init(
        rates rate1: Int, _ rate2: Int, _ rate3: Int, _ rate4: Int,
        levels level1: Int, _ level2: Int, _ level3: Int, _ level4: Int
    ) {
        self.rate1 = rate1
        self.rate2 = rate2
        self.rate3 = rate3
        self.rate4 = rate4
        self.level1 = level1
        self.level2 = level2
        self.level3 = level3
        self.level4 = level4
    }
}

/// How an operator's level changes along the keyboard: unchanged at the
/// break point, and bent away from there by a depth and along a curve of
/// its own to either side.
public struct DX7LevelScaling: Sendable, Equatable, Codable {
    /// The shape of one side.
    public enum Curve: Int, Sendable, Codable, CaseIterable {
        /// Quieter, the same amount every key.
        case negativeLinear = 0
        /// Quieter, slowly at first and then steeply.
        case negativeExponential = 1
        /// Louder, slowly at first and then steeply.
        case positiveExponential = 2
        /// Louder, the same amount every key.
        case positiveLinear = 3
    }

    /// 0…99, in keys up from the A at MIDI note 21: 39 is middle C.
    public var breakPoint = 39
    /// 0…99: how far the level has moved at the bottom of the keyboard.
    public var leftDepth = 0
    /// 0…99: how far it has moved at the top.
    public var rightDepth = 0
    public var leftCurve = Curve.negativeLinear
    public var rightCurve = Curve.negativeLinear

    public init(
        breakPoint: Int = 39,
        leftDepth: Int = 0,
        rightDepth: Int = 0,
        leftCurve: Curve = .negativeLinear,
        rightCurve: Curve = .negativeLinear
    ) {
        self.breakPoint = breakPoint
        self.leftDepth = leftDepth
        self.rightDepth = rightDepth
        self.leftCurve = leftCurve
        self.rightCurve = rightCurve
    }
}

/// A DX7 voice's low frequency oscillator: it moves the pitch (vibrato) and
/// the operators' levels (tremolo, or a wah on a modulator).
public struct DX7LFO: Sendable, Equatable, Codable {
    public enum Waveform: Int, Sendable, Codable, CaseIterable {
        case triangle = 0
        case sawtoothDown = 1
        case sawtoothUp = 2
        case square = 3
        case sine = 4
        /// A new random level every cycle.
        case sampleAndHold = 5
    }

    /// 0…99: from a cycle every sixteen seconds to about 49 a second.
    public var speed = 35
    /// 0…99: how long after a note starts the LFO fades in.
    public var delay = 0
    /// 0…99: how far it bends the pitch, scaled by the voice's
    /// `pitchModulationSensitivity`.
    public var pitchDepth = 0
    /// 0…99: how far it moves the level of the operators that have an
    /// `amplitudeModulationSensitivity`.
    public var amplitudeDepth = 0
    /// Whether its cycle starts anew with each note.
    public var keySync = true
    public var waveform = Waveform.triangle

    public init(
        speed: Int = 35,
        delay: Int = 0,
        pitchDepth: Int = 0,
        amplitudeDepth: Int = 0,
        keySync: Bool = true,
        waveform: Waveform = .triangle
    ) {
        self.speed = speed
        self.delay = delay
        self.pitchDepth = pitchDepth
        self.amplitudeDepth = amplitudeDepth
        self.keySync = keySync
        self.waveform = waveform
    }
}

extension Int {
    /// The value, or the end of `range` it lies beyond, as the engine's
    /// integers.
    func held(to range: ClosedRange<Int>) -> Int32 {
        Int32(Swift.min(Swift.max(self, range.lowerBound), range.upperBound))
    }
}
