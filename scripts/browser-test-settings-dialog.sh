#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/browser-common.sh
source "$SCRIPT_DIR/browser-common.sh"

open_app

wait_for_button "Settings" 30000

ab eval "(async () => {
  const settings = Array.from(document.querySelectorAll('button'))
    .find(button => button.textContent.trim() === 'Settings' || (button.getAttribute('aria-label') || '').trim() === 'Settings')
  if (!settings) throw new Error('Settings button missing')
  const header = settings.closest('.header')
  if (!header) throw new Error('Settings button should be in the header')
  const about = Array.from(header.querySelectorAll('button')).find(b => (b.getAttribute('aria-label') || b.textContent).trim() === 'About')
  if (!about) throw new Error('About button missing next to Settings in the header')
  settings.click()
  await new Promise(r => setTimeout(r, 100))

  const panel = document.querySelector('.settings-panel')
  if (!panel) throw new Error('Settings panel missing')
  if (panel.getAttribute('role') !== 'dialog') throw new Error('Settings panel is not a dialog')
  const panelBox = panel.getBoundingClientRect()
  const panelCenterX = panelBox.left + panelBox.width / 2
  const panelCenterY = panelBox.top + panelBox.height / 2
  if (Math.abs(panelCenterX - window.innerWidth / 2) > 2 || Math.abs(panelCenterY - window.innerHeight / 2) > 2) {
    throw new Error('Settings panel is not centered')
  }

  const body = document.querySelector('.settings-panel-body')
  if (!body) throw new Error('Settings panel body missing')
  const bodyStyle = getComputedStyle(body)
  if (bodyStyle.overflowY !== 'auto') throw new Error('Settings panel body is not scrollable')

  const main = document.querySelector('.settings-panel-main')
  if (!main) throw new Error('Settings panel main layout missing')
  const mainStyle = getComputedStyle(main)
  const columns = mainStyle.gridTemplateColumns.split(' ')
  if (columns[0] !== '150px' || columns.length < 2) {
    throw new Error('Settings panel should use a fixed left segmented-control column')
  }

  const segmented = document.querySelector('.settings-segmented-control')
  if (!segmented) throw new Error('Settings segmented control missing')
  const segmentedStyle = getComputedStyle(segmented)
  if (segmentedStyle.overflowY !== 'auto') {
    throw new Error('Settings segmented control is not vertically scrollable')
  }

  const title = document.querySelector('#settings-panel-title')
  if (!title || title.textContent.trim() !== 'Settings') {
    throw new Error('Settings dialog title missing')
  }

  const segmentLabels = Array.from(document.querySelectorAll('.settings-segmented-control button'))
    .map(button => button.textContent.trim())
  const expectedSegments = ['General', 'Shortcuts', 'Environment']
  const missingSegments = expectedSegments.filter(section => !segmentLabels.includes(section))
  if (missingSegments.length) {
    throw new Error('Missing settings segments: ' + missingSegments.join(', '))
  }

  if (!document.querySelector('#settings-panel-general')) throw new Error('Settings should open on the General segment')
  const dead = panel.querySelectorAll('select:disabled').length
  if (dead) throw new Error('General shows selects that cannot be used: ' + dead)

  document.querySelector('#settings-tab-environment').click()
  await new Promise(r => setTimeout(r, 100))
  const current = document.querySelector('.settings-environments [aria-current=true]')
  if (!current?.textContent.includes('Agda 2.')) throw new Error('The current environment is not shown')

  document.querySelector('#settings-tab-shortcuts').click()
  await new Promise(r => setTimeout(r, 100))
  if (!document.querySelector('#settings-panel-shortcuts')) throw new Error('Shortcuts section missing')

  const rows = Array.from(document.querySelectorAll('.shortcut-settings-row'))
  const labels = rows.map(row => row.querySelector('strong')?.textContent?.trim())
  const expected = ['Load', 'Give', 'Case split', 'Goal type', 'Why in scope']
  const missing = expected.filter(label => !labels.includes(label))
  if (missing.length) throw new Error('Missing shortcut settings rows: ' + missing.join(', '))

  return {
    ok: true,
    rows: rows.length,
    centered: true,
    segments: segmentLabels,
    layout: mainStyle.gridTemplateColumns,
    segmentedOverflowY: segmentedStyle.overflowY,
    overflowY: bodyStyle.overflowY,
  }
})()"

echo "PASS settings dialog shows its sections"

ab eval "(async () => {
  const close = document.querySelector('.settings-close-button')
  if (!close) throw new Error('Settings close button missing')
  close.click()
  await new Promise(r => setTimeout(r, 100))
  if (document.querySelector('.settings-panel')) throw new Error('Settings panel is still visible')
  return { ok: true }
})()"

echo "PASS settings dialog closes"
echo "browser-test-settings-dialog: PASS"
