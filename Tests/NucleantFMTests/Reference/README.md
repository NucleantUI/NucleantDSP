# Reference renders

Each `.fmref` file is a case and what the original engine played for it:
msfa as kept in Dexed (https://github.com/asb2m10/dexed, `source/msfa`, at
commit c314161a), built by itself from its C++ with standard tuning.
`ReferenceTests` plays the same case through `DX7` and expects every block
to be the same, sample for sample.

One line of the original was changed for these renders, as it is in
`DX7`: a note counts as playing while an operator that reaches the output
still has a level to play. The original also counts the modulators that
add to a bus, so in some algorithms a note that can no longer be heard
goes on being played.

The patches in them were written for these tests, some of them at random.

All values are little-endian:

    "FMR1"
    u32  sample rate
    u32  number of blocks (64 samples each)
    u32  number of events
    events, 8 bytes each, in order:
        u32  the block it happens before
        u8   what happens, see below
        u8   a
        u8   b
        u8   c
    u32  number of patches
    patches, 156 bytes each: the DX7's 155 voice parameters, then a bit
        for each operator that is on, operator 6 the lowest
    u32  for every block, FNV-1a over its 64 samples (the engine's 32-bit
         integers, low byte first)

What happens:

    0   key down. a: MIDI note, b: velocity
    1   key up
    2   patch. a: its index
    3   pitch bend. a | b << 7: 14 bits around 8192, two semitones
        either way
    4   modulation wheel. a: 0…127
    5   aftertouch. a: 0…127
    6   breath controller. a: 0…127
    7   foot controller. a: 0…127
    8   what a source does. a: 0 wheel, 1 foot, 2 breath, 3 aftertouch;
        b: its range, 0…99; c: bit 0 pitch, bit 1 amplitude, bit 2
        envelope bias
    9   portamento. a: on or off; b: its time, 0…127; c: glissando
    10  tuning. a, b, c: 24 bits, signed, high byte first, of an octave
        in 2²⁴

In a block, the patch and the controls change first, then the key goes
down, then the key goes up.

## The bank

`bank.syx` is a DX7 bank of 32 voices made at random, and `bank.voices`
those voices as msfa's own `UnpackPatch` (Google's
https://github.com/google/music-synthesizer-for-android, `patch.cc`)
unpacks them: 155 parameters each, one after the other. `SysexTests` reads
the bank and expects the same.
