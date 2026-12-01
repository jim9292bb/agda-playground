/**
 * Reactive state behind the Settings panel's shortcut-override editor:
 * the saved overrides, the in-progress drafts, and the status message.
 *
 * Panel visibility, focus restoration and running shortcuts stay in each
 * page, since those differ between the scratchpad and the notebook routes.
 */

import { createAgdaShortcutRegistry, validateAgdaShortcutOverrides } from './shortcuts'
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
  registry = $derived(createAgdaShortcutRegistry(this.overrides))
  draftValidation = $derived(validateAgdaShortcutOverrides(cleanShortcutOverrides(this.drafts)))

  #storageKey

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
    return saved
  }

  /** Says which saved overrides are not used, or ''. */
  get unusableMessage() {
    if (this.unusable.length === 0) return ''
    return `Saved shortcut overrides not in use because they conflict with other shortcuts: ${this.unusable.join(', ')}. Change them in Settings > Commands.`
  }

  /** Resets drafts to the saved overrides, e.g. when the panel opens --
   *  read again from storage, where another tab may have saved since. */
  beginEditing = () => {
    this.drafts = { ...this.#loadSaved() }
    this.message = this.unusableMessage
  }

  /**
   * Follows overrides another tab saves, so this tab runs them too and a
   * later Save here doesn't drop them.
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
    this.message = ''
  }

  /** @param {string} id */
  clearDraft = (id) => {
    const next = { ...this.drafts }
    delete next[id]
    this.drafts = next
    this.message = ''
  }

  save = () => {
    const cleaned = cleanShortcutOverrides(this.drafts)
    const validation = validateAgdaShortcutOverrides(cleaned)
    if (!validation.valid) {
      this.message = validation.errors.join(' ')
      return
    }

    this.overrides = cleaned
    this.unusable = []
    this.drafts = { ...cleaned }
    localStorage.setItem(this.#storageKey, JSON.stringify(cleaned))
    this.message = Object.keys(cleaned).length
      ? 'Shortcut overrides saved.'
      : 'Shortcut overrides cleared.'
  }

  reset = () => {
    this.overrides = {}
    this.unusable = []
    this.drafts = {}
    localStorage.removeItem(this.#storageKey)
    this.message = 'Shortcut overrides reset to defaults.'
  }
}
