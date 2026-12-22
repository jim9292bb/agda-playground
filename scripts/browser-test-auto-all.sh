#!/usr/bin/env bash
# Auto (C-c C-a) outside any goal runs on every goal, as in Emacs and
# agda-mode-vscode: the goals it solves are filled in, the others stay, and
# the log says how many it solved. Agda 2.7 and 2.8 give the solved goals
# again when it runs a second time without a Load; that is no error.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

auto_outside_goals() {
  ab eval "document.querySelector('.cm-content').cmTile.view.dispatch({ selection: { anchor: 0 } })" >/dev/null
  press_agda_chord "a" "KeyA" >/dev/null
}

check_environment() {
  set_editor_fixture "test-fixtures/agda/auto-all.agda" >/dev/null
  load_agda >/dev/null

  auto_outside_goals
  wait_for_log_contains "Auto finished." 20000
  assert_editor_contains "idN n = n" "$1: the first goal is filled in"
  assert_editor_contains "pair a b = a , b" "$1: the second goal is filled in"
  assert_editor_contains "apply f x = f x" "$1: the last goal is filled in"
  assert_editor_contains "stuck = {!" "$1: a goal without a solution stays"
  assert_log_contains "3 goals solved." "$1: the log says how many were solved"

  auto_outside_goals
  wait_for_log_matches "Auto finished\\.[\\s\\S]*Auto finished\\." 20000
  assert_log_contains "No solutions found." "$1: a second run finds nothing more"
  assert_log_not_contains "Could not find goal"
}

open_app
start_als
check_environment "default environment"

pick_environment "2.7.0.1" >/dev/null
start_als
check_environment "Agda 2.7.0.1"

echo "browser-test-auto-all: PASS"
