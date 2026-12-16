#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ ! -x HushMeter.app/Contents/MacOS/HushMeter ]]; then
    ./build.sh
fi
echo "Play audio in Chrome, then dictate within 30 seconds. Keep playback running."
open -W HushMeter.app --args "Google Chrome" --relay --follow
cat ~/Library/Logs/HushMeter.log
