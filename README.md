# Fuzzy

A low-latency guitar effects app for macOS. Plug a USB audio interface into your Mac, open Fuzzy and play. No drivers, no plugins.

![Fuzzy](docs/screenshot.png)

## Features

- **Low latency**: about 7 ms round trip on an Apple Silicon MacBook Air.
- **Pedalboard**: Envelope Wah, Germanium Fuzz, Green Screamer, Overdrive, Vibe, Rotary Speaker, Feedback, Delay, Spring Reverb, Hall Reverb, Noise Gate and Volume. Add, reorder and switch them on or off.
- **Amp and cab**: Blackface, Plexi and Super Reverb voices with 4x10, 4x12, Texas and open-back 2x12 cabinets.
- **Templates**: ready-made rigs to start from, plus your own saved ones.
- **Tuner**: mutes the output while you tune.
- **Recording**: your guitar alone or mixed with a backing track playing on your Mac.
- **Reamp** records dry guitar, loops it through the live board and exports a processed WAV.
- **Session restore**: reopens with the board, knobs and devices you left.

## Install

Needs a Mac with Apple Silicon and macOS 15 or later. Allow microphone access on first launch so Fuzzy can hear your interface.

### Terminal

Open Terminal, paste this line and press Return. Run it again to update.

```bash
curl -fsSL https://raw.githubusercontent.com/renanmoretto/fuzzy/main/install.sh | bash
```

### Download

1. Download `Fuzzy.zip` from the [latest release](https://github.com/renanmoretto/fuzzy/releases/latest) and open it.
2. Drag Fuzzy into Applications.
3. Open Fuzzy. macOS blocks it the first time, so go to System Settings → Privacy & Security and click **Open Anyway**.

### Build from source

Needs Swift 6, from Xcode or `xcode-select --install`.

```bash
git clone https://github.com/renanmoretto/fuzzy.git
cd fuzzy
./build.sh
open Fuzzy.app
```

macOS asks for microphone access again after each rebuild.

## Play

1. Plug in your interface and open Fuzzy. It picks the interface for input and your headphones or Mac speakers for output.
2. Press **Space** to start audio. Set the interface gain so hard strums reach yellow on **IN**, never red.
3. Pick a template or build your own board, then press **⌘S** to save it.

## Templates

- **Fender — Super Reverb**: neck pickup, guitar volume and tone open. Gain sets the breakup, Reverb the spring.
- **Fender — Texas Glass** blends a low-drive Green Screamer with the clean signal into a Super Reverb and open-back 2x12. Start on the neck pickup. Lower the first Volume pedal for cleaner attacks or raise the Screamer Mix for more bite.
- **Fender — Texas Glass Mic** uses a dynamic mic slightly off-center and less input boost for a softer attack.
- **SRV — Little Wing**: neck pickup, tone open. Guitar volume at 6–7 for clean, 10 for grit. Turn on Overdrive for leads.
- **SRV — Texas Blues**, **Hendrix — Little Wing** and **Clean Amp**.

## Mic the cabinet

Click **Mic** beside **Level** on the Cabinet panel. **Dynamic** emphasizes pick attack and **Ribbon** smooths the high end. Move **Position** from the center toward the speaker edge to soften the bite. Increase **Distance** to reduce close-up bass and hear more of the room. These are simulated placements, with no microphone input required beyond your guitar interface.

Switch the mic **Off** to hear the cabinet alone. Mic settings are saved with the template and used for live playing, recording and reamping.

## Record with a backing track

1. Click the chevron beside Record, turn on **Include Mac Audio** and set **Mac level**. −6 dB is a good start.
2. Press **R**, allow system audio recording if macOS asks, and play the track in any app.
3. Press **R** again to stop. Click the folder icon to find the file.

Sounds from other apps, notifications included, end up in the file. Turn on Do Not Disturb for a clean take.

## Reamp a take

1. Click **Reamp** beside the CPU meter. With audio running, click **Record Dry**. You'll hear your effects while Fuzzy saves the untouched guitar as a mono 32-bit float WAV.
2. Click **Stop**, then **Loop**. The take replaces live input until you stop the loop. Drag the green edges to trim playback or click **Full take** to reset.
3. Change knobs, pedals or templates while it plays. **Dry** previews the unprocessed guitar. Save any templates you want to keep before quitting.
4. **Export WAV** renders the selected section once with the current effects, master volume and up to ten seconds of effect tails. Finder shows the new file. **Open…** reloads a dry WAV for another pass.

For a backing track, enable **Include Mac Audio** before recording dry. Fuzzy saves a separate stereo `.backing.wav` alongside the guitar. Keep the two files together. **Backing** controls whether you hear it and include it in the export. The guitar effects never touch the backing.

Playback loads up to 512 MiB of decoded audio, about 46 minutes of guitar alone or 15 minutes with stereo backing at 48 kHz.

## Shortcuts

| Key | Action |
| --- | --- |
| Space | Start or stop audio |
| T | Tuner |
| R | Record or stop recording |
| ⌘S | Save template |
| ⇧⌘S | Save as new template |

## Files

| What | Where |
| --- | --- |
| Dry takes and backing tracks | `~/Music/Fuzzy/Dry Takes/` |
| Recordings and exports | `~/Music/Fuzzy/` |
| Your templates | `~/Library/Application Support/Fuzzy/presets.json` |
| Log | `~/Library/Logs/Fuzzy.log` |

## License

MIT. See [LICENSE](LICENSE).
