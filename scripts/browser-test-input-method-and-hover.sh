#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

# Regressions for Unicode input and positions:
# - a digit that continues a sequence (\b1 -> 𝟙, \frac13 -> ⅓) was taken
#   as a candidate index (agda-mode-vscode Translator.res types it);
# - in the command-input prompt, the key that ends a sequence was
#   swallowed ("(\bN)" gave "(ℕ"), and clicking Run with the input method
#   open deleted the symbol shown;
# - hover after non-BMP characters on the line showed a token further
#   right (the ALS fork reads LSP columns as code points);
# - after a complete unique sequence (\bN) the input method stayed open, so
#   the next Enter or Backspace acted on it instead of the text.

failed=0

# --- a digit that continues a sequence is typed ---
if ( set +e
# \b1 should produce 𝟙 (agda-input.el: ("b1" . ("𝟙"))), but the digit is taken
# as "select candidate 1 of \b" (♭) because \b has 2 candidates.
open_app >/dev/null

# Same key-driving technique as scripts/browser-test-unicode-input.sh.
run_seq() {
  local keys_json; keys_json="$(json_string "$1")"
  ab eval "(() => {
    const view = document.querySelector('.cm-content').cmTile.view
    view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: 'x = ' }, selection: { anchor: 4 } })
    view.focus()
    const target = document.querySelector('.cm-content')
    const codeOf = k => k === '\\\\' ? 'Backslash' : /[0-9]/.test(k) ? 'Digit' + k : k === ' ' ? 'Space' : k === 'Tab' ? 'Tab' : 'Key' + k.toUpperCase()
    const press = k => target.dispatchEvent(new KeyboardEvent('keydown', { key: k, code: codeOf(k), bubbles: true, cancelable: true }))
    for (const key of $keys_json) press(key)
    // A unique complete sequence already closed the input method.
    if (document.querySelector('.agda-im-tooltip')) press('Tab')
    return view.state.doc.toString()
  })()"
}

fail=0
check() {
  local seq="$1" want="$2" got
  got="$(run_seq "$seq")"
  echo "\\${seq:1} + Tab -> $got (expected x = $want)"
  if [[ "$got" != "\"x = $want\"" ]]; then fail=1; fi
}
check '\b1' '𝟙'
check '\frac13' '⅓'
check '\st4' '✦'
check '\b0' '𝟘'   # control: 0 is not bound as a candidate selector

if (( fail )); then
  echo "FAIL: a digit that continues a longer input sequence is consumed as a candidate index"
  exit 1
fi
echo "OK"
); then echo "PASS: a digit that continues a sequence is typed"; else echo "FAIL: a digit that continues a sequence is typed" >&2; failed=1; fi

# --- the prompt keeps the key that ends a sequence ---
if ( set +e
# Command-input prompt (#command-input, agda-input-dom.ts): a printable key that
# ends an input sequence (no trie continuation) commits the symbol but the key
# itself is swallowed, e.g. "(\bN)" becomes "(ℕ". The editor IM (agda-input.ts)
# lets the key through ("(ℕ)").
open_app >/dev/null
start_als
set_editor_fixture "test-fixtures/agda/normalization.agda" >/dev/null
load_agda

# Open the top-level Compute prompt (C-c C-n with cursor outside any goal).
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.dispatch({ selection: { anchor: 0 } }); v.focus(); return true })()" >/dev/null
press_agda_chord "n" "KeyN" >/dev/null
ab wait .command-input-panel >/dev/null
ab focus '#command-input' >/dev/null 2>&1 || ab click '#command-input' >/dev/null

# Real keystrokes.
for k in '(' '\' b N ')' ' ' x; do ab press "$k" >/dev/null; done
val="$(ab eval "document.querySelector('#command-input').value")"
echo "prompt value after typing ( \\ b N ) space x: $val (expected \"(ℕ) x\")"

# Control: same keys in the editor.
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view
  v.dispatch({ changes: { from: 0, to: v.state.doc.length, insert: '' }, selection: { anchor: 0 } }); v.focus(); return true })()" >/dev/null
ab press Escape >/dev/null || true
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.focus(); return true })()" >/dev/null
for k in '(' '\' b N ')' ' ' x; do ab press "$k" >/dev/null; done
ed="$(ab eval "document.querySelector('.cm-content').cmTile.view.state.doc.toString()")"
echo "editor after same keys: $ed"

if [[ "$val" != '"(ℕ) x"' ]]; then
  echo "FAIL: command-input IM swallowed the key that terminated the sequence: $val"
  exit 1
fi
echo OK
); then echo "PASS: the prompt keeps the key that ends a sequence"; else echo "FAIL: the prompt keeps the key that ends a sequence" >&2; failed=1; fi

# --- clicking Run keeps the pending symbol ---
if ( set +e
# Command-input prompt: while the input method is open (e.g. after "\to" (which legitimately stays open: \to has longer continuations),
# showing →), clicking the Run button blurs the input, and agda-input-dom.ts's
# onBlur -> cancel() deletes the pending symbol, so the expression submitted
# to Agda silently lacks it.
open_app >/dev/null
start_als
set_editor_fixture "test-fixtures/agda/normalization.agda" >/dev/null
load_agda >/dev/null

ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.dispatch({ selection: { anchor: 0 } }); v.focus(); return true })()" >/dev/null
press_agda_chord "n" "KeyN" >/dev/null
ab wait .command-input-panel >/dev/null
ab click '#command-input' >/dev/null
ab eval "(() => { window.__submitted = null
  document.querySelector('.command-input-panel').addEventListener('submit',
    () => { window.__submitted = document.querySelector('#command-input').value }, true)
  return true })()" >/dev/null

for k in i d N ' ' '\' t o; do ab press "$k" >/dev/null; done
before="$(ab eval "document.querySelector('#command-input').value")"
echo "value before clicking Run: $before"
ab click '.command-input-panel button[type=submit]' >/dev/null
ab wait 500 >/dev/null
sub="$(ab eval "window.__submitted")"
echo "value submitted: $sub (expected \"idN →\")"
if [[ "$sub" != '"idN →"' ]]; then
  echo "FAIL: clicking Run with the IM open dropped the pending symbol: submitted $sub"
  exit 1
fi
echo OK
); then echo "PASS: clicking Run keeps the pending symbol"; else echo "FAIL: clicking Run keeps the pending symbol" >&2; failed=1; fi

# --- a complete unique sequence closes the input method ---
if ( set +e
# \bN has one translation and no longer sequence, so the input method closes
# when N is typed (agda-mode-vscode IM.res shouldDestroy; Emacs quail). It
# stayed open: the next Enter only confirmed (no newline) and Backspace
# turned ℕ into ♭.
open_app >/dev/null
clear_editor() {
  ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view
    v.dispatch({ changes: { from: 0, to: v.state.doc.length, insert: '' }, selection: { anchor: 0 } }); v.focus(); return true })()" >/dev/null
}
doc() { ab eval "JSON.stringify(document.querySelector('.cm-content').cmTile.view.state.doc.toString())"; }
clear_editor
for k in '\' b N Enter; do ab press "$k" >/dev/null; done
d1="$(doc)"
clear_editor
for k in '\' b N Backspace; do ab press "$k" >/dev/null; done
d2="$(doc)"
echo "editor: \\bN Enter -> $d1, \\bN Backspace -> $d2"
[[ "$d1" == *'ℕ\\n'* ]] || { echo "FAIL: Enter after \\bN did not insert a newline: $d1"; exit 1; }
[[ "$d2" == '"\"\""' ]] || { echo "FAIL: Backspace after \\bN did not delete ℕ: $d2"; exit 1; }

# Same in the command-input prompt.
start_als
set_editor_fixture "test-fixtures/agda/normalization.agda" >/dev/null
load_agda >/dev/null
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.dispatch({ selection: { anchor: 0 } }); v.focus(); return true })()" >/dev/null
press_agda_chord "n" "KeyN" >/dev/null
ab wait .command-input-panel >/dev/null
ab click '#command-input' >/dev/null
for k in x '\' b N Backspace; do ab press "$k" >/dev/null; done
val="$(ab eval "document.querySelector('#command-input').value")"
tip="$(ab eval "document.querySelector('.agda-im-dom-tooltip, .agda-im-tooltip') ? 'open' : 'closed'")"
echo "prompt: x\\bN Backspace -> $val, tooltip $tip"
[[ "$val" == '"x"' ]] || { echo "FAIL: Backspace after \\bN in the prompt gave $val"; exit 1; }
echo OK
); then echo "PASS: a complete unique sequence closes the input method"; else echo "FAIL: a complete unique sequence closes the input method" >&2; failed=1; fi

# --- hover after non-BMP characters on / ---
if ( set +e
# Hover sends CodeMirror's UTF-16 column as the LSP `character`, but the ALS
# (Agda/Position.hs toAgdaPositionWithoutFile + Parser.tokenAt over Text)
# treats it as a code-point column. With non-BMP characters earlier on the
# line the server looks at the wrong token.
open_app >/dev/null
start_als

SRC=$'data 𝔹 : Set where\n  𝕥 𝕗 : 𝔹\n\nidB : 𝔹 → 𝔹\nidB x = x\n\nnumber : Set → Set\nnumber A = A\n\n𝕓𝕓𝕓 : 𝔹\n𝕓𝕓𝕓 = idB 𝕥\n\nbbb : 𝔹\nbbb = idB 𝕥\n'
SRC_JSON="$(json_string "$SRC")"
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view
  v.dispatch({ changes: { from: 0, to: v.state.doc.length, insert: $SRC_JSON } }); v.focus(); return true })()" >/dev/null
load_agda >/dev/null

hover_at() {   # $1 = line prefix, $2 = token to hover (first occurrence on that line)
  local pre_json tok_json
  pre_json="$(json_string "$1")"; tok_json="$(json_string "$2")"
  ab eval "(() => { document.querySelectorAll('.cm-lsp-hover-tooltip').forEach(t => t.remove())
    const v = document.querySelector('.cm-content').cmTile.view
    const doc = v.state.doc
    let pos = -1
    for (let i = 1; i <= doc.lines; i++) { const l = doc.line(i); if (l.text.startsWith($pre_json)) { pos = l.from + l.text.indexOf($tok_json); break } }
    const c = v.coordsAtPos(pos + 1)
    window.__ht = { x: c.left - 1, y: (c.top + c.bottom) / 2 }
    v.dom.querySelector('.cm-content').dispatchEvent(new MouseEvent('mousemove', { clientX: 0, clientY: 0, bubbles: true }))
    return pos })()" >/dev/null
  ab mouse move 1 1 >/dev/null 2>&1 || true
  ab eval "(() => { const {x,y} = window.__ht; document.elementFromPoint(x,y).dispatchEvent(new MouseEvent('mousemove', { clientX: x, clientY: y, bubbles: true })); return true })()" >/dev/null
  ab wait 2500 >/dev/null
  ab eval "document.querySelector('.cm-lsp-hover-tooltip')?.textContent ?? '(no tooltip)'"
}

ascii="$(hover_at 'bbb = ' 'idB')"
echo "hover idB on ASCII line:     $ascii"
nonbmp="$(hover_at '𝕓𝕓𝕓 = ' 'idB')"
echo "hover idB after 𝕓𝕓𝕓 on line: $nonbmp"

if [[ "$ascii" != *'→'* ]]; then echo "harness: control hover failed ($ascii)"; exit 2; fi
if [[ "$nonbmp" != *'→'* ]]; then
  echo "FAIL: hover after non-BMP characters on the same line queries the wrong column: $nonbmp"
  exit 1
fi
echo OK
); then echo "PASS: hover after non-BMP characters on /"; else echo "FAIL: hover after non-BMP characters on /" >&2; failed=1; fi

exit "$failed"
