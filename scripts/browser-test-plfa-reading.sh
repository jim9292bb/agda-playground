#!/usr/bin/env bash
set -euo pipefail

# Reading PLFA: a chapter opens at its start, a link to a heading of another
# chapter opens it there and Back returns to the place that was left; the
# chapters' {#id} and <!-- notes --> are not shown; the Chapters menu works
# from the keyboard.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-plfa-common.sh
source "$SCRIPT_DIR/browser-plfa-common.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
js() { ab eval "$1" | tail -n 1; }
title_is() { wait_until "$1 is open" "document.querySelector('.literate-markdown-content h1')?.textContent.startsWith('$1')"; }
near_top="const box = document.querySelector('.editor-wrap').getBoundingClientRect()
  const near = el => { const y = el?.getBoundingClientRect().top - box.top; return y >= -2 && y < 80 }"

plfa_open_app
select_plfa_chapter "Lists" >/dev/null
title_is Lists
js "(() => { const w = document.querySelector('.editor-wrap'); w.scrollTop = w.scrollHeight; return true })()" >/dev/null
select_plfa_chapter "Connectives" >/dev/null
title_is Connectives
wait_until "Connectives is at its start" "document.querySelector('.editor-wrap').scrollTop === 0" 5000
echo "PASS: a chapter opens at its start"
[[ "$(js "document.querySelector('.literate-cells').textContent.includes('<!--')")" == "false" ]] || fail "an HTML comment is shown"
select_plfa_chapter "Naturals" >/dev/null
title_is Naturals
[[ "$(js "[...document.querySelectorAll('.literate-markdown-content :is(h1,h2,h3)')].some(h => h.textContent.includes('{#'))")" == "false" ]] || fail "a heading shows its {#id}"
echo "PASS: {#id} and comments are not shown"

# A link to a heading, and back.
select_plfa_chapter "Induction" >/dev/null
title_is Induction
left="$(js "(() => {
  const a = [...document.querySelectorAll('.literate-cell a')].find(a => a.getAttribute('href') === '?chapter=Naturals#Bin')
  if (!a) return 'none'
  a.id = 'link-under-test'
  a.scrollIntoView({ block: 'center' })
  return Math.round(document.querySelector('.editor-wrap').scrollTop)
})()")"
[[ "$left" != '"none"' ]] || fail "no link to Naturals#Bin in Induction"
ab click '#link-under-test' >/dev/null
title_is Naturals
wait_until "the Bin heading is at the top" "(() => { $near_top; return near(document.querySelector('[data-anchor=Bin]')) })()" 5000
[[ "$(js "location.search + location.hash")" == '"?chapter=Naturals#Bin"' ]] || fail "the URL doesn't name the heading: $(js "location.href")"
echo "PASS: a link opens the other chapter at its heading"
ab back >/dev/null
title_is Induction
wait_until "the place in Induction is back" "Math.abs(document.querySelector('.editor-wrap').scrollTop - $left) < 60" 5000
echo "PASS: Back returns to the place that was left"

# A heading without {#id}, from the URL.
ab open "${APP_URL}?chapter=Relations#even-and-odd" >/dev/null
wait_for_app_ready .literate-cell
title_is Relations
wait_until "the heading named by the URL is at the top" "(() => { $near_top; return near(document.querySelector('[data-anchor=even-and-odd]')) })()" 8000
echo "PASS: ?chapter=...#heading opens there"

# The menu, from the keyboard.
js "(() => { document.querySelector('.header-examples-btn').focus(); return true })()" >/dev/null
ab press Enter >/dev/null
wait_until "the current chapter's item has the focus" "document.activeElement?.textContent.trim().startsWith('Relations') && document.activeElement.getAttribute('role') === 'menuitem'" 5000
ab press ArrowDown >/dev/null
[[ "$(js "document.activeElement.textContent.trim()")" == *Equality* ]] || fail "ArrowDown went to $(js "document.activeElement.textContent.trim()")"
ab press Escape >/dev/null
wait_until "Escape closes the menu and returns to the button" "!document.querySelector('.header-examples-menu') && document.activeElement?.classList.contains('header-examples-btn')" 5000
ab press ArrowDown >/dev/null
wait_until "ArrowDown opens it" "document.activeElement?.getAttribute('role') === 'menuitem'" 5000
ab press ArrowDown >/dev/null
ab press Enter >/dev/null
title_is Equality
[[ "$(js "document.activeElement?.classList.contains('header-examples-btn')")" == "true" ]] || fail "picking a chapter lost the focus"
echo "PASS: the Chapters menu works from the keyboard"

echo "PASS: plfa-reading"
