#!/usr/bin/env bash
# Regressions for the Commands menu:
# - Ctrl-K inside the modal Settings dialog opened the menu behind it and
#   took focus out of the dialog (commands could then run behind it);
# - on a phone, opening the menu focused its search field, raising the
#   on-screen keyboard over the Goal commands at the end of the list.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

failed=0

if ( set +e
open_app >/dev/null
res="$(ab eval "(async () => {
  const settings = Array.from(document.querySelectorAll('button'))
    .find(b => b.textContent.trim() === 'Settings' || (b.getAttribute('aria-label') || '').trim() === 'Settings')
  settings.click()
  await new Promise(r => setTimeout(r, 200))
  const dialog = document.querySelector('.settings-panel[role=dialog]')
  if (!dialog) return 'no dialog'
  document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', code: 'KeyK', ctrlKey: true, bubbles: true, cancelable: true }))
  await new Promise(r => setTimeout(r, 200))
  if (!dialog.contains(document.activeElement)) return 'focus left the dialog: ' + document.activeElement.className
  if (document.querySelector('#commands-menu')) return 'the Commands menu opened behind the dialog'
  return 'ok'
})()")"
echo "Ctrl-K in Settings: $res"
[[ "$res" == '"ok"' ]]
); then echo "PASS: Ctrl-K inside a modal dialog does nothing"; else echo "FAIL: Ctrl-K inside a modal dialog does nothing" >&2; failed=1; fi

if ( set +e
trap 'ab set viewport 1280 720 >/dev/null 2>&1 || true' EXIT
open_app >/dev/null
ab set viewport 390 844 >/dev/null; ab wait 500 >/dev/null
ab eval "document.querySelector('.commands-menu-toggle').click()" >/dev/null
ab wait 400 >/dev/null
res="$(ab eval "(() => {
  const menu = document.querySelector('#commands-menu')
  if (!menu) return 'menu did not open'
  const a = document.activeElement
  if (a?.matches('input, textarea, [contenteditable=true]')) return 'a text field has focus: ' + a.outerHTML.slice(0, 60)
  if (!menu.contains(a)) return 'focus is outside the menu: ' + a?.tagName
  return 'ok'
})()")"
echo "phone Commands: $res"
[[ "$res" == '"ok"' ]]
); then echo "PASS: on a phone the Commands menu doesn't focus its search field"; else echo "FAIL: on a phone the Commands menu doesn't focus its search field" >&2; failed=1; fi

exit "$failed"
