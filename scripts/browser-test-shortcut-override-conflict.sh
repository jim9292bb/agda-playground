#!/usr/bin/env bash
# A shortcut override saved before a new default took its chord (here
# toggle-implicit-args = C-c C-=, now Show constraints) was used silently:
# the chord table held both, one of them won, and Settings called the
# override effective. Such an override is now not used, the log says so,
# and the shortcut keeps its default chord.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

KEY='agda-playground.shortcut-overrides.v1'
trap "ab eval \"localStorage.removeItem('$KEY')\" >/dev/null 2>&1 || true" EXIT

open_app
ab eval "localStorage.setItem('$KEY', JSON.stringify({ 'toggle-implicit-args': 'Ctrl-c Ctrl-=' }))" >/dev/null
ab reload >/dev/null
wait_for_app_ready
assert_log_contains "Saved shortcut overrides not in use because they conflict" "the log names the conflicting saved override"
assert_log_contains "(Ctrl-c Ctrl-=)" "the message shows the chord"

start_als
load_agda
press_agda_chord "=" "Equal" >/dev/null
wait_for_log_contains "Show constraints finished." 30000
assert_log_not_contains "Toggle implicit arguments" "C-c C-= runs only Show constraints"

echo "browser-test-shortcut-override-conflict: PASS"
