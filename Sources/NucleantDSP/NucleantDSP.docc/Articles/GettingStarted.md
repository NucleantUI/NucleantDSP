# Getting started

Add NucleantDSP, play a processor, chain and mix several, and change them while they play.

## Add the package

NucleantDSP makes the sound; NucleantAudio plays it. Depend on both:

```swift
dependencies: [
    .package(url: "https://github.com/NucleantUI/NucleantDSP.git", .upToNextMinor(from: "0.0.0")),
    .package(url: "https://github.com/NucleantUI/NucleantAudio.git", .upToNextMinor(from: "0.0.0")),
],
targets: [
    .executableTarget(
        name: "MyApp",
        dependencies: [
            .product(name: "NucleantDSP", package: "NucleantDSP"),
            .product(name: "NucleantAudio", package: "NucleantAudio"),
        ]
    ),
]
```

## Play a processor

An `AudioPlayer` runs one `AudioProcessor`, asking it for a buffer of
samples at a time on the audio thread. An ``Oscillator`` fills the buffer
with a tone:

```swift
import NucleantAudio
import NucleantDSP

let player = try AudioPlayer(Oscillator(.sine, frequency: 440, amplitude: 0.2), channels: 2)
try player.start()
```

In a browser the page stays silent until it is clicked or a key is pressed;
the player starts then on its own.

## Chain processors

``Then`` runs one processor after another on the same buffer, and
`then(_:)` builds it. The first fills the buffer, and each one after it
changes what is there:

```swift
let voice = Oscillator(.sawtooth, frequency: 110, amplitude: 0.3)
    .then(StateVariableFilter(.lowPass, cutoff: 600, resonance: 1))
    .then(SoftSaturation(drive: 4))
    .then(Delay(time: 0.3, feedback: 0.4, mix: 0.3))
```

Every processor in the chain stays reachable by its place in it:
`voice.first.first.second` is the filter above.

``Chain`` is the same chain written as a block, one processor a line:

```swift
let voice = Chain {
    Oscillator(.sawtooth, frequency: 110, amplitude: 0.3)
    StateVariableFilter(.lowPass, cutoff: 600, resonance: 1)
    SoftSaturation(drive: 4)
    Delay(time: 0.3, feedback: 0.4, mix: 0.3)
}
```

It plays the same. Each processor is kept as the type it is, and reached
by its number in the block, counted from 0: `voice.processors.1` is the
filter.

## Mix processors

``Mixer`` plays several processors side by side. Each is handed the buffer
as it came, and what they leave is added together, each at its own level:
oscillators are mixed, and filters or effects run in parallel on the same
sound.

Written as a block, each can be of its own kind:

```swift
let oscillators = Mixer(levels: [0.3, 0.3, 0.2]) {
    Oscillator(.sawtooth, frequency: 110)
    PulseOscillator(frequency: 110.64, width: 0.3)  // 10 cents up
    Supersaw(frequency: 55)                         // an octave down
}
```

Each is reached by its number in the block: `oscillators.inputs.1.source`
is the pulse, and `oscillators.inputs.2.level` how loud the supersaw is.

From an array they are all of one kind, and there can be any number of
them:

```swift
let oscillators = Mixer([
    Oscillator(.sawtooth, frequency: 110),
    Oscillator(.sawtooth, frequency: 110.64),  // 10 cents up
    Oscillator(.square, frequency: 55),        // an octave down
], levels: [0.3, 0.3, 0.2])
```

These are reached by index: `oscillators.inputs[2].level`.

A change of level, such as `oscillators.inputs.2.level = 0.4`, is spread
over the next buffer, so it does not click.

## Put blocks in blocks

A ``Mixer`` or a ``Chain`` is a processor like any other, so one goes in
another's block, or after a `then(_:)`:

```swift
let voice = Chain {
    Mixer(levels: [0.3, 0.2]) {
        Oscillator(.sawtooth, frequency: 110)
        Supersaw(frequency: 55)
    }
    LadderFilter(cutoff: 800, resonance: 0.5)
    Envelope(attack: 0.01, decay: 0.3, sustain: 0.6, release: 0.5)
}
```

`voice.processors.0.inputs.1.source` is the supersaw, and
`voice.processors.1.cutoff` the filter's cutoff.

## Use if and ForEach in a block

A line of a block can be an `if`, an `if`-`else` or a ``ForEach``, with a
block of its own. The block is run once, when the ``Chain`` or ``Mixer`` is
made: an `if` says whether its processors are there at all, and a `ForEach`
how many there are, one for every element of its data.

```swift
var voice = Chain {
    Mixer(levels: [0.3, 0.2, 0.1]) {
        Oscillator(.sawtooth, frequency: 110)
        if hasSub {
            Oscillator(.square, frequency: 55)
        }
        ForEach([2, 3, 4]) { ratio in
            Oscillator(.sine, frequency: 110 * ratio)
        }
    }
    ForEach([200, 800, 3_200]) { frequency in
        Biquad(.peak(decibels: 3), frequency: frequency)
    }
    if isWarm {
        SoftSaturation(drive: 4)
    } else {
        CubicClipper(drive: 2)
    }
}
```

A ``Chain`` runs an `if`'s processors when they are there, and every one
of a `ForEach`'s, in order. A ``Mixer`` mixes them all in, and an `if` that
is not there adds nothing. A level in `levels` is a line's: the three sines
above all start at 0.1.

Each line keeps its number in the block, and is reached by it:

- An `if` is an optional: `voice.processors.0.inputs.1?.level = 0.3`.
- A `ForEach` is an array: `voice.processors.1[0].frequency = 250`, and
  `voice.processors.0.inputs.2[1].level` for the second sine.
- An `if`-`else` is a ``ConditionalProcessors``, whose `first` is the
  `if`'s side and `second` the `else`'s; the side not taken is nil:
  `voice.processors.2.first?.drive = 8`.
- A block of several lines inside one is a tuple, as everywhere:
  `processors.1[0].1` is the second line of a `ForEach`'s first element.

A `for` loop in a block does what a `ForEach` does.

## Oversample what adds harmonics

A waveshaper, or a filter that saturates, adds harmonics above what the
output can hold, and they fold back as tones of their own. ``Oversampled``
runs a processor at a multiple of the output's rate and filters them away
on the way back down:

```swift
let voice = Oscillator(.sawtooth, frequency: 220, amplitude: 0.3)
    .then(Wavefolder(level: 0.7).oversampled(4))
```

The processor stays reachable as `processor`: `voice.second.processor.level`.

## Change it while it plays

`withProcessor` hands you the player's processor between two buffers, so a
change never lands halfway through one:

```swift
player.withProcessor { voice in
    voice.first.first.second.cutoff = 1_200
}
```

An ``Envelope`` shapes a note: `open()` starts it, `close()` lets it go.

```swift
let player = try AudioPlayer(
    Oscillator(.square, frequency: 220, amplitude: 0.2)
        .then(Envelope(attack: 0.01, decay: 0.2, sustain: 0.5, release: 0.4)),
    channels: 2
)
try player.start()
player.withProcessor { $0.second.open() }   // key down
player.withProcessor { $0.second.close() }  // key up
```

## Write your own

A processor is any `Sendable` type with one method. It is handed the
buffer, interleaved, as a `MutableSpan<Float>`:

```swift
struct Tremolo: AudioProcessor {
    var rate = 5.0
    var depth: Float = 0.5
    private var phase = 0.0

    mutating func process(into buffer: inout MutableSpan<Float>, channels: Int, sampleRate: Double) {
        for frame in 0..<(buffer.count / channels) {
            let level = 1 - depth * Float(0.5 + 0.5 * sin(2 * .pi * phase))
            for channel in 0..<channels { buffer[frame * channels + channel] *= level }
            phase = (phase + rate / sampleRate).truncatingRemainder(dividingBy: 1)
        }
    }
}
```

It chains with the rest: `Oscillator(frequency: 220).then(Tremolo())`.

A processor is a value, and the ones built on C state copy it before a
change while another copy shares it. So a copy of a processor carries on
from the same state, on its own.
