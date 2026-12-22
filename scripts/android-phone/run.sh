#!/usr/bin/env bash
# Opens the app in Chrome on an emulated Android phone, for checking by hand
# what desktop Chrome can't show, such as the on-screen keyboard. Not part of
# the test suites. Needs Docker, KVM and adb, about 15 GB of disk for the
# first build (which accepts Google's Android SDK license) and 4 GB of
# memory, and the dev server on port 8099.
#
#   scripts/android-phone/run.sh [/literate]    start, or open another page
#   adb exec-out screencap -p > phone.png       see the screen
#   adb shell input tap 500 1400                touch it (1080x2400)
#   docker rm -f agda-phone                     stop
#
# Chrome's DevTools protocol is on http://127.0.0.1:9333/json.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
phone() { adb -s emulator-5554 "$@"; }

if [[ -z "$(docker ps -q --filter name='^agda-phone$')" ]]; then
  docker build -t agda-phone .
  # Host network: the emulator's ports then listen on localhost only.
  docker run -d --rm --name agda-phone --network host --device /dev/kvm \
    --cap-drop ALL --security-opt no-new-privileges --shm-size 1g agda-phone >/dev/null
fi

echo "Waiting for the phone to start..."
for _ in $(seq 60); do
  [[ "$(phone shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]] && break
  sleep 3
done
[[ "$(phone shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] || { echo "It didn't start: see docker logs agda-phone" >&2; exit 1; }

# As localhost, so the page may use WebAssembly threads.
phone reverse tcp:8099 tcp:8099 >/dev/null
phone forward tcp:9333 localabstract:chrome_devtools_remote >/dev/null
phone shell 'echo "chrome --disable-fre --no-first-run" > /data/local/tmp/chrome-command-line
  settings put secure show_ime_with_hard_keyboard 1
  am set-debug-app --persistent com.android.chrome
  pm grant com.android.chrome android.permission.POST_NOTIFICATIONS'
phone shell am start -n com.android.chrome/com.google.android.apps.chrome.Main -d "http://localhost:8099${1:-/}"
