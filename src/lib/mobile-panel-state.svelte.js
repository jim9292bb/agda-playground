import { tick } from 'svelte'
import { EditorView } from '@codemirror/view'

/**
 * Phones (see AgdaSidePanel's `mobile` mode): the editor sits over the Agda
 * panel, which shows Goals or Messages and can collapse to a one-line
 * summary. While the on-screen keyboard is up it collapses on its own, so
 * the editor keeps the room -- unless focus is inside the panel (typing
 * into a command's prompt), which keeps it open. Tapping the summary or the
 * chevron overrides that until the keyboard next opens or closes; the
 * keyboard stays up.
 *
 * The keyboard covers the bottom of the page without making it any shorter,
 * and the browser may scroll what's left up to show the cursor. So while it
 * is up, `--visible-top` and `--visible-height` on the root element say which
 * part of the page can be seen, and the page and its dialogs fit in there.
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

/** How long the keyboard has to be away to count as closed. */
export const KEYBOARD_CLOSE_MS = 200

/** How long the keyboard coming back leaves a new result open: running a
 *  prompt's command puts it away and back while the result arrives. */
const RESULT_KEPT_MS = 1000

/** Scrolls the cursor of the editor being typed in into view. @param {Document} doc */
function showCursor(doc) {
  const editor = /** @type {HTMLElement | null | undefined} */ (doc.activeElement?.closest('.cm-editor'))
  const view = editor && EditorView.findFromDOM(editor)
  view?.dispatch({ effects: EditorView.scrollIntoView(view.state.selection.main.head, { yMargin: 20 }) })
}

export class MobilePanelState {
  /** @type {'goals' | 'messages'} */
  tab = $state('goals')
  keyboardOpen = $state(false)
  /** The user's own collapse choice; null follows the keyboard. */
  #collapsedOverride = $state(/** @type {boolean | null} */ (null))

  #resultShownAt = -Infinity

  /** The page whose keyboard is followed. @type {Document | null} */
  #document = null

  collapsed = $derived(this.#collapsedOverride ?? this.keyboardOpen)

  /** @param {boolean} collapsed */
  #setCollapsed(collapsed) {
    this.#collapsedOverride = collapsed
    // Above a keyboard the editor has little room left for the cursor.
    const doc = this.#document
    if (this.keyboardOpen && doc) void tick().then(() => showCursor(doc))
  }

  toggleCollapsed = () => {
    this.#setCollapsed(!this.collapsed)
  }

  expand = () => {
    this.#setCollapsed(false)
  }

  /** A command is asking for input: show its prompt. */
  showPrompt = () => {
    this.tab = 'goals'
    this.#setCollapsed(false)
  }

  /** A query result or diagnostic arrived: show it, even if the panel was
   *  collapsed (by hand or for the keyboard), or nothing visibly happens. */
  showMessages = () => {
    this.tab = 'messages'
    this.#resultShownAt = Date.now()
    this.#setCollapsed(false)
  }

  /**
   * Follows the on-screen keyboard through `visualViewport`.
   * @param {Window} win
   * @returns {() => void} stops watching
   */
  watchKeyboard(win) {
    const viewport = win.visualViewport
    if (!viewport) return () => {}
    this.#document = win.document
    const root = win.document.documentElement.style
    let visibleHeight = 0
    /** @type {ReturnType<typeof setTimeout> | undefined} */
    let closing
    /** @param {boolean} open */
    const apply = (open) => {
      // Zoomed in, the page moves under the fingers: leave it alone.
      const height = open && viewport.scale < 1.01 ? viewport.height : 0
      if (height) {
        root.setProperty('--visible-top', `${viewport.offsetTop}px`)
        root.setProperty('--visible-height', `${height}px`)
      } else {
        root.removeProperty('--visible-top')
        root.removeProperty('--visible-height')
      }
      if (height !== visibleHeight) {
        visibleHeight = height
        if (height) void tick().then(() => showCursor(win.document))
      }
      if (open === this.keyboardOpen) return
      this.keyboardOpen = open
      const typingInPanel = Boolean(win.document.activeElement?.closest('.agda-side-panel'))
      const resultJustShown = Date.now() - this.#resultShownAt < RESULT_KEPT_MS
      this.#collapsedOverride = open && (typingInPanel || resultJustShown) ? false : null
    }
    const update = () => {
      const open = isKeyboardOpen(win.innerHeight, viewport)
      const wasClosing = closing !== undefined
      clearTimeout(closing)
      closing = undefined
      // Running a prompt's command moves the focus back to the editor, which
      // puts the keyboard away for a moment: don't lay the page out twice.
      if (!open && this.keyboardOpen) {
        closing = setTimeout(() => { closing = undefined; apply(false) }, KEYBOARD_CLOSE_MS)
        return
      }
      apply(open)
      // The panel may have opened over the cursor before the editor had the
      // focus back.
      if (open && wasClosing) void tick().then(() => showCursor(win.document))
    }
    viewport.addEventListener('resize', update)
    viewport.addEventListener('scroll', update)
    update()
    return () => {
      clearTimeout(closing)
      viewport.removeEventListener('resize', update)
      viewport.removeEventListener('scroll', update)
      root.removeProperty('--visible-top')
      root.removeProperty('--visible-height')
    }
  }
}
