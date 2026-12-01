#!/usr/bin/env bash
# A goal number is drawn after each piece of a hole's mark
# (.agda-hole[data-goal-id]::after). After a failed Give on ALS 2.7.0.1,
# Agda highlights an unsolved meta inside the hole, which split the hole
# mark: the editor showed "{! 0 λ n → ... !}0" (more pieces, and more 0s,
# around highlighted → and ≡). Goals are now the outermost marks, and the
# hole's fill stays over the highlighting inside it, as in Emacs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

open_app
start_als
pick_environment "2.7.0.1" >/dev/null
ab wait 1500 >/dev/null
start_als
[[ "$(current_environment_label)" == *2.7.0.1* ]] || { echo "could not switch to ALS 2.7.0.1"; exit 1; }

set_editor_fixture "test-fixtures/agda/give-subst-lambda.agda" >/dev/null
load_agda >/dev/null
cursor_in_goal 0 >/dev/null
press_agda_chord " " "Space" >/dev/null
wait_for_log_contains "Give failed" 30000
ab wait 1000 >/dev/null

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
  const meta = hole.querySelector('.agda-unsolvedmeta')
  if (!meta) throw new Error('expected Agda to highlight an unsolved meta inside the hole: ' + hole.innerHTML)
  const bg = getComputedStyle(meta).backgroundColor
  if (bg !== 'rgba(0, 0, 0, 0)') throw new Error('highlighting inside the hole paints over its fill: ' + bg)
  return { ok: true, text: hole.textContent }
})()"
echo "PASS goal 0 is one piece with one number, and keeps its fill"

echo "browser-test-goal-label-split: PASS"
