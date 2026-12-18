<p align="center">
  <img src="docs/icon.png" width="128" alt="Grand Piano icon">
</p>

<h1 align="center">Grand Piano</h1>

<p align="center">
  A concert grand for macOS that you play on your computer keyboard.<br>
  Native, low-latency, and built around one goal: sounding like a real piano.<br>
  It can also play fourteen classical pieces by itself, keys moving on screen.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="C audio engine" src="https://img.shields.io/badge/audio%20engine-C-555">
  <img alt="Latency about 3 ms" src="https://img.shields.io/badge/latency-~3%20ms-2e8b57">
  <img alt="16 velocity layers" src="https://img.shields.io/badge/velocity%20layers-16-c8962e">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <a href="#getting-started">Getting started</a> ·
  <a href="#playing">Playing</a> ·
  <a href="#songs">Songs</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#credits">Credits</a> ·
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="docs/screenshot.png" alt="Grand Piano window: dynamics selector, hand ranges and an 88-key keyboard labelled with the computer keys that play each note">
</p>

## Features

- **A real instrument.** Every note comes from the
  [Salamander Grand Piano](https://freepats.zenvoid.org/Piano/acoustic-grand-piano.html),
  a Yamaha C5 recorded at 48 kHz / 24-bit with **16 velocity layers**.
- **Piano behaviour, not just samples.** The app models:
  - dampers that stop each string at a note-dependent speed
  - undamped top strings (above F#6) that ring on, as on a real grand
  - key-release mechanism noise
  - string resonance when a damper lands
  - recorded pedal-up and pedal-down sounds
- **Two hands on one keyboard.** The bottom two letter rows are the left hand and
  the top two rows are the right hand, each with its own octave shift.
- **Dynamics without a velocity-sensitive keyboard.** Pick ppp to fff with the
  arrow keys, and hold Shift (accent) or Option (soft) for single notes. A little
  random variation keeps repeated notes from sounding mechanical.
- **Low latency.** The real-time engine is written in C and runs on a 128-frame
  audio buffer, about 3 ms.
- **Demo songs.** The piano can play by itself, with keys and pedal moving on
  screen. It comes with fourteen public-domain pieces and also plays your own MIDI files.
- **Any keyboard layout.** Keys are mapped by physical position, and the on-screen
  labels show the characters printed on *your* keyboard.

## Requirements

- macOS 14 or later (Apple silicon or Intel)
- Swift 6 toolchain. The Xcode Command Line Tools are enough: `xcode-select --install`
- About 1.8 GB of disk space and 2.6 GB of free memory for the piano samples

## Getting started

### 1. Download the piano samples

The samples aren't included in this repository. Download them once (1.26 GB) into
Application Support. Apps can read that folder without asking for permission.

```bash
mkdir -p ~/Library/Application\ Support/Grand\ Piano/Samples
curl -L -o /tmp/salamander.tar.xz "https://freepats.zenvoid.org/Piano/SalamanderGrandPiano/SalamanderGrandPianoV3+20161209_48khz24bit.tar.xz"
tar -xJf /tmp/salamander.tar.xz -C ~/Library/Application\ Support/Grand\ Piano/Samples && rm /tmp/salamander.tar.xz
```

You should end up with
`~/Library/Application Support/Grand Piano/Samples/SalamanderGrandPianoV3_48khz24bit/`.
To keep the samples somewhere else, set `PIANO_SAMPLES` to the
`SalamanderGrandPianoV3_48khz24bit` folder.

### 2. Build and run

```bash
./scripts/build-app.sh
open "build/Grand Piano.app"
```

The app opens immediately and loads the samples in the background, middle
register first, so you can start playing within a second or two.

## Playing

| Keys | Action |
|---|---|
| `Z` row (white) · `A` row (black) | Left hand, starting at C3 |
| `Q` row (white) · number row (black) | Right hand, starting at C4 |
| `←` `→` | Move both hands down / up an octave |
| `⇧ ←` `⇧ →` | Move the left hand only |
| `⌥ ←` `⌥ →` | Move the right hand only |
| `↑` `↓` | Dynamics: ppp · pp · p · mp · mf · f · ff · fff |
| Hold `⇧` while striking | Accent (louder) |
| Hold `⌥` while striking | Soft |
| `Space` | Sustain pedal |
| `Tab` | Reverb: dry, room, hall, concert hall |
| `Return` | Open the song list |
| `Esc` | Silence everything |

You can also play notes by clicking them.

## Songs

Press `Return` to open the song list. Choose a song with `↑` `↓` and press
`Return` to play it. The piano plays it with the keys and sustain pedal
moving on screen, and you can play along. `Esc` stops it.

<p align="center">
  <img src="docs/screenshot-songs.png" alt="The song list open over the keyboard, with a song playing">
</p>

| Song | Composer | Version |
|---|---|---|
| Für Elise | Ludwig van Beethoven | Main theme, middle section and return |
| Moonlight Sonata, 1st movement | Ludwig van Beethoven | Complete, from a Mutopia MIDI file |
| Clair de Lune | Claude Debussy | Complete, from a Mutopia MIDI file |
| Gymnopédie No. 1 | Erik Satie | Complete, from a Mutopia MIDI file |
| Nocturne in E-flat, Op. 9 No. 2 | Frédéric Chopin | Complete, from a Mutopia MIDI file |
| Consolation No. 3 | Franz Liszt | Complete, from a Mutopia MIDI file |
| Prelude in E minor, Op. 28 No. 4 | Frédéric Chopin | Complete, from a Mutopia MIDI file |
| Raindrop Prelude, Op. 28 No. 15 | Frédéric Chopin | Complete, from a Mutopia MIDI file |
| Première Arabesque | Claude Debussy | Complete, from a Mutopia MIDI file |
| The Entertainer | Scott Joplin | Complete, from a Mutopia MIDI file |
| Prelude in C major, BWV 846 | Johann Sebastian Bach | Complete |
| Greensleeves | Traditional | Verse and chorus with flowing accompaniment |
| Ode to Joy | Ludwig van Beethoven | Two verses, the second in octaves |
| Canon in D | Johann Pachelbel | Ground bass with five variations |

Five songs are arranged in code (`Sources/Piano/Songs.swift`) in a compact notation,
with humanised timing and velocity, pedalling, and a slow-down at the end.
The other nine are complete scores from the
[Mutopia Project](https://www.mutopiaproject.org/), in `Resources/Songs`.

**Your own songs:** put `.mid` / `.midi` files in
`~/Library/Application Support/Grand Piano/Songs` (the list's *Open folder* link
opens it). They appear under *Your MIDI files* the next time you open the list.
Recorded performances play exactly as recorded. Files exported from sheet music
often leave things out, and the app fills in what's missing:
- **One loudness throughout:** dynamics that follow the music's density and
  register, with the melody brought out above the accompaniment
- **No pedal:** pedal changes on each new bass note

**Tips**
- Use wired headphones or speakers. Bluetooth audio adds around 150 ms of delay.
- Many laptop keyboards can't register more than 4–6 keys pressed at once.
  If a big chord drops a note, that's the keyboard hardware. Mechanical keyboards
  with N-key rollover don't have this limit.

## How it works

```
Keyboard ─▶ PianoController ─▶ Instrument ─▶ lock-free queue ─▶ PianoDSP (C) ─▶ Reverb ─▶ Limiter ─▶ Output
            key mapping,        velocity layers,                 voices, dampers,
            dynamics            dampers, pedal, noises           interpolation
```

- **`Sources/PianoDSP`**: the real-time engine in C. It has up to 256 voices and
  4-point Hermite interpolation for pitch shifting. Damper releases use
  exponential decays. Events reach the audio thread through a single-producer /
  single-consumer queue, and the audio thread never locks or allocates memory.
- **`Sources/Piano/Instrument.swift`**: piano logic. It picks the velocity layer
  and pitch-shifts the nearest recording (sampled every 3 semitones, so a shift is
  never more than 1 semitone). It also handles the sustain pedal, restriking and
  the release and pedal sounds.
- **`Sources/Piano/SFZ.swift`**: reads the instrument's SFZ map, so the app uses
  the sample author's own tuning, velocity ranges and release settings.
- **`Sources/Piano/AudioOutput.swift`**: sets up the AVAudioEngine graph, the
  device buffer size, and recovery when the output device changes.
- **`Sources/Piano/Songs.swift`** and **`SongPlayer.swift`**: the demo songs, the
  MIDI-file loader, and a real-time player that presses keys through the same
  path as your keyboard.
- **`Sources/Piano/Views.swift`**: the SwiftUI interface.

## Self-test

The sound engine can be checked offline, without speakers:

```bash
swift build -c release
.build/release/Piano --self-test build
```

It checks the following, then writes a short demo to `build/piano-demo.wav`:
- tuning of recorded and pitch-shifted notes, to within 20 cents
- that higher velocities are louder
- that dampers stop strings unless the sustain pedal is down
- that the audio has no invalid sample values
- that every demo song is well-formed and renders cleanly
  (written to `build/song-*.wav`)

`--snapshot <file.png>` renders the interface to an image.

## Project layout

```
Sources/
  PianoDSP/          real-time sample engine (C)
  Piano/             app, instrument logic, UI (Swift)
scripts/
  build-app.sh       builds "build/Grand Piano.app"
  make-icon.swift    draws the app icon
Resources/           app icon artwork, bundled MIDI songs
docs/                README images
```

## Credits

Piano samples: **Salamander Grand Piano V3** by Alexander Holm, licensed under
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).

Songs from the [Mutopia Project](https://www.mutopiaproject.org/):
- *Moonlight Sonata*, 1st movement, typeset by Stewart Holmes,
  [CC BY-SA 2.5](https://creativecommons.org/licenses/by-sa/2.5/)
- *Nocturne Op. 9 No. 2*, typeset by Renato Biolcati Rinaldi,
  [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)
- *Consolation No. 3*, typeset by Ryan Prince,
  [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)
- *Clair de Lune*, *Gymnopédie No. 1*, *Prelude in E minor*, *Raindrop Prelude*,
  *Première Arabesque* and *The Entertainer*: public domain

Details are in [`Resources/Songs/CREDITS.md`](Resources/Songs/CREDITS.md).

## License

The code is released under the [MIT License](LICENSE).

The piano samples (downloaded separately) and the bundled MIDI songs are not
covered by it. They keep their own licenses, listed under [Credits](#credits).
