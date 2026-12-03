# Reference renders

Each `.fmref` file is a case and what the original engine played for it:
msfa as kept in Dexed (https://github.com/asb2m10/dexed, `source/msfa`, at
commit c314161a), built by itself from its C++ with standard tuning.
`ReferenceTests` plays the same case through `DX7` and expects every block
to be the same, sample for sample.

The patches in them were written for these tests, some of them at random.

All values are little-endian:

    "FMR1"
    u32  sample rate
    u32  number of blocks (64 samples each)
    u32  number of events
    events, 8 bytes each, in order:
        u32  the block it happens before
        u8   0 key down (a: MIDI note, b: velocity) · 1 key up ·
             2 patch (a: its index) · 3 pitch bend (a | b << 7, 14 bits
             around 8192, two semitones either way)
        u8   a
        u8   b
        u8   unused
    u32  number of patches
    patches, 156 bytes each: the DX7's 155 voice parameters, then a bit
        for each operator that is on, operator 6 the lowest
    u32  for every block, FNV-1a over its 64 samples (the engine's 32-bit
         integers, low byte first)

In a block, a patch change comes first, then the key going down, then the
key going up.

## The bank

`bank.syx` is a DX7 bank of 32 voices made at random, and `bank.voices`
those voices as msfa's own `UnpackPatch` (Google's
https://github.com/google/music-synthesizer-for-android, `patch.cc`)
unpacks them: 155 parameters each, one after the other. `SysexTests` reads
the bank and expects the same.
