#!/usr/bin/env bash
# A goal number is drawn after each piece of a hole's mark
# (.agda-hole[data-goal-id]::after). After a failed Give on ALS 2.7.0.1,
# Agda highlights an unsolved meta inside the hole, which split the hole
# mark: the editor showed "{! 0 λ n → ... !}0" (more pieces, and more 0s,
# around highlighted → and ≡). Goals are now the outermost marks, and the
# hole's fill stays over the highlighting inside it, as in Emacs.
# On ALS 2.8.0 the same split shows after Refine then a failed Give: Agda
# marks the error around the → and + inside the hole.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

assert_goal0_one_piece() {
  ab eval "(() => {
    const v = document.querySelector('.cm-content').cmTile.view
    const pos = v.state.doc.toString().indexOf('{! λ')
    v.scrollDOM.scrollTop = v.lineBlockAt(pos).top - 100
    return true
  })()" >/dev/null
  ab wait 400 >/dev/null
  ab eval "(() => {
    const pieces = document.querySelectorAll('.agda-hole[data-goal-id=\"0\"]')
    if (pieces.length !== 1) throw new Error('goal 0 is drawn in ' + pieces.length + ' pieces: ' + JSON.stringify(Array.from(pieces).map(p => p.textContent)))
    const hole = pieces[0]
    const inner = hole.querySelector('.$1')
    if (!inner) throw new Error('expected Agda to highlight .$1 inside the hole: ' + hole.innerHTML)
    const bg = getComputedStyle(inner).backgroundColor
    if (bg !== 'rgba(0, 0, 0, 0)') throw new Error('highlighting inside the hole paints over its fill: ' + bg)
    return { ok: true, text: hole.textContent }
  })()"
}

switch_environment() {
  pick_environment "$1" >/dev/null
  ab wait 1500 >/dev/null
  start_als
  [[ "$(current_environment_label)" == *"$1"* ]] || { echo "could not switch to ALS $1"; exit 1; }
}

fill_goal() {
  local index="$1" text_json
  text_json="$(json_string "$2")"
  ab eval "(() => {
    const v = document.querySelector('.cm-content').cmTile.view
    const doc = v.state.doc.toString()
    let from = -1, at = 0
    for (let i = 0; i <= $index; i++) { from = doc.indexOf('{!', at); at = from + 2 }
    const to = doc.indexOf('!}', from)
    v.dispatch({ changes: { from: from + 2, to, insert: ' ' + $text_json + ' ' } })
    return true
  })()" >/dev/null
}

open_app
start_als
switch_environment "2.7.0.1"

set_editor_fixture "test-fixtures/agda/give-subst-lambda.agda" >/dev/null
load_agda >/dev/null
cursor_in_goal 0 >/dev/null
press_agda_chord " " "Space" >/dev/null
wait_for_log_contains "Give failed" 30000
ab wait 1000 >/dev/null

assert_goal0_one_piece agda-unsolvedmeta
echo "PASS ALS 2.7.0.1: goal 0 is one piece with one number, and keeps its fill"

switch_environment "2.8.0"
set_editor_fixture "test-fixtures/agda/refine-subst-lambda.agda" >/dev/null
load_agda >/dev/null
cursor_in_goal 0 >/dev/null
press_agda_chord "r" "KeyR" >/dev/null
# Refine re-loads the file (which clears the log); wait for its three goals.
for _ in $(seq 1 60); do
  goals="$(ab eval "document.querySelectorAll('.agda-hole[data-goal-id]').length")"
  [[ "$goals" == *3* ]] && break
  ab wait 500 >/dev/null
done
[[ "$goals" == *3* ]] || { echo "Refine did not leave three goals"; exit 1; }
fill_goal 1 "plus-suc y x"
cursor_in_goal 1 >/dev/null
press_agda_chord " " "Space" >/dev/null
wait_for_log_contains "Give finished." 30000
fill_goal 0 "λ n → suc x + y ≡ n"
cursor_in_goal 0 >/dev/null
press_agda_chord " " "Space" >/dev/null
wait_for_log_contains "Give failed" 30000
ab wait 1000 >/dev/null
assert_goal0_one_piece agda-error
echo "PASS ALS 2.8.0: after Refine, goal 0 is one piece with one number, and keeps its fill"

echo "browser-test-goal-label-split: PASS"
