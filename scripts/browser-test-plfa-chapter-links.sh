#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=scripts/browser-plfa-common.sh
source "$SCRIPT_DIR/browser-plfa-common.sh"

# Regression: PLFA's cross-chapter links (](/Naturals/#...)) went to the
# app's 404 page. They are generated as ?chapter=Naturals#... and open that
# chapter in place.

plfa_open_app
select_plfa_chapter "Induction" >/dev/null
ab wait 500 >/dev/null
href="$(ab eval "(() => {
  const a = [...document.querySelectorAll('.literate-cell a')].find(a => a.getAttribute('href')?.startsWith('?chapter=Naturals'))
  if (!a) return 'NONE'
  a.id = 'chapter-link'
  a.scrollIntoView()
  return a.getAttribute('href') })()")"
[[ "$href" != *NONE* ]] || { echo "FAIL: no ?chapter=Naturals link in Induction" >&2; exit 1; }
ab click '#chapter-link' >/dev/null
ab wait 1500 >/dev/null
[[ "$(ab eval "location.href")" == *'chapter=Naturals'* ]] || { echo "FAIL: the link did not go to ?chapter=Naturals" >&2; exit 1; }
assert_cell_contains 0 "data ℕ : Set where" "the link opens Naturals"
