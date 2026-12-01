#!/usr/bin/env bash
# Abort (C-c C-x C-a) gave no feedback at all. The WASM runtime doesn't
# preempt a pure computation, so Agda reads the abort only after the running
# command ends; the log now says what happened: nothing was running, the
# command was aborted, or it ran to the end (use Restart).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

open_app
start_als
set_editor_fixture "test-fixtures/agda/slow-compute.agda" >/dev/null
load_agda >/dev/null

press_abort() {
  ab eval "(() => {
    const target = document.querySelector('.cm-content')
    for (const [key, code] of [['c', 'KeyC'], ['x', 'KeyX'], ['a', 'KeyA']]) {
      target.dispatchEvent(new KeyboardEvent('keydown', { key, code, ctrlKey: true, bubbles: true, cancelable: true }))
    }
    return true
  })()" >/dev/null
}

# Nothing running.
cursor_in_goal 0 >/dev/null
press_abort
wait_for_log_contains "Abort: no command is running." 10000
echo "PASS Abort with nothing running says so"

# During a Compute: press Abort 200 ms after the Compute request goes out.
ab eval "(() => {
  const target = document.querySelector('.cm-content')
  const kd = (key, code) => target.dispatchEvent(new KeyboardEvent('keydown', { key, code, ctrlKey: true, bubbles: true, cancelable: true }))
  const orig = console.log
  let fired = false
  console.log = function (...args) {
    try {
      if (!fired && args[0] === '<--' && JSON.stringify(args[1] ?? '').includes('Cmd_compute')) {
        fired = true
        setTimeout(() => { kd('c', 'KeyC'); kd('x', 'KeyX'); kd('a', 'KeyA') }, 200)
      }
    } catch {}
    return orig.apply(this, args)
  }
  return true
})()" >/dev/null
press_agda_chord "n" "KeyN" >/dev/null
wait_for_log_matches "Aborted\\.|Abort: the command ran to the end" 30000
ab eval "(document.querySelector('.messages-panel')?.dataset.logContent ?? '').split('\\n').filter(l => /Abort|Compute/.test(l)).join(' | ')"
echo "PASS Abort during a Compute reports its outcome"

echo "browser-test-abort-feedback: PASS"
