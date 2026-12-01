#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

# Regressions for notebook feedback:
# - on a phone, a result left the collapsed panel collapsed;
# - hover in a later cell said "Not in scope" after a command in an
#   earlier cell (the drive kept only the re-loaded prefix);
# - cell Edit / Delete buttons stayed transparent under keyboard focus.

failed=0

# --- a result expands the collapsed phone panel ---
if ( set +e
# /literate variant: phone viewport, panel collapsed, Commands > Goal type in a cell goal -> result hidden.
cd "$SCRIPT_DIR/.."
set +e
js() { ab eval "$1" | tail -n 1; }
expanded() { js "document.querySelector('.mobile-collapse-btn').getAttribute('aria-expanded')" | tr -d '"'; }
run_menu() {
  js "document.querySelector('.commands-menu-toggle').click()" >/dev/null; ab wait 300 >/dev/null
  js "(() => { const b = [...document.querySelectorAll('#commands-menu button')].find(b => b.textContent.trim().startsWith($(json_string "$1"))); b.click(); return true })()" >/dev/null
}
cleanup() { ab set viewport 1280 720 >/dev/null 2>&1 || true; }
trap cleanup EXIT

literate_open_app >/dev/null
ab set viewport 390 844 >/dev/null; ab wait 500 >/dev/null
start_als >/dev/null
set_cell_content 0 "$(cat test-fixtures/agda/query-goal.agda)" >/dev/null
run_menu "Load"
wait_for_log_contains "Load finished." 60000 >/dev/null
ab wait 800 >/dev/null
js "document.querySelector('.mobile-collapse-btn').click()" >/dev/null; ab wait 300 >/dev/null
[[ "$(expanded)" == "false" ]] || { echo "setup: panel did not collapse"; exit 2; }
cursor_in_cell_goal 0 0 >/dev/null
run_menu "Goal type, context and inferred type"
wait_for_log_contains "Goal type, context and inferred type finished." 30000 >/dev/null
ab wait 500 >/dev/null
vis="$(js "(() => { const el = document.querySelector('.messages-panel'); return Boolean(el && el.getClientRects().length) })()")"
qr="$(js "document.querySelector('.messages-panel')?.getAttribute('data-query-results')?.slice(0,40)")"
bar="$(js "document.querySelector('.mobile-panel-bar').innerText.replace(/\\s+/g,' ')")"
echo "expanded=$(expanded) messages-visible=$vis query-results=$qr bar=$bar"
if [[ "$(expanded)" == "false" && "$vis" == "false" ]]; then
  echo "FAIL: /literate query result arrived ($qr) but the panel stayed collapsed (bar: $bar)"
  exit 1
fi
echo "OK"; exit 0
); then echo "PASS: a result expands the collapsed phone panel"; else echo "FAIL: a result expands the collapsed phone panel" >&2; failed=1; fi

# --- hover in a later cell after a command in an earlier one ---
if ( set +e
# /literate: after a goal command in an earlier cell, hovering a name that is
# defined in a LATER cell shows "Error: Not in scope" instead of its type:
# the ALS hover type-checks the file on the drive, which now holds only the
# prefix up to the earlier cell.

literate_open_app
start_als
set_cell_content 0 "data N : Set where
  z : N
  s : N -> N

a : N
a = {! z !}" >/dev/null
press_agda_chord_in_cell 0 "l" "KeyL" >/dev/null
wait_for_log_contains "Load finished." 30000
click_toolbar_button "+ Code" >/dev/null
ab wait 500 >/dev/null
set_cell_content 1 "double : N -> N
double n = s (s n)" >/dev/null
press_agda_chord_in_cell 1 "l" "KeyL" >/dev/null
ab wait 300 >/dev/null
wait_for_log_contains "Load finished." 30000

hover_double() {
  local xy
  xy="$(ab eval "(() => {
    const view = document.querySelectorAll('.literate-cell-editor .cm-content')[1].cmTile.view
    view.dom.scrollIntoView({ block: 'center' })
    const c = view.coordsAtPos(1)
    return Math.round(c.left + 2) + ' ' + Math.round((c.top + c.bottom) / 2)
  })()")"
  xy="${xy//\"/}"
  # real pointer: move away first, then onto the 'double' token
  ab mouse move 2 2 >/dev/null
  ab wait 600 >/dev/null
  ab mouse move $xy >/dev/null
  local i
  for i in $(seq 1 30); do
    local t
    t="$(ab eval "(() => { const t=document.querySelector('.cm-lsp-hover-tooltip'); return t && !t.classList.contains('cm-lsp-hover-tooltip--loading') ? t.textContent : '' })()")"
    if [[ "$t" != '""' ]]; then echo "$t"; return; fi
    ab wait 500 >/dev/null
  done
  echo "(no tooltip)"
}

before="$(hover_double)"
echo "hover 'double' after full Load: $before"
if [[ "$before" != *"N → N"* ]]; then echo "setup failed: hover after full load gave $before" >&2; exit 2; fi

# Read-only goal query in cell 1 (C-c C-t). No edit.
cursor_in_cell_goal 0 0 >/dev/null
press_agda_chord_in_cell 0 "t" "KeyT" >/dev/null
wait_for_log_matches "Goal type (finished|failed)" 30000 || true
ab wait 1000 >/dev/null

after="$(hover_double)"
echo "hover 'double' after Goal type in cell 1: $after"
if [[ "$after" != *"N → N"* ]]; then
  echo "FAIL: hovering 'double' (cell 2) after a goal command in cell 1 shows '$after' instead of N → N"
  exit 1
fi
echo "OK"
); then echo "PASS: hover in a later cell after a command in an earlier one"; else echo "FAIL: hover in a later cell after a command in an earlier one" >&2; failed=1; fi

# --- cell buttons are visible under keyboard focus ---
if ( set +e
# The markdown cell's "Edit" button and every cell's "Delete this block" button
# are opacity:0 unless the mouse hovers the cell. Reached with Tab they get
# keyboard focus but stay fully transparent (no :focus-visible/:focus-within
# rule), so a keyboard user can't see what Enter will do -- and Enter on the
# invisible Delete button deletes a cell.

literate_open_app
ab eval "(() => { document.activeElement?.blur(); window.scrollTo(0,0); })()" >/dev/null
ab mouse move 0 0 >/dev/null 2>&1 || true
found=""
for i in $(seq 1 60); do
  ab press Tab >/dev/null
  info="$(ab eval "(() => { const el = document.activeElement; if (!el) return ''; const cls = el.className || ''; if (typeof cls === 'string' && (cls.includes('literate-markdown-edit-btn') || cls.includes('literate-cell-delete-btn'))) return JSON.stringify({ cls, label: el.getAttribute('aria-label'), opacity: getComputedStyle(el).opacity, focusVisible: el.matches(':focus-visible') }); return '' })()")"
  if [[ "$info" != '""' && -n "$info" ]]; then found="$info"; break; fi
done
echo "first cell button reached by Tab: $found"
if [[ -z "$found" ]]; then echo "could not reach a cell button by Tab"; exit 2; fi
if echo "$found" | grep -q 'opacity\\":\\"0\\"'; then
  echo "FAIL: keyboard-focused cell button is fully transparent: $found"
  exit 1
fi
echo OK
); then echo "PASS: cell buttons are visible under keyboard focus"; else echo "FAIL: cell buttons are visible under keyboard focus" >&2; failed=1; fi

exit "$failed"
