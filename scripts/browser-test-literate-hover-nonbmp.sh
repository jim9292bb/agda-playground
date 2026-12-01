#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

# Regression: hover after non-BMP characters (𝔹, 𝕥) on a notebook line
# showed the type of a token further right (code-point vs UTF-16 columns).

failed=0

# --- hover after non-BMP characters on /literate ---
if ( set +e
# /literate variant of repro.sh: hover after non-BMP characters on a line.
literate_open_app >/dev/null
start_als
set_cell_content 0 $'data 𝔹 : Set where\n  𝕥 𝕗 : 𝔹\n\nidB : 𝔹 → 𝔹\nidB x = x\n\n𝕓𝕓𝕓 : 𝔹\n𝕓𝕓𝕓 = idB 𝕥\n\nbbb : 𝔹\nbbb = idB 𝕥' >/dev/null
press_agda_chord_in_cell 0 "l" "KeyL" >/dev/null
wait_for_log_contains "Load finished." 30000

hover_at() {
  local pre_json tok_json
  pre_json="$(json_string "$1")"; tok_json="$(json_string "$2")"
  ab eval "(() => { document.querySelectorAll('.cm-lsp-hover-tooltip').forEach(t => t.remove())
    const v = document.querySelectorAll('.literate-cell-editor .cm-content')[0].cmTile.view
    const doc = v.state.doc
    let pos = -1
    for (let i = 1; i <= doc.lines; i++) { const l = doc.line(i); if (l.text.startsWith($pre_json)) { pos = l.from + l.text.indexOf($tok_json); break } }
    const n = v.domAtPos(pos + 1).node; (n.nodeType === 1 ? n : n.parentElement).scrollIntoView({ block: 'center' })
    const c = v.coordsAtPos(pos + 1)
    window.__ht = { x: c.left - 1, y: (c.top + c.bottom) / 2 }
    return pos })()" >/dev/null
  ab mouse move 1 1 >/dev/null 2>&1 || true
  ab eval "(() => { const {x,y} = window.__ht; document.elementFromPoint(x,y).dispatchEvent(new MouseEvent('mousemove', { clientX: x, clientY: y, bubbles: true })); return true })()" >/dev/null
  ab wait 2500 >/dev/null
  ab eval "document.querySelector('.cm-lsp-hover-tooltip')?.textContent ?? '(no tooltip)'"
}
ascii="$(hover_at 'bbb = ' 'idB')"; echo "ASCII line: $ascii"
nonbmp="$(hover_at '𝕓𝕓𝕓 = ' 'idB')"; echo "after 𝕓𝕓𝕓: $nonbmp"
if [[ "$ascii" != *'→'* ]]; then echo "harness: control hover failed ($ascii)"; exit 2; fi
if [[ "$nonbmp" != *'→'* ]]; then echo "FAIL: /literate hover after non-BMP characters shows the wrong type: $nonbmp"; exit 1; fi
echo OK
); then echo "PASS: hover after non-BMP characters on /literate"; else echo "FAIL: hover after non-BMP characters on /literate" >&2; failed=1; fi

exit "$failed"
