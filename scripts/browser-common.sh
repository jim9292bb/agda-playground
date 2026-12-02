#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_URL="${APP_URL:-http://127.0.0.1:8099/}"
AGENT_BROWSER_RUNTIME="${AGENT_BROWSER_RUNTIME:-/tmp/agent-browser-runtime}"

if [[ -f /usr/share/nvm/init-nvm.sh ]]; then
  # shellcheck source=/usr/share/nvm/init-nvm.sh
  source /usr/share/nvm/init-nvm.sh
fi

json_string() {
  node -e 'process.stdout.write(JSON.stringify(process.argv[1]))' "$1"
}

json_file() {
  node -e 'process.stdout.write(JSON.stringify(require("fs").readFileSync(process.argv[1], "utf8")))' "$1"
}

ab() {
  XDG_RUNTIME_DIR="$AGENT_BROWSER_RUNTIME" agent-browser "$@"
}

# Waits for a freshly (re)loaded page to have mounted `selector`.
#
# Not `wait --load networkidle`: since agent-browser 0.4x that also tracks
# the ALS Web Worker's own traffic plus Vite's HMR connection, so the page
# never goes idle and every wait times out. The app-level readiness signals
# the tests actually need (Restart enabled, "Load finished." in the log) are
# polled separately by start_als / load_agda anyway.
wait_for_app_ready() {
  local selector="${1:-.cm-content}"
  ab wait --load load >/dev/null
  ab wait "$selector" >/dev/null
}

# Clears the given localStorage keys, then reloads so each test starts from
# a clean app state, even when the dev server has hot-reloaded between test
# runs. `ab reload` (rather than an in-page location.reload()) waits for the
# new navigation, so the next wait can't race against the old document.
reset_storage_and_reload() {
  local selector="$1"
  shift
  local keys_json
  keys_json="$(node -e 'console.log(JSON.stringify(process.argv.slice(1)))' "$@")"
  ab eval "(() => { for (const key of $keys_json) localStorage.removeItem(key) })()" >/dev/null
  ab reload >/dev/null
  wait_for_app_ready "$selector"
}

open_app() {
  ab open "$APP_URL"
  wait_for_app_ready
  # Clear shortcut overrides so tests don't inherit state from a previous test run.
  reset_storage_and_reload .cm-content 'agda-playground.shortcut-overrides.v1'
}

click_button() {
  local label="$1"
  # "Load" is no longer a standalone button; dispatch it via keyboard shortcut.
  if [[ "$label" == "Load" ]]; then
    press_agda_chord "l" "KeyL"
    return
  fi
  local label_json
  label_json="$(json_string "$label")"
  ab eval "(() => {
    const label = $label_json
    const button = Array.from(document.querySelectorAll('button, quiet-button'))
      .find(button => (button.textContent.trim() === label || (button.getAttribute('aria-label') || '').trim() === label)
        && !(button.disabled ?? button.hasAttribute('disabled')))
    if (!button) throw new Error('button not found: ' + label)
    button.click()
    return { ok: true, label }
  })()"
}

wait_for_button() {
  local label="$1"
  local timeout_ms="${2:-30000}"
  local elapsed=0
  while (( elapsed < timeout_ms )); do
    local found
    found="$(ab eval "(() => {
      const button = Array.from(document.querySelectorAll('button, quiet-button'))
        .find(button => (button.textContent.trim() === '$label' || (button.getAttribute('aria-label') || '').trim() === '$label')
          && !(button.disabled ?? button.hasAttribute('disabled')))
      return Boolean(button)
    })()")"
    if [[ "$found" == *"true"* ]]; then
      return 0
    fi
    ab wait 1000 >/dev/null
    elapsed=$((elapsed + 1000))
  done
  echo "Timed out waiting for button: $label" >&2
  return 1
}

start_als() {
  # ALS auto-starts on page load. Wait for it to become active.
  # Signal: the Restart button transitions from disabled to enabled.
  local timeout_ms=45000
  local elapsed=0
  while (( elapsed < timeout_ms )); do
    local enabled
    enabled="$(ab eval "(() => {
      // The side panel publishes ALS's status; on phones Restart itself is
      // only rendered while the status is opened.
      const panel = document.querySelector('[data-als-status]')
      if (panel) return panel.dataset.alsStatus === 'active'
      const btn = Array.from(document.querySelectorAll('button')).find(b => b.textContent.trim() === 'Restart')
      return btn ? !(btn.disabled ?? btn.hasAttribute('disabled')) : false
    })()")"
    if [[ "$enabled" == *"true"* ]]; then return 0; fi
    ab wait 500 >/dev/null
    elapsed=$(( elapsed + 500 ))
  done
  echo "Timed out waiting for ALS to become active (Restart button never enabled)" >&2
  return 1
}

set_editor_fixture() {
  local fixture="$1"
  local marker="${2:-}"
  local offset="${3:-0}"
  local source_json marker_json
  source_json="$(json_file "$ROOT_DIR/$fixture")"
  marker_json="$(json_string "$marker")"

  ab eval "(() => {
    const source = $source_json
    const marker = $marker_json
    const offset = Number($offset)
    const view = document.querySelector('.cm-content')?.cmTile?.view
    if (!view) return { ok: false, error: 'missing CodeMirror view' }
    const anchor = marker ? source.indexOf(marker) + offset : 0
    // No-op outside the /literate route; see literate-fence-guard.js.
    window.__agdaTestBypassFenceGuard = true
    view.dispatch({
      changes: { from: 0, to: view.state.doc.length, insert: source },
      selection: { anchor: Math.max(0, anchor) },
    })
    view.focus()
    return { ok: true, text: view.state.doc.toString(), cursor: view.state.selection.main.head }
  })()"
}

load_agda() {
  # Trigger Cmd_load via the C-c C-l keyboard chord.
  # The standalone Load button was removed; load is dispatched through the shortcut.
  local before_len
  before_len="$(ab eval "(() => (document.querySelector('.messages-panel')?.dataset.logContent ?? '').length)()")"
  # Observer must be registered BEFORE the dispatch so we cannot miss a fast load.
  _begin_load_wait
  press_agda_chord "l" "KeyL"
  _poll_load_completion "$before_len" 20000
}

# Register a MutationObserver on .messages-panel BEFORE triggering a load action.
# Must be called before the dispatch that starts the load.
_begin_load_wait() {
  ab eval "(() => {
    window.__loadWaitChanged = false
    const panel = document.querySelector('.messages-panel')
    if (panel) {
      const obs = new MutationObserver(() => {
        window.__loadWaitChanged = true
        obs.disconnect()
      })
      obs.observe(panel, { attributes: true, attributeFilter: ['data-log-content'] })
    }
  })()" >/dev/null
}

# Poll for "Load finished." / "Load failed." after _begin_load_wait + trigger.
_poll_load_completion() {
  local before_len="$1"
  local timeout_ms="${2:-20000}"
  local elapsed=0
  # loadAgdaFile() resets the log before appending new output, so the log can
  # temporarily become the same length as before_len. The MutationObserver set by
  # _begin_load_wait catches this reset; once __loadWaitChanged is true, the whole
  # log is checked (not just the tail from before_len).
  while (( elapsed < timeout_ms )); do
    local found
    found="$(ab eval "(() => {
      const log = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
      if (window.__loadWaitChanged || log.length !== Number('$before_len')) {
        return log.includes('Load finished.') || log.includes('Load failed.')
      }
      return false
    })()")"
    if [[ "$found" == *"true"* ]]; then return 0; fi
    ab wait 500 >/dev/null
    elapsed=$(( elapsed + 500 ))
  done
  echo "Timed out waiting for Load to complete" >&2
  return 1
}

_wait_for_load_completion() {
  local before_len="$1"
  local timeout_ms="${2:-20000}"
  _begin_load_wait
  _poll_load_completion "$before_len" "$timeout_ms"
}

# Waits for a Load command round-trip to complete.
# The IOTCM status <li> was removed from the UI; this now waits for
# "Load finished." or "Load failed." to appear in the messages log.
wait_for_iotcm_cycle() {
  local timeout_ms="${1:-20000}"
  local before_len
  before_len="$(ab eval "(() => (document.querySelector('.messages-panel')?.dataset.logContent ?? '').length)()")"
  _wait_for_load_completion "$before_len" "$timeout_ms"
}

wait_for_log_contains() {
  local needle_json timeout_ms elapsed
  needle_json="$(json_string "$1")"
  timeout_ms="${2:-30000}"
  elapsed=0
  while (( elapsed < timeout_ms )); do
    local found
    found="$(ab eval "(() => {
      const needle = $needle_json
      const text = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
      return text.includes(needle)
    })()")"
    if [[ "$found" == *"true"* ]]; then
      return 0
    fi
    ab wait 1000 >/dev/null
    elapsed=$((elapsed + 1000))
  done
  echo "Timed out waiting for log text: $1" >&2
  return 1
}

# wait_until <label> <JS expression> [timeout ms]: polls the page until the
# expression is true. Prefer it to a fixed `ab wait`: how long Agda takes
# depends on the machine. `doc` is the editor's text, `log` the Log's,
# `goals` how many goals the Goals panel lists.
wait_until() {
  local label="$1" expression="$2" timeout_ms="${3:-30000}"
  local deadline=$(( $(date +%s%3N) + timeout_ms ))
  while (( $(date +%s%3N) < deadline )); do
    if [[ "$(ab eval "(() => {
      const doc = document.querySelector('.cm-content')?.cmTile?.view?.state.doc.toString() ?? ''
      const log = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
      const goals = document.querySelectorAll('.goal-entry').length
      return Boolean($expression)
    })()" | tail -n 1)" == "true" ]]; then return 0; fi
    ab wait 200 >/dev/null
  done
  echo "Timed out waiting until $label" >&2
  return 1
}

wait_for_log_matches() {
  local pattern_json timeout_ms elapsed
  pattern_json="$(json_string "$1")"
  timeout_ms="${2:-30000}"
  elapsed=0
  while (( elapsed < timeout_ms )); do
    local found
    found="$(ab eval "(() => {
      const pattern = new RegExp($pattern_json, 'i')
      const text = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
      return pattern.test(text)
    })()")"
    if [[ "$found" == *"true"* ]]; then
      return 0
    fi
    ab wait 1000 >/dev/null
    elapsed=$((elapsed + 1000))
  done
  echo "Timed out waiting for log pattern: $1" >&2
  return 1
}

# Runs a prompted shortcut (Search about, Module contents, Why in scope, ...)
# at top level: moves the cursor to the start of the document -- outside any
# goal -- presses Ctrl-c + `key`, then types `input` into the command input
# panel. (A selection is never used as a command's input: with text selected
# the chords yield to copy/cut, as in agda-mode-vscode.)
# Picks the Agda environment whose deploy profile label contains `needle`
# from the side panel's environment menu (fails if the menu is disabled, as
# it is while ALS is downloading or stopping); prints the full profile label.
pick_environment() {
  local needle_json
  needle_json="$(json_string "$1")"
  ab eval "(async () => {
    const toggle = document.querySelector('.agda-env-toggle')
    if (!toggle) throw new Error('Environment menu not found')
    if (toggle.disabled) throw new Error('Environment menu is disabled')
    if (toggle.getAttribute('aria-expanded') !== 'true') toggle.click()
    await new Promise(r => setTimeout(r, 50))
    const option = Array.from(document.querySelectorAll('#agda-env-list [role=option]'))
      .find(o => o.dataset.profileLabel.includes($needle_json))
    if (!option) throw new Error('environment not found: ' + $needle_json)
    option.click()
    return option.dataset.profileLabel
  })()" | tail -n 1 | tr -d '"'
}

# Prints the deploy profile label of the environment currently selected.
current_environment_label() {
  ab eval "(() => document.querySelector('.agda-env-toggle')?.dataset.profileLabel ?? '')()" | tail -n 1 | tr -d '"'
}

run_toplevel_prompted_chord() {
  local key="$1" code="$2" input="$3"
  ab eval "(() => {
    const view = document.querySelector('.cm-content')?.cmTile?.view
    if (!view) throw new Error('missing CodeMirror view')
    view.dispatch({ selection: { anchor: 0 } })
    view.focus()
    return { ok: true }
  })()" >/dev/null
  press_agda_chord "$key" "$code" >/dev/null
  ab wait .command-input-panel >/dev/null
  submit_command_prompt "$input" >/dev/null
}

set_goal_content() {
  local index content_json
  index="$1"
  content_json="$(json_string "$2")"
  ab eval "(() => {
    const index = Number($index)
    const content = $content_json
    const view = document.querySelector('.cm-content')?.cmTile?.view
    if (!view) return { ok: false, error: 'missing CodeMirror view' }
    const doc = view.state.doc.toString()
    const holes = []
    let searchFrom = 0
    while (searchFrom < doc.length) {
      const from = doc.indexOf('{!', searchFrom)
      if (from < 0) break
      const close = doc.indexOf('!}', from + 2)
      if (close < 0) break
      holes.push({ from, innerFrom: from + 2, innerTo: close, to: close + 2 })
      searchFrom = close + 2
    }
    const hole = holes[index]
    if (!hole) return { ok: false, error: 'hole not found', index, holes: holes.length }
    const insert = ' ' + content + ' '
    view.dispatch({
      changes: { from: hole.innerFrom, to: hole.innerTo, insert },
      selection: { anchor: hole.innerFrom + insert.length - 1 },
    })
    view.focus()
    return { ok: true, text: view.state.doc.toString(), cursor: view.state.selection.main.head }
  })()"
}

cursor_in_goal() {
  local index
  index="${1:-0}"
  ab eval "(() => {
    const index = Number($index)
    const view = document.querySelector('.cm-content')?.cmTile?.view
    if (!view) return { ok: false, error: 'missing CodeMirror view' }
    const doc = view.state.doc.toString()
    const holes = []
    let searchFrom = 0
    while (searchFrom < doc.length) {
      const from = doc.indexOf('{!', searchFrom)
      if (from < 0) break
      const close = doc.indexOf('!}', from + 2)
      if (close < 0) break
      holes.push({ from, close })
      searchFrom = close + 2
    }
    const hole = holes[index]
    if (!hole) return { ok: false, error: 'hole not found', index, holes: holes.length }
    view.dispatch({ selection: { anchor: Math.max(hole.from + 3, hole.close) } })
    view.focus()
    return { ok: true, cursor: view.state.selection.main.head }
  })()"
}

press_agda_chord() {
  local key="$1"
  local code="${2:-Key${key^^}}"
  ab eval "(() => {
    const view = document.querySelector('.cm-content')?.cmTile?.view
    const target = document.querySelector('.cm-content')
    if (!view || !target) return { ok: false, error: 'missing editor' }
    view.focus()
    target.dispatchEvent(new KeyboardEvent('keydown', { key: 'c', code: 'KeyC', ctrlKey: true, bubbles: true, cancelable: true }))
    target.dispatchEvent(new KeyboardEvent('keydown', { key: '$key', code: '$code', ctrlKey: true, bubbles: true, cancelable: true }))
    return { ok: true, key: '$key', code: '$code' }
  })()"
}

editor_text() {
  ab eval "(() => document.querySelector('.cm-content')?.cmTile?.view?.state.doc.toString() ?? '')()"
}

log_text() {
  ab eval "(() => document.querySelector('.messages-panel')?.dataset.logContent ?? '')()"
}

assert_editor_contains() {
  local needle_json label
  needle_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const needle = $needle_json
    const text = document.querySelector('.cm-content')?.cmTile?.view?.state.doc.toString() ?? ''
    if (!text.includes(needle)) throw new Error('Editor does not contain: ' + needle)
    return { ok: true, contains: needle }
  })()"
  echo "PASS editor contains: $label"
}

assert_log_contains() {
  local needle_json label
  needle_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const needle = $needle_json
    const text = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
    if (!text.includes(needle)) throw new Error('Log does not contain: ' + needle)
    return { ok: true, contains: needle }
  })()"
  echo "PASS log contains: $label"
}

assert_queries_contains() {
  local needle_json label
  needle_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const needle = $needle_json
    const text = document.querySelector('.messages-panel')?.dataset.queryResults ?? ''
    if (!text.includes(needle)) throw new Error('Queries do not contain: ' + needle)
    return { ok: true, contains: needle }
  })()"
  echo "PASS queries contain: $label"
}

assert_command_prompt() {
  local label_json
  label_json="$(json_string "$1")"
  ab eval "(() => {
    const label = $label_json
    const panel = document.querySelector('.command-input-panel')
    const input = document.querySelector('#command-input')
    if (!panel) throw new Error('Command input panel is missing')
    if (!panel.textContent.includes(label)) throw new Error('Command input panel label mismatch: ' + panel.textContent)
    if (document.activeElement !== input) throw new Error('Command input is not focused')
    return { ok: true, label, text: panel.textContent.trim() }
  })()"
  echo "PASS command prompt focused: $1"
}

submit_command_prompt() {
  local content_json
  content_json="$(json_string "$1")"
  ab eval "(() => {
    const content = $content_json
    const input = document.querySelector('#command-input')
    const panel = document.querySelector('.command-input-panel')
    if (!input || !panel) throw new Error('Command input panel is missing')
    input.value = content
    input.dispatchEvent(new Event('input', { bubbles: true }))
    panel.requestSubmit()
    return { ok: true, content }
  })()"
}

cancel_command_prompt() {
  ab eval "(() => {
    const button = document.querySelector('.command-input-panel button[type=button]')
    if (!button) throw new Error('Cancel button is missing')
    button.click()
    return { ok: true }
  })()"
}

assert_no_command_prompt() {
  ab eval "(() => {
    if (document.querySelector('.command-input-panel')) throw new Error('Command input panel is still visible')
    return { ok: true }
  })()"
  echo "PASS command prompt hidden"
}

assert_editor_focused() {
  ab eval "(() => {
    const editor = document.querySelector('.cm-content')
    if (!editor?.contains(document.activeElement)) throw new Error('Editor is not focused')
    return { ok: true }
  })()"
  echo "PASS editor focused"
}

assert_active_goal_contains() {
  local needle_json label
  needle_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const needle = $needle_json
    const card = document.querySelector('.goal-entry.active')
    if (!card) throw new Error('Active goal entry is missing')
    const text = card.textContent
    if (!text.includes(needle)) throw new Error('Active goal card does not contain: ' + needle + '\\n' + text)
    return { ok: true, contains: needle, text: card.textContent.trim() }
  })()"
  echo "PASS active goal contains: $label"
}

assert_log_not_contains() {
  local needle_json label
  needle_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const needle = $needle_json
    const text = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
    if (text.includes(needle)) throw new Error('Log unexpectedly contains: ' + needle)
    return { ok: true, missing: needle }
  })()"
  echo "PASS log excludes: $label"
}

assert_log_not_matches() {
  local pattern_json label
  pattern_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const pattern = new RegExp($pattern_json, 'i')
    const text = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
    if (pattern.test(text)) throw new Error('Log unexpectedly matches: ' + pattern)
    return { ok: true, pattern: String(pattern) }
  })()"
  echo "PASS log does not match: $label"
}

assert_log_matches() {
  local pattern_json label
  pattern_json="$(json_string "$1")"
  label="${2:-$1}"
  ab eval "(() => {
    const pattern = new RegExp($pattern_json, 'i')
    const text = document.querySelector('.messages-panel')?.dataset.logContent ?? ''
    if (!pattern.test(text)) throw new Error('Log does not match: ' + pattern + '\\n' + text)
    return { ok: true, pattern: String(pattern) }
  })()"
  echo "PASS log matches: $label"
}
