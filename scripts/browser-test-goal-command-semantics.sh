#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIXTURES="$(cd "$SCRIPT_DIR/../test-fixtures/agda" && pwd)"

# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

# Regressions for goal commands:
# - Give of "s {! z !}": Agda makes {! z !} a new goal, but the editor never
#   registered it (only a "?" triggered the reload);
# - after a Give in ?0, the Goals panel kept ?1's context "x : ?0";
# - Case split with empty input (split on the result, Emacs: "empty for
#   split on result") was refused by the prompt.

set_editor_text() {
  local src_json marker_json
  src_json="$(json_file "$1")"
  marker_json="$(json_string "${2:-}")"
  ab eval "(() => {
    const source = $src_json, marker = $marker_json
    const view = document.querySelector('.cm-content')?.cmTile?.view
    const anchor = marker ? source.indexOf(marker) + Number(${3:-0}) : 0
    view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: source }, selection: { anchor: Math.max(0, anchor) } })
    view.focus()
    return true
  })()" >/dev/null
}

wait_editor_contains() {
  local needle="$1" timeout="${2:-30000}" elapsed=0
  while (( elapsed < timeout )); do
    if [[ "$(editor_text)" == *"$needle"* ]]; then return 0; fi
    ab wait 500 >/dev/null; elapsed=$((elapsed+500))
  done
  return 1
}


failed=0

# --- Give with a {! !} inside registers the new goal ---
if ( set +e
# Give an outer goal whose content contains a `{! !}` hole. Agda creates a new
# interaction point for the inner hole (shown in the log as ?1 : N), but the
# editor never registers it: no goal marker, no Goals panel entry.

open_app
start_als
set_editor_text "$FIXTURES/give-nested-hole.agda" "{! s" 3
load_agda
press_agda_chord " " "Space" >/dev/null
wait_editor_contains 'g = s {! z !}' 20000 || { echo INCONCLUSIVE; exit 2; }
# allow any automatic reload / InteractionPoints processing to complete
ab wait 8000 >/dev/null
echo "log: $(log_text | tail -c 300)"
markers="$(ab eval "(() => [...document.querySelectorAll('.agda-hole[data-goal-id]')].map(e => e.dataset.goalId + ':' + e.textContent).join(','))()")"
panel="$(ab eval "(() => [...document.querySelectorAll('.goal-entry')].map(e => e.textContent.trim()).join(' | '))()")"
echo "editor: $(editor_text)"
echo "goal markers: $markers"
echo "goals panel: $panel"
if [[ "$markers" == '""' ]]; then
  echo "FAIL: after Give, the new inner hole '{! z !}' is not a registered goal (Agda reports it as a goal)"
  exit 1
fi
echo OK; exit 0
); then echo "PASS: Give with a {! !} inside registers the new goal"; else echo "FAIL: Give with a {! !} inside registers the new goal" >&2; failed=1; fi

# --- the Goals panel refreshes a goal's context after a Give ---
if ( set +e
# Goals panel keeps a goal's context from before a Give in another goal.

open_app
start_als
SRC="$(json_file "$FIXTURES/stale-goal-context.agda")"
ab eval "(() => { const v = document.querySelector('.cm-content').cmTile.view; v.dispatch({changes:{from:0,to:v.state.doc.length,insert:$SRC}}); v.focus(); return true })()" >/dev/null
load_agda
ab wait 1500
# Put the cursor in ?1 so the panel fetches its context in the background.
cursor_in_goal 1 >/dev/null
ab wait 3000
before="$(ab eval "document.querySelector('.goal-entry.active')?.textContent ?? ''")"
echo "Active goal before Give: $before"
case "$before" in *"x : ?0"*) ;; *) echo "setup failed: context of ?1 not 'x : ?0'"; exit 2;; esac

# Give N to ?0.
set_goal_content 0 "N" >/dev/null
press_agda_chord " " "Space"
wait_for_log_contains "Give finished." 15000 >/dev/null || true
ab wait 1000
# Back into the remaining goal ?1 (still ?1: Agda keeps ids after Give).
cursor_in_goal 0 >/dev/null
ab wait 3000
editor="$(editor_text)"
after="$(ab eval "document.querySelector('.goal-entry.active')?.textContent ?? ''")"
echo "Editor: $editor"
echo "Active goal after Give: $after"
case "$editor" in *"test = N ,"*) ;; *) echo "setup failed: Give did not fill ?0"; exit 2;; esac

# Ground truth: ask Agda directly (C-c C-, shows it in the Queries panel).
press_agda_chord "," "Comma"
ab wait 3000
queries="$(ab eval "document.querySelector('.messages-panel')?.dataset.queryResults ?? ''")"
echo "Agda's own C-c C-, answer: $queries"

case "$after" in
  *"x : ?0"*) echo "FAIL: Goals panel still shows context 'x : ?0' (a goal that no longer exists) after Give; Agda says x : N"; exit 1;;
esac
echo "OK: context refreshed"
exit 0
); then echo "PASS: the Goals panel refreshes a goal's context after a Give"; else echo "FAIL: the Goals panel refreshes a goal's context after a Give" >&2; failed=1; fi

# --- Case split with empty input splits on the result ---
if ( set +e
# Case split (C-c C-c) on an EMPTY goal of record type (copattern / "split on
# result"). Emacs prompts "pattern variables to case (empty for split on
# result)" and sends Cmd_make_case with ""; agda-mode-vscode
# (State__Command.res:218-220) sends Case(goal) when the prompt is empty.
# The app's prompt refuses empty input ("Enter an expression before
# submitting.", command-input-state.svelte.js:101-104), so result splitting
# is unreachable: the goal stays `r = {!   !}` and no command is sent.

open_app >/dev/null
start_als
set_editor_text "$FIXTURES/split-on-result.agda"
load_agda >/dev/null
[[ "$(editor_text)" == *'r = {!   !}'* ]] || { echo "INCONCLUSIVE: load did not expand goal"; exit 2; }
cursor_in_goal 0 >/dev/null
press_agda_chord "c" "KeyC" >/dev/null
ab wait .command-input-panel >/dev/null || { echo "INCONCLUSIVE: no prompt"; exit 2; }
submit_command_prompt "" >/dev/null 2>&1 || true
ab wait 8000 >/dev/null
text="$(editor_text)"
err="$(ab eval "(() => document.querySelector('.command-input-panel')?.textContent ?? '')()")"
echo "editor: $text"
echo "prompt panel: $err"
echo "log tail: $(log_text | tail -c 200)"
if [[ "$text" == *'r = {!   !}'* && "$text" != *' r = '* ]]; then
  echo "FAIL: empty Case split input (split on result) is refused; no Cmd_make_case sent, goal unchanged"
  exit 1
fi
echo OK; exit 0
); then echo "PASS: Case split with empty input splits on the result"; else echo "FAIL: Case split with empty input splits on the result" >&2; failed=1; fi

exit "$failed"
