#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

# Regression: the chord matcher checked only the newest key against each
# chord's next step, ignoring the keys before it. C-x (which starts the
# Unicode lookup chord C-x =) followed by C-s completed C-c C-s and ran
# Solve constraints; C-x C-l ran Load. As in agda-mode-vscode and Emacs,
# only the exact key sequence may fire a command.

KEY='agda-playground.shortcut-overrides.v1'
ROOT_APP_URL="${APP_URL%literate}"

press_pair() { ab press "Control+$1" >/dev/null; ab wait 150 >/dev/null; ab press "Control+$2" >/dev/null; ab wait 3000 >/dev/null; }
focus_start() { ab eval "(() => { const v = ($1).cmTile.view; v.dispatch({ selection: { anchor: 0 } }); v.focus(); return true })()" >/dev/null; }

# --- / : C-x C-s does nothing ---
APP_URL="$ROOT_APP_URL" open_app
start_als
set_editor_fixture test-fixtures/agda/constraints-solve.agda >/dev/null
load_agda
before="$(editor_text)"
focus_start "document.querySelector('.cm-content')"
press_pair x s
if [[ "$(editor_text)" != "$before" ]]; then echo "FAIL: C-x C-s changed the code" >&2; exit 1; fi
assert_log_not_contains "Solve"
echo "PASS: C-x C-s runs no command on /"

# --- / : with Load rebound to C-x C-g, C-c C-g does nothing and C-x C-g loads ---
ab eval "localStorage.setItem('$KEY', JSON.stringify({ load: 'C-x C-g' })); true" >/dev/null
ab reload >/dev/null
wait_for_app_ready
start_als
set_editor_fixture test-fixtures/agda/plus-complete.agda >/dev/null
focus_start "document.querySelector('.cm-content')"
press_pair c g
assert_log_not_contains "Load"
press_pair x g
wait_for_log_contains "Load finished." 60000
ab eval "localStorage.removeItem('$KEY'); true" >/dev/null
echo "PASS: only the rebound C-x C-g runs Load"

# --- /literate : C-x C-l does nothing ---
literate_open_app
start_als
set_cell_content 0 $'data N : Set where\n  z : N\n' >/dev/null
focus_start "document.querySelectorAll('.literate-cell-editor .cm-content')[0]"
press_pair x l
assert_log_not_contains "Load"
echo "PASS: C-x C-l runs no command on /literate"
