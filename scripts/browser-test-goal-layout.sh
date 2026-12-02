#!/usr/bin/env bash
set -euo pipefail

# The layout inside a goal of the Goals panel: the goal's type and what its
# contents have start in one column, with a rule under both; the context is
# aligned by Emacs mode's rule (names under 10 characters share a column, a
# longer one puts its type on the next line); wrapped lines hang; copying a
# context entry gives `name : type`; Constraints collapses, from the keyboard
# too, and stays collapsed in the next goal.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

js() {
  ab eval "$1" | tail -n 1
}

# check <label> <expression>: the expression is a list of problems. `left`
# gives where a text starts inside an element, `near` compares positions.
check() {
  local problems
  problems="$(js "(() => {
    const goal = document.querySelector('.goal-entry.active')
    const near = (a, b) => Math.abs(a - b) < 1.5
    const left = (el, text) => {
      const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT)
      for (let n = walker.nextNode(); n; n = walker.nextNode()) {
        const at = n.data.indexOf(text)
        if (at < 0) continue
        const r = document.createRange()
        r.setStart(n, at); r.setEnd(n, at + 1)
        return r.getBoundingClientRect().left
      }
      return NaN
    }
    const entry = name => [...goal.querySelectorAll('.goal-context-item')].find(e => e.textContent.startsWith(name + ' '))
    const copied = el => {
      const selection = getSelection()
      selection.selectAllChildren(el)
      const text = selection.toString()
      selection.removeAllRanges()
      return text
    }
    const bad = []
    $2
    return bad.join('; ') || 'ok'
  })()")"
  [[ "$problems" == '"ok"' ]] || fail "$1: $problems"
  echo "PASS: $1"
}

open_app
start_als
set_editor_fixture "test-fixtures/agda/goal-layout.agda" "{! IH" 3 >/dev/null
load_agda >/dev/null
ab wait 2000 >/dev/null

# C-c C-. also asks for the type of what the hole contains.
press_agda_chord "." "Period" >/dev/null
ab wait 2000 >/dev/null
check "the goal's type and Have start in one column, with a rule under both" "
  const row = goal.querySelector('.goal-row'), aux = goal.querySelector('.goal-aux'), details = goal.querySelector('.goal-context')
  if (!aux?.textContent.includes('n + s m == s (n + m)')) bad.push('no Have: ' + aux?.textContent)
  else if (!near(left(row, 's (n + m)'), left(aux, 'n + s m'))) bad.push('the types start apart')
  if (getComputedStyle(details).borderTopWidth !== '1px') bad.push('no rule')
  if (details.getBoundingClientRect().top < aux.getBoundingClientRect().bottom - 1) bad.push('the rule is not below Have')
  const colons = ['n', 'm', 'IH'].map(n => left(entry(n), ':'))
  if (!colons.every(c => near(c, colons[0]))) bad.push('the colons are not aligned: ' + colons)
"

cursor_in_goal 1 >/dev/null
ab wait 2000 >/dev/null
check "a long name keeps its own line, its type in the shared column" "
  const long = entry('reassociate-four-summands'), assoc = entry('assoc'), n = entry('n')
  if (!near(left(long, ':'), left(assoc, ':')) || !near(left(assoc, ':'), left(n, ':'))) bad.push('the colons are not aligned')
  const name = long.querySelector('.entry-name').getBoundingClientRect(), colon = long.querySelector('.entry-colon').getBoundingClientRect()
  if (colon.top < name.bottom - 2) bad.push('the type is beside the long name')
  const expected = [
    [long, 'reassociate-four-summands : (a b c d : N) → a + b + c + d == a + (b + (c + d))'],
    [assoc, 'assoc : (a b c : N) → a + b + c == a + (b + c)'],
    [n, 'n : N'],
  ]
  for (const [e, text] of expected) if (copied(e) !== text) bad.push('copied as ' + JSON.stringify(copied(e)))
"

cursor_in_goal 2 >/dev/null
ab wait 2000 >/dev/null
check "a type of several lines stays one entry" "
  const items = goal.querySelectorAll('.goal-context-item')
  if (items.length !== 1) bad.push(items.length + ' entries')
  if (!items[0]?.textContent.startsWith('f : (first second')) bad.push('not f: ' + items[0]?.textContent)
"

cursor_in_goal 10 >/dev/null
ab wait 2000 >/dev/null
check "a goal without a context says so; arrows line up at the right end" "
  if (!goal.textContent.includes('No local bindings.')) bad.push('no text for an empty context')
  const id = goal.querySelector('.goal-id').getBoundingClientRect()
  if (id.right > left(goal.querySelector('.goal-row'), 'N')) bad.push('?10 runs into its type')
  const arrows = [...document.querySelectorAll('.goal-row')].map(r => r.getBoundingClientRect().right - r.querySelector('.goal-chevron').getBoundingClientRect().right)
  if (!arrows.every(a => near(a, arrows[0]) && a < 14)) bad.push('arrows at ' + arrows)
  const list = document.querySelector('.goals-list')
  if (list.scrollWidth > list.clientWidth) bad.push('the list scrolls sideways')
"

set_editor_fixture "test-fixtures/agda/give-subst-lambda.agda" "{! λ" 3 >/dev/null
load_agda >/dev/null
ab wait 2000 >/dev/null
check "Constraints is open; an entry that is not in scope keeps Agda's note" "
  if (!goal.querySelector('details.goal-constraints')?.open) bad.push('Constraints is not open')
  if (copied(goal.querySelector('.goal-context-item')) !== 'x₁ : ℕ (not in scope)') bad.push('copied as ' + JSON.stringify(copied(goal.querySelector('.goal-context-item'))))
"
ab eval "(() => { document.querySelector('.goal-constraints summary').focus(); return true })()" >/dev/null
ab press Enter >/dev/null
[[ "$(js "document.querySelector('.goal-constraints').open")" == "false" ]] || fail "Enter didn't collapse Constraints"
cursor_in_goal 1 >/dev/null
ab wait 2000 >/dev/null
cursor_in_goal 0 >/dev/null
ab wait 1000 >/dev/null
[[ "$(js "document.querySelector('.goal-entry.active .goal-constraints')?.open ?? null")" == "false" ]] || fail "Constraints didn't stay collapsed"
echo "PASS: Constraints collapses from the keyboard and stays collapsed"

echo "PASS: goal-layout"
