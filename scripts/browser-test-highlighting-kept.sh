#!/usr/bin/env bash
# Regressions for Agda's highlighting getting lost between two Loads:
# - Give: the given text had none, though Agda highlights it in the hole;
# - a notebook command in one cell took it from every later cell;
# - undoing a deletion in a notebook cell brought the text back without it;
# - a notebook cell didn't say what a highlighted text is when hovered.
# And for the first notebook command after a Load that wrote a `?` out as a
# hole: it had Agda check everything again.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_URL="${APP_URL:-http://127.0.0.1:8099/}"
BASE_URL="${BASE_URL%/}"
BASE_URL="${BASE_URL%/literate}"
APP_URL="$BASE_URL/literate"
# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

NAT='data N : Set where
  z : N
  s : N -> N
'

# marks <cell> <text of a line>: JS for that line's highlighting, "class:text ...".
marks() {
  echo "[...([...document.querySelectorAll('.cm-content')[$1].querySelectorAll('.cm-line')].find(l => l.textContent === '$2')?.querySelectorAll('[class*=agda-]') ?? [])].map(e => [...e.classList].filter(c => c.startsWith('agda-')).join('.') + ':' + e.textContent).join(' ')"
}
given='agda-function:foo agda-bound:n agda-symbol:= agda-inductiveconstructor:s agda-bound:n'

# --- Give, on / and in a notebook
APP_URL="$BASE_URL/" open_app >/dev/null
start_als
set_editor_fixture test-fixtures/agda/give-embedded-goal.agda >/dev/null
load_agda >/dev/null
# A Give that fails first marks the hole; none of that may stay.
set_goal_content 0 "s s" >/dev/null
press_agda_chord " " "Space" >/dev/null
wait_until "the wrong Give fails" "log.includes('Give failed')"
set_goal_content 0 "s n" >/dev/null
press_agda_chord " " "Space" >/dev/null
wait_until "the given text is highlighted on /" "$(marks 0 'foo n = s n') === '$given'" 10000
echo "PASS: / keeps the highlighting of what was given"

literate_open_app >/dev/null
start_als
set_cell_content 0 "$NAT
foo : N -> N
foo n = {! s n !}" >/dev/null
click_toolbar_button "+ Code" >/dev/null
wait_until "there is a second cell" "document.querySelectorAll('.literate-cell-editor').length === 2"
set_cell_content 1 'bar : N -> N
bar m = s m
loop : N -> N
loop n = loop n' >/dev/null
press_agda_chord_in_cell 1 l KeyL >/dev/null
bar='agda-function:bar agda-bound:m agda-symbol:= agda-inductiveconstructor:s agda-bound:m'
wait_until "the second cell is highlighted" "log.includes('Load finished.') && $(marks 1 'bar m = s m') === '$bar'"

# --- what a highlighted text is
read -r x y < <(ab eval "(() => { const r = document.querySelector('.literate-cell-editor .agda-terminationproblem').getBoundingClientRect(); return Math.round(r.left + 3) + ' ' + Math.round(r.top + r.height / 2) })()" | tail -n 1 | tr -d '"')
ab mouse move 2 2 >/dev/null
ab mouse move "$x" "$y" >/dev/null
wait_until "the hover says what the mark is" "[...document.querySelectorAll('.cm-tooltip-hover')].some(t => t.textContent.includes('Termination problem'))" 10000
ab mouse move 2 2 >/dev/null
echo "PASS: a notebook cell says what a highlighted text is"

# --- undo
ab eval "(() => {
  const view = document.querySelectorAll('.literate-cell-editor .cm-content')[1].cmTile.view
  const line = view.state.doc.line(2)
  view.dispatch({ selection: { anchor: line.from, head: line.to } })
  view.focus()
  return true
})()" >/dev/null
ab press Backspace >/dev/null
wait_until "the line is gone" "!document.querySelectorAll('.literate-cell-editor .cm-content')[1].textContent.includes('bar m')"
ab press Control+z >/dev/null
wait_until "undo brings the line back as it was" "$(marks 1 'bar m = s m') === '$bar'" 5000
echo "PASS: undo in a cell brings the highlighting back"

# --- a command in an earlier cell
cursor_in_cell_goal 0 0 >/dev/null
press_agda_chord_in_cell 0 t KeyT >/dev/null
wait_until "Goal type is done" "log.includes('Goal type finished.')"
wait_until "the later cell keeps its highlighting" "$(marks 1 'bar m = s m') === '$bar'" 2000
press_agda_chord_in_cell 0 " " Space >/dev/null
wait_until "the given text is highlighted in a cell" "$(marks 0 'foo n = s n') === '$given'"
wait_until "the later cell still has its highlighting" "log.includes('Give finished.') && $(marks 1 'bar m = s m') === '$bar'"
echo "PASS: a command in one cell leaves the later cells' highlighting alone"

# --- no second check after `?` was written out; the goal still takes a Give
literate_open_app >/dev/null
start_als
set_cell_content 0 "$NAT
a : N
a = s ?" >/dev/null
press_agda_chord_in_cell 0 l KeyL >/dev/null
wait_until "the ? is a hole" "log.includes('Load finished.') && document.querySelector('.literate-cell-editor .cm-content').textContent.includes('{!   !}')"
cursor_in_cell_goal 0 0 >/dev/null
press_agda_chord_in_cell 0 t KeyT >/dev/null
wait_until "Goal type is done" "log.includes('Goal type finished.')"
[[ "$(ab eval "document.querySelector('.messages-panel').dataset.logContent.split('Load finished.')[1].includes('Checking')" | tail -n 1)" == false ]] \
  || { echo "FAIL: Goal type checked the cells again" >&2; exit 1; }
ab eval "(() => {
  const view = document.querySelector('.literate-cell-editor .cm-content').cmTile.view
  const from = view.state.doc.toString().indexOf('{!')
  view.dispatch({ changes: { from: from + 2, to: from + 5, insert: ' s z ' }, selection: { anchor: from + 4 } })
  view.focus()
  return true
})()" >/dev/null
press_agda_chord_in_cell 0 " " Space >/dev/null
wait_until "the Give goes in" "document.querySelector('.literate-cell-editor .cm-content').textContent.includes('a = s (s z)')"
echo "PASS: the first command after a Load doesn't check everything again"
