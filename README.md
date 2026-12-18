# Hush

A Swift menu bar app that turns down Apple Music, Spotify or Chrome while you dictate with Willow Voice or Wispr Flow. Keep listening through speakers without feeding as many lyrics into your transcript.

Hush watches Core Audio input activity, so it works with hold-to-talk and locked dictation. Native EQ processes playback in memory. Hush doesn't save audio, capture keystrokes, or change your system volume.

**[Download Hush for Mac](https://github.com/benminer/hush/releases/latest/download/Hush.dmg)** · [All releases and checksums](https://github.com/benminer/hush/releases)

Apple silicon · macOS 15 or later. Open the DMG and drag Hush to Applications. Quit any older copy first. Launch Hush and click the waveform in your menu bar.

> Hush is ad-hoc signed and has not been notarized by Apple. macOS may block the first launch. See [Apple’s guidance](https://support.apple.com/en-us/102445) or build from source below.

### First launch

Choose Willow Voice, Wispr Flow or both and finish setup. Play a song, then select **Preview 5s**. Allow system audio access for native processing. Smart Pause for Apple Music and Spotify uses Automation permission.

**Auto** follows one active source at a time using Core Audio output activity. If multiple apps play, Hush stays with the current player. Initial priority is Apple Music, Spotify, then Chrome. Chrome includes browser calls and all playing tabs. Pick a specific source to override Auto. Existing installations retain their previous playback choice.

**Settings → Check for Updates** contacts GitHub only when you click it. If a newer release is available, follow the link to download it. Hush never installs updates automatically.

### Setup, Tape Feed and settings

<p><img src="concepts/setup.png" width="280" alt="First launch setup"> <img src="concepts/live-tape.png" width="280" alt="Tape Feed comparing input and ducked output during simulated dictation"> <img src="concepts/settings.png" width="280" alt="Native EQ, persistent Music connection and Smart Pause settings"></p>

The Hard Cut panel shows the selected ducking depth and Smart Pause countdown. Tape Feed shows the same recent stereo levels before processing (gray IN) and after EQ and ducking (orange OUT). It freezes during Smart Pause. Live levels require the native relay. Enable the selected player’s Keep Connected setting to see levels between dictations. The display stores only a short history of RMS levels in memory. Adjust native ducking from 0 to 24 dB while idle. At 0 dB the vocal EQ still applies. Open **Settings** for playback options, dictation apps, Smart Pause, login and quit.

## Build and run

Use a Mac with a recent Swift toolchain and macOS SDK. Tested on Apple silicon with macOS 27.2.1 and Swift 6.4.2. Install Xcode Command Line Tools with `xcode-select --install` if needed.

```sh
git clone https://github.com/benminer/hush.git
cd hush
./build.sh
open Hush.app
```

The script compiles the app, signs it locally, verifies the signature, and runs self-checks. For a permanent install, quit Hush and move Hush.app to Applications before enabling launch at login. Rebuilds may require granting permissions again.

## Custom apps (main branch)

Launch the app first, then open Hush. Under **Settings → Mic Triggers → Add running app**, select any additional dictation or calling apps. All microphone activity in those apps counts, including background calls. Remove a trigger in Settings to stop watching it.

Choose one running app under **Playback** for native EQ and ducking. Auto still follows Apple Music, Spotify and Chrome. Smart Pause is limited to Apple Music and Spotify. Hush remembers custom app paths. Reselect an app if you move or rename it. Audio handled by a separate system process may be unavailable.

## Native Voice EQ

Open **Settings → Voice EQ** while using native playback. Play a song and select **Preview 15s** to adjust the music without starting dictation. Try Flat, Light, Default or Deep, then adjust the cuts at 950 Hz, 2.2 kHz and 3.8 kHz from 0 to 18 dB. The curve shows the combined EQ response at 48 kHz, excluding overall ducking. Flat leaves volume ducking in place. Default restores the original 6, 10 and 5 dB cuts.

Hush remembers the latest curve across native sources. Selecting a preset replaces the current values. Your microphone audio and the separate Apple Music Equalizer preset are unchanged.

## Output devices

Open **Settings → Output Device** to set a rule for the current macOS default output. **Automatic** bypasses recognized headphones and otherwise allows ducking. **Always duck** and **Never duck** override detection for that device. Hush remembers the choice by Core Audio device ID across launches.

Bypass stops the relay, Smart Pause and preview. Hush checks the output again when devices change. If a headset reports a generic name or an interface exposes headphones and monitors as the same output, choose a rule manually. Hush cannot tell which physical jack you are using in that case.

## Spotify desktop

Play a track on this Mac and choose **Spotify** or **Auto**. **Keep Spotify connected** defaults to on to reduce clicks during transitions. You can turn it off in Settings. Smart Pause uses Spotify automation and resumes only if the same track is still paused. The native relay handles the fade. Spotify Connect playback on a remote speaker is outside the local audio path.

## Try the original Apple Music controls

1. Play a song in Music. Click the waveform in the menu bar and select **Apple Music**, then open **Settings**, turn off **Native EQ** and select **Volume**.
2. Click **Preview 5s** and allow Hush to control Music when macOS asks. The slider should drop and return to its starting value.
3. Select the dictation apps you use. Try a short recording, then a locked recording.

**Volume** uses a target of 5 on Music's 0–100 slider. **EQ** cuts the midrange while leaving volume alone. **Hybrid** combines EQ with a target of 8 and falls back to volume ducking at 5 if EQ is unavailable. Choose your own targets in the menu.

**Smart Pause** pauses the song after 60 seconds of continuous dictation by default. Change the threshold from 1 to 3,600 seconds or turn it off. When dictation ends, Hush checks that the same track is still paused and fades playback back in over 2.4 seconds. A quick manual play and pause between checks can go unnoticed.

## Apple Music with Native EQ

Select **Apple Music**, enable **Settings → Native EQ**, play a song, and click **Preview 5s**. Allow system audio recording if prompted. The same engine used for Chrome applies voice EQ and 12 dB of ducking. Music’s Equalizer window can stay closed, and Hush needs no Accessibility access for this mode. Leave Music’s own EQ off to avoid stacking filters.

Enable **Keep Music connected** to keep playback in memory between dictations and reduce switching clicks. Wait for **Music connected**. The relay adds latency and can briefly interrupt playback on connection or disconnection. Smart Pause still uses Music automation to pause, resume and fade the volume back up. Turn Native EQ off for the original volume and EQ controls if a stream is silent or unsupported.

## Chrome playback (beta)

Select **Chrome** in the waveform menu, start a song in Chrome, then click **Preview 5s**. Grant Hush system audio recording access if prompted and retry after granting permission. No separate lab or Music Equalizer window is needed. The source selection persists. Choose **Apple Music** to return to the original controls, including Smart Pause.

Chrome mode affects all audio from the Chrome processes playing when dictation starts, including calls. It uses a fixed vocal EQ plus adjustable attenuation (12 dB by default). By default each session starts a private process tap and fades back to direct playback after dictation. There is no 30-second cutoff. A brief gap is possible during routing changes. If playback or the output route changes, the relay can stop until the next dictation. For multichannel interfaces use stereo content on the first output pair. Avoid running the audio lab at the same time.

Enable **Keep Chrome connected** to reduce snaps at dictation boundaries. Wait for **Chrome connected** before speaking. Hush keeps processing Chrome playback in memory between dictations, including other tabs, and passes the original samples through when the effect is off. This adds buffering latency and can affect video sync. The initial connection and disconnection can still cause a brief gap. Disable this option to return to per-session capture.

## Set up the original Apple Music EQ (Native EQ off)

Music's Equalizer window must stay open for EQ controls. Volume mode works without this setup.

1. In Music, choose **Window → Equalizer**. Select Flat, then use the preset menu to create a new preset named exactly **Hush Voice**. Leave **On** unchecked.
2. In Hush Settings, select **Hybrid** and click **Allow Hush to control EQ**. Enable Hush under **Privacy & Security → Device Control and Data Access** (Accessibility on some versions). This grants broad UI control. Hush uses it to read the preset and toggle Music's equalizer.
3. Expand **Hush Voice EQ** and click **Apply to Hush Voice** to write the ten bands to that preset. Select Hush Voice in Music and leave the window open. Preview with a vocal track.

The EQ controls depend on English Music window and preset names. If Hush exits unexpectedly, check Music's EQ switch and volume before resuming playback.

## Experimental audio lab

The [Core Audio lab](lab/README.md) runs separately from Hush. It can meter one app or briefly relay stereo playback on supported outputs.

[Compare the three Hard Cut motion studies](concepts/motion.html) by opening the HTML file locally. Tape Feed is the shipping treatment.

## Releases

Run `./package.sh` on Apple silicon to build and test the app and create a verified disk image and SHA-256 checksum in `dist/`. Increment both version fields in `Info.plist` and push to `main` to publish a new version. The **Release Hush** workflow also supports manual runs on main. It skips versions already published.
