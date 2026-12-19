# Fuzzy

A low-latency guitar effects app for macOS. Plug in a USB audio interface, open the app, play. No drivers, no plugins, no downloads: it talks to Core Audio directly.

## Features

- **Low latency**: Core Audio AUHAL with buffers down to 32 frames (about 7 ms round trip on an Apple Silicon MacBook Air).
- **Auto device pick**: uses the USB interface for input, and EarPods or the Mac speakers for output. Picks you make by hand are remembered.
- **Pedalboard**: add, remove, reorder, and switch pedals on or off.
  - Envelope Wah, Germanium Fuzz, Green Screamer, Overdrive, Vibe
  - Rotary Speaker, Feedback, Delay, Spring Reverb, Hall Reverb, Noise Gate, Volume
- **Amp and cab**: Blackface, Plexi and Super Reverb voices with 4x10, 4x12 and Texas cabinets.
- **Templates**: Fender — 1959 Strato + Super Reverb, SRV — Little Wing, SRV — Texas Blues, Hendrix — Little Wing and Clean Amp are built in. Save, rename, and revert your own.
- **Tuner**: a chromatic tuner that mutes the output while you tune.
- **Recording** saves the processed guitar alone or mixed with stereo Mac audio to `.m4a` (AAC) in `~/Music/Fuzzy`.
- **Session restore**: reopens with the same board, knobs, volume and devices you had when you quit.

## Requirements

- macOS 15 or later.
- Swift 6 via Xcode or the Command Line Tools. To install the tools, run `xcode-select --install`.

## Build and run

```bash
./build.sh
open Fuzzy.app
```

`build.sh` makes a release build and wraps it in a signed `Fuzzy.app`. The first launch asks for microphone access, which the app needs to read your interface input. Because the app is signed locally rather than with a developer certificate, macOS asks again after each rebuild.

To quit from the terminal and still save your session:

```bash
osascript -e 'quit app "Fuzzy"'
```

## Playing Fender — 1959 Strato + Super Reverb

Use the neck pickup alone with the guitar volume and tone open. Set the interface gain so strong chords just reach yellow on **IN**. The signal goes straight into the Super Reverb voice and 4x10 cabinet. Adjust Gain for breakup and Reverb for the amount of spring return.

## Playing SRV — Little Wing

Start on the neck pickup with the guitar tone open. To play along with the recording, tune down a half step (E♭ A♭ D♭ G♭ B♭ E♭). The Texas cabinet keeps the low mids full and emphasizes pick attack around 3.3 kHz.

1. Leave Overdrive off. With the guitar volume at 10, set the interface gain so hard strums just turn the **IN** meter yellow. Keep it out of the red.
2. Roll the guitar volume back to 6–7 for the clean intro. Turn up to 10 and dig in for grit. If it breaks up too early, lower the amp Gain from 3.4. Raise it if hard attacks stay clean.
3. Switch on Overdrive for more sustain on leads. Use the app's output volume to set listening level without changing the breakup.

## Recording with a backing track

1. Click the chevron beside Record and enable **Include Mac Audio**. This option starts off each time you open Fuzzy.
2. Set **Mac level** to balance the backing track against your guitar in the file. Start at −6 dB. This control leaves your monitoring volume alone.
3. Press **R** and grant system audio recording access if macOS asks. Play the backing track in another app. The speaker icon stays orange until Fuzzy detects Mac audio.
4. Press **R** again to finish the stereo mix. Click the folder icon to show it in Finder.

Fuzzy captures sound from other apps, including notifications. Turn on Do Not Disturb for a clean take. If no Mac audio comes through, check Fuzzy in System Settings → Privacy & Security → Screen & System Audio Recording.

## Shortcuts

| Key | Action |
| --- | --- |
| Space | Start or stop audio |
| T | Tuner |
| R | Record or stop recording |
| ⌘S | Save template |
| ⇧⌘S | Save as new template |

## Tests

```bash
./test.sh
```

This runs the swift-testing suite: DSP behaviour of each pedal, the tuner, the recorder, devices, templates and sessions. The script adds the Command Line Tools framework path, so it works without Xcode.

## Headless mode

Runs the engine without a window and logs latency and CPU stats. Useful for checking performance.

```bash
.build/release/Fuzzy --list
.build/release/Fuzzy --headless 10 --buffer 32 --preset srv --all-on
.build/release/Fuzzy --headless 10 --buffer 32 --preset "SRV — Little Wing"
```

`--list` prints each audio device's ID. Use those IDs with `--in` and `--out`.

## Files

| What | Where |
| --- | --- |
| Log | `~/Library/Logs/Fuzzy.log` |
| Your templates | `~/Library/Application Support/Fuzzy/presets.json` |
| Last session | `~/Library/Application Support/Fuzzy/session.json` |
| Recordings | `~/Music/Fuzzy/` |

## Layout

- `Sources/FuzzyCore`: the audio engine, devices, DSP, pedals, templates, recorder and session store.
- `Sources/Fuzzy`: the SwiftUI app and headless entry point.
- `Tests/FuzzyCoreTests`: the tests.
- `templates`: the built-in templates, one JSON file each.

## Templates

Each file in `templates/` is one built-in template. `build.sh` bundles them into the app, and they show up in the menu sorted by name. To add one, drop in a new file and rebuild:

```json
{
  "id": "5A5A0000-0000-0000-0000-000000000004",
  "name": "My Tone",
  "pedals": [
    { "kind": "screamer", "values": { "drive": 0.4, "tone": 0.5, "level": 0.7 } },
    { "kind": "delay", "enabled": false }
  ],
  "amp": { "kind": "amp", "values": { "voice": 1, "gain": 0.5 } },
  "cabinet": { "kind": "cabinet", "values": { "model": 1 } }
}
```

- `id` must be unique.
- `kind` is the pedal's type: `wah`, `fuzz`, `screamer`, `overdrive`, `vibe`, `rotary`, `feedback`, `delay`, `spring`, `reverb`, `gate`, `volume`.
- `enabled` defaults to `true`. Knobs left out of `values` keep their default.
- Most values are knob positions from 0 to 1. Amp `voice` is 0 for Blackface, 1 for Plexi or 2 for Super Reverb. Cabinet `model` is 0 for 4x10, 1 for 4x12 or 2 for Texas.

## License

MIT. See [LICENSE](LICENSE).
