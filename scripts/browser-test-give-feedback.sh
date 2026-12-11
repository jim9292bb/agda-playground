#!/usr/bin/env bash
set -euo pipefail

# What a rejected Give tells the learner, in the Playground and the notebook:
# - the Errors tab shows this Give's error (it kept the last Load's list) and
#   its place (one column left of it before), the Log says it once, not twice;
# - the next command that works puts the file's own list back;
# - undo takes back an accepted Give alone, not the text typed just before it;
# - a Give whose expression comes from the prompt (empty goal) puts it in.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_URL="${APP_URL:-http://127.0.0.1:8099/}"
BASE_URL="${BASE_URL%/}"
BASE_URL="${BASE_URL%/literate}"
# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

js() { ab eval "$1" | tail -n 1; }

# In-page helpers: V is the editor under test, chord() runs C-c C-<key>.
helpers() {
  echo "
    const el = document.querySelector('$EDITOR'), V = el.cmTile.view
    const key = (key, code) => el.dispatchEvent(new KeyboardEvent('keydown', { key, code, ctrlKey: true, bubbles: true, cancelable: true }))
    const chord = (k, code) => { V.focus(); key('c', 'KeyC'); key(k, code) }
    const doc = () => V.state.doc.toString()
    const cards = () => [...document.querySelectorAll('.diagnostic-card')]
    const tab = () => document.querySelector('.messages-tab.active').textContent.trim()
    const log = () => document.querySelector('.messages-panel').dataset.logContent
    const bad = []
  "
}

# check <label> <statements>: they push what is wrong to \`bad\`
check() {
  local problems
  problems="$(js "(() => { $(helpers) $2; return bad.join('; ') || 'ok' })()")"
  [[ "$problems" == '"ok"' ]] || { echo "FAIL ($ROUTE): $1: $problems" >&2; exit 1; }
  echo "PASS ($ROUTE): $1"
}

give() { js "(() => { $(helpers) V.dispatch({ selection: { anchor: doc().indexOf('{!') + 3 } }); chord(' ', 'Space'); return true })()" >/dev/null; }

run_route() {
  local source
  source="$(json_file "$SCRIPT_DIR/../test-fixtures/agda/give-feedback.agda")"
  js "(() => { $(helpers) V.dispatch({ changes: { from: 0, to: doc().length, insert: $source } }); chord('l', 'KeyL'); return true })()" >/dev/null
  wait_for_log_contains "Load finished." 60000 >/dev/null
  ab wait 1500 >/dev/null
  check "Load lists the file's warning" "
    if (!cards().some(c => /[Uu]nreachable/.test(c.textContent))) bad.push('cards: ' + cards().map(c => c.textContent))
  "

  # From the Log tab, so that the switch to Errors shows. (Agda repeats the
  # file's warnings after the error.)
  js "(() => { [...document.querySelectorAll('.messages-tab')].find(b => b.textContent.trim().startsWith('Log')).click(); return true })()" >/dev/null
  give
  wait_for_log_contains "Give failed" 30000 >/dev/null
  ab wait 500 >/dev/null
  check "a rejected Give shows its own error, once" "
    if (!tab().startsWith('Errors')) bad.push('tab ' + tab())
    if (!cards()[0]?.textContent.includes('Bool !=< N')) bad.push('cards: ' + cards().map(c => c.textContent))
    const times = log().split('Bool !=< N').length - 1
    if (times !== 1) bad.push('the log says it ' + times + ' times')
    cards()[0]?.click()
    const head = V.state.selection.main.head, at = doc().indexOf('s true') + 2
    if (head !== at) bad.push('the card leads to ' + JSON.stringify(doc().slice(head, head + 5)))
  "

  js "(() => { $(helpers) V.dispatch({ selection: { anchor: doc().indexOf('{!') + 3 } }); chord(',', 'Comma'); return true })()" >/dev/null
  wait_for_log_contains "Goal type and context finished." 30000 >/dev/null
  ab wait 500 >/dev/null
  check "the next command puts the file's list back, without leaving its result" "
    if (!tab().startsWith('Queries')) bad.push('tab ' + tab())
    document.querySelectorAll('.messages-tab').forEach(b => { if (b.textContent.trim().startsWith('Errors')) b.click() })
  "
  ab wait 300 >/dev/null
  check "the Give's error is gone" "
    if (cards().length !== 1 || !/[Uu]nreachable/.test(cards()[0].textContent)) bad.push('cards: ' + cards().map(c => c.textContent))
  "

  # A first answer, so that the next Give needs no slow re-load in between;
  # then type another and give it at once.
  js "(() => { $(helpers) const from = doc().indexOf('{!') + 2; V.dispatch({ changes: { from, to: doc().indexOf('!}'), insert: '  ' }, selection: { anchor: from + 1 } }); chord(',', 'Comma'); return true })()" >/dev/null
  ab wait 3000 >/dev/null
  js "(() => { $(helpers) const at = V.state.selection.main.head; V.dispatch({ changes: { from: at, insert: 'z' }, selection: { anchor: at + 1 }, userEvent: 'input.type' }); chord(' ', 'Space'); return true })()" >/dev/null
  wait_for_log_contains "Give finished." 30000 >/dev/null
  ab wait 500 >/dev/null
  check "a corrected Give goes in and leaves no error of the first" "
    if (!/g = z\\s*\$/.test(doc())) bad.push('text: ' + doc().slice(-20))
    if (cards().some(c => c.textContent.includes('!=<'))) bad.push('cards: ' + cards().map(c => c.textContent))
  "
  js "(() => { $(helpers) V.focus(); return true })()" >/dev/null
  ab press Control+z >/dev/null
  ab wait 500 >/dev/null
  check "undo takes back the Give, not the answer" "
    if (!/g = \\{! z !\\}\\s*\$/.test(doc())) bad.push('text: ' + doc().slice(-20))
  "
  ab press Control+y >/dev/null
  ab wait 500 >/dev/null
  check "redo gives it again" "if (!/g = z\\s*\$/.test(doc())) bad.push('text: ' + doc().slice(-20))"
  # Agda is done with the goal: the text alone comes back, a Load makes it one.
  ab press Control+z >/dev/null
  js "(() => { $(helpers) chord('l', 'KeyL'); return true })()" >/dev/null
  ab wait 500 >/dev/null
  wait_for_log_contains "Load finished." 60000 >/dev/null
  ab wait 500 >/dev/null
  check "after undo, Load makes it a goal again" "
    if (document.querySelectorAll('$EDITOR [data-goal-id]').length !== 1) bad.push(doc().slice(-20))
  "

  # An empty goal asks for the expression; Agda answers a literal give by
  # keeping the goal's own text, so the answer has to be written there first
  # (it used to leave `g = ` with the hole gone and the answer lost).
  js "(() => { $(helpers) const from = doc().indexOf('{!') + 2; V.dispatch({ changes: { from, to: doc().indexOf('!}'), insert: '  ' }, selection: { anchor: from + 1 } }); chord(' ', 'Space'); return true })()" >/dev/null
  ab wait .command-input-panel >/dev/null
  submit_command_prompt "s z" >/dev/null
  wait_for_log_contains "Give finished." 30000 >/dev/null
  ab wait 500 >/dev/null
  check "Give from the prompt puts the answer in the empty goal" "
    if (!/g = s z\\s*\$/.test(doc())) bad.push('text: ' + JSON.stringify(doc().slice(-20)))
    if (document.querySelectorAll('$EDITOR [data-goal-id]').length !== 0) bad.push('a goal is left')
  "
}

ROUTE="/" EDITOR=".cm-content"
APP_URL="$BASE_URL/"
open_app >/dev/null
start_als >/dev/null
run_route

ROUTE="/literate" EDITOR=".literate-cell-editor .cm-content"
APP_URL="$BASE_URL/literate"
literate_open_app >/dev/null
start_als >/dev/null
run_route

echo "PASS: give-feedback"
