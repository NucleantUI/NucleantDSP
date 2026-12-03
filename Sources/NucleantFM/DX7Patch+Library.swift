//
//  DX7Patch+Library.swift
//  NucleantFM
//
//  Patches written for NucleantFM. None of them is a DX7 factory voice.
//

extension DX7Patch {
    /// The patches that come with NucleantFM.
    public static let library: [DX7Patch] = [electricPiano, bass, bell, brass, organ, pad]

    /// An electric piano: two soft bodies a little apart, and a tine that
    /// rings out at once. Brighter the harder it is played.
    public static let electricPiano = DX7Patch(
        name: "E.PIANO",
        algorithm: 5,
        feedback: 5,
        op1: DX7Operator(
            outputLevel: 99, coarse: 1,
            envelope: DX7Envelope(rates: 96, 25, 18, 62, levels: 99, 78, 0, 0),
            rateScaling: 2, velocitySensitivity: 2
        ),
        op2: DX7Operator(
            outputLevel: 62, coarse: 1,
            envelope: DX7Envelope(rates: 96, 30, 20, 62, levels: 99, 70, 0, 0),
            levelScaling: DX7LevelScaling(breakPoint: 51, rightDepth: 30),
            rateScaling: 2, velocitySensitivity: 5
        ),
        op3: DX7Operator(
            outputLevel: 86, coarse: 1, detune: 2,
            envelope: DX7Envelope(rates: 96, 27, 18, 62, levels: 99, 72, 0, 0),
            rateScaling: 2, velocitySensitivity: 3
        ),
        op4: DX7Operator(
            outputLevel: 70, coarse: 14,
            envelope: DX7Envelope(rates: 98, 58, 40, 62, levels: 99, 30, 0, 0),
            levelScaling: DX7LevelScaling(breakPoint: 51, rightDepth: 40),
            rateScaling: 4, velocitySensitivity: 7
        ),
        op5: DX7Operator(
            outputLevel: 92, coarse: 1, detune: -3,
            envelope: DX7Envelope(rates: 96, 25, 18, 62, levels: 99, 78, 0, 0),
            rateScaling: 2, velocitySensitivity: 2
        ),
        op6: DX7Operator(
            outputLevel: 72, coarse: 1, detune: 3,
            envelope: DX7Envelope(rates: 96, 28, 20, 62, levels: 99, 72, 0, 0),
            rateScaling: 2, velocitySensitivity: 6
        )
    )

    /// A plucked bass: a bright start that settles into a round tone and
    /// holds it.
    public static let bass = DX7Patch(
        name: "BASS",
        algorithm: 5,
        feedback: 6,
        op1: DX7Operator(
            outputLevel: 99, coarse: 1,
            envelope: DX7Envelope(rates: 99, 45, 30, 65, levels: 99, 93, 88, 0),
            velocitySensitivity: 2
        ),
        op2: DX7Operator(
            outputLevel: 82, coarse: 1,
            envelope: DX7Envelope(rates: 99, 52, 35, 65, levels: 99, 72, 62, 0),
            velocitySensitivity: 5
        ),
        op3: DX7Operator(
            outputLevel: 93, coarse: 1,
            envelope: DX7Envelope(rates: 99, 40, 30, 65, levels: 99, 95, 92, 0)
        ),
        op4: DX7Operator(
            outputLevel: 62, coarse: 1,
            envelope: DX7Envelope(rates: 99, 50, 30, 65, levels: 99, 80, 70, 0)
        ),
        op5: DX7Operator(
            outputLevel: 80, coarse: 1, detune: 1,
            envelope: DX7Envelope(rates: 99, 50, 35, 65, levels: 99, 80, 65, 0),
            velocitySensitivity: 3
        ),
        op6: DX7Operator(
            outputLevel: 80, coarse: 1,
            envelope: DX7Envelope(rates: 99, 58, 40, 65, levels: 99, 60, 45, 0),
            velocitySensitivity: 6
        )
    )

    /// A bell: partials that are not multiples of the note, ringing on
    /// after the key is let go.
    public static let bell = DX7Patch(
        name: "BELL",
        algorithm: 5,
        feedback: 3,
        op1: DX7Operator(
            outputLevel: 99, coarse: 1,
            envelope: DX7Envelope(rates: 99, 27, 24, 45, levels: 99, 50, 0, 0),
            rateScaling: 1, velocitySensitivity: 3
        ),
        op2: DX7Operator(
            outputLevel: 76, coarse: 2, fine: 75,
            envelope: DX7Envelope(rates: 99, 32, 26, 46, levels: 99, 55, 0, 0),
            rateScaling: 1, velocitySensitivity: 5
        ),
        op3: DX7Operator(
            outputLevel: 88, coarse: 1, detune: 3,
            envelope: DX7Envelope(rates: 99, 25, 22, 44, levels: 99, 55, 0, 0),
            rateScaling: 1, velocitySensitivity: 3
        ),
        op4: DX7Operator(
            outputLevel: 72, coarse: 7, fine: 1,
            envelope: DX7Envelope(rates: 99, 42, 30, 48, levels: 99, 40, 0, 0),
            rateScaling: 2, velocitySensitivity: 6
        ),
        op5: DX7Operator(
            outputLevel: 80, coarse: 2, detune: -2,
            envelope: DX7Envelope(rates: 99, 31, 26, 45, levels: 99, 45, 0, 0),
            rateScaling: 1, velocitySensitivity: 3
        ),
        op6: DX7Operator(
            outputLevel: 68, coarse: 5, fine: 53,
            envelope: DX7Envelope(rates: 99, 40, 28, 48, levels: 99, 45, 0, 0),
            rateScaling: 2, velocitySensitivity: 5
        )
    )

    /// Brass: it swells into its brightness, with a small scoop up to the
    /// note and a vibrato that comes in late.
    public static let brass = DX7Patch(
        name: "BRASS",
        algorithm: 22,
        feedback: 7,
        op1: DX7Operator(
            outputLevel: 99, coarse: 1,
            envelope: DX7Envelope(rates: 56, 50, 35, 60, levels: 99, 97, 94, 0),
            velocitySensitivity: 2
        ),
        op2: DX7Operator(
            outputLevel: 76, coarse: 1,
            envelope: DX7Envelope(rates: 46, 45, 35, 60, levels: 99, 97, 94, 0),
            velocitySensitivity: 5
        ),
        op3: DX7Operator(
            outputLevel: 90, coarse: 1, detune: 2,
            envelope: DX7Envelope(rates: 56, 50, 35, 60, levels: 99, 97, 94, 0),
            velocitySensitivity: 2
        ),
        op4: DX7Operator(
            outputLevel: 84, coarse: 1, detune: -3,
            envelope: DX7Envelope(rates: 56, 50, 35, 60, levels: 99, 97, 94, 0),
            velocitySensitivity: 2
        ),
        op5: DX7Operator(
            outputLevel: 78, coarse: 2,
            envelope: DX7Envelope(rates: 60, 45, 35, 60, levels: 99, 88, 80, 0),
            velocitySensitivity: 3
        ),
        op6: DX7Operator(
            outputLevel: 84, coarse: 1,
            envelope: DX7Envelope(rates: 43, 42, 35, 60, levels: 99, 98, 96, 0),
            levelScaling: DX7LevelScaling(breakPoint: 51, rightDepth: 25),
            velocitySensitivity: 6
        ),
        pitchEnvelope: DX7Envelope(rates: 75, 99, 99, 75, levels: 50, 50, 50, 48),
        lfo: DX7LFO(speed: 36, delay: 45, pitchDepth: 8, waveform: .sine)
    )

    /// An organ: six sines at the drawbars' pitches, on at once and off at
    /// once.
    public static let organ = DX7Patch(
        name: "ORGAN",
        algorithm: 32,
        feedback: 4,
        op1: DX7Operator(outputLevel: 99, coarse: 1, envelope: DX7Envelope(rates: 99, 80, 80, 78, levels: 99, 99, 99, 0)),
        op2: DX7Operator(outputLevel: 92, coarse: 0, envelope: DX7Envelope(rates: 99, 80, 80, 78, levels: 99, 99, 99, 0)),
        op3: DX7Operator(outputLevel: 90, coarse: 2, envelope: DX7Envelope(rates: 99, 80, 80, 78, levels: 99, 99, 99, 0)),
        op4: DX7Operator(outputLevel: 84, coarse: 3, envelope: DX7Envelope(rates: 99, 80, 80, 78, levels: 99, 99, 99, 0)),
        op5: DX7Operator(outputLevel: 80, coarse: 4, envelope: DX7Envelope(rates: 99, 80, 80, 78, levels: 99, 99, 99, 0)),
        op6: DX7Operator(outputLevel: 74, coarse: 6, envelope: DX7Envelope(rates: 99, 80, 80, 78, levels: 99, 99, 99, 0))
    )

    /// A pad: slow in and slow out, its operators running free and a
    /// little apart so that it never stands still.
    public static let pad = DX7Patch(
        name: "PAD",
        algorithm: 5,
        feedback: 3,
        oscillatorKeySync: false,
        op1: DX7Operator(
            outputLevel: 97, coarse: 1, detune: 2,
            envelope: DX7Envelope(rates: 42, 40, 30, 42, levels: 99, 95, 90, 0)
        ),
        op2: DX7Operator(
            outputLevel: 64, coarse: 1,
            envelope: DX7Envelope(rates: 35, 35, 30, 42, levels: 99, 85, 75, 0),
            velocitySensitivity: 3
        ),
        op3: DX7Operator(
            outputLevel: 90, coarse: 1, detune: -3,
            envelope: DX7Envelope(rates: 42, 40, 30, 42, levels: 99, 95, 90, 0)
        ),
        op4: DX7Operator(
            outputLevel: 60, coarse: 2,
            envelope: DX7Envelope(rates: 30, 35, 30, 42, levels: 99, 80, 70, 0)
        ),
        op5: DX7Operator(
            outputLevel: 84, coarse: 2, detune: 1,
            envelope: DX7Envelope(rates: 38, 40, 30, 42, levels: 99, 90, 85, 0)
        ),
        op6: DX7Operator(
            outputLevel: 66, coarse: 1, detune: -1,
            envelope: DX7Envelope(rates: 33, 35, 30, 42, levels: 99, 85, 80, 0)
        ),
        lfo: DX7LFO(speed: 28, delay: 30, pitchDepth: 5, keySync: false),
        pitchModulationSensitivity: 2
    )
}
