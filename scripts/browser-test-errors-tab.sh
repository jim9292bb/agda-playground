#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

# Regressions for the Errors tab (agda-mode-vscode lists every error and
# warning Agda reports; native Emacs shows an error's warnings with it):
# 1. An error without a location (unsolved constraints) was dropped.
# 2. A Load with warnings but no errors left the tab empty.
# 3. A failing Load dropped the warnings Agda sent with the error.
# 4. Clicking a card on a line with non-ASCII text landed too far right
#    (UTF-8 bytes counted instead of code points).
# 5. Cards were named "Jump to <location>", hiding the message from screen
#    readers.

# JSON list of {text, name, clickable} for the Errors tab's cards.
cards() {
  ab eval "(async () => {
    Array.from(document.querySelectorAll('.messages-tab-group .messages-tab')).find(b => b.textContent.trim().startsWith('Errors'))?.click()
    await new Promise(requestAnimationFrame)
    return JSON.stringify(Array.from(document.querySelectorAll('.diagnostic-card')).map(c => ({
      text: c.textContent.replace(/\\s+/g, ' ').trim(),
      label: c.getAttribute('aria-label'),
      clickable: c.matches('button'),
    })))
  })()"
}
expect_cards() {
  local label="$1"; shift
  local got; got="$(cards)"
  for needle in "$@"; do
    [[ "$got" == *"$needle"* ]] || { echo "FAIL: $label: Errors tab lacks '$needle': $got" >&2; exit 1; }
  done
  echo "PASS: $label"
}

open_app
start_als

set_editor_fixture test-fixtures/agda/constraints-solve.agda >/dev/null
load_agda
expect_cards "an error without a location is listed" "Failed to solve the following constraints"

set_editor_fixture test-fixtures/agda/warning-only.agda >/dev/null
load_agda
expect_cards "a warnings-only Load lists its warnings" "warning" "Unreachable clause"

set_editor_fixture test-fixtures/agda/error-with-warning.agda >/dev/null
press_agda_chord "l" "KeyL" >/dev/null
wait_for_log_matches "Load (failed|finished)" 60000
assert_log_contains "Unreachable clause" "the error's warnings are shown in the log"
expect_cards "a failing Load lists its error and its warnings" "!=<" "Unreachable clause"
got="$(cards)"
[[ "$got" != *'"label":"Jump to'* ]] || { echo "FAIL: a card's aria-label hides its message: $got" >&2; exit 1; }
echo "PASS: cards are named by their own text"

SRC=$'module source where\n\ndata ℕ : Set where\n  zero : ℕ\n\nf : ℕ → ℕ\nf = λ x → yy\n'
ab eval "(() => {
  const view = document.querySelector('.cm-content').cmTile.view
  view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: $(json_string "$SRC") } })
  view.focus(); return true })()" >/dev/null
press_agda_chord "l" "KeyL" >/dev/null
wait_for_log_matches "Load (failed|finished)" 60000
result="$(ab eval "(async () => {
  Array.from(document.querySelectorAll('.messages-tab-group .messages-tab')).find(b => b.textContent.trim().startsWith('Errors'))?.click()
  await new Promise(requestAnimationFrame)
  document.querySelector('button.diagnostic-card')?.click()
  const view = document.querySelector('.cm-content').cmTile.view
  return view.state.selection.main.head === view.state.doc.toString().indexOf('yy')
})()")"
[[ "$result" == true ]] || { echo "FAIL: clicking the card did not land on 'yy'" >&2; exit 1; }
echo "PASS: a card on a line with non-ASCII text jumps to the error"
