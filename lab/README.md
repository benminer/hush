# Hush Meter

This standalone experiment measures one app’s outgoing stereo mix. It never replaces the default device, mutes the source or writes audio to disk. The installed Hush app is independent.

Run from this directory on the test Mac with a recent macOS SDK.

```sh
./build.sh
open HushMeter.app
# After the first run exits, test a browser separately
open HushMeter.app --args "Google Chrome"
```

Play a song or video in the selected app. The meter waits up to two minutes for an active output process and measures five seconds. Allow system audio access for Hush Meter if prompted. If permission arrives too late, relaunch the same build. Spotify is also accepted by name. Chrome includes audio from other tabs in the same process.

Read the last status with `cat ~/Library/Logs/HushMeter.log`. Each run overwrites that status. A nonzero peak confirms samples from the app, not which track or tab produced them. Compare a known audible stream with an unprotected local recording before drawing conclusions from silence. No playback processing or latency measurement is included.
