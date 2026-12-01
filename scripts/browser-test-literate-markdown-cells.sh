#!/usr/bin/env bash
# Regressions for notebook markdown cells:
# - in dark appearance the markdown editor kept CodeMirror's light theme
#   (black caret, light selection under white text);
# - "+ Markdown" didn't select its "_new block_" placeholder, so typing
#   gave "Hello_new block_";
# - a reload added an empty markdown cell after each code cell followed by
#   another code cell (assembleDocument's blank line after a fence).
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

exit "$failed"
