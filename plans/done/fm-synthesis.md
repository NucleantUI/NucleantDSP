# FM synthesis: a DX7 as an oscillator

A new target, `NucleantFM`, with one processor to start with: `DX7`, a whole
six-operator DX7 voice that sits wherever an `Oscillator` sits. It has every
parameter of a DX7 voice, plays DX7 patches, and is one note at a time:
polyphony is several of them, the way the demo synth already keeps voices.

```swift
import NucleantDSP
import NucleantFM

var voice = Chain {
    DX7(.electricPiano)
    LadderFilter(cutoff: 4_000)
    Gain(decibels: -6)
}

voice.processors.0.open(note: 60, velocity: 100)
voice.processors.0.close()

voice.processors.0.algorithm = 5
voice.processors.0.feedback = 6
voice.processors.0.op2.outputLevel = 82
```

## Where the code comes from, and the license

Dexed as a whole is GPL v3. That cannot go into this package: NucleantDSP is
MIT, and GPL code would make every app that uses it GPL.

The engine inside Dexed is not GPL. It is `msfa` (Google's "music synthesizer
for Android", by Raph Levien), and Dexed's README says it stays Apache 2.0.
Dexed's own improvements to it (envelope timing measured from a real DX7,
changing a patch while a note plays, portamento, the modulation sources) are
in that same folder under Apache 2.0 too. Apache 2.0 is fine inside an MIT
package: we keep the copyright lines, ship the license text, and say what we
changed.

So the rule for this work:

- Taken from: `source/msfa/` in Dexed, and Google's original for the two
  pieces Dexed moved elsewhere (unpacking a packed voice, `patch.cc`; turning
  the engine's integers into samples, `synth_unit.cc`). Every file there
  carries an Apache 2.0 header: Google Inc., Pascal Gauthier, Jean Pierre
  Cimalando.
- Not taken, because it is GPL: Dexed's "Mark I" and "OPL" engine variants
  (`source/engine/`), its filter, its sysex and cartridge code
  (`PluginData`), the plugin and the UI. Nothing is read out of those into
  our code.
- Not taken, no need: microtuning (`tuning.cc`, Surge's tuning library) and
  MTS-ESP. A note can be opened at any frequency instead, see below.
- No Yamaha data: the factory cartridges are Yamaha's. The package ships
  patches written for it, and loads `.syx` files people bring themselves.

Credits, done in the first step so they are never forgotten:

- `Licenses/msfa.txt`: what was taken from where, the copyright lines, and
  the full Apache 2.0 text. Same shape as `Licenses/DSPFilters.txt`.
- Each ported file names, at its top, the file it was rewritten from and
  that it was changed (turned into Swift, state moved off globals).
- README "Licenses" gets a line for it, and the FM section says the engine
  is msfa by way of Dexed, with links to both.
- "DX7" is Yamaha's name; the README says the type plays DX7 patches and is
  not Yamaha's.

## The target

- `NucleantFM`: a library product of the NucleantDSP package, its own
  target, depending only on `AudioProtocols`. `import NucleantFM` alone is
  enough to play it; with `NucleantDSP` it goes into `Chain`, `Mixer` and
  `then` like any processor.
- Tests in their own target, `NucleantFMTests`.
- Written in Swift, not wrapped C++. The engine is about 2,600 lines of
  integer math, and it needs taking apart anyway: it keeps the sample rate
  and its tables in globals (one rate for the whole process), and it pulls
  in the tuning libraries. In Swift the parameters are plain properties
  instead of 155 values pushed through a C API, and it builds wherever the
  rest does (Android, WebAssembly) with nothing extra.

## What `DX7` is

- An `AudioProcessor` that fills every channel with one voice, like
  `Oscillator`.
- `open(note:velocity:)` starts a note (MIDI note and velocity, which is
  what the DX7's key scaling and velocity curve are written in), `close()`
  releases it, `reset()` cuts it, `isActive` says whether it still sounds.
  The names `Envelope` already uses.
- `open(frequency:velocity:)` plays at exactly that pitch, with the nearest
  key used for the scaling. That is what replaces microtuning.
- `pitchBend`, in semitones, moves a playing note.
- `amplitude`: 1 is the engine's own level, where one carrier at full output
  peaks near 1/8, so several voices can be added without clipping.
- All of a voice's parameters, in the DX7's own ranges, the numbers every
  patch sheet uses:
  - `algorithm` 1…32, `feedback` 0…7, `oscillatorKeySync`, `transpose`,
    `name`
  - `op1` … `op6`, each: the envelope's four rates and four levels (0…99),
    `outputLevel`, ratio or fixed frequency, `coarse`, `fine`, `detune`,
    keyboard level scaling (break point, both depths, both curves),
    `rateScaling`, `velocitySensitivity`, `amplitudeModulationSensitivity`,
    and `isOn`
  - `pitchEnvelope`: four rates, four levels
  - `lfo`: `speed`, `delay`, `pitchDepth`, `amplitudeDepth`, `keySync`,
    `waveform`; and the voice's `pitchModulationSensitivity`
- The parameters live in a `DX7Patch` value: `DX7(patch)`, `voice.patch =
  bank[3]`, and `voice.feedback` reads and writes through to it. A patch is
  plain data: `Sendable`, `Equatable`, `Codable`.
- A parameter changed while a note sounds takes effect at the next block of
  64 samples, without restarting the note.

How it runs:

- Blocks of 64 samples, as the original: envelopes, LFO and pitch move once
  a block, operators run every sample. A buffer of any length works; what
  is left of a block carries over to the next call.
- Any sample rate. What depends on the rate is worked out for the rate
  `process` is given, per voice, and again if it changes.
- Nothing allocated while playing. The sine and exponent tables are made
  once, when the first `DX7` is made.
- Fixed point as the original, in `Int32` and `Int64` by name, never `Int`:
  WebAssembly's `Int` is 32 bits, and the docs build compiles the demo for
  it.
- Each voice has its own LFO. A real DX7 has one for all sixteen notes; ours
  stay in step with each other as long as the voices are made together and
  all processed every buffer.

## Steps

Each ends built, tested, committed and pushed.

1. **Target and credits.** `NucleantFM` and `NucleantFMTests` in
   `Package.swift`, the product, `Licenses/msfa.txt`, the README license
   line.
2. **The patch.** `DX7Patch` with every parameter above, the init voice as
   its default, values held to their ranges.
3. **A note that sounds.** The tables, the operator (plain, modulated, with
   feedback), the 32 algorithms, the amplitude envelope with the DX7's
   measured timings, and what a key does to a note: frequency from ratio or
   fixed, coarse, fine and detune, level scaling, rate scaling, velocity.
   `DX7` with `open`, `close`, `reset`, `isActive`, at any rate and buffer
   length.
4. **Reference check.** The original C++ built once, outside the repo, and
   made to render a handful of our own patches; the renders kept as test
   fixtures, and the Swift engine compared with them sample for sample. The
   engine is integer math, so they should match exactly where no floating
   point is involved.
5. **Movement.** The pitch envelope, the LFO with its delay, pitch and
   amplitude modulation, oscillator key sync, transpose, operators switched
   off, `pitchBend`.
6. **Changing while it plays.** Every parameter live, picked up at the next
   block.
7. **Sysex.** Read and write a single voice (155 parameters) and a
   32-voice bank (4,104 bytes, 128 a voice), checksum checked. Written from
   the format itself and msfa's unpacker, not from Dexed's.
8. **Patches of our own.** A small set written for the package: an electric
   piano, a bass, a bell, brass, an organ, a pad.
9. **The rest of the keyboard.** Modulation wheel, aftertouch, breath and
   foot, each with its range and what it moves (pitch, amplitude, envelope
   bias); portamento and glissando; master tune.
10. **Demo.** FM pages in the demo synth: the voice's sources gain a
    `DX7` next to the three oscillators, with a patch picker, algorithm and
    feedback, and the operators one at a time (six rows of twelve knobs do
    not fit the window). The web build keeps working.
11. **Docs.** README section, a DocC article, `NucleantFM`'s symbols on the
    docs site.

## Tests

- Against the reference renders (step 4).
- Pitch: A4 at ratio 1 is 440 Hz, at 44.1, 48 and 96 kHz; an envelope takes
  the same time at each.
- A render in odd buffer lengths equals the same render in one go.
- Silent before a note, `isActive` false once the release has run out.
- A copy of a voice carries on by itself, the original untouched.
- Sysex: a voice and a bank read back as written; a bad checksum is
  refused.
- Inside `Chain` and `Mixer`.

## Not in this plan

- Dexed's Mark I and OPL engine variants (GPL). The "modern" msfa engine is
  the one ported.
- The sixteen-voice instrument with its own note stealing, mono mode and
  legato: that is the host's job here, as in the demo.
- MPE, MTS-ESP, scale files.
