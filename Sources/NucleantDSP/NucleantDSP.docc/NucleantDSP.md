# ``NucleantDSP``

Audio processors in Swift, C and Vult: oscillators, an envelope, filters and equalizers, waveshapers, oversampling, a delay and a reverb, played on every platform through NucleantAudio.

@Metadata {
    @CallToAction(url: "/NucleantDSP/synth/", purpose: link, label: "Play the synth in your browser")
    @PageImage(purpose: card, source: "synth", alt: "The demo synth: three oscillators beside a scope, then glowing knobs for the filter, its envelope, the amp envelope, drive, delay and reverb, and a two-octave keyboard.")
}

## Overview

@Image(source: "synth", alt: "The demo synth: three oscillators beside a scope, then glowing knobs for the filter, its envelope, the amp envelope, drive, delay and reverb, and a two-octave keyboard.")

Every processor here is an `AudioProcessor`, the protocol from NucleantAudio's
AudioProtocols that NucleantAudio's `AudioPlayer` runs on the audio thread of
macOS, iOS, Linux, Android and the browser. NucleantDSP depends on
AudioProtocols alone, never on a platform, so what you build from its
processors plays wherever NucleantAudio does.

```swift
import NucleantAudio
import NucleantDSP

var voice = Oscillator(.sawtooth, frequency: 110, amplitude: 0.3)
    .then(LadderFilter(cutoff: 800, resonance: 0.5))
    .then(Envelope(attack: 0.01, decay: 0.3, sustain: 0.6, release: 0.5))
    .then(Reverb(roomSize: 0.7, mix: 0.25))
voice.first.second.open()

let player = try AudioPlayer(voice, channels: 2)
try player.start()
```

A setup can also be written as a block, one processor a line, with
``Chain`` and ``Mixer``:

```swift
var voice = Chain {
    Mixer(levels: [0.3, 0.3, 0.2]) {
        Oscillator(.sawtooth, frequency: 110)
        PulseOscillator(frequency: 110.64)
        Supersaw(frequency: 55)
    }
    LadderFilter(cutoff: 800, resonance: 0.5)
    Envelope(attack: 0.01, decay: 0.3, sustain: 0.6, release: 0.5)
    Reverb(roomSize: 0.7, mix: 0.25)
}
voice.processors.2.open()
```

The processors are written three ways, and you use them all the same way:

- **Swift**: ``Oscillator``, ``PulseOscillator``, ``Supersaw``, ``Envelope``,
  ``Gain``, ``Biquad``, the designed filters (``Butterworth``,
  ``ChebyshevI``, ``ChebyshevII``, ``Elliptic``, ``Bessel``, ``Legendre``),
  ``MoogLadder``, ``ThreePoleLowPass``, ``FormantFilter``, ``LinkwitzRiley``,
  ``DCBlocker``, ``ThreeBandEqualizer``, ``TiltEqualizer``, ``Oversampled``,
  ``Mixer``, ``Then`` and ``Chain``. ``Gain``, ``Biquad`` and the designed filters work
  on four samples or channels at a time as one vector. See
  <doc:FilterDesigns> for the filters and where each comes from.
- **C**: ``Delay`` and ``Reverb``, a Freeverb.
- **Vult**: ``StateVariableFilter``, ``LadderFilter``, ``SoftSaturation``,
  ``CubicClipper``, ``Wavefolder`` and ``Bitcrusher``. They are Vult's own
  example processors, compiled to C++ and called through a C API. See
  <doc:VultProcessors>.

The <doc:SynthDemo> puts every one of them in a polyphonic synth that runs in
your browser.

The same package has a second library,
[NucleantFM](/NucleantDSP/documentation/nucleantfm/): `DX7`, a six-operator
FM voice that plays DX7 patches and goes wherever an ``Oscillator`` goes.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:SynthDemo>
- ``AudioProcessor``

### Making sound

- ``Oscillator``
- ``PulseOscillator``
- ``Supersaw``
- ``Envelope``

### Filters

- <doc:FilterDesigns>
- ``Biquad``
- ``Butterworth``
- ``ChebyshevI``
- ``ChebyshevII``
- ``Elliptic``
- ``Bessel``
- ``Legendre``
- ``MoogLadder``
- ``ThreePoleLowPass``
- ``FormantFilter``
- ``LinkwitzRiley``
- ``DCBlocker``
- ``StateVariableFilter``
- ``LadderFilter``

### Equalizers

- ``ThreeBandEqualizer``
- ``TiltEqualizer``

### Shaping

- ``SoftSaturation``
- ``CubicClipper``
- ``Wavefolder``
- ``Bitcrusher``
- ``Oversampled``

### Time and space

- ``Delay``
- ``Reverb``

### Level and routing

- ``Gain``
- ``Mixer``
- ``MixerInput``
- ``Then``
- ``Chain``

### Setups written as a block

- ``AudioProcessorBuilder``
- ``ProcessorTuple``
- ``ContentTuple``
- ``ForEach``
- ``ConditionalProcessors``
- ``ProcessorContent``
- ``ChainContent``
- ``MixerSources``
- ``MixerPass``

### Behind the processors

- <doc:VultProcessors>
