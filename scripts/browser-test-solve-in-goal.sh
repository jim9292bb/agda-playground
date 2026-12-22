#!/usr/bin/env bash
# Solve constraints (C-c C-s) inside a goal gives the solution as is, and
# C-u C-c C-s the simplified one, as in Emacs and agda-mode-vscode.
# Regression: Agda's Cmd_solveOne lowers the level it is sent by one step,
# so both used to give the solution as is.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

# solve_in_goal <C-u presses> <label in the log> <expected editor text>
solve_in_goal() {
  local count="$1" label="$2" expected="$3" i
  set_editor_fixture "test-fixtures/agda/solve-in-goal.agda" >/dev/null
  load_agda >/dev/null
  cursor_in_goal 0 >/dev/null
  for ((i = 0; i < count; i++)); do
    ab eval "document.querySelector('.cm-content').dispatchEvent(
      new KeyboardEvent('keydown', { key: 'u', code: 'KeyU', ctrlKey: true, bubbles: true, cancelable: true }))" >/dev/null
  done
  press_agda_chord "s" "KeyS" >/dev/null
  wait_for_log_contains "$label finished." 20000
  assert_editor_contains "$expected" "$label inside a goal gives '$expected'"
}

open_app
start_als

solve_in_goal 0 "Solve constraints" "x = t (f (s z))"
solve_in_goal 1 "Solve constraints [Simplified]" "x = t z"
solve_in_goal 2 "Solve constraints [Normalised]" "x = t z"

echo "browser-test-solve-in-goal: PASS"
