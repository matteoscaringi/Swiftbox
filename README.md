# Swiftbox

A native macOS DJ app in SwiftUI with Liquid Glass. It uses your **rekordbox library directly**, so there is nothing to sync, and supports the **Pioneer DDJ-FLX10**.

Requires macOS 26 or later. Download the DMG from [Releases](../../releases), or build it from source.

## Setting up on a new Mac

You need Xcode 26 or later and the [GitHub CLI](https://cli.github.com), signed in to an account that can see this private repository (`gh auth login`).

1. Clone the repository and go into it:

   ```bash
   gh repo clone matteoscaringi/Swiftbox && cd Swiftbox
   ```

2. Download the stem model. It is too big for git, so it lives on a GitHub release:

   ```bash
   Tools/fetch_model.sh
   ```

3. Turn on the commit check. Git never turns on a repository's hooks by itself, so every clone needs this once. After it, a commit that breaks the code rules in `CLAUDE.md` is refused:

   ```bash
   git config core.hooksPath .githooks
   ```

4. Open `Swiftbox.xcodeproj` in Xcode and press ⌘R. Every build checks the code rules too, and fails on a broken one.

Claude Code reads `CLAUDE.md` by itself in every session in this folder, so a Claude instance on the new Mac follows the same rules. It doesn't know earlier conversations: only what is written in the repository.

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
  - The on-screen mixer is optional (toolbar › Mixer). Swiftbox does the mixing in software either way, following the FLX10's faders, TRIM, EQ and COLOR knobs.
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
- **Beat FX.** The FLX10's 14, in the order of its FX select knob: LOW CUT ECHO, ECHO, MT DELAY, SPIRAL, REVERB, TRANS, ENIGMA JET, FLANGER, PHASER, STRETCH, SLIP ROLL, ROLL, MOBIUS (saw) and MOBIUS (triangle). They sync to the tempo and beat of the channel CH SELECT picks (the master deck on MST).
  - BPM: **AUTO** follows that channel, and **TAP** sets the tempo by hand (SHIFT + BEAT ◀ / ▶ on the FLX10).
  - Beat length from 1/16 to 64 beats (REVERB shows size in %), LEVEL/DEPTH, ON/OFF, and a channel choice of deck 1–4 or MASTER.
  - LFO and gate effects line up with the master deck's beat grid when switched on.
  - Delay, echo and reverb tails continue after OFF.
- The FX strip sits between the waveforms and the decks; toggle it with **FX** in the toolbar. The effects are original DSP written for Swiftbox (state-variable filters, Freeverb, interpolated delay lines) and use about 1 % of one core in the worst case.
- **Audio.** Real-time engine with variable-speed playback, vinyl-style scratching, CDJ-style jog pitch bend (by how fast the ring turns), time-stretch key lock and isolator-style EQ.

## DDJ-FLX10

**Audio routing.** The FLX10's USB audio has two stereo outputs, MASTER (1-2) and PHONES (3-4), and Swiftbox uses them as rekordbox does:
- **Mixing:** Swiftbox mixes the decks with the FLX10's channel faders, TRIM, EQ and crossfader, which are MIDI controls. Set the channel INPUT switches to **PC**.
- **Volumes:** MASTER LEVEL, HEADPHONES MIX and HEADPHONES LEVEL work in the FLX10 itself.
- **Master:** Swiftbox sends the master at full level.
- **Headphones:** Swiftbox sends only what's cued (plus the master with MASTER CUE), and the FLX10 blends in the master with HEADPHONES MIX.
- **Clipping:** a limiter on the master and headphones turns down peaks above −0.3 dBFS instead of clipping them.
- **Syncing:** when the FLX10 connects, Swiftbox asks it where every knob, fader and switch is (including the crossfader assign and the FX select and CH SELECT knobs), so the mix matches the hardware straight away.
- **Meters:** the channel level indicators show each channel after EQ and FX, before the fader, as on a DJM.

**MIDI.** The default mapping (`Swiftbox/MIDI/FLX10/FLX10Mapping.swift`) follows AlphaTheta's *DDJ-FLX10 List of MIDI message* (E1):
- deck controls on MIDI channels 1–4
- pads on channels 8/10/12/14 (with SHIFT one channel higher)
- Beat FX on channel 5, and the mixer, Sound Color FX and FX Part Select on channel 7
- the jog displays on channel 16

If a control does nothing on your firmware:
1. Open Settings › Controller.
2. Turn on the MIDI monitor and move the control.
3. Click **Learn** next to the action and move the control again.

Overrides are saved. **Reset** brings back the defaults. Use **Calibrate…** to measure the jog wheel resolution, so scratching matches the platter.

**Controller feedback.**
- **Pads:** hot cue pads light in their cue's colour (the nearest of the FLX10's pad colours) and empty ones stay dark. Beat loop pads are orange, with the running loop's size in white. Beat jump pads are blue.
- **Jog displays:** the platter marker, the cue point, BPM, tempo %, time left, key, MASTER, SYNC and MASTER TEMPO. They go blank when Swiftbox quits. Keys show as C, Am, D♭…, because the display's own Camelot labels don't follow the usual wheel.
- **Jog screen waveforms:** each deck's RGB waveform (rekordbox's own when it has analysed the track) and its artwork, sent over the FLX10's USB screen interface the way DJ apps do, as worked out by the community. The waveform scrolls smoothly with the deck, 200 updates a second. While it's connected, BPM, time and key come from there too; the BPM is the same number Swiftbox shows on the Mac (the BPM you hear, after the tempo slider, to one decimal).
- **PLAY and CUE** light as on CDJs:
  - PLAY is lit while playing and blinks while paused.
  - CUE is lit when paused on the cue point (or while held to preview), blinks fast when pressing it would set a new cue point, and stays lit while the track plays.
  - Both are dark with no track and at the end of a track.
  - SHIFT + PLAY returns to the cue point and plays (Stutter). SHIFT + CUE returns to the start of the track.
- **Other lights:** sync, key lock, quantize, headphone cue, loop, ACTIVE PART, Beat FX ON, the Sound Color FX buttons and FX PART SELECT.
- **QUANTIZE** turns the deck's quantize on and off, as its Q button on screen does.
- **Deck state:** Swiftbox tells the FLX10 when each deck has a track loaded and when a loop is playing, as rekordbox does.

**FX controls.**
- The FX select knob, CH SELECT (1–4 and MST; MIC and SP aren't used), BEAT ◀ ▶, SHIFT + BEAT ◀ / ▶ (AUTO / TAP), LEVEL/DEPTH, ON/OFF and the six SOUND COLOR FX buttons all work as on the controller. ON/OFF and the Color FX buttons follow the FLX10's own state: pressing the lit Color FX button turns Color FX off in Swiftbox too. Swiftbox reads their positions when the FLX10 connects.
- The Beat FX screen on the FLX10 is drawn by the controller itself. Its BPM can't be set over MIDI, so it may show a different BPM from Swiftbox. Swiftbox's FX strip shows the tempo the effect really uses.
- **FX PART SELECT** (VOCAL, DRUMS, INST) picks which parts of stem-separated tracks the Color FX and Beat FX change. The other parts play on untouched. SHIFT + a part selects only that part, and doing it again selects all three. It's also in the FX strip (⌥-click for one part). Tracks without stems get the effects on everything.

**ACTIVE PART** DRUMS, VOCAL and INST mute and unmute stems. INST covers everything but drums and vocals (bass included), as on the FLX10.

## Not done yet

- Hot cues and loops set in Swiftbox are **not written back** to rekordbox (read-only by design).
- Stem FX and per-stem level knobs (stems are on/off only). A second Beat FX unit, Beat FX parameters beyond beat and level, pad modes beyond hot cue / beat loop / beat jump, sampler, recording, histories, and streaming tracks (shown with a cloud icon, not playable).

## Source map

| Folder | What |
|---|---|
| `Library/` | rekordbox library: `Database/` (SQLCipher decryptor, SQLite reader), `Analysis/` (ANLZ parser), `Models/` (tracks, cues, playlists, smart playlists, keys) |
| `Waveform/` | Waveform data (rekordbox or computed) and the tile renderer |
| `Audio/` | `Engine/` (Core Audio output, mixing, key lock and EQ), `Playback/` (deck voice: playback, scratch, loops), `FX/` (Color FX, Beat FX and their DSP) |
| `Stems/` | HT-Demucs separator (STFT/iSTFT and overlap-add in Accelerate, network in Core ML), stem cache |
| `MIDI/` | CoreMIDI; `Controls/` (controller-independent actions and bindings); `FLX10/` (the DDJ-FLX10's mapping, controller logic, lights, jog displays and screens) |
| `Model/` | `AppState/`, `Deck/`, `Settings/`, and `Debug/` (DEBUG-only tests) |
| `UI/` | SwiftUI views, a folder per part of the window (`Deck/`, `Mixer/`, `FX/`, `Browser/`, `Settings/`…) |
| `Support/` | Small shared helpers (lock, time formatting, reading file bytes, adding samples, system error codes) |
| `Tools/` | `check_rules.sh` (the code rules in `CLAUDE.md`: formatting, names, doc comments, sizes), `fx_selftest.sh` (offline checks of every effect), `convert_htdemucs.py` (PyTorch → Core ML) and `fetch_model.sh` |
