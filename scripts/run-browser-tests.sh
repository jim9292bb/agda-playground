#!/usr/bin/env bash
# Runs the named browser tests one after another, carrying on past a failure,
# and ends with a summary. Each name is the part after `test:browser:` in
# package.json. The dev server must already be running.
#
# Each test's output goes to $BROWSER_TEST_RESULTS/<name>.log (default
# test-results/browser/); a failed test's output is also printed, and the page
# it stopped on is saved as <name>.png. A failure is not retried.
#
# Usage: scripts/run-browser-tests.sh core-commands literate-basic ...
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

if (( $# == 0 )); then
  echo "usage: $0 <test name>..." >&2
  exit 2
fi

results="${BROWSER_TEST_RESULTS:-$PWD/test-results/browser}"
mkdir -p "$results"

# Catch a renamed or mistyped test before spending minutes on the others.
for name in "$@"; do
  if ! node -e 'process.exit(require("./package.json").scripts["test:browser:" + process.argv[1]] ? 0 : 1)' "$name"; then
    echo "no such browser test: $name" >&2
    exit 2
  fi
done

failed=()
for name in "$@"; do
  started=$SECONDS
  if timeout --kill-after=10 "${BROWSER_TEST_TIMEOUT:-300}" npm run --silent "test:browser:$name" >"$results/$name.log" 2>&1; then
    echo "PASS $name ($((SECONDS - started))s)"
    rm -f "$results/$name.png"
    continue
  fi
  failed+=("$name")
  echo "FAIL $name ($((SECONDS - started))s)"
  sed 's/^/    /' "$results/$name.log"
  XDG_RUNTIME_DIR="${AGENT_BROWSER_RUNTIME:-/tmp/agent-browser-runtime}" \
    timeout 30 agent-browser screenshot "$results/$name.png" >/dev/null 2>&1 ||
    echo "    (no screenshot: the browser did not answer)"
done

echo
echo "$(($# - ${#failed[@]})) of $# browser tests passed"
if (( ${#failed[@]} )); then
  printf 'failed: %s\n' "${failed[*]}"
  exit 1
fi
