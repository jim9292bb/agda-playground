#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

# Clear any shortcut overrides left by previous tests (e.g. browser-test-shortcut-overrides.sh)
ab eval "(() => { localStorage.removeItem('agda-playground.shortcut-overrides.v1'); return {ok:true} })()" 2>/dev/null || true
open_app
start_als

set_editor_fixture "test-fixtures/agda/query-bool.agda"
load_agda

run_toplevel_prompted_chord "z" "KeyZ" "Bool"
ab wait 2000

run_toplevel_prompted_chord "o" "KeyO" "Agda.Builtin.Bool"
ab wait 2000

run_toplevel_prompted_chord "w" "KeyW" "true"
ab wait 3000

assert_log_contains "Search about finished." "Search about response"
assert_log_contains "Module contents finished." "Module contents response"
assert_log_contains "Why in scope finished." "Why in scope response"

# The Log tab: one group per command (from its "..." line to its result),
# a rule between groups, inset like the other tabs.
log_groups="$(ab eval "(async () => {
  Array.from(document.querySelectorAll('.messages-tab')).find(b => b.textContent.trim().startsWith('Log')).click()
  await new Promise(requestAnimationFrame)
  const log = document.querySelector('.messages-log')
  const groups = Array.from(log.querySelectorAll('.messages-log-group'))
  return JSON.stringify({
    groups: groups.map(g => Array.from(g.querySelectorAll('.messages-log-entry')).map(e => e.textContent)),
    rules: groups.map(g => getComputedStyle(g).borderTopStyle),
    left: Math.round(groups[0].getBoundingClientRect().left - log.getBoundingClientRect().left),
  })
})()")"
node -e '
  const l = JSON.parse(JSON.parse(process.argv[1]))
  const starts = l.groups.map(g => g[0])
  const want = ["Search about...", "Module contents...", "Why in scope..."]
  const bad = []
  if (!/^Loading .*\.\.\.$/.test(starts[0] ?? "") || l.groups[0].at(-1) !== "Load finished.") bad.push("the Load is not one group")
  for (const w of want) {
    const g = l.groups.find(g => g[0] === w)
    if (!g || !/ finished\.$/.test(g.at(-1))) bad.push(w + " is not a group ending in its result")
  }
  if (l.rules[0] !== "none" || l.rules.slice(1).some(r => r !== "solid")) bad.push("rules are not between groups: " + l.rules)
  if (l.left < 8) bad.push("the log is not inset: " + l.left)
  if (bad.length) { console.error("FAIL: " + bad.join("; ") + ": " + JSON.stringify(l)); process.exit(1) }
' "$log_groups"
echo "PASS: Log groups each command's lines, with a rule between commands"

# The Queries tab: one card per result at the top, inset like the Errors
# tab, no heading repeating the tab's name, and Clear on the tabs row.
layout="$(ab eval "(async () => {
  Array.from(document.querySelectorAll('.messages-tab')).find(b => b.textContent.trim().startsWith('Queries')).click()
  await new Promise(requestAnimationFrame)
  const panel = document.querySelector('.queries-panel')
  const cards = Array.from(panel.querySelectorAll('.query-result'))
  const first = cards[0]
  const rows = Array.from(first.children)
  const content = rows.at(-1).getBoundingClientRect().bottom - rows[0].getBoundingClientRect().top
  const p = panel.getBoundingClientRect(), c = first.getBoundingClientRect()
  const clear = document.querySelector('.messages-tabs-row .messages-clear')
  return JSON.stringify({
    cards: cards.length,
    heading: !!panel.querySelector('header'),
    extra: Math.round(c.height - content), top: Math.round(c.top - p.top), left: Math.round(c.left - p.left),
    clearBeforeCopy: !!clear && clear.nextElementSibling?.classList.contains('messages-copy'),
  })
})()")"
node -e '
  const l = JSON.parse(JSON.parse(process.argv[1]))
  const bad = []
  if (l.cards !== 3) bad.push("expected 3 result cards")
  if (l.heading) bad.push("a heading repeats the tab name")
  if (l.extra > 40) bad.push("a card is " + l.extra + "px taller than its text")
  if (l.top > 16 || l.top < 4 || l.left < 4) bad.push("the cards are not inset at the top-left")
  if (!l.clearBeforeCopy) bad.push("Clear is not on the tabs row, before the copy button")
  if (bad.length) { console.error("FAIL: " + bad.join("; ") + ": " + JSON.stringify(l)); process.exit(1) }
' "$layout"
cleared="$(ab eval "(async () => {
  document.querySelector('.messages-clear').click()
  await new Promise(requestAnimationFrame)
  return JSON.stringify({ cards: document.querySelectorAll('.query-result').length, clear: !!document.querySelector('.messages-clear'), empty: !!document.querySelector('.queries-empty') })
})()")"
[[ "$cleared" == *'\"cards\":0,\"clear\":false,\"empty\":true'* ]] || { echo "FAIL: Clear did not empty the Queries tab: $cleared" >&2; exit 1; }
echo "PASS: Queries tab lists result cards at the top; Clear on the tabs row empties it"

echo "browser-test-query-shortcuts: PASS"
