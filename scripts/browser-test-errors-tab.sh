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
# 6. The panel's height was shared out among a lone card's rows (a tall card
#    with wide gaps), under a redundant "Diagnostics" heading, flush with the
#    panel's edges.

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
layout="$(ab eval "(() => {
  const panel = document.querySelector('.diagnostics-panel')
  const card = document.querySelector('.diagnostic-card')
  const rows = Array.from(card.children)
  const content = rows.at(-1).getBoundingClientRect().bottom - rows[0].getBoundingClientRect().top
  const p = panel.getBoundingClientRect(), c = card.getBoundingClientRect()
  return JSON.stringify({
    heading: /diagnostics/i.test(panel.firstElementChild?.textContent ?? '') && !panel.firstElementChild.classList.contains('diagnostics-list'),
    extra: Math.round(c.height - content), top: Math.round(c.top - p.top), left: Math.round(c.left - p.left),
  })
})()")"
node -e '
  const l = JSON.parse(JSON.parse(process.argv[1]))
  const bad = []
  if (l.heading) bad.push("a Diagnostics heading repeats the tab name")
  if (l.extra > 40) bad.push("the card is " + l.extra + "px taller than its text")
  if (l.top > 16 || l.top < 4 || l.left < 4) bad.push("the card is not inset at the top-left: " + JSON.stringify(l))
  if (bad.length) { console.error("FAIL: " + bad.join("; ")); process.exit(1) }
' "$layout"
echo "PASS: a lone card fits its text, inset at the top of the tab"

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
