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

This first test accepts output-only devices with matching interleaved stereo Float32 streams. It rejects duplex interfaces (including typical Apollo configurations) before starting the tap to avoid relaying hardware inputs. Unsupported callback layouts can cause a brief dropout. Direct playback should return when the five-second test stops.

The log counts copied and skipped buffers. A 48 kHz built-in speaker test with a quiet Chrome tone copied 466 buffers and skipped zero. These are callback counts, not measurements of audible quality or end-to-end latency.
