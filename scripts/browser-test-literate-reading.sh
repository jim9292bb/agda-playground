#!/usr/bin/env bash
# Regressions for reading and writing a notebook (/literate):
# - a link to a heading in the notebook did nothing on the first click (only
#   /plfa listened for the URL's #anchor to change; a second click worked);
# - after a text block's Done and Edit again, undo had forgotten the edits;
# - on a phone, a wide display equation or a long word made the whole
#   notebook scroll sideways;
# - on a phone, "+ Code" focused a new block below the visible pane.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"
FIXTURE="$(cd "$SCRIPT_DIR/.." && pwd)/test-fixtures/agda/notebook-reading.lagda.md"
trap 'ab set viewport 1280 720 >/dev/null 2>&1 || true' EXIT

js() { ab eval "$1" | tail -n 1; }
pane=".editor-wrap"

ab set viewport 1280 720 >/dev/null
literate_open_app >/dev/null
start_als
ab upload 'input[type=file]' "$FIXTURE" >/dev/null
wait_until "the file is open" "document.querySelector('.literate-markdown-content a[href=\"#the-end\"]')"

# --- a heading link, first click
ab eval "(() => { document.querySelector('$pane').scrollTop = 0; document.querySelector('.literate-markdown-content a[href=\"#the-end\"]').click(); return true })()" >/dev/null
wait_until "the first click goes to the heading" "(() => {
  const h = document.querySelector('[data-anchor=\"the-end\"]').getBoundingClientRect()
  const p = document.querySelector('$pane').getBoundingClientRect()
  // (near the end, the pane can't scroll it all the way to the top)
  return h.top >= p.top - 1 && h.bottom <= p.bottom
})()" 5000
echo "PASS: a link to a heading goes there on the first click"

# --- undo in a text block after Done
ab eval "(() => { document.querySelector('$pane').scrollTop = 0; [...document.querySelectorAll('button')].find(b => b.textContent.trim() === '+ Markdown').click(); return true })()" >/dev/null
wait_until "the new text block is focused" "document.activeElement?.getAttribute('aria-label') === 'Markdown text block'"
ab keyboard type "My draft" >/dev/null
ab wait 700 >/dev/null
ab eval "(() => { document.querySelector('.literate-markdown-done-btn').click(); return true })()" >/dev/null
wait_until "Done hands the focus to Edit" "document.activeElement?.matches('.literate-markdown-edit-btn')"
ab press Enter >/dev/null
wait_until "Edit focuses the block" "document.activeElement?.getAttribute('aria-label') === 'Markdown text block'"
ab press Control+z >/dev/null
wait_until "undo takes back the draft" "document.activeElement.cmTile.view.state.doc.toString() === '_new block_'" 3000
ab eval "(() => { document.querySelector('.literate-markdown-done-btn').click(); return true })()" >/dev/null
echo "PASS: undo carries on after Done and Edit"

# --- a phone
ab set viewport 390 844 >/dev/null
ab wait 500 >/dev/null
[[ "$(js "(() => { const p = document.querySelector('$pane'); return p.scrollWidth <= p.clientWidth + 1 })()")" == true ]] \
  || { echo "FAIL: the notebook scrolls sideways: $(js "(() => { const p = document.querySelector('$pane'); return p.clientWidth + ' < ' + p.scrollWidth })()")" >&2; exit 1; }
echo "PASS: a wide equation and a long word stay in their block on a phone"

# After the first block, at the top of the notebook.
ab eval "(() => { document.querySelector('.literate-markdown-render').click(); return true })()" >/dev/null
ab eval "(() => { document.querySelector('$pane').scrollTop = 0; [...document.querySelectorAll('button')].find(b => /More actions/i.test(b.getAttribute('aria-label') ?? '')).click(); return true })()" >/dev/null
wait_until "More actions is open" "[...document.querySelectorAll('button, [role=menuitem]')].some(b => b.textContent.trim() === '+ Code' && b.offsetParent)"
ab eval "(() => { [...document.querySelectorAll('button, [role=menuitem]')].find(b => b.textContent.trim() === '+ Code' && b.offsetParent).click(); return true })()" >/dev/null
wait_until "the new code block is focused and in view" "(() => {
  const el = document.activeElement
  if (el?.getAttribute('aria-label') !== 'Agda code block') return false
  const r = el.getBoundingClientRect(), p = document.querySelector('$pane').getBoundingClientRect()
  return r.top >= p.top - 1 && r.bottom <= p.bottom + 1
})()" 5000
echo "PASS: a block added on a phone is in view"

echo "PASS: literate-reading"
