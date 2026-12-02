#!/usr/bin/env bash
set -euo pipefail

# The Agda side panel: status + environment menu (keyboard: opens on the
# selected option, arrows move, Escape closes back to the toggle), goals
# listed as `?n type` with the active one expanded to its context, the
# Goals / Messages divider (keyboard-operable, remembered across reloads),
# and the Messages tabs (counts, copy button).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

SPLIT_KEY='agda-playground.goals-messages-split.v1'

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

js() {
  ab eval "$1" | tail -n 1
}

open_app
ab eval "(() => { localStorage.removeItem('$SPLIT_KEY'); return true })()" >/dev/null
ab reload >/dev/null
wait_for_app_ready
start_als

# ── Status and environment menu ──────────────────────────────────────────────
[[ "$(js "document.querySelector('.agda-status-label')?.textContent.trim()")" == '"Active"' ]] || fail "status label isn't Active"
ab eval "(() => { document.querySelector('.agda-env-toggle').focus(); return true })()" >/dev/null
ab press Enter >/dev/null
ab wait 200 >/dev/null
[[ "$(js "document.activeElement?.getAttribute('aria-selected')")" == '"true"' ]] || fail "opening the environment menu didn't focus the selected option"
ab press ArrowDown >/dev/null
[[ "$(js "document.activeElement?.getAttribute('role')")" == '"option"' ]] || fail "ArrowDown left the options"
[[ "$(js "document.activeElement?.getAttribute('aria-selected')")" == '"false"' ]] || fail "ArrowDown didn't move to the next option"
ab press Escape >/dev/null
ab wait 200 >/dev/null
[[ "$(js "Boolean(document.querySelector('#agda-env-list'))")" == "false" ]] || fail "Escape didn't close the environment menu"
[[ "$(js "document.activeElement?.classList.contains('agda-env-toggle') ?? false")" == "true" ]] || fail "Escape didn't return focus to the environment toggle"
echo "PASS: environment menu opens on the selected option, moves with arrows, closes on Escape"

# ── Goals: list, active goal expanded with its context ───────────────
set_editor_fixture "test-fixtures/agda/query-goal.agda" "{! n !}" 4 >/dev/null
load_agda >/dev/null
ab wait 1500 >/dev/null
[[ "$(js "document.querySelectorAll('.goals-section .goal-entry').length")" == "1" ]] || fail "goals list should hold exactly one goal"
assert_active_goal_contains "?0 N" "the active goal reads ?0 N"
assert_active_goal_contains "n : N" "the active goal is expanded to its context"
[[ "$(js "document.querySelector('.goal-entry.active .goal-row')?.getAttribute('aria-expanded')")" == '"true"' ]] || fail "active goal row isn't aria-expanded"
echo "PASS: goals list shows ?n type and expands the active goal"

# Every goal is framed; the active one still stands out (accent bar).
set_editor_fixture "test-fixtures/agda/give-subst-lambda.agda" "{! λ" 3 >/dev/null
load_agda >/dev/null
ab wait 1500 >/dev/null
frames="$(js "JSON.stringify(Array.from(document.querySelectorAll('.goals-section .goal-entry')).map(e => ({
  active: e.classList.contains('active'),
  border: getComputedStyle(e).borderTopColor,
  width: getComputedStyle(e).borderTopWidth,
  shadow: getComputedStyle(e).boxShadow !== 'none',
})))")"
node -e '
  const f = JSON.parse(JSON.parse(process.argv[1]))
  const bad = []
  if (f.length !== 2) bad.push("expected two goals")
  if (f.some(e => e.border === "rgba(0, 0, 0, 0)" || e.width !== "1px")) bad.push("a goal has no visible frame")
  if (f.filter(e => e.active).length !== 1 || f.some(e => e.shadow !== e.active)) bad.push("the active goal does not stand out")
  if (bad.length) { console.error("FAIL: " + bad.join("; ") + ": " + JSON.stringify(f)); process.exit(1) }
' "$frames"
echo "PASS: every goal is framed and the active one stands out"

# The active goal's details: context entries line by line under a Context
# heading, then a Constraints section with each constraint its own item (a constraint's
# "(blocked on …)" line stays with it).
details="$(js "JSON.stringify(Array.from(document.querySelectorAll('.goal-entry.active .goal-context-section')).map(s => ({
  heading: s.querySelector('.goal-context-heading')?.textContent.trim() ?? null,
  items: Array.from(s.querySelectorAll('.goal-context-item')).map(i => i.textContent),
})))")"
node -e '
  const d = JSON.parse(JSON.parse(process.argv[1]))
  const bad = []
  const ctx = d.find(s => s.heading === "Context")
  const cons = d.find(s => s.heading === "Constraints")
  if (!ctx || !ctx.items.includes("p : x + y ≡ y + x")) bad.push("the context entries are not listed one per item")
  if (!cons || cons.items.length < 2) bad.push("constraints are not one item each under a Constraints heading")
  else if (!cons.items.some(i => /=<[^]*\n\s+\(blocked on/.test(i))) bad.push("a constraint lost its (blocked on …) line")
  if (d.at(-1) !== cons) bad.push("Constraints is not the last section")
  if (bad.length) { console.error("FAIL: " + bad.join("; ") + ": " + JSON.stringify(d)); process.exit(1) }
' "$details"
echo "PASS: the active goal lists its context, then each constraint under a Constraints heading"

# ── Goals / Messages divider: keyboard, remembered ──────────────────────────
divider='.agda-side-split [role=separator]'
before="$(js "document.querySelector('$divider').getAttribute('aria-valuenow')")"
ab eval "(() => { document.querySelector('$divider').focus(); return true })()" >/dev/null
ab press ArrowDown >/dev/null
ab press ArrowDown >/dev/null
after="$(js "document.querySelector('$divider').getAttribute('aria-valuenow')")"
[[ "${after//\"/}" -eq $(( ${before//\"/} + 10 )) ]] || fail "two ArrowDowns moved the divider from $before to $after, expected +10"
ab reload >/dev/null
wait_for_app_ready
remembered="$(js "document.querySelector('$divider').getAttribute('aria-valuenow')")"
[[ "$remembered" == "$after" ]] || fail "divider position not remembered across reload ($after before, $remembered after)"
echo "PASS: the Goals / Messages divider moves with the keyboard and is remembered"
ab eval "(() => { localStorage.removeItem('$SPLIT_KEY'); return true })()" >/dev/null

# ── Messages: segmented tabs, copy button ───────────────────────────────────
[[ "$(js "document.querySelector('.messages-tab.active')?.getAttribute('aria-pressed')")" == '"true"' ]] || fail "active Messages tab isn't aria-pressed"
[[ "$(js "document.querySelector('.messages-copy')?.getAttribute('aria-label')")" == '"Copy log"' ]] || fail "Messages copy button missing"
copy_place="$(js "(() => {
  const copy = document.querySelector('.messages-copy')
  const row = document.querySelector('.messages-tabs-row')
  if (!copy || !row || copy.parentElement !== row) return 'not in the tabs row'
  const gap = row.getBoundingClientRect().right - copy.getBoundingClientRect().right
  return gap < 12 ? 'right end' : 'gap ' + gap
})()")"
[[ "$copy_place" == '"right end"' ]] || fail "Messages copy button isn't at the right end of the Log / Queries / Errors row: $copy_place"
[[ "$(js "document.querySelector('.messages-log-empty, .messages-log-entry')?.textContent.trim() ?? ''")" != '"WIP"' ]] || fail "Messages still shows the WIP placeholder"
echo "PASS: Messages tabs are toggle buttons and the copy button ends their row"

echo "PASS: side-panel"
