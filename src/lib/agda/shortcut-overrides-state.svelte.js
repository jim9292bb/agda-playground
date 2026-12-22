/**
 * Reactive state behind the Settings dialog's shortcut list: the overrides
 * in use, the text in each field (drafts), and why a draft was not saved.
 *
 * There is no Save button. commit() saves the edited drafts when a field is
 * left, and finishEditing() when the dialog closes; a draft that can't be
 * used is rejected with its reason, and the shortcut keeps what it had.
 *
 * Panel visibility, focus restoration and running shortcuts stay in each
 * page, since those differ between the scratchpad and the notebook routes.
 */

import { agdaShortcutRegistry, createAgdaShortcutRegistry, validateAgdaShortcutOverrides } from './shortcuts'
import { cleanShortcutOverrides, loadShortcutOverrides, splitUsableShortcutOverrides } from './shortcut-overrides'

export class ShortcutOverridesState {
  /** @type {Record<string, string>} */
  overrides = $state({})
  /** @type {Record<string, string>} */
  drafts = $state({})
  message = $state('')
  /** Saved overrides not in use because they conflict: "Label (chord)".
   *  @type {string[]} */
  unusable = $state([])
  /** Why a draft was not saved, by shortcut id.
   *  @type {Record<string, string>} */
  rejected = $state({})
  registry = $derived(createAgdaShortcutRegistry(this.overrides))

  #storageKey
  /** Drafts changed since they were last saved or rejected.
   *  @type {Set<string>} */
  #edited = new Set()
  /** Saved overrides not in use. Kept in storage until they are edited.
   *  @type {Record<string, string>} */
  #unusableSaved = {}
  /** Closing was refused once, to show the rejected drafts. */
  #closeRefused = false

  /** @param {string} storageKey */
  constructor(storageKey) {
    this.#storageKey = storageKey
    this.drafts = { ...this.#loadSaved() }
    this.message = this.unusableMessage
  }

  /**
   * Reads the saved overrides and uses those that don't conflict; returns
   * all of them, for the drafts, where Settings shows the conflict.
   */
  #loadSaved() {
    const saved = loadShortcutOverrides(this.#storageKey)
    const { usable, unusable } = splitUsableShortcutOverrides(saved)
    this.overrides = usable
    this.unusable = unusable
    this.#unusableSaved = Object.fromEntries(
      Object.entries(cleanShortcutOverrides(saved)).filter(([id]) => !(id in usable)))
    return saved
  }

  /** Says which saved overrides are not used, or ''. */
  get unusableMessage() {
    if (this.unusable.length === 0) return ''
    return `Saved shortcut overrides not in use because they conflict with other shortcuts: ${this.unusable.join(', ')}. Change them in Settings > Shortcuts.`
  }

  /** Resets drafts to the saved overrides, e.g. when the panel opens --
   *  read again from storage, where another tab may have saved since. */
  beginEditing = () => {
    this.drafts = { ...this.#loadSaved() }
    this.rejected = {}
    this.#edited.clear()
    this.#closeRefused = false
    this.message = this.unusableMessage
  }

  /**
   * Follows overrides another tab saves, so this tab runs them too and a
   * later save here doesn't drop them.
   * @param {Window} win
   * @returns {() => void} stops watching
   */
  watchOtherTabs(win) {
    /** @param {StorageEvent} event */
    const listener = event => {
      if (event.key !== this.#storageKey) return
      this.#loadSaved()
    }
    win.addEventListener('storage', listener)
    return () => win.removeEventListener('storage', listener)
  }

  /**
   * @param {string} id
   * @param {string} value
   */
  setDraft = (id, value) => {
    this.drafts = { ...this.drafts, [id]: value }
    this.#edited.add(id)
    this.#closeRefused = false
    this.message = ''
    this.#setRejected(id, undefined)
  }

  /** Puts one shortcut back to its default. @param {string} id */
  clearDraft = (id) => {
    this.setDraft(id, '')
    this.commit()
  }

  /** @param {string} id @param {string | undefined} reason */
  #setRejected(id, reason) {
    const next = { ...this.rejected }
    if (reason === undefined) delete next[id]
    else next[id] = reason
    this.rejected = next
  }

  /**
   * Saves the edited drafts that can be used, and rejects the others.
   * Drafts rejected before are tried again: another edit may have freed
   * their chord (swapping two shortcuts takes two edits).
   */
  commit = () => {
    if (this.#edited.size === 0) return
    const drafts = cleanShortcutOverrides(this.drafts)
    /** @param {Record<string, string>} base @param {string[]} ids */
    const withDrafts = (base, ids) => {
      const next = { ...base }
      for (const id of ids) {
        if (drafts[id] === undefined) delete next[id]
        else next[id] = drafts[id]
      }
      return next
    }

    let pending = agdaShortcutRegistry.map(shortcut => shortcut.id)
      .filter(id => this.#edited.has(id) || id in this.rejected)
    let next = this.overrides
    const all = withDrafts(next, pending)
    if (validateAgdaShortcutOverrides(all).valid) {
      next = all
      pending = []
    }
    for (let progress = true; progress && pending.length;) {
      progress = false
      for (const id of pending) {
        const trial = withDrafts(next, [id])
        if (!validateAgdaShortcutOverrides(trial).valid) continue
        next = trial
        pending = pending.filter(other => other !== id)
        progress = true
      }
    }

    this.rejected = Object.fromEntries(pending.map(id =>
      [id, validateAgdaShortcutOverrides(withDrafts(next, [id])).errors.join(' ')]))
    for (const id of this.#edited) delete this.#unusableSaved[id]
    this.unusable = this.unusable.filter(name =>
      agdaShortcutRegistry.some(({ id, label }) => id in this.#unusableSaved && name === `${label} (${this.#unusableSaved[id]})`))
    this.#edited.clear()

    this.overrides = next
    const stored = { ...this.#unusableSaved, ...next }
    if (Object.keys(stored).length) localStorage.setItem(this.#storageKey, JSON.stringify(stored))
    else localStorage.removeItem(this.#storageKey)
    this.message = pending.length ? '' : 'Shortcuts saved.'
  }

  /**
   * Saves what is still being typed as the dialog closes.
   * @returns {boolean} false when a draft could not be saved and the user may
   *   not have seen why: the dialog should stay open this once
   */
  finishEditing = () => {
    this.commit()
    if (Object.keys(this.rejected).length === 0 || this.#closeRefused) return true
    this.#closeRefused = true
    this.message = 'Some shortcuts were not saved. Fix them, or close again to discard them.'
    return false
  }

  reset = () => {
    this.overrides = {}
    this.unusable = []
    this.#unusableSaved = {}
    this.drafts = {}
    this.rejected = {}
    this.#edited.clear()
    localStorage.removeItem(this.#storageKey)
    this.message = 'Shortcuts reset to defaults.'
  }
}
