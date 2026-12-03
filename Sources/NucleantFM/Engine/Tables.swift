//
//  Tables.swift
//  NucleantFM
//
//  Rewritten in Swift from msfa's sin.cc, exp2.cc, freqlut.cc, fm_core.cc,
//  env.cc, pitchenv.cc, lfo.cc and dx7note.cc (Copyright 2012, 2013 Google
//  Inc., Copyright 2014-2025 Pascal Gauthier; Apache License 2.0, see
//  Licenses/msfa.txt). Changed: the tables are made once and kept by one
//  object rather than in globals, and the frequency table is made for
//  44.1 kHz, other rates scaled from it.
//

import Foundation

/// What the engine looks up: made once, when the first `DX7` is, and never
/// changed or freed. A voice keeps a reference, so playing reads them
/// without making anything.
final class Tables: @unchecked Sendable {
    static let shared = Tables()

    /// The engine's samples to a block. Envelopes, the LFO and the pitch
    /// move once a block; operators run every sample.
    static let block = 64
    static let blockShift: Int32 = 6

    /// A cycle of a sine in 1024 steps, Q24: for each step the difference
    /// to the next, then its value.
    let sine: UnsafePointer<Int32>
    /// 2^x for x in 0..<1, Q30, in 1024 steps: difference, then value.
    let exponent: UnsafePointer<Int32>
    /// The phase step of an octave at 44.1 kHz, in 1024 steps and one more.
    let frequency: UnsafePointer<Int32>

    private init() {
        sine = Tables.makeSine()
        exponent = Tables.makeExponent()
        frequency = Tables.makeFrequency()
    }

    private static func makeSine() -> UnsafePointer<Int32> {
        let count = 1024
        let table = UnsafeMutablePointer<Int32>.allocate(capacity: count << 1)
        let step = 2 * Double.pi / Double(count)
        let c = Int64((cos(step) * Double(1 << 30) + 0.5).rounded(.down))
        let s = Int64((sin(step) * Double(1 << 30) + 0.5).rounded(.down))
        let round: Int64 = 1 << 29
        var u: Int64 = 1 << 30
        var v: Int64 = 0
        for i in 0..<count / 2 {
            let value = Int32(truncatingIfNeeded: (v + 32) >> 6)
            table[(i << 1) + 1] = value
            table[((i + count / 2) << 1) + 1] = -value
            let t = Int64(Int32(truncatingIfNeeded: (u * s + v * c + round) >> 30))
            u = Int64(Int32(truncatingIfNeeded: (u * c - v * s + round) >> 30))
            v = t
        }
        for i in 0..<count - 1 {
            table[i << 1] = table[(i << 1) + 3] - table[(i << 1) + 1]
        }
        table[(count << 1) - 2] = -table[(count << 1) - 1]
        return UnsafePointer(table)
    }

    private static func makeExponent() -> UnsafePointer<Int32> {
        let count = 1024
        let table = UnsafeMutablePointer<Int32>.allocate(capacity: count << 1)
        let step = exp2(1.0 / Double(count))
        var y = Double(1 << 30)
        for i in 0..<count {
            table[(i << 1) + 1] = Int32((y + 0.5).rounded(.down))
            y *= step
        }
        for i in 0..<count - 1 {
            table[i << 1] = table[(i << 1) + 3] - table[(i << 1) + 1]
        }
        table[(count << 1) - 2] = Int32(truncatingIfNeeded: (Int64(1) << 31) - Int64(table[(count << 1) - 1]))
        return UnsafePointer(table)
    }

    private static func makeFrequency() -> UnsafePointer<Int32> {
        let count = 1024
        let table = UnsafeMutablePointer<Int32>.allocate(capacity: count + 1)
        var y = Double(Int64(1) << 44) / 44_100
        let step = pow(2, 1.0 / Double(count))
        for i in 0...count {
            table[i] = Int32((y + 0.5).rounded(.down))
            y *= step
        }
        return UnsafePointer(table)
    }

    /// The sine of `phase`, where 2²⁴ is a cycle. Q24.
    @inline(__always)
    static func sine(_ phase: Int32, _ table: UnsafePointer<Int32>) -> Int32 {
        let low = phase & 0x3fff
        let index = Int((phase &>> 13) & 0x7fe)
        return table[index + 1] &+ Int32(truncatingIfNeeded: (Int64(table[index]) &* Int64(low)) &>> 14)
    }

    /// 2^x, x and the result in Q24.
    func exponential(_ x: Int32) -> Int32 {
        let low = x & 0x3fff
        let index = Int((x &>> 13) & 0x7fe)
        let y = exponent[index + 1] &+ Int32(truncatingIfNeeded: (Int64(exponent[index]) &* Int64(low)) &>> 14)
        return y >> (6 - (x >> 24))
    }

    /// The phase step a sample for a pitch of `logFrequency` (Q24, an
    /// octave to the unit, 0 at 1 Hz), at a rate whose ratio to 44.1 kHz
    /// is `scale`: 1 there, and less the higher the rate.
    func phaseStep(_ logFrequency: Int32, scale: Double) -> Int32 {
        let index = Int((logFrequency & 0xffffff) &>> 14)
        let y0 = frequency[index]
        let y1 = frequency[index + 1]
        let low = logFrequency & 0x3fff
        var y = Int64(y0) + ((Int64(y1 - y0) * Int64(low)) >> 14)
        if scale != 1 {
            y = Int64((Double(y) * scale).rounded())
        }
        let shifted = y >> Int64(20 - (logFrequency >> 24))
        return Int32(truncatingIfNeeded: shifted)
    }

    // MARK: The DX7's own curves

    /// Each algorithm's six operators, operator 6 first: where an operator
    /// takes its modulation from and where it puts its sound.
    ///
    /// Bits 0 and 1: the bus it writes to, 0 the output. Bit 2: it adds to
    /// what is there. Bits 4 and 5: the bus it is modulated from. Bits 6
    /// and 7: it feeds back into itself.
    let algorithms: [UInt8] = [
        0xc1, 0x11, 0x11, 0x14, 0x01, 0x14, // 1
        0x01, 0x11, 0x11, 0x14, 0xc1, 0x14, // 2
        0xc1, 0x11, 0x14, 0x01, 0x11, 0x14, // 3
        0xc1, 0x11, 0x94, 0x01, 0x11, 0x14, // 4
        0xc1, 0x14, 0x01, 0x14, 0x01, 0x14, // 5
        0xc1, 0x94, 0x01, 0x14, 0x01, 0x14, // 6
        0xc1, 0x11, 0x05, 0x14, 0x01, 0x14, // 7
        0x01, 0x11, 0xc5, 0x14, 0x01, 0x14, // 8
        0x01, 0x11, 0x05, 0x14, 0xc1, 0x14, // 9
        0x01, 0x05, 0x14, 0xc1, 0x11, 0x14, // 10
        0xc1, 0x05, 0x14, 0x01, 0x11, 0x14, // 11
        0x01, 0x05, 0x05, 0x14, 0xc1, 0x14, // 12
        0xc1, 0x05, 0x05, 0x14, 0x01, 0x14, // 13
        0xc1, 0x05, 0x11, 0x14, 0x01, 0x14, // 14
        0x01, 0x05, 0x11, 0x14, 0xc1, 0x14, // 15
        0xc1, 0x11, 0x02, 0x25, 0x05, 0x14, // 16
        0x01, 0x11, 0x02, 0x25, 0xc5, 0x14, // 17
        0x01, 0x11, 0x11, 0xc5, 0x05, 0x14, // 18
        0xc1, 0x14, 0x14, 0x01, 0x11, 0x14, // 19
        0x01, 0x05, 0x14, 0xc1, 0x14, 0x14, // 20
        0x01, 0x14, 0x14, 0xc1, 0x14, 0x14, // 21
        0xc1, 0x14, 0x14, 0x14, 0x01, 0x14, // 22
        0xc1, 0x14, 0x14, 0x01, 0x14, 0x04, // 23
        0xc1, 0x14, 0x14, 0x14, 0x04, 0x04, // 24
        0xc1, 0x14, 0x14, 0x04, 0x04, 0x04, // 25
        0xc1, 0x05, 0x14, 0x01, 0x14, 0x04, // 26
        0x01, 0x05, 0x14, 0xc1, 0x14, 0x04, // 27
        0x04, 0xc1, 0x11, 0x14, 0x01, 0x14, // 28
        0xc1, 0x14, 0x01, 0x14, 0x04, 0x04, // 29
        0x04, 0xc1, 0x11, 0x14, 0x04, 0x04, // 30
        0xc1, 0x14, 0x04, 0x04, 0x04, 0x04, // 31
        0xc4, 0x04, 0x04, 0x04, 0x04, 0x04, // 32
    ]

    /// The pitch a coarse ratio adds, Q24: an octave down for 0, then the
    /// logarithm of 1…31.
    let coarse: [Int32] = [
        -16777216, 0, 16777216, 26591258, 33554432, 38955489, 43368474, 47099600,
        50331648, 53182516, 55732705, 58039632, 60145690, 62083076, 63876816,
        65546747, 67108864, 68576247, 69959732, 71268397, 72509921, 73690858,
        74816848, 75892776, 76922906, 77910978, 78860292, 79773775, 80654032,
        81503396, 82323963, 83117622,
    ]

    /// How loud a key's velocity is, in pairs of MIDI velocities.
    let velocity: [UInt8] = [
        0, 70, 86, 97, 106, 114, 121, 126, 132, 138, 142, 148, 152, 156, 160, 163,
        166, 170, 173, 174, 178, 181, 184, 186, 189, 190, 194, 196, 198, 200, 202,
        205, 206, 209, 211, 214, 216, 218, 220, 222, 224, 225, 227, 229, 230, 232,
        233, 235, 237, 238, 240, 241, 242, 243, 244, 246, 246, 248, 249, 250, 251,
        252, 253, 254,
    ]

    /// The exponential level scaling curve, by groups of three keys from
    /// the break point.
    let exponentialScaling: [UInt8] = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 14, 16, 19, 23, 27, 33, 39, 47, 56, 66,
        80, 94, 110, 126, 142, 158, 174, 190, 206, 222, 238, 250,
    ]

    let pitchModulationSensitivity: [Int32] = [0, 10, 20, 33, 55, 92, 153, 255]
    let amplitudeModulationSensitivity: [Int32] = [0, 4342338, 7171437, 16777216]

    /// Output levels 0…19, where the DX7's scale is not a straight line.
    let lowLevels: [Int32] = [
        0, 5, 9, 13, 17, 20, 23, 25, 27, 29, 31, 33, 35, 37, 39, 41, 42, 43, 45, 46,
    ]

    /// How long an envelope waits where a stage has nowhere to go, in
    /// samples at 44.1 kHz, by rate: measured from the instrument.
    let waits: [Int32] = [
        1764000, 1764000, 1411200, 1411200, 1190700, 1014300, 992250,
        882000, 705600, 705600, 584325, 507150, 502740, 441000, 418950,
        352800, 308700, 286650, 253575, 220500, 220500, 176400, 145530,
        145530, 125685, 110250, 110250, 88200, 88200, 74970, 61740,
        61740, 55125, 48510, 44100, 37485, 31311, 30870, 27562, 27562,
        22050, 18522, 17640, 15435, 14112, 13230, 11025, 9261, 9261, 7717,
        6615, 6615, 5512, 5512, 4410, 3969, 3969, 3439, 2866, 2690, 2249,
        1984, 1896, 1808, 1411, 1367, 1234, 1146, 926, 837, 837, 705,
        573, 573, 529, 441, 441,
    ]

    let pitchEnvelopeRates: [UInt8] = [
        1, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12,
        12, 13, 13, 14, 14, 15, 16, 16, 17, 18, 18, 19, 20, 21, 22, 23, 24,
        25, 26, 27, 28, 30, 31, 33, 34, 36, 37, 38, 39, 41, 42, 44, 46, 47,
        49, 51, 53, 54, 56, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76, 79, 82,
        85, 88, 91, 94, 98, 102, 106, 110, 115, 120, 125, 130, 135, 141, 147,
        153, 159, 165, 171, 178, 185, 193, 202, 211, 232, 243, 254, 255,
    ]

    let pitchEnvelopeLevels: [Int8] = [
        -128, -116, -104, -95, -85, -76, -68, -61, -56, -52, -49, -46, -43,
        -41, -39, -37, -35, -33, -32, -31, -30, -29, -28, -27, -26, -25, -24,
        -23, -22, -21, -20, -19, -18, -17, -16, -15, -14, -13, -12, -11, -10,
        -9, -8, -7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
        11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27,
        28, 29, 30, 31, 32, 33, 34, 35, 38, 40, 43, 46, 49, 53, 58, 65, 73,
        82, 92, 103, 115, 127,
    ]

    /// The LFO's cycles a second, by speed.
    let lfoSpeeds: [Double] = [
        0.062541, 0.125031, 0.312393, 0.437120, 0.624610,
        0.750694, 0.936330, 1.125302, 1.249609, 1.436782,
        1.560915, 1.752081, 1.875117, 2.062494, 2.247191,
        2.374451, 2.560492, 2.686728, 2.873976, 2.998950,
        3.188013, 3.369840, 3.500175, 3.682224, 3.812065,
        4.000800, 4.186202, 4.310716, 4.501260, 4.623209,
        4.814636, 4.930480, 5.121901, 5.315191, 5.434783,
        5.617346, 5.750431, 5.946717, 6.062811, 6.248438,
        6.431695, 6.564264, 6.749460, 6.868132, 7.052186,
        7.250580, 7.375719, 7.556294, 7.687577, 7.877738,
        7.993605, 8.181967, 8.372405, 8.504848, 8.685079,
        8.810573, 8.986341, 9.122423, 9.300595, 9.500285,
        9.607994, 9.798158, 9.950249, 10.117361, 11.251125,
        11.384335, 12.562814, 13.676149, 13.904338, 15.092062,
        16.366612, 16.638935, 17.869907, 19.193858, 19.425019,
        20.833333, 21.034918, 22.502250, 24.003841, 24.260068,
        25.746653, 27.173913, 27.578599, 29.052876, 30.693677,
        31.191516, 32.658393, 34.317090, 34.674064, 36.416606,
        38.197097, 38.550501, 40.387722, 40.749796, 42.625746,
        44.326241, 44.883303, 46.772685, 48.590865, 49.261084,
    ]
}
