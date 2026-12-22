#!/usr/bin/env bash
# Settings has no Save button: a shortcut typed into its field is kept
# however the dialog is closed. Regression: closing it used to drop the text
# without a word. One that can't be used says why and holds the dialog open
# once. The Environment section switches Agda without losing the focus.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

KEY='agda-playground.shortcut-overrides.v1'
trap "ab set viewport 1280 720 >/dev/null 2>&1; ab eval \"localStorage.removeItem('$KEY')\" >/dev/null 2>&1 || true" EXIT

open_section() {
  ab eval "[...document.querySelectorAll('button')].find(b => b.getAttribute('aria-label') === 'Settings').click()" >/dev/null
  wait_until "Settings is open" "document.querySelector('#settings-tab-$1')" 5000
  ab eval "document.querySelector('#settings-tab-$1').click()" >/dev/null
  wait_until "$1 shows" "document.querySelector('#settings-panel-$1')" 5000
}

stored() { printf "(JSON.parse(localStorage.getItem('%s') ?? '{}').%s ?? '')" "$KEY" "$1"; }

ab set viewport 1280 720 >/dev/null
open_app >/dev/null

open_section shortcuts
ab fill '#shortcut-override-load' 'C-c C-g' >/dev/null
ab press Escape >/dev/null
wait_until "Escape closes Settings" "!document.querySelector('.settings-panel')" 5000
wait_until "the shortcut is saved" "$(stored load) === 'C-c C-g'" 5000
echo "PASS Escape keeps the shortcut being typed"

open_section shortcuts
ab fill '#shortcut-override-give' 'C-c C-y' >/dev/null
ab mouse move 5 300 >/dev/null; ab mouse down >/dev/null; ab mouse up >/dev/null
wait_until "a click outside closes Settings" "!document.querySelector('.settings-panel')" 5000
wait_until "the shortcut is saved" "$(stored give) === 'C-c C-y'" 5000
echo "PASS a click outside keeps the shortcut being typed"

open_section shortcuts
ab fill '#shortcut-override-refine' 'C-c C-c' >/dev/null
ab press Escape >/dev/null
wait_until "the dialog stays, with the reason" "document.querySelector('#shortcut-error-refine')?.textContent.includes('Case split') && document.activeElement.id === 'shortcut-override-refine'" 5000
wait_until "the reason is in view" "(() => {
  const body = document.querySelector('.settings-panel-body').getBoundingClientRect()
  const reason = document.querySelector('#shortcut-error-refine').getBoundingClientRect()
  return reason.top >= body.top && reason.bottom <= body.bottom
})()" 5000
wait_until "nothing is saved for it" "$(stored refine) === ''" 5000
ab press Escape >/dev/null
wait_until "closing again discards it" "!document.querySelector('.settings-panel')" 5000
echo "PASS a conflicting shortcut is explained before it is discarded"

open_section shortcuts
ab fill '.shortcut-settings-tools input' 'goal type' >/dev/null
wait_until "the search narrows the list" "(() => { const rows = [...document.querySelectorAll('.shortcut-settings-row strong')].map(e => e.textContent); return rows.length > 1 && rows.length < 8 && rows.every(r => /goal type/i.test(r)) })()" 5000
ab fill '.shortcut-settings-tools input' 'C-c C-g' >/dev/null
wait_until "a chord finds its shortcut" "[...document.querySelectorAll('.shortcut-settings-row strong')].map(e => e.textContent).join() === 'Load'" 5000
ab eval "document.querySelector('.shortcut-settings-row button').click()" >/dev/null
wait_until "Reset puts the default back" "$(stored load) === ''" 5000
ab press Escape >/dev/null
echo "PASS the list can be searched and one shortcut reset"

start_als
open_section environment
before="$(current_environment_label)"
ab focus '.settings-environments li:not(.current) button' >/dev/null
ab press Enter >/dev/null
wait_until "Agda switches" "document.querySelector('.agda-env-toggle').dataset.profileLabel !== $(json_string "$before")" 10000
start_als
wait_until "the focus stays in the dialog" "document.querySelector('.settings-panel').contains(document.activeElement)" 5000
ab press Escape >/dev/null
wait_until "Escape still closes it" "!document.querySelector('.settings-panel')" 5000
echo "PASS the environment can be switched from Settings"

ab set viewport 390 844 >/dev/null
open_section shortcuts
wait_until "the tabs share one row and leave the room to the list" "(() => {
  const tops = new Set([...document.querySelectorAll('.settings-panel [role=tab]')].map(t => Math.round(t.getBoundingClientRect().top)))
  const panel = document.querySelector('.settings-panel').getBoundingClientRect()
  const body = document.querySelector('.settings-panel-body')
  return tops.size === 1 && body.clientHeight / panel.height > .75 && body.scrollWidth <= body.clientWidth
})()" 5000
echo "PASS on a phone the list gets most of the dialog"

echo "browser-test-settings-autosave: PASS"
