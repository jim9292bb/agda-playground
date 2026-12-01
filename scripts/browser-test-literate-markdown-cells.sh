#!/usr/bin/env bash
# Regressions for notebook markdown cells:
# - in dark appearance the markdown editor kept CodeMirror's light theme
#   (black caret, light selection under white text);
# - "+ Markdown" didn't select its "_new block_" placeholder, so typing
#   gave "Hello_new block_";
# - a reload added an empty markdown cell after each code cell followed by
#   another code cell (assembleDocument's blank line after a fence);
# - two adjacent markdown cells came back as one after a reload or
#   Export -> Open: a "<!-- cell -->" line now keeps them apart, and
#   inserting or deleting a cell between them keeps the saved document
#   (the hidden view's text) right.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

failed=0

if ( set +e
literate_open_app >/dev/null
ab eval "localStorage.setItem('agda-playground.appearance.v1', 'dark')" >/dev/null
ab reload >/dev/null
wait_for_app_ready .literate-cell
ab wait 800 >/dev/null
res="$(ab eval "(async () => {
  document.querySelector('.literate-markdown-edit-btn').click()
  await new Promise(r => setTimeout(r, 400))
  const md = document.querySelector('.cm-content[aria-label=\"Markdown text block\"]')
  if (!md) return 'no markdown editor'
  md.cmTile.view.focus()
  await new Promise(r => setTimeout(r, 200))
  const cursor = md.closest('.cm-editor').querySelector('.cm-cursor')
  const color = cursor ? getComputedStyle(cursor).borderLeftColor : 'no cursor'
  return color === 'rgb(0, 0, 0)' ? 'black caret on a dark page' : 'ok'
})()")"
ab eval "localStorage.removeItem('agda-playground.appearance.v1')" >/dev/null
echo "dark markdown editor: $res"
[[ "$res" == '"ok"' ]]
); then echo "PASS: the markdown editor follows the dark appearance"; else echo "FAIL: the markdown editor follows the dark appearance" >&2; failed=1; fi

if ( set +e
literate_open_app >/dev/null
ab click '.literate-cell-code .cm-content' >/dev/null
ab wait 200 >/dev/null
click_toolbar_button "+ Markdown" >/dev/null
ab wait 500 >/dev/null
ab keyboard type "Hello" >/dev/null
ab wait 200 >/dev/null
text="$(ab eval "document.querySelector('.literate-cell-markdown .cm-content')?.cmTile?.view?.state.doc.toString() ?? null")"
echo "new markdown cell after typing Hello: $text"
[[ "$text" == '"Hello"' ]]
); then echo "PASS: typing replaces the new markdown cell's placeholder"; else echo "FAIL: typing replaces the new markdown cell's placeholder" >&2; failed=1; fi

if ( set +e
literate_open_app >/dev/null
set_cell_content 0 "data N : Set where
  z : N" >/dev/null
click_toolbar_button "+ Code" >/dev/null
ab wait 500 >/dev/null
set_cell_content 1 "a : N
a = z" >/dev/null
ab wait 800 >/dev/null
nb="$(cell_count)"
ab reload >/dev/null
wait_for_app_ready .literate-cell
ab wait 800 >/dev/null
na="$(cell_count)"
echo "cells before reload: $nb, after: $na"
[[ "$na" == "$nb" ]]
); then echo "PASS: a reload keeps adjacent code cells adjacent"; else echo "FAIL: a reload keeps adjacent code cells adjacent" >&2; failed=1; fi

if ( set +e
literate_open_app >/dev/null
cells_json() {
  ab eval "Array.from(document.querySelectorAll('.literate-cell')).map(c => c.classList.contains('literate-cell-markdown') ? 'md' : 'code').join(',')"
}
second_text() {
  ab eval "Array.from(document.querySelectorAll('.literate-cell-markdown'))[1]?.textContent.trim() ?? ''"
}
edit_markdown() {
  ab eval "document.querySelectorAll('.literate-markdown-edit-btn')[$1].click()" >/dev/null
  ab wait 300 >/dev/null
}
edit_markdown 0
click_toolbar_button "+ Markdown" >/dev/null
ab wait 400 >/dev/null
ab keyboard type "Second." >/dev/null
ab wait 300 >/dev/null
export_text="$(ab eval "(async () => {
  let captured = null
  const orig = URL.createObjectURL
  URL.createObjectURL = b => { captured = b; return 'blob:x' }
  const origClick = HTMLAnchorElement.prototype.click
  HTMLAnchorElement.prototype.click = function () {}
  try {
    const btn = Array.from(document.querySelectorAll('button')).find(b => b.textContent.trim() === 'Export' || b.getAttribute('aria-label') === 'Export')
    btn.click()
  } finally { URL.createObjectURL = orig; HTMLAnchorElement.prototype.click = origClick }
  return await captured.text()
})()")"
[[ "$export_text" == *'<!-- cell -->'* ]] || { echo "FAIL: export has no cell break: $export_text"; exit 1; }
# A code cell inserted between the two markdown cells, then deleted.
edit_markdown 0
click_toolbar_button "+ Code" >/dev/null
ab wait 400 >/dev/null
mid="$(cells_json)"
ab eval "document.querySelectorAll('.literate-cell')[1].querySelector('.literate-cell-delete-btn').click()" >/dev/null
ab wait 800 >/dev/null
before="$(cells_json)"
ab reload >/dev/null
wait_for_app_ready .literate-cell
ab wait 800 >/dev/null
after="$(cells_json)"
echo "with a code cell between: $mid"
echo "before reload: $before"
echo "after reload:  $after"
[[ "$mid" == '"md,code,md,code"' ]] || { echo "FAIL: the code cell wasn't inserted between the markdown cells"; exit 1; }
[[ "$before" == '"md,md,code"' && "$after" == "$before" ]] || { echo "FAIL: the reload changed the cells"; exit 1; }
text="$(second_text)"
echo "second markdown cell: $text"
[[ "$text" == *'Second.'* ]] || { echo "FAIL: the second markdown cell lost its text"; exit 1; }
echo OK
); then echo "PASS: adjacent markdown cells stay apart"; else echo "FAIL: adjacent markdown cells stay apart" >&2; failed=1; fi

exit "$failed"
