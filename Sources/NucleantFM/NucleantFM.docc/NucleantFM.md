# ``NucleantFM``

FM synthesis in Swift: a DX7 voice that goes wherever an oscillator goes, plays DX7 patches, and has every one of their parameters as a property.

@Metadata {
    @CallToAction(url: "/NucleantDSP/synth/", purpose: link, label: "Play it in your browser")
    @PageImage(purpose: card, source: "synth-fm", alt: "The demo synth on its FM Operators page: one of the DX7's six operators, with knobs for its level, its pitch and its envelope's four rates and levels.")
}

## Overview

``DX7`` is one voice of a DX7: six sine operators that modulate each other,
wired by one of 32 algorithms, each with its own envelope. It is an
`AudioProcessor`, the protocol from NucleantAudio's AudioProtocols, so
NucleantAudio's `AudioPlayer` plays it on macOS, iOS, Linux, Android and in
the browser, alone or with NucleantDSP's processors around it.

```swift
import NucleantAudio
import NucleantDSP
import NucleantFM

var voice = Chain {
    DX7(.electricPiano)
    Reverb(roomSize: 0.6, mix: 0.2)
}
voice.processors.0.open(note: 60, velocity: 100)

let player = try AudioPlayer(voice, channels: 2)
try player.start()
```

A voice plays one note at a time, as an oscillator does. `open` starts it,
`close` releases it, and the patch's own envelopes do the rest. Several
voices make a polyphonic instrument: see <doc:PlayingADX7>.

The sound is a ``DX7Patch``, plain data in the DX7's own numbers. The voice
has its parameters as its own, to read and to change while a note plays:

```swift
voice.processors.0.algorithm = 5
voice.processors.0.feedback = 6
voice.processors.0.op2.outputLevel = 82
```

Patches come from three places: the six in ``DX7Patch/library``, written
for NucleantFM; a `.syx` file of your own, read by ``DX7Bank`` or
``DX7Patch/init(sysex:verifyingChecksum:)``; or one you build, starting
from the init voice a new `DX7Patch()` is.

NucleantFM is written in Swift alone and depends only on AudioProtocols.
Its engine works in fixed point and makes nothing while it plays. On the
standard library's SIMD types, its operators run four samples at a time
and the six operators' envelopes move in one step.

### Where it comes from

The engine is rewritten in Swift from
[msfa](https://github.com/google/music-synthesizer-for-android), Google's
"music synthesizer for Android" by Raph Levien, as kept and improved in
[Dexed](https://github.com/asb2m10/dexed) by Pascal Gauthier, under the
Apache License 2.0. NucleantFM's tests play it against that engine and
expect the same samples. It plays DX7 patches and is not made or endorsed
by Yamaha, whose name DX7 is.

## Topics

### Essentials

- <doc:PlayingADX7>
- ``DX7``

### The sound

- ``DX7Patch``
- ``DX7Operator``
- ``DX7Envelope``
- ``DX7LevelScaling``
- ``DX7LFO``

### Sysex

- ``DX7Bank``

### While it plays

- ``DX7ModulationSource``
- ``DX7Portamento``
