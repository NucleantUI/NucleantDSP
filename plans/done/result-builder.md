# implement ResultBuilder with DSP structures..

do like in NucleantUI with ViewBuilder 
where proper Tuple / PaameterPacks is used..

we still keep the current .then and so on..

but should allow us to make setups easier..

```swift
Mixer(....) {
    OSC()
    OSC()
    OSC()
}
```

most important is we keep making proper usage of generics, and dont type erase..

soo it should not break anything current using it either.. 
just a new way to init / code the setup...