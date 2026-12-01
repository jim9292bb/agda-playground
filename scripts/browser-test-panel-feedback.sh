#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

# Regressions for feedback from the Agda panel:
# - results and errors never reached a live region (WCAG 4.1.3): the
#   Log's role=log unmounts when results switch tabs;
# - on a phone, a result or a failed command left the collapsed panel
#   collapsed (also while the on-screen keyboard is up);
# - saving shortcut overrides in one tab deleted another tab's.

failed=0

# --- a Load error is announced ---
if ( set +e
open_app >/dev/null
start_als >/dev/null
set_editor_fixture test-fixtures/agda/error-not-in-scope.agda >/dev/null
press_agda_chord "l" "KeyL" >/dev/null
wait_for_log_matches "Load (failed|finished)" 60000 >/dev/null
said="$(ab eval "document.querySelector('[data-announcement]')?.textContent ?? ''")"
[[ "$said" == *"Not in scope"* ]] || { echo "the Load error was not put in a live region: $said"; exit 1; }
); then echo "PASS: a Load error is announced"; else echo "FAIL: a Load error is announced" >&2; failed=1; fi

# --- a result or failure expands the collapsed phone panel ---
if ( set +e
# Phone (390x844): with the Agda panel collapsed -- by the chevron, or
# automatically while the on-screen keyboard is up -- a command picked from
# the Commands menu produces a result (or an error) that never becomes
# visible: the panel stays collapsed and the one-line bar keeps showing the
# goal summary, with no sign that anything arrived.
cd "$SCRIPT_DIR/.."

js() { ab eval "$1" | tail -n 1; }
expanded() { js "document.querySelector('.mobile-collapse-btn').getAttribute('aria-expanded')" | tr -d '"'; }
run_menu() {
  js "document.querySelector('.commands-menu-toggle').click()" >/dev/null; ab wait 300 >/dev/null
  js "(() => { const b = [...document.querySelectorAll('#commands-menu button')].find(b => b.textContent.trim().startsWith($(json_string "$1"))); b.click(); return true })()" >/dev/null
}
cleanup() { ab set viewport 1280 720 >/dev/null 2>&1 || true; }
trap cleanup EXIT

open_app >/dev/null
ab set viewport 390 844 >/dev/null; ab wait 500 >/dev/null
start_als >/dev/null
set_editor_fixture "test-fixtures/agda/query-goal.agda" "{! n !}" 4 >/dev/null
load_agda >/dev/null; ab wait 800 >/dev/null

bugs=()

# 1. User collapses the panel with the chevron, then taps Commands > "Goal type, context and inferred type".
js "document.querySelector('.mobile-collapse-btn').click()" >/dev/null; ab wait 300 >/dev/null
[[ "$(expanded)" == "false" ]] || { echo "setup: panel did not collapse"; exit 2; }
cursor_in_goal 0 >/dev/null
run_menu "Goal type, context and inferred type"
wait_for_log_contains "Goal type, context and inferred type finished." 30000 >/dev/null
ab wait 500 >/dev/null
qr_visible="$(js "(() => { const el = document.querySelector('.messages-panel'); return Boolean(el && el.getClientRects().length) })()")"
bar="$(js "document.querySelector('.mobile-panel-bar').innerText.replace(/\\s+/g,' ')")"
echo "after query while collapsed: expanded=$(expanded) messages-visible=$qr_visible bar=$bar"
[[ "$(expanded)" == "false" && "$qr_visible" == "false" ]] && bugs+=("query result arrived but panel stayed collapsed (bar: $bar)")

# 2. On-screen keyboard: visualViewport shrinks (Chrome Android default resizes-visual) -> panel auto-collapses.
js "document.querySelector('.mobile-summary')?.click()" >/dev/null; ab wait 300 >/dev/null
js "(() => { Object.defineProperty(visualViewport, 'height', { configurable: true, get: () => 480 }); visualViewport.dispatchEvent(new Event('resize')); return true })()" >/dev/null
ab wait 300 >/dev/null
[[ "$(expanded)" == "false" ]] || { echo "setup: keyboard did not collapse the panel"; exit 2; }
set_goal_content 0 "z z" >/dev/null
cursor_in_goal 0 >/dev/null
run_menu "Give"
wait_for_log_contains "Give failed" 30000 >/dev/null
ab wait 500 >/dev/null
bar="$(js "document.querySelector('.mobile-panel-bar').innerText.replace(/\\s+/g,' ')")"
echo "after failing Give with keyboard up: expanded=$(expanded) bar=$bar"
[[ "$(expanded)" == "false" && "$bar" != *rror* && "$bar" != *ailed* ]] && bugs+=("Give error arrived with keyboard up but panel stayed collapsed, bar shows no error (bar: $bar)")

if (( ${#bugs[@]} )); then
  printf 'FAIL: %s\n' "${bugs[@]}"
  exit 1
fi
echo "OK: results expand / signal the collapsed panel"
exit 0
); then echo "PASS: a result or failure expands the collapsed phone panel"; else echo "FAIL: a result or failure expands the collapsed phone panel" >&2; failed=1; fi

# --- saving overrides keeps another tab's ---
if ( set +e
# Two tabs of / open. Tab A saves a shortcut override (Load = C-c C-y).
# Tab B, opened before that, then saves a different override (Auto = C-c C-j).
# Tab B writes its whole stale in-memory override set, so A's Load override
# is silently deleted from storage -- tab A still shows it as saved until reload.
KEY='agda-playground.shortcut-overrides.v1'
tabs_json() { ab tab list --json; }
first_tab() { tabs_json | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{console.log(JSON.parse(s).data.tabs[0].tabId)})'; }
extra_tabs() { tabs_json | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{console.log(JSON.parse(s).data.tabs.slice(1).map(t=>t.tabId).join(" "))})'; }

# Sets the draft of row `$1` to `$2` in the Settings > Commands panel and saves.
save_override() {
  local row_json val_json; row_json="$(json_string "$1")"; val_json="$(json_string "$2")"
  ab eval "(async () => {
    const sleep = ms => new Promise(r => setTimeout(r, ms))
    const settings = Array.from(document.querySelectorAll('button')).find(b => (b.getAttribute('aria-label') || b.textContent || '').trim() === 'Settings')
    settings.click(); await sleep(150)
    Array.from(document.querySelectorAll('.settings-segmented-control button')).find(b => b.textContent.trim() === 'Commands').click(); await sleep(150)
    const row = Array.from(document.querySelectorAll('.shortcut-settings-row')).find(r => r.querySelector('strong')?.textContent?.trim() === $row_json)
    if (!row) throw new Error('row missing ' + $row_json)
    const input = row.querySelector('input'); input.value = $val_json
    input.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: $val_json })); await sleep(100)
    Array.from(document.querySelectorAll('button')).find(b => b.textContent.trim() === 'Save shortcuts').click(); await sleep(150)
    const msg = document.querySelector('.settings-message')?.textContent.trim()
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
    return msg + ' | stored=' + localStorage.getItem('$KEY')
  })()" | tail -n 1
}

for id in $(extra_tabs); do ab tab close "$id" >/dev/null; done
TAB_A="$(first_tab)"
open_app >/dev/null
trap 'ab tab "$TAB_A" >/dev/null 2>&1; ab eval "localStorage.removeItem(\"$KEY\")" >/dev/null 2>&1; ab tab close tabb >/dev/null 2>&1' EXIT

ab tab new --label tabb "$APP_URL" >/dev/null
wait_for_app_ready
wait_for_button "Settings" 30000 >/dev/null

ab tab "$TAB_A" >/dev/null
echo "tab A: $(save_override Load 'C-c C-y')"
ab tab tabb >/dev/null
echo "tab B: $(save_override Auto 'C-c C-j')"
stored="$(ab eval "localStorage.getItem('$KEY')" | tail -n 1)"
echo "final stored: $stored"
if [[ "$stored" != *'C-c C-y'* ]]; then
  echo "FAIL: tab B's Save deleted tab A's saved Load override (stored: $stored)"
  exit 1
fi
echo "OK: both overrides kept"
exit 0
); then echo "PASS: saving overrides keeps another tab's"; else echo "FAIL: saving overrides keeps another tab's" >&2; failed=1; fi

exit "$failed"
