/**
 * Phones (see AgdaSidePanel's `mobile` mode): the editor sits over the Agda
 * panel, which shows Goals or Messages and can collapse to a one-line
 * summary. While the on-screen keyboard is up it collapses on its own, so
 * the editor keeps the room -- unless focus is inside the panel (typing
 * into a command's prompt), which keeps it open. Tapping the summary or the
 * chevron overrides that until the keyboard next opens or closes.
 */

/**
 * Whether an on-screen keyboard is taking up the bottom of the window: the
 * visual viewport (what's left above the keyboard) is much shorter than the
 * layout viewport. Zooming in with two fingers makes it shorter too, by the
 * zoom's scale, which is no keyboard.
 * @param {number} innerHeight window.innerHeight
 * @param {{ height: number, scale: number }} viewport window.visualViewport
 */
export function isKeyboardOpen(innerHeight, { height, scale }) {
  return innerHeight - height * scale > 150
}

export class MobilePanelState {
  /** @type {'goals' | 'messages'} */
  tab = $state('goals')
  keyboardOpen = $state(false)
  /** The user's own collapse choice; null follows the keyboard. */
  #collapsedOverride = $state(/** @type {boolean | null} */ (null))

  collapsed = $derived(this.#collapsedOverride ?? this.keyboardOpen)

  toggleCollapsed = () => {
    this.#collapsedOverride = !this.collapsed
  }

  expand = () => {
    this.#collapsedOverride = false
  }

  /** A command is asking for input: show its prompt. */
  showPrompt = () => {
    this.tab = 'goals'
    this.#collapsedOverride = false
  }

  /** A query result or diagnostic arrived: show it, even if the panel was
   *  collapsed (by hand or for the keyboard), or nothing visibly happens. */
  showMessages = () => {
    this.tab = 'messages'
    this.#collapsedOverride = false
  }

  /**
   * Follows the on-screen keyboard through `visualViewport`.
   * @param {Window} win
   * @returns {() => void} stops watching
   */
  watchKeyboard(win) {
    const viewport = win.visualViewport
    if (!viewport) return () => {}
    const update = () => {
      const open = isKeyboardOpen(win.innerHeight, viewport)
      if (open === this.keyboardOpen) return
      this.keyboardOpen = open
      const typingInPanel = Boolean(win.document.activeElement?.closest('.agda-side-panel'))
      this.#collapsedOverride = open && typingInPanel ? false : null
    }
    viewport.addEventListener('resize', update)
    update()
    return () => viewport.removeEventListener('resize', update)
  }
}
