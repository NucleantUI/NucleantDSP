//
//  DX7Controls.swift
//  NucleantFM
//

/// One of the things a player moves while a DX7 sounds, the modulation
/// wheel, the foot pedal, the breath controller or the keys' pressure, and
/// what it does to the voice.
///
///     voice.modulationWheel.range = 60
///     voice.modulationWheel.destinations = [.pitch]
///     voice.modulationWheel.value = 0.5
///
/// It does nothing until it has a range and a destination.
public struct DX7ModulationSource: Sendable, Equatable {
    /// What a source moves.
    public struct Destinations: OptionSet, Sendable, Hashable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// It sends the LFO to the pitch: vibrato, scaled by the patch's
        /// `pitchModulationSensitivity`.
        public static let pitch = Destinations(rawValue: 1)
        /// It sends the LFO to the levels of the operators that have an
        /// `amplitudeModulationSensitivity`.
        public static let amplitude = Destinations(rawValue: 2)
        /// It opens those operators itself: at 0 they are held down, at
        /// full they are as loud as the patch has them.
        public static let envelopeBias = Destinations(rawValue: 4)
    }

    /// 0…1: where it stands. Taken in the 127 steps a MIDI controller has.
    public var value: Float
    /// 0…99: how far it reaches when it stands at 1.
    public var range: Int
    public var destinations: Destinations

    public init(value: Float = 0, range: Int = 0, destinations: Destinations = []) {
        self.value = value
        self.range = range
        self.destinations = destinations
    }
}

/// A glide from each note to the next.
public struct DX7Portamento: Sendable, Equatable {
    /// 0…99: how slowly the pitch moves to a new note. 0 is none; at 99 an
    /// octave takes about two seconds.
    public var time: Int
    /// The glide goes up or down in semitones rather than smoothly, and
    /// more slowly.
    public var isGlissando: Bool

    public init(time: Int = 0, isGlissando: Bool = false) {
        self.time = time
        self.isGlissando = isGlissando
    }
}
