#!/usr/bin/env bash
# Refine (C-c C-r) fills an empty goal of a function type with a plain
# lambda, and C-u C-c C-r with a pattern-matching one, which Case split can
# then split -- as in Emacs and agda-mode-vscode.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

open_app
start_als
set_editor_fixture "test-fixtures/agda/refine-pattern-lambda.agda" >/dev/null
load_agda >/dev/null

# New goals make the app Load again, which clears the log: wait for the text,
# then for that Load, so the next command finds its goal.
settled="log.includes('Load finished.') && !log.includes('Refine')"

cursor_in_goal 0 >/dev/null
press_agda_chord "r" "KeyR" >/dev/null
wait_until "Refine gives a plain lambda" "doc.includes('plain = λ x → {!') && $settled" 20000
echo "PASS Refine gives a plain lambda"

cursor_in_goal 1 >/dev/null
ab eval "document.querySelector('.cm-content').dispatchEvent(
  new KeyboardEvent('keydown', { key: 'u', code: 'KeyU', ctrlKey: true, bubbles: true, cancelable: true }))" >/dev/null
press_agda_chord "r" "KeyR" >/dev/null
wait_until "C-u Refine gives a pattern-matching lambda" "doc.includes(\"pattern' = λ { x → {!\") && $settled" 20000
echo "PASS C-u Refine gives a pattern-matching lambda"

set_goal_content 1 "x" >/dev/null
press_agda_chord "c" "KeyC" >/dev/null
wait_until "Case split splits the new lambda" "/true → \\{!/.test(doc) && /false → \\{!/.test(doc)" 20000
echo "PASS Case split splits the new lambda"

echo "browser-test-refine-pattern-lambda: PASS"
