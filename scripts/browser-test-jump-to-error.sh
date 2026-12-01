#!/usr/bin/env bash
# After a failed Load, Agda's JumpToError puts the cursor at the start of
# the error. Its position is posPos, counted from 1 (Emacs goto-char;
# agda-mode-vscode State__Response.res subtracts 1); the cursor used to land
# one character late.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

open_app
start_als

set_editor_fixture "test-fixtures/agda/error-not-in-scope.agda" >/dev/null
press_agda_chord l KeyL >/dev/null
wait_for_log_contains "Load failed" 30000 >/dev/null
ab wait 500 >/dev/null

ab eval "(() => {
  const view = document.querySelector('.cm-content').cmTile.view
  const doc = view.state.doc.toString()
  const expected = doc.indexOf('= x') + 2
  const head = view.state.selection.main.head
  if (head !== expected) throw new Error('JumpToError cursor at ' + head + ', expected ' + expected + ' (before the x): ' + JSON.stringify(doc.slice(head, head + 5)))
  return { ok: true, head }
})()"
echo "PASS JumpToError puts the cursor at the start of the error"

echo "browser-test-jump-to-error: PASS"
