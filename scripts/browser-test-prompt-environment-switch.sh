#!/usr/bin/env bash
# A command prompt opened before an environment switch used to stay open,
# and submitting it failed ("Panic: no such interaction point"): the new
# Agda starts with no goals and an empty /source. The switch now closes the
# prompt and says why.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

open_app
start_als
TARGET="2.7.0.1"
[[ "$(current_environment_label)" == *2.7.0.1* ]] && TARGET="2.8.0"
set_editor_fixture "test-fixtures/agda/idN-auto.agda" "{! !}" 3 >/dev/null
load_agda >/dev/null
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.dispatch({ selection: { anchor: 0 } }); v.focus() })()" >/dev/null
press_agda_chord n KeyN >/dev/null
ab wait .command-input-panel >/dev/null
assert_command_prompt "Input for Compute"

pick_environment "$TARGET" >/dev/null
ab wait 500 >/dev/null
assert_no_command_prompt
assert_log_contains "Compute cancelled: the environment changed." "the switch closes the prompt and says why"

echo "browser-test-prompt-environment-switch: PASS"
