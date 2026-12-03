//
//  Clock.swift
//  NucleantFM
//
//  Rewritten in Swift from what msfa keeps in globals for the sample rate
//  (env.cc, pitchenv.cc, lfo.cc, porta.cpp: Copyright 2012, 2013 Google
//  Inc., Copyright 2017 Pascal Gauthier, Copyright 2019 Jean Pierre
//  Cimalando; Apache License 2.0, see Licenses/msfa.txt). Changed: kept by
//  each voice, for the rate it is played at.
//

import Foundation

/// What of the engine depends on the sample rate, worked out for one rate.
struct Clock: Sendable, Equatable {
    var sampleRate: Double
    /// 44.1 kHz over the rate: the frequency table is made for 44.1 kHz.
    var frequencyScale: Double
    /// The same in Q24: an envelope's step a block is written for 44.1 kHz.
    var envelopeScale: Int64
    /// The rate over 44.1 kHz in Q24: an envelope's waits are counted in
    /// samples at 44.1 kHz.
    var waitScale: Int64
    /// The pitch envelope's step a block, at rate 1.
    var pitchEnvelopeUnit: Int32
    /// The LFO delay's step a block.
    var lfoDelayUnit: UInt32
    /// The LFO's phase step a block for one cycle a second.
    var lfoRatio: UInt32
    /// How far a pitch moves in a block with no portamento: not at once,
    /// but faster than is heard as a glide.
    var quickestGlide: Int32 = 0

    init(sampleRate: Double = 44_100) {
        let block = Double(Tables.block)
        self.sampleRate = sampleRate
        frequencyScale = 44_100 / sampleRate
        envelopeScale = Int64(44_100 / sampleRate * Double(1 << 24))
        waitScale = Int64(sampleRate / 44_100 * Double(1 << 24))
        pitchEnvelopeUnit = Int32(block * Double(1 << 24) / (21.3 * sampleRate) + 0.5)
        // 2³² over 15.5 seconds, over 11.
        lfoDelayUnit = UInt32(block * 25_190_424 / sampleRate + 0.5)
        lfoRatio = UInt32(4_437_500_000 * block / sampleRate)
        quickestGlide = glideStep(time: 0, isGlissando: false)
    }

    /// How far a glide moves in a block, Q24 octaves, for a portamento
    /// time of 0…127: 0 is at once.
    func glideStep(time: Int32, isGlissando: Bool) -> Int32 {
        let semitone = Double((1 << 24) / 12)
        // Semitones a second; a glissando is slower.
        let speed = (isGlissando ? 1_300.0 : 2_100.0) * pow(2, -0.062 * Double(time))
        let perBlock = speed / sampleRate * Double(Tables.block)
        return Int32(0.5 + semitone * perBlock)
    }
}
