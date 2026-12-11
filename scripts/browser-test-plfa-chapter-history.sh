#!/usr/bin/env bash
# Regressions for moving between PLFA chapters:
# - every section heading was an <h1>, like the chapter title (19 in
#   Naturals), so headings gave a chapter no outline;
# - after switching to another chapter and back, undo had forgotten the
#   edits made before;
# - picking a chapter from Chapters replaced the URL, so Back skipped the
#   chapter read before it;
# - on a phone, End in the Chapters menu scrolled the pane holding it, and
#   the toolbar with the Chapters button went out of sight.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-plfa-common.sh
source "$SCRIPT_DIR/browser-plfa-common.sh"
trap 'ab set viewport 1280 720 >/dev/null 2>&1 || true' EXIT

js() { ab eval "$1" | tail -n 1; }
seven="[...document.querySelectorAll('.literate-cell-editor .cm-content')].find(e => e.cmTile.view.state.doc.toString().startsWith('seven'))"

ab set viewport 1280 720 >/dev/null
plfa_open_app >/dev/null
start_als
select_plfa_chapter Naturals >/dev/null
wait_until "Naturals is open" "location.search === '?chapter=Naturals' && $seven"

# --- headings
[[ "$(js "document.querySelectorAll('.literate-cell h1').length")" == 1 ]] \
  || { echo "FAIL: Naturals has $(js "document.querySelectorAll('.literate-cell h1').length") <h1>s" >&2; exit 1; }
[[ "$(js "document.querySelector('[data-anchor=seven]')?.tagName")" == '"H3"' ]] || { echo "FAIL: exercise seven isn't under its section" >&2; exit 1; }
echo "PASS: the chapter title is the only <h1>, sections and exercises sit under it"

# --- undo across a chapter switch
ab eval "(() => { const v = $seven.cmTile.view; v.focus(); const l = v.state.doc.line(1); v.dispatch({ changes: { from: l.to, insert: ' -- mine' }, selection: { anchor: l.to + 8 }, userEvent: 'input.type' }); return true })()" >/dev/null
ab wait 700 >/dev/null
select_plfa_chapter Induction >/dev/null
wait_until "Induction is open" "location.search === '?chapter=Induction'"
ab wait 500 >/dev/null
select_plfa_chapter Naturals >/dev/null
wait_until "Naturals is back, with the edit" "$seven?.cmTile.view.state.doc.line(1).text === 'seven : ℕ -- mine'"
ab eval "(() => { $seven.cmTile.view.focus(); return true })()" >/dev/null
ab press Control+z >/dev/null
wait_until "undo takes the edit back" "$seven.cmTile.view.state.doc.line(1).text === 'seven : ℕ'" 3000
echo "PASS: undo carries on after switching chapters"

# --- Back after picking a chapter
select_plfa_chapter Relations >/dev/null
wait_until "Relations is open" "location.search === '?chapter=Relations'"
ab back >/dev/null
wait_until "Back returns to Naturals" "location.search === '?chapter=Naturals' && $seven" 10000
echo "PASS: Back returns to the chapter picked before"

# --- the Chapters menu on a phone
ab set viewport 390 844 >/dev/null
ab wait 500 >/dev/null
ab eval "(() => { document.querySelector('.header-examples-btn').click(); return true })()" >/dev/null
wait_until "Chapters is open" "document.activeElement?.matches('.header-examples-item')"
ab press End >/dev/null
wait_until "the last chapter is focused" "document.activeElement === [...document.querySelectorAll('.header-examples-item')].at(-1)"
ab wait 300 >/dev/null
check="(() => {
  const b = document.querySelector('.header-examples-btn').getBoundingClientRect()
  const last = document.activeElement.getBoundingClientRect()
  return b.top >= 0 && last.bottom <= window.innerHeight
})()"
[[ "$(js "$check")" == true ]] \
  || { echo "FAIL: End in Chapters moved the button to $(js "Math.round(document.querySelector('.header-examples-btn').getBoundingClientRect().top)")" >&2; exit 1; }
ab press Escape >/dev/null
echo "PASS: on a phone, the Chapters menu stays under its button"

echo "PASS: plfa-chapter-history"
