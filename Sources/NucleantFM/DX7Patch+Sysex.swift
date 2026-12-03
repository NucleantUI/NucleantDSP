//
//  DX7Patch+Sysex.swift
//  NucleantFM
//
//  The DX7's own system exclusive messages, which is how its voices are
//  passed around as `.syx` files. A bank's packed voices are unpacked as
//  msfa's patch.cc does it (Copyright 2013 Google Inc.; Apache License
//  2.0, see Licenses/msfa.txt), rewritten in Swift, and packed the other
//  way round.
//

extension DX7Patch {
    /// A voice from the DX7's message for one voice: 163 bytes, the 155
    /// parameters between a header and a checksum. Nil if `sysex` is not
    /// that message, or its checksum is wrong and `verifyingChecksum` is
    /// left on. Every operator is on, which the message does not say.
    public init?(sysex: some Collection<UInt8>, verifyingChecksum: Bool = true) {
        let bytes = Array(sysex)
        guard bytes.count == 163, bytes[0] == 0xf0, bytes[1] == 0x43, bytes[2] & 0xf0 == 0,
              bytes[3] == 0x00, bytes[4] == 0x01, bytes[5] == 0x1b, bytes[162] == 0xf7
        else { return nil }
        let data = bytes[6..<161]
        if verifyingChecksum, bytes[161] != DX7Patch.checksum(data) { return nil }
        self.init(parameters: data.map { $0 & 0x7f })
    }

    /// The voice as the DX7's message for one voice, on MIDI channel 1:
    /// what a `.syx` file of a single voice holds.
    public var sysex: [UInt8] {
        let data = parameters
        return [0xf0, 0x43, 0x00, 0x00, 0x01, 0x1b] + data + [DX7Patch.checksum(data), 0xf7]
    }

    /// What the DX7 closes a message's data with: the seven bits that
    /// bring the data's sum to 0.
    static func checksum(_ data: some Sequence<UInt8>) -> UInt8 {
        let sum = data.reduce(0) { ($0 + Int($1 & 0x7f)) & 0x7f }
        return UInt8((128 - sum) & 0x7f)
    }

    /// How long a voice is in a bank, where the small values share bytes.
    static let packedCount = 128

    /// A voice from the 128 bytes it takes in a bank.
    init?(packed: some Collection<UInt8>) {
        guard packed.count >= DX7Patch.packedCount else { return nil }
        let bulk = packed.prefix(DX7Patch.packedCount).map { $0 & 0x7f }
        var parameters = [UInt8](repeating: 0, count: DX7Patch.parameterCount)
        for index in 0..<6 {
            let from = index * 17
            let to = index * 21
            // The envelope, the break point and the two depths, as they are.
            parameters.replaceSubrange(to..<to + 11, with: bulk[from..<from + 11])
            parameters[to + 11] = bulk[from + 11] & 3
            parameters[to + 12] = (bulk[from + 11] >> 2) & 3
            parameters[to + 13] = bulk[from + 12] & 7
            parameters[to + 20] = bulk[from + 12] >> 3
            parameters[to + 14] = bulk[from + 13] & 3
            parameters[to + 15] = bulk[from + 13] >> 2
            parameters[to + 16] = bulk[from + 14]
            parameters[to + 17] = bulk[from + 15] & 1
            parameters[to + 18] = bulk[from + 15] >> 1
            parameters[to + 19] = bulk[from + 16]
        }
        // The pitch envelope and the algorithm.
        parameters.replaceSubrange(126..<135, with: bulk[102..<111])
        parameters[135] = bulk[111] & 7
        parameters[136] = bulk[111] >> 3
        // The LFO's speed, delay and depths.
        parameters.replaceSubrange(137..<141, with: bulk[112..<116])
        parameters[141] = bulk[116] & 1
        parameters[142] = (bulk[116] >> 1) & 7
        parameters[143] = bulk[116] >> 4
        // The transpose and the name.
        parameters.replaceSubrange(144..<155, with: bulk[117..<128])
        self.init(parameters: parameters)
    }

    /// The voice as the 128 bytes it takes in a bank.
    var packed: [UInt8] {
        let parameters = self.parameters
        var bulk = [UInt8](repeating: 0, count: DX7Patch.packedCount)
        for index in 0..<6 {
            let from = index * 21
            let to = index * 17
            bulk.replaceSubrange(to..<to + 11, with: parameters[from..<from + 11])
            bulk[to + 11] = parameters[from + 11] | parameters[from + 12] << 2
            bulk[to + 12] = parameters[from + 13] | parameters[from + 20] << 3
            bulk[to + 13] = parameters[from + 14] | parameters[from + 15] << 2
            bulk[to + 14] = parameters[from + 16]
            bulk[to + 15] = parameters[from + 17] | parameters[from + 18] << 1
            bulk[to + 16] = parameters[from + 19]
        }
        bulk.replaceSubrange(102..<111, with: parameters[126..<135])
        bulk[111] = parameters[135] | parameters[136] << 3
        bulk.replaceSubrange(112..<116, with: parameters[137..<141])
        bulk[116] = parameters[141] | parameters[142] << 1 | parameters[143] << 4
        bulk.replaceSubrange(117..<128, with: parameters[144..<155])
        return bulk
    }
}

/// A DX7's 32 voices, as its message for all of them holds them: what a
/// `.syx` bank file is.
///
///     if let bank = DX7Bank(sysex: try Data(contentsOf: file)) {
///         voice.patch = bank[3]
///     }
public struct DX7Bank: Sendable, Equatable, Codable {
    /// The voices, in the bank's order. A bank written out has 32: more
    /// are left out, and init voices fill what is missing.
    public var patches: [DX7Patch]

    /// A bank of `patches`, or of 32 init voices.
    public init(_ patches: [DX7Patch] = [DX7Patch](repeating: DX7Patch(), count: 32)) {
        self.patches = patches
    }

    /// A bank from the DX7's message for 32 voices: 4,104 bytes, 128 a
    /// voice between a header and a checksum. Nil if `sysex` is not that
    /// message, or its checksum is wrong and `verifyingChecksum` is left
    /// on. Banks with a wrong checksum are common; a DX7 refuses them.
    public init?(sysex: some Collection<UInt8>, verifyingChecksum: Bool = true) {
        let bytes = Array(sysex)
        guard bytes.count == 4_104, bytes[0] == 0xf0, bytes[1] == 0x43, bytes[2] & 0xf0 == 0,
              bytes[3] == 0x09, bytes[4] == 0x20, bytes[5] == 0x00, bytes[4_103] == 0xf7
        else { return nil }
        let data = bytes[6..<4_102]
        if verifyingChecksum, bytes[4_102] != DX7Patch.checksum(data) { return nil }
        var patches: [DX7Patch] = []
        for index in 0..<32 {
            let start = 6 + index * DX7Patch.packedCount
            guard let patch = DX7Patch(packed: bytes[start..<start + DX7Patch.packedCount]) else { return nil }
            patches.append(patch)
        }
        self.patches = patches
    }

    /// The bank as the DX7's message for 32 voices, on MIDI channel 1.
    public var sysex: [UInt8] {
        var data: [UInt8] = []
        data.reserveCapacity(32 * DX7Patch.packedCount)
        for index in 0..<32 {
            data += (index < patches.count ? patches[index] : DX7Patch()).packed
        }
        return [0xf0, 0x43, 0x00, 0x09, 0x20, 0x00] + data + [DX7Patch.checksum(data), 0xf7]
    }

    public subscript(index: Int) -> DX7Patch {
        get { patches[index] }
        set { patches[index] = newValue }
    }
}
