#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
FIXTURES="$REPO_ROOT/test-fixtures/agda"

# shellcheck source=scripts/browser-literate-common.sh
source "$SCRIPT_DIR/browser-literate-common.sh"

# Regressions for opening files and for fence lines in notebook cells:
# - / : Foo.agda with "module Foo where" failed (the buffer is
#   /source.agda): the header is renamed to source; a .lagda.md was checked
#   as plain Agda: it is refused with a pointer to the Notebook.
# - / : Open kept the previous file's errors and log.
# - notebook: an opened .agda file became one prose cell: it is one code
#   cell.
# - notebook: a ``` line typed in a code cell ended the Agda block (and a
#   reload re-split the notebook); a plain ``` example in a markdown cell
#   was checked as Agda. Such lines are rewritten (-- ``` / ~~~).

ROOT_APP_URL="${APP_URL%literate}"
cells_json() {
  ab eval "JSON.stringify(Array.from(document.querySelectorAll('.literate-cell')).map(c => c.querySelector('.literate-cell-editor .cm-content')?.cmTile.view.state.doc.toString() ?? '[markdown]'))"
}

# --- / : Open ---
APP_URL="$ROOT_APP_URL" open_app
start_als
# Open used to keep the previous file's errors and log.
set_editor_fixture "test-fixtures/agda/error-not-in-scope.agda" >/dev/null
load_agda >/dev/null 2>&1 || true
wait_for_log_contains "Load failed" 30000
ab upload 'input[type=file]' "$FIXTURES/Foo.agda" >/dev/null
ab wait 800 >/dev/null
ab eval "(() => {
  const errorsTab = Array.from(document.querySelectorAll('.messages-tab-group .messages-tab')).find(b => b.textContent.trim().startsWith('Errors'))
  if (/\\d/.test(errorsTab?.textContent ?? '')) throw new Error('Errors tab still counts the previous file: ' + errorsTab.textContent)
  return { ok: true }
})()"
assert_log_not_contains "NotInScope" "Open clears the previous file's log"
assert_log_contains "File loaded into editor." "Open says the file was loaded"
assert_log_contains "top-level module Foo was renamed to source" "Open explains the renamed module"
assert_editor_contains "module source where" "the header is renamed"
load_agda
assert_log_not_contains "ModuleNameDoesntMatchFileName"
ab upload 'input[type=file]' "$FIXTURES/idN-auto.lagda.md" >/dev/null
ab wait 800 >/dev/null
assert_log_contains "open literate Agda (.lagda.md) in the Notebook" "/ refuses a literate file"

# --- notebook : Open a plain .agda file ---
literate_open_app
start_als
ab upload 'input[type=file]' "$FIXTURES/three-goals.agda" >/dev/null
wait_for_log_contains "File loaded into editor." 10000
cells="$(cells_json)"
[[ "$cells" == *'data N'* && "$cells" != *'[markdown]'* ]] || { echo "FAIL: an opened .agda file is not one code cell: $cells" >&2; exit 1; }
echo "PASS: an opened .agda file is one code cell"

# --- notebook : a ``` line in a code cell ---
literate_open_app
start_als
set_cell_content 0 'data N : Set where
  z : N
```
b : N
b = ?' >/dev/null
assert_cell_contains 0 $'z : N\n-- ```' "the fence line becomes a comment"
press_agda_chord_in_cell 0 "l" "KeyL" >/dev/null
wait_for_log_contains "Load finished." 60000
assert_cell_contains 0 'b = {!' "the code after it is checked"
ab wait 1000 >/dev/null
before="$(cell_count)"
ab reload >/dev/null
wait_for_app_ready .literate-cell
ab wait 500 >/dev/null
[[ "$(cell_count)" == "$before" ]] || { echo "FAIL: reload changed the cells: $before -> $(cell_count): $(cells_json)" >&2; exit 1; }
echo "PASS: a reload keeps the notebook's cells"

# --- notebook : a plain ``` example in a markdown cell ---
literate_open_app
start_als
ab eval "(() => document.querySelector('.literate-markdown-edit-btn').click())()" >/dev/null
ab wait 300 >/dev/null
ab eval "(() => { const v = document.querySelector('.literate-cell-markdown .cm-content').cmTile.view; v.dispatch({ changes: { from: 0, to: v.state.doc.length, insert: '# Setup\n\nInstall the tools first:\n\n\`\`\`\nnpm install --save my-tool\n\`\`\`\n\nThen read on.' } }) })()" >/dev/null
click_toolbar_button "✓ Done" >/dev/null
ab wait 300 >/dev/null
rendered="$(ab eval "(() => document.querySelector('.literate-markdown-content pre code')?.textContent ?? null)()")"
[[ "$rendered" == *'npm install'* ]] || { echo "FAIL: the example no longer renders as a code block: $rendered" >&2; exit 1; }
set_cell_content 0 $'data N : Set where\n  z : N' >/dev/null
press_agda_chord_in_cell 0 "l" "KeyL" >/dev/null
wait_for_log_matches "Load (finished|failed)" 60000
assert_log_contains "Load finished." "a plain code example in prose is not checked as Agda"
