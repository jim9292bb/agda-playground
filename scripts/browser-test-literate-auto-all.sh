#!/usr/bin/env bash
# Notebook counterpart of test:browser:auto-all: Auto outside any goal fills
# in goals of several cells from one command's responses.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

literate_open_app
start_als
click_toolbar_button "+ Code" >/dev/null

set_cell_content 0 "$(cat "$ROOT_DIR/test-fixtures/agda/auto-all.agda")" >/dev/null
set_cell_content 1 "twice : (N -> N) -> N -> N
twice f n = ?" >/dev/null
press_agda_chord_in_cell 1 "l" "KeyL" >/dev/null
wait_for_log_contains "Load finished." 30000

ab eval "document.querySelectorAll('.literate-cell-editor .cm-content')[1].cmTile.view.dispatch({ selection: { anchor: 0 } })" >/dev/null
press_agda_chord_in_cell 1 "a" "KeyA" >/dev/null
wait_for_log_contains "Auto finished." 20000
assert_cell_contains 0 "idN n = n" "the first cell's first goal"
assert_cell_contains 0 "stuck = {!" "the goal without a solution"
assert_cell_contains 0 "apply f x = f x" "the first cell's last goal"
assert_cell_contains 1 "twice f n = n" "the second cell's goal"
assert_log_contains "4 goals solved." "Auto reports what it solved"

echo "browser-test-literate-auto-all: PASS"
