# Hush Meter

By default this standalone experiment measures one app’s outgoing stereo mix. Meter mode leaves playback untouched. Neither mode changes the default device or saves audio. The installed Hush app is independent.

Run from this directory on the test Mac with a recent macOS SDK.

```sh
./build.sh
open HushMeter.app
# After the first run exits, test a browser separately
open HushMeter.app --args "Google Chrome"
```

Play a song or video in the selected app. The meter waits up to two minutes for an active output process and measures five seconds. Allow system audio access for Hush Meter if prompted. If permission arrives too late, relaunch the same build. Spotify is also accepted by name. Chrome includes audio from other tabs in the same process.

Read the last status with `cat ~/Library/Logs/HushMeter.log`. Each run overwrites that status. A nonzero peak confirms samples from the app, not which track or tab produced them. Compare a known audible stream with an unprotected local recording before drawing conclusions from silence. The meter does not measure latency.

## Five-second stereo relay

With a quiet source playing on the default output, run from this directory:

```sh
open HushMeter.app --args "Google Chrome" --relay
```

The relay temporarily suppresses the selected processes' direct playback while a private Core Audio aggregate device copies the stereo samples to the default output. Other tabs sharing the same Chrome audio process are affected. Avoid calls, live sessions and sources routed to a different device. Run only one experiment at a time.

Output-only devices use the original single-device relay. For a duplex device, Hush Meter automatically creates a tap-only capture device and sends stereo samples through a separate AVAudioEngine output. No hardware input is attached to that capture device. The output follows the system default stereo mix. Check monitor routing before testing a multichannel interface.

To exercise the duplex path on built-in speakers, use `open HushMeter.app --args "Google Chrome" --relay --isolated`. The log includes frames read by the output engine and underruns after startup. The bounded queue inserts silence on starvation and rejects overflowing blocks. Independent clocks can drift, so this is a five-second test only. Expect a short gap at startup and some buffered audio to be discarded at teardown. Apollo hardware routing and end-to-end latency remain unverified.

The log counts copied and skipped buffers. A 48 kHz built-in speaker test with a quiet Chrome tone copied 466 buffers and skipped zero. These are callback counts, not measurements of audible quality or end-to-end latency.

## Voice EQ

To audition the independent three-band parametric EQ for five seconds, start quiet playback and run:

```sh
open HushMeter.app --args "Google Chrome" --relay --voice-eq
```

This uses the isolated relay even on output-only devices. It applies the same curve independently to both channels without touching Music's equalizer. The fixed starting preset in `VoiceEQ.swift` uses overlapping bell filters:

| Center | Gain | Q |
| --- | ---: | ---: |
| 950 Hz | −6 dB | 1.2 |
| 2.2 kHz | −10 dB | 1.4 |
| 3.8 kHz | −5 dB | 1.2 |

The log reports the RMS level change across the filter and the original tap peak. A 2.2 kHz test tone should drop about 12.7 dB at 48 kHz. Music varies by arrangement. These are digital measurements before the speakers. The lab does not yet follow dictation or smoothly switch EQ on and off.

## Dictation and preview

Build the lab once with `./build.sh` from this directory. Play a quiet track in Chrome for at least 35 seconds. Choose one command at a time:

```sh
open HushMeter.app --args "Google Chrome" --relay --preview
open HushMeter.app --args "Google Chrome" --relay --follow
```

Preview simulates one session from seconds 1–3 of a five-second run. Follow watches Willow Voice and Wispr Flow input activity every 25 ms for 30 seconds, then allows 1.4 seconds for release. Start dictation after playback begins. Try holding Fn and then locking with a double tap. Overlapping inputs count as one session. The timer ends even if you are still dictating.

Both modes crossfade from dry stereo to the filtered signal at quarter amplitude over 75 ms. After the last input closes, the effect holds for 400 ms and fades out over 900 ms. The log reports the number of sessions, RMS change during full effect when measurable, and final mix (0 means dry). These settings are independent of Hush 1.1. Disable the installed app before testing Music to avoid double processing. Use Chrome to leave Hush running unchanged.

The lab taps the processes active at startup. Keep playback continuous and avoid changing tabs or output devices during the test.

## Multichannel monitor outputs

For a default output whose first stream has more than two channels, relay mode uses a device-specific process tap on stream 0. It requires preferred stereo channels 1 and 2 and copies only that pair into the stereo engine. Other channels from the tapped process are omitted during relay. Use stereo media only. The tap peak covers all captured channels, while the effect measurement covers the monitor pair.

On a 10-output Universal Audio Thunderbolt interface, the generic stereo mixdown measured a −46 dBFS Chrome tone at −60 dBFS. The direct tap measured −46 dBFS at 44.1 kHz without gain compensation. One initial run produced silence. If that occurs, let the lab exit, check system audio permission and retry with playback already running. Do not raise monitor gain to compensate.

Use `open HushMeter.app --args "Google Chrome" --session-test` with 40 seconds of uninterrupted playback (replace "Google Chrome" with Music to test Apple Music) to exercise the menu app's Chrome session loop, including a three-second gap between sessions on one tap and a hold beyond 30 seconds. Select Apple Music in the installed app before running this test.
