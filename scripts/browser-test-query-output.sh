#!/usr/bin/env bash
# Regressions for output that left out what Agda's Emacs mode shows:
# - Show constraints: a stuck instance search's candidates lost "name =", and
#   "(stuck)" read as part of the last candidate;
# - an unsolved meta that is no goal was logged without its place;
# - Search About without hits was an empty card.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

results="document.querySelector('.messages-panel').dataset.queryResults"

open_app >/dev/null
start_als
set_editor_fixture test-fixtures/agda/stuck-instance.agda >/dev/null
load_agda >/dev/null

wait_until "the unsolved meta is logged with its place" "/^_\\S+ : .* \\[ at 20,\\d+-\\d+ \\]\$/m.test(log)" 5000
echo "PASS: an unsolved meta is logged with its place"

press_agda_chord = Equal >/dev/null
wait_until "the constraints show" "$results.includes('Candidate:')"
ab eval "$results"
wait_until "the candidates are laid out as Agda does" \
  "/\\n    showN = showN : Show N\\n    showB = showB : Show B\\n  (\\[ at [^\\n]*\\] )?\\(stuck\\)/.test($results)" 2000
echo "PASS: a stuck instance search is laid out as Agda does"

run_toplevel_prompted_chord z KeyZ "N B"
wait_until "an empty search says what it looked for" "$results.includes('No definitions about N, B.')"
echo "PASS: an empty Search About says what it looked for"
