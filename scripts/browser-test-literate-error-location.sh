#!/usr/bin/env bash
# Notebook error locations:
# - JumpToError put the caret one character late, and a further character
#   early for each non-BMP character before the error (Agda counts code
#   points, CodeMirror UTF-16 units).
# - Error cards showed lines of the hidden assembled document, which no cell
#   shows, and could not be clicked. They now name the cell, line and column
#   and move that cell's caret to the error.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

literate_open_app
start_als

set_cell_content 0 "{- 𝔸𝔸𝔸𝔸 -}
data N : Set where
  z : N

bad : N
bad = x" >/dev/null
ab eval "(() => { const v = document.querySelectorAll('.literate-cell-editor .cm-content')[0].cmTile.view; v.dispatch({selection:{anchor:0}}); return true })()" >/dev/null
press_agda_chord_in_cell 0 "l" "KeyL" >/dev/null
wait_for_log_matches "Load (failed|finished)" 60000
ab wait 1000 >/dev/null

check_caret_at_error() {
  ab eval "(() => {
    const v = document.querySelectorAll('.literate-cell-editor .cm-content')[0].cmTile.view
    const doc = v.state.doc.toString()
    const expected = doc.indexOf('= x') + 2
    const head = v.state.selection.main.head
    if (head !== expected) throw new Error('caret at ' + head + ', expected ' + expected + ': ' + JSON.stringify(doc.slice(head, head + 5)))
    return { ok: true, head }
  })()"
  echo "PASS $1"
}

check_caret_at_error "JumpToError puts the caret on the out-of-scope x"

ab eval "(() => {
  Array.from(document.querySelectorAll('.messages-tab-group .messages-tab')).find(b => b.textContent.trim().startsWith('Errors'))?.click()
  return true
})()" >/dev/null
ab wait 300 >/dev/null
ab eval "(() => {
  const card = document.querySelector('.diagnostic-card')
  if (!card) throw new Error('no diagnostic card')
  const text = card.textContent.replace(/\s+/g, ' ')
  if (!text.includes('Cell 2, line 6, column 7')) throw new Error('card does not name the cell location: ' + text)
  if (!card.classList.contains('clickable')) throw new Error('card is not clickable')
  return { ok: true, text }
})()"
echo "PASS the error card names cell 2, line 6, column 7 and is clickable"

ab eval "(() => { const v = document.querySelectorAll('.literate-cell-editor .cm-content')[0].cmTile.view; v.dispatch({selection:{anchor:0}}); return true })()" >/dev/null
ab eval "(() => { document.querySelector('.diagnostic-card.clickable').click(); return true })()" >/dev/null
ab wait 300 >/dev/null
check_caret_at_error "clicking the card puts the cell's caret on the error"

echo "browser-test-literate-error-location: PASS"
