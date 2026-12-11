#!/usr/bin/env bash
# Regressions for where the keyboard focus goes and what the page says:
# - focus fell to <body> after Clear (Queries), Restart, "More actions" items,
#   a notebook text block's Done and the Commands menu on a fresh /plfa;
# - a half-typed chord outlived leaving the editor and swallowed the next key;
# - the Settings tabs ignored the arrow keys, and Settings named /source.agda
#   on every route;
# - Copy said nothing, whether it worked or not;
# - the Examples button kept naming an example that had been edited away;
# - the tab's title stayed the notebook's after switching to the Playground;
# - picking an example right after typing: undo dropped what was typed too,
#   and the Queries tab kept showing the old source's results;
# - Settings showed the (always on) Unicode input as off, and named every
#   shortcut's controls just "Override" / "Clear";
# - typing in the command prompt made Svelte warn ownership_invalid_mutation.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"
ORIGIN="$(node -e 'process.stdout.write(new URL(process.argv[1]).origin)' "$APP_URL")"
trap 'ab set viewport 1280 720 >/dev/null 2>&1 || true' EXIT

js() { ab eval "$1" | tail -n 1; }
focus_on() { wait_until "the focus is on $1" "document.activeElement?.matches('$1')" 10000; echo "PASS: $2"; }
press_on() { ab eval "(() => { document.querySelector('$1').focus(); return true })()" >/dev/null; ab press Enter >/dev/null; }
# What the clipboard does is up to the browser, so stand in for it.
clipboard() { ab eval "(() => { Object.defineProperty(navigator, 'clipboard', { configurable: true, value: $1 }); return true })()" >/dev/null; }

# Leaving a page while its Agda starts can crash the tab (see
# browser-plfa-common.sh), so each page gets to finish that first.
open_notebook() { ab open "$ORIGIN/literate" >/dev/null; wait_for_app_ready .literate-cell; start_als; }

ab set viewport 1280 720 >/dev/null
open_app >/dev/null

# --- the Examples button
label="document.querySelector('.header-examples-label').textContent"
ab eval "(() => { document.querySelector('.header-examples-btn').click(); return true })()" >/dev/null
wait_until "the Examples menu is open" "document.querySelector('.header-examples-item')"
ab eval "(() => { [...document.querySelectorAll('.header-examples-item')].find(b => b.textContent.trim() === 'Query practice').click(); return true })()" >/dev/null
wait_until "the button names the example" "$label === 'Query practice'"
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.dispatch({ changes: { from: 0, insert: '-- mine\\n' } }); return true })()" >/dev/null
wait_until "the button says Examples again" "$label === 'Examples'"
echo "PASS: the Examples button names only an example that is in the editor"

# --- picking an example straight after typing, then undo
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.focus(); v.dispatch({ changes: { from: v.state.doc.length, insert: 'typed' }, userEvent: 'input.type' }); document.querySelector('.messages-tab:not(.active)')?.click(); [...document.querySelectorAll('.messages-tab')].find(b => b.textContent.trim().startsWith('Queries')).click(); return true })()" >/dev/null
ab eval "(() => { document.querySelector('.header-examples-btn').click(); return true })()" >/dev/null
wait_until "the Examples menu is open" "document.querySelector('.header-examples-item')"
ab eval "(() => { [...document.querySelectorAll('.header-examples-item')].find(b => b.textContent.trim() === 'Nat basics').click(); return true })()" >/dev/null
wait_until "the example is in" "$label === 'Nat basics'"
wait_until "the Log tab shows the example's note" "document.querySelector('.messages-tab.active')?.textContent.trim().startsWith('Log')" 3000
ab eval "(() => { document.querySelector('.cm-content').cmTile.view.focus(); return true })()" >/dev/null
ab press Control+z >/dev/null
wait_until "undo brings back what was typed" "doc.endsWith('typed')" 3000
echo "PASS: picking an example is one undo step of its own, and shows the Log"

# --- a chord given up by leaving the editor
set_editor_fixture test-fixtures/agda/plus-complete.agda >/dev/null
ab press Control+c >/dev/null
wait_until "the chord hint shows" "document.querySelector('.chord-hint')"
ab click .messages-panel >/dev/null
wait_until "the chord is given up" "!document.querySelector('.chord-hint')"
ab eval "(() => { document.querySelector('.cm-content').cmTile.view.focus(); return true })()" >/dev/null
ab press x >/dev/null
wait_until "the next key is typed" "doc.startsWith('x')" 5000
echo "PASS: leaving the editor gives up a half-typed chord"

# --- Copy
clipboard "{ writeText: async text => { window.copied = text } }"
press_on '[data-action=copy-code]'
wait_until "Copy says so" "document.querySelector('[data-action=copy-code]').textContent.trim() === 'Copied' && window.copied === doc"
wait_until "Copy is back" "document.querySelector('[data-action=copy-code]').textContent.trim() === 'Copy'"
clipboard "undefined"
press_on '[data-action=copy-code]'
wait_until "a failed Copy is in the log" "log.includes('Copy failed: ')"
echo "PASS: Copy says whether it worked"

# --- Settings
ab eval "(() => { [...document.querySelectorAll('button')].find(b => b.getAttribute('aria-label') === 'Settings').click(); return true })()" >/dev/null
wait_until "Settings is open" "document.querySelector('#settings-tab-general')"
[[ "$(js "document.querySelector('.settings-panel').textContent.includes('/source.agda')")" == true ]]
ab eval "(() => { document.querySelector('#settings-tab-general').focus(); return true })()" >/dev/null
ab press ArrowRight >/dev/null
wait_until "ArrowRight selects the next tab" "document.activeElement.id === 'settings-tab-editor' && document.querySelector('#settings-panel-editor')"
ab press End >/dev/null
wait_until "End selects the last tab" "document.activeElement.id === 'settings-tab-planned'"
ab press ArrowRight >/dev/null
wait_until "the tabs wrap around" "document.activeElement.id === 'settings-tab-general'"
[[ "$(js "document.querySelectorAll('.settings-panel [role=tab][tabindex=\"0\"]').length")" == 1 ]]
echo "PASS: the Settings tabs follow the arrow keys"
ab eval "(() => { document.querySelector('#settings-tab-editor').click(); return true })()" >/dev/null
wait_until "the Unicode input shows as on" "[...document.querySelectorAll('.settings-toggle-row')].find(r => r.textContent.includes('Unicode input'))?.querySelector('input').checked"
ab eval "(() => { document.querySelector('#settings-tab-commands').click(); return true })()" >/dev/null
wait_until "each shortcut's controls are named after it" "(() => {
  const names = [...document.querySelectorAll('.shortcut-settings-row')].flatMap(r => [...r.querySelectorAll('input, button')].map(e => e.getAttribute('aria-label')))
  return names.length > 4 && names.includes('Override Load shortcut') && names.includes('Clear Load override') && new Set(names).size === names.length
})()"
ab press Escape >/dev/null
echo "PASS: Settings shows the Unicode input as on and names each shortcut's controls"

# --- Clear, Restart
start_als
set_editor_fixture test-fixtures/agda/plus-complete.agda >/dev/null
load_agda >/dev/null
run_toplevel_prompted_chord n KeyN z
# A finished query hands the focus to the editor, after its result shows.
wait_until "the query is done" "document.querySelector('.messages-clear') && document.activeElement.matches('.cm-content')"
if ab console 2>/dev/null | grep -q ownership_invalid_mutation; then echo "FAIL: typing in the command prompt warns ownership_invalid_mutation" >&2; exit 1; fi
echo "PASS: the command prompt's input warns nothing"
press_on .messages-clear
focus_on '.messages-tab.active' "Clear leaves the focus on the Queries tab"
ab eval "(() => { [...document.querySelectorAll('.agda-status-btn')].find(b => b.textContent.trim() === 'Restart').focus()
  // The restart can be over before the next look at the page.
  const status = document.querySelector('[data-als-status]')
  new MutationObserver(() => { if (status.dataset.alsStatus !== 'active') window.restarted = true }).observe(status, { attributes: true })
  return true
})()" >/dev/null
ab press Enter >/dev/null
wait_until "Agda restarts" "window.restarted" 5000
start_als
focus_on .agda-status-btn "Restart keeps the focus"

# --- More actions, on a narrow screen
ab set viewport 400 800 >/dev/null
clipboard "{ writeText: async () => {} }"
wait_until "More actions shows" "document.querySelector('.editor-overflow-toggle')?.offsetWidth"
press_on .editor-overflow-toggle
wait_until "the menu is open" "document.activeElement.matches('.editor-overflow-item')"
ab press Enter >/dev/null
wait_until "the button says Copied" "document.querySelector('.editor-overflow-toggle').getAttribute('aria-label') === 'Copied'"
focus_on .editor-overflow-toggle "a More actions item leaves the focus on the button"
ab set viewport 1280 720 >/dev/null

# --- the notebooks
open_notebook
press_on .literate-markdown-edit-btn
wait_until "the block is being edited" "document.querySelector('.literate-markdown-done-btn')"
press_on .literate-markdown-done-btn
focus_on .literate-markdown-edit-btn "Done leaves the focus on the block's Edit button"
ab eval "(() => { [...document.querySelectorAll('button')].find(b => b.getAttribute('aria-label') === 'Settings').click(); return true })()" >/dev/null
wait_until "Settings names the notebook's file" "document.querySelector('.settings-panel')?.textContent.includes('/source.lagda.md')"
ab press Escape >/dev/null

wait_until "the notebook has its title" "document.title === 'Agda Notebook'"
ab eval "(() => { [...document.querySelectorAll('a')].find(a => a.textContent.trim() === 'Playground').click(); return true })()" >/dev/null
wait_until "the Playground has its own title" "location.pathname === '/' && document.title === 'Agda Playground'"
start_als
echo "PASS: the tab's title follows the app switcher"

# No block has been chosen yet, so the command has no editor to go back to.
open_notebook
press_on .commands-menu-toggle
wait_until "the Commands menu is open" "document.querySelector('.commands-menu-item')"
ab press ArrowDown >/dev/null
ab press Enter >/dev/null
wait_until "the Commands menu is closed" "!document.querySelector('.commands-menu-item')"
focus_on .commands-menu-toggle "a command run before any block was chosen leaves the focus on Commands"
