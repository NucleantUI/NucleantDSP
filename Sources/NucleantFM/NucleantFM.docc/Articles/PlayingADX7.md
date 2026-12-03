# Playing a DX7

A note, a chord, a patch of your own, a `.syx` file, and what a player moves while it sounds.

## Overview

@Image(source: "synth-fm", alt: "The demo synth on its FM Operators page: one of the DX7's six operators, with knobs for its level, its pitch and its envelope's four rates and levels.")

Add the product to your target, beside NucleantAudio to play it:

```swift
.product(name: "NucleantFM", package: "NucleantDSP"),
```

## A note

```swift
import NucleantAudio
import NucleantFM

let player = try AudioPlayer(DX7(.bell), channels: 2)
try player.start()

player.withProcessor { $0.open(note: 69, velocity: 100) }
// …
player.withProcessor { $0.close() }
```

``DX7/open(note:velocity:)`` takes a MIDI note, 60 for middle C, and how
hard the key is played, 1 to 127. ``DX7/close()`` lets the key go: the
patch's envelopes fall to their last level. ``DX7/isActive`` is true from
`open` until that release has run out, and ``DX7/reset()`` cuts the note
off.

``DX7/open(frequency:velocity:)`` starts a note at a frequency in hertz
instead, for any tuning. The nearest key is used where the patch scales by
key.

A voice needs no `Envelope` after it: a DX7's operators each have their
own. One operator at full level peaks near 1/8, so several voices can be
added together; ``DX7/amplitude`` scales that.

## A chord

A voice is one note. For more, keep several and give each new note to one
that is free:

```swift
struct Piano: AudioProcessor {
    var voices = Mixer((0..<8).map { _ in DX7(.electricPiano) })

    mutating func press(_ note: Int, velocity: Int) {
        let free = voices.inputs.firstIndex { !$0.source.isActive } ?? 0
        voices.inputs[free].source.open(note: note, velocity: velocity)
    }

    mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        voices.process(into: &buffer, channels: channels, sampleRate: sampleRate)
    }
}
```

A voice also has to remember its note, for the key to let go of the right
one, and when every voice is busy one has to be taken: the demo synth's
`Engine.swift` does both. A voice that is not playing costs next to
nothing.

## How a DX7 makes its sound

Each of the six operators is a sine with an envelope. An operator that is
heard is a carrier. One that is not heard, but fed into another operator's
phase, is a modulator: the louder it is, the more harmonics the operator it
feeds gets, and since it has its own envelope the tone changes over the
note. The algorithm says which operators are carriers and which modulate
which; ``DX7Patch/isCarrier(operator:)`` tells you.

- ``DX7Patch/algorithm`` 1 to 32, as drawn on a DX7's panel. In 32 all six
  are carriers, an organ's drawbars. In 5 there are three pairs, each a
  carrier with its modulator. In 1 and 2 there are two stacks.
- ``DX7Operator/outputLevel`` 0 to 99: a carrier's loudness, a modulator's
  brightness.
- ``DX7Operator/coarse`` and ``DX7Operator/fine``: the operator's pitch as
  a multiple of the note's. Whole multiples sound like one pitched tone;
  others give bells and metal.
- ``DX7Operator/envelope``: four rates and four levels, 0 to 99. A note
  moves to level 1 at rate 1, to level 2 at rate 2, to level 3 at rate 3
  and stays there while the key is held, then to level 4 at rate 4.
- ``DX7Patch/feedback`` 0 to 7: one operator of each algorithm modulates
  itself, which turns its sine toward a sawtooth.

A patch is built the same way it is changed:

```swift
var patch = DX7Patch()              // the init voice: operator 1 alone
patch.name = "PLUCK"
patch.algorithm = 5
patch.op1.envelope = DX7Envelope(rates: 99, 45, 30, 60, levels: 99, 80, 0, 0)
patch.op2 = DX7Operator(
    outputLevel: 78, coarse: 3,
    envelope: DX7Envelope(rates: 99, 55, 35, 60, levels: 99, 40, 0, 0),
    velocitySensitivity: 5
)
voice.patch = patch
```

Values are the DX7's own, the ones on a patch sheet. One outside its range
is played as the nearest inside.

## Changing it while it plays

Every parameter of the patch is the voice's own:

```swift
voice.feedback = 7
voice.op2.outputLevel = 60
voice.lfo.speed = 40
```

A change is heard from the next block of 64 samples on, and the note does
not start again. Only the envelope of an operator whose own level or
envelope changed is moved: it makes for its third level from wherever it
is. `voice.patch = other` swaps the whole sound.

## Patches from a .syx file

DX7 voices are passed around as system exclusive files: one voice, 163
bytes, or more often a bank of 32, 4,104 bytes.

```swift
let bytes = try Data(contentsOf: url)
if let bank = DX7Bank(sysex: bytes) {
    voice.patch = bank[0]
} else if let patch = DX7Patch(sysex: bytes) {
    voice.patch = patch
}
```

Both check the message's checksum, as a DX7 does. Many files in circulation
have a wrong one; pass `verifyingChecksum: false` to read them anyway.
``DX7Bank/sysex`` and ``DX7Patch/sysex`` write the same messages, and a
patch is `Codable` if you would rather keep it as JSON.

NucleantFM comes with no DX7 factory voices, which are Yamaha's. Its own
are in ``DX7Patch/library``: ``DX7Patch/electricPiano``, ``DX7Patch/bass``,
``DX7Patch/bell``, ``DX7Patch/brass``, ``DX7Patch/organ`` and
``DX7Patch/pad``.

## What a player moves

``DX7/pitchBend`` is in semitones, and ``DX7/tune`` in cents.

The modulation wheel, the foot and breath controllers and the keys'
pressure are a ``DX7ModulationSource`` each. One does nothing until it has
a range and something to move:

```swift
voice.modulationWheel.range = 60
voice.modulationWheel.destinations = [.pitch]     // vibrato from the LFO
voice.modulationWheel.value = 0.5

voice.aftertouch = DX7ModulationSource(range: 99, destinations: [.envelopeBias])
```

``DX7/portamento`` glides into each note from the one the voice played
before, smoothly or in semitones.

## Rates and blocks

A voice plays at whatever rate it is asked for, and in buffers of any
length. Inside, the envelopes, the LFO and the pitch move once every 64
samples and the operators every sample, as in the engine it is rewritten
from. Each voice has its own LFO, where a DX7 has one for all its notes;
voices made together and all processed every buffer keep theirs in step.
