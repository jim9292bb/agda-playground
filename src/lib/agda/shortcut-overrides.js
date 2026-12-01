/**
 * Pure helpers for user shortcut overrides persisted in localStorage.
 * Shared by the scratchpad route and the notebook routes, which differ
 * only in the storage key they pass in.
 */

import { agdaShortcutRegistry, validateAgdaShortcutOverrides } from './shortcuts'

const agdaShortcutIds = new Set(agdaShortcutRegistry.map(shortcut => shortcut.id))

/**
 * Reads saved overrides, tolerating missing storage and malformed data.
 * @param {string} storageKey
 * @returns {Record<string, string>}
 */
export function loadShortcutOverrides(storageKey) {
  if (typeof localStorage === 'undefined') return {}
  try {
    const raw = localStorage.getItem(storageKey)
    if (!raw) return {}
    const parsed = JSON.parse(raw)
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {}
    return Object.fromEntries(
      Object.entries(parsed)
        .filter(([, value]) => typeof value === 'string')
    )
  } catch {
    return {}
  }
}

/**
 * Trims values and drops empty entries and unknown shortcut ids.
 * @param {Record<string, string>} overrides
 * @returns {Record<string, string>}
 */
export function cleanShortcutOverrides(overrides) {
  return Object.fromEntries(
    Object.entries(overrides)
      .map(([id, value]) => [id, value.trim()])
      .filter(([id, value]) => agdaShortcutIds.has(id) && value)
  )
}

/**
 * Splits saved overrides into those that can be used and those that can't:
 * a chord saved before a new default took it (C-c C-=, C-c C-s) would be
 * ambiguous, and the chord table would silently run one of the two.
 * Overrides are taken in registry order while the set stays valid.
 * @param {Record<string, string>} overrides
 * @returns {{ usable: Record<string, string>, unusable: string[] }} unusable
 *   names each dropped override as "Label (chord)"
 */
export function splitUsableShortcutOverrides(overrides) {
  const cleaned = cleanShortcutOverrides(overrides)
  if (validateAgdaShortcutOverrides(cleaned).valid) return { usable: cleaned, unusable: [] }
  /** @type {Record<string, string>} */
  let usable = {}
  /** @type {string[]} */
  const unusable = []
  for (const shortcut of agdaShortcutRegistry) {
    const value = cleaned[shortcut.id]
    if (value === undefined) continue
    const next = { ...usable, [shortcut.id]: value }
    if (validateAgdaShortcutOverrides(next).valid) usable = next
    else unusable.push(`${shortcut.label} (${value})`)
  }
  return { usable, unusable }
}
