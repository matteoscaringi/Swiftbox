# Swiftbox

A native macOS DJ app in SwiftUI with Liquid Glass. It uses your **rekordbox library directly**, so there is nothing to sync, and supports the **Pioneer DDJ-FLX10**.

Requires macOS 26 or later. Download the DMG from [Releases](../../releases), or build from source:

1. Run `Tools/fetch_model.sh` once. It downloads the stem model, which is too big for git (needs the GitHub CLI).
2. Open `Swiftbox.xcodeproj` in Xcode 26 or later and press ⌘R.

## What's in it

- **rekordbox library, read-only.** Swiftbox decrypts `~/Library/Pioneer/rekordbox/master.db` (SQLCipher 4) into a temporary snapshot. It also applies any uncommitted WAL pages. It never writes to rekordbox's files.
  - You get tracks, playlists, folders, intelligent playlists (My Tag / rating / BPM / text rules), hot cues, memory cues, ratings, colours and keys.
  - When rekordbox changes the library, Swiftbox reloads it on its own. ⌘R reloads by hand.
- **rekordbox analysis.** Beat grids (PQTZ) and waveforms come straight from `share/PIONEER/USBANLZ`:
  - **RGB**: PWV5, the same colours as rekordbox (red = low, green = mid, blue = high)
  - **3-Band**: PWV7, low (blue), mid (orange), high (white)
  - Switch between them in the toolbar, with ⇧⌘W, or in Settings › General. Tracks rekordbox hasn't analysed get waveforms computed from the audio.
- **Layout.** Like rekordbox Performance mode: stacked enlarged waveforms on top, then the decks, then the browser. Switch between 2 and 4 decks.
  - Each deck has a rotating jog display that turns at 33⅓ rpm. Its centre shows BPM, tempo % and tempo range, and its ring shows track progress and cue markers. Drag the jog with the mouse to scratch.
  - Each deck's controls follow rekordbox's deck panel. From left to right:
    - a pads / stems switcher (the stems icon shows separation progress, then a green dot when ready)
    - 2×4 pads (A–D above E–H) with a pad-mode menu: HOT CUE, BEAT LOOP or BEAT JUMP. Hot cue pads show their time.
    - the loop column: auto loop size with ‹ ›, and AU/MA to switch between auto and manual IN / OUT / RELOOP
    - CUE and PLAY
    - the jog display
    - SYNC and MASTER, the tempo range, then Q (quantize, per deck) and MT (master tempo)
  - There's no on-screen tempo fader. Tempo comes from the FLX10's fader.
  - Each stacked waveform shows the BPM and a live countdown to the next memory cue, rekordbox-style: -15.4, -15.3, -15.2, -15.1, -14.4 …, where the number after the dot is the beats left in the current bar. It turns orange in the last 4 bars and red in the last one.
  - The software mixer is optional (toolbar › Mixer). With the FLX10, the hardware mixer handles mixing.
- Streaming-only tracks (Spotify etc.) are hidden.
- **Decks.** CDJ-style CUE, play, 8 hot cues, key lock, tempo ranges (±6/10/16 %, WIDE), BPM sync with phase alignment, master deck, auto loops, loop in/out, loop halve/double, beat jump and quantize.
- **Stems.** Every track is split into vocals, instrumental, bass and drums when it loads. Each deck has VOCAL / INST / BASS / DRUMS buttons to mute and unmute them.
  - Separation uses Meta's [HT-Demucs](https://github.com/facebookresearch/demucs) (MIT licence), converted to Core ML with `Tools/convert_htdemucs.py`. It takes about 30 s for a 5-minute track (measured on this Mac: 3.1 s per 30 s of audio).
  - Stems are cached in `~/Library/Caches/app.swiftbox.Swiftbox/Stems` (about 30 MB per track, capped at 6 GB). Settings › General has the switch for automatic separation, the compute unit and a Clear button.
  - **It runs on the GPU, not the Neural Engine.** The Neural Engine computes in fp16 internally, and HT-Demucs' normalisation layers don't survive that: stems come out at about 0–8 dB SNR against PyTorch (badly smeared), versus 53–63 dB on the GPU. The Neural Engine choice is still in Settings, marked experimental.
  - With every stem on, playback is bit-identical to the original file. Only drums, bass and vocals are stored; INST is the original minus those three.
- **Sound Color FX.** SPACE, D.ECHO, CRUSH, PITCH, NOISE and FILTER, the six on the DDJ-FLX10, in the order of its buttons.
  - Each deck's CFX knob (the FLX10's, or the one in the FX strip) drives the selected effect. The centre is off, and left and right give the two variations.
  - PARAM sets the secondary parameter: filter resonance, reverb size, pitch grain size and so on.
  - PITCH shifts down or up by as much as an octave.
  - NOISE sweeps filtered white noise with the knob: up towards HI, down towards LOW. The track is filtered with it, and PARAM sets the resonance.
  - Reverb and echo tails ring out after the knob returns to the centre.
- **Beat FX.** The FLX10's 14, in the order of its FX select knob: LOW CUT ECHO, ECHO, MT DELAY, SPIRAL, REVERB, TRANS, ENIGMA JET, FLANGER, PHASER, STRETCH, SLIP ROLL, ROLL, MOBIUS (saw) and MOBIUS (triangle). They sync to the master deck's BPM.
  - BPM: **AUTO** follows the master deck, and **TAP** sets the tempo by hand (SHIFT + BEAT ◀ / ▶ on the FLX10).
  - Beat length from 1/16 to 64 beats (REVERB shows size in %), LEVEL/DEPTH, ON/OFF, and a channel choice of deck 1–4 or MASTER.
  - LFO and gate effects line up with the master deck's beat grid when switched on.
  - Delay, echo and reverb tails continue after OFF.
- The FX strip sits between the waveforms and the decks; toggle it with **FX** in the toolbar. The effects are original DSP written for Swiftbox (state-variable filters, Freeverb, interpolated delay lines) and use about 1 % of one core in the worst case.
- **Audio.** Real-time engine with variable-speed playback, vinyl-style scratching, jog pitch bend, time-stretch key lock and isolator-style EQ.

## DDJ-FLX10

**Audio routing** (Settings › Audio):
- **Controller mixer** (picked automatically for an FLX10 with 8 or more outputs). Deck 1 goes to USB outputs 1-2, deck 2 to 3-4, deck 3 to 5-6 and deck 4 to 7-8. Set the FLX10's channel input switches to **USB**. The FLX10's hardware mixer then does EQ, faders, crossfader and headphone cue.
- **Software mixer.** Swiftbox mixes: master on 1-2, headphones on 3-4.

**MIDI.** The default mapping (`Swiftbox/MIDI/FLX10Mapping.swift`) follows Pioneer's DDJ layout:
- deck controls on MIDI channels 1–4
- pads on channels 8/10/12/14 (shifted pads one channel higher)
- browse, load, crossfader and CFX knobs on channel 7

Pioneer's official FLX10 MIDI message list wasn't available while building this, so some numbers may differ from your firmware. If a control does nothing:
1. Open Settings › Controller.
2. Turn on the MIDI monitor and move the control.
3. Click **Learn** next to the action and move the control again.

Overrides are saved. Use **Calibrate…** to measure the jog wheel resolution, so scratching matches the platter.

LED feedback covers play, cue, sync, key lock, headphone cue, loop, the hot cue pads, the stem buttons, Beat FX ON, the Color FX type and the Beat FX channel.

**FX controls.**
- The CFX knobs use the existing per-deck mapping.
- Beat FX defaults follow Pioneer's DDJ layout on MIDI channel 5: ON note 0x47, beat ◀ / ▶ notes 0x4A / 0x4B, FX select note 0x63, LEVEL/DEPTH CC 0x02. These are unverified on the FLX10.
- Color FX select, Color FX parameter, Beat FX channel, TAP / AUTO and the 14-position FX select knob have no defaults. Assign them with **Learn**: either each knob position ("Beat FX Select …") or the knob's single CC ("Beat FX Select Knob").
- With the controller mixer, Swiftbox applies Color FX to each deck before sending it to the FLX10. If your FLX10 also filters in hardware, turn this off in Settings › General › Effects.

**Stem buttons** have no default MIDI messages, because the FLX10's stem messages aren't known here. Assign them once with **Learn** (Settings › Controller › Stem VOCAL / INST / BASS / DRUMS).

## Not done yet

- Hot cues and loops set in Swiftbox are **not written back** to rekordbox (read-only by design).
- Stem FX and per-stem level knobs (stems are on/off only). A second Beat FX unit, Beat FX parameters beyond beat and level, pad modes beyond hot cue / beat loop / beat jump, sampler, recording, the FLX10 jog displays, histories, and streaming tracks (shown with a cloud icon, not playable).

## Source map

| Folder | What |
|---|---|
| `Library/` | SQLCipher decryptor, SQLite reader, rekordbox schema, smart playlists, ANLZ parser |
| `Waveform/` | Waveform data (rekordbox or computed) and the tile renderer |
| `Audio/` | Deck voice (playback/scratch/loops), per-deck chain (key lock, EQ, filter), CoreAudio output and routing |
| `Stems/` | HT-Demucs separator (STFT/iSTFT and overlap-add in Accelerate, network in Core ML), stem cache |
| `MIDI/` | CoreMIDI, FLX10 mapping and learn, controller logic and LEDs |
| `Model/` | Deck and app state, settings |
| `UI/` | SwiftUI views |
| `Tools/` | `convert_htdemucs.py` (PyTorch → Core ML) and `fetch_model.sh` |
