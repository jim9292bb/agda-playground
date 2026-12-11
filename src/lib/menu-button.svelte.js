import { tick } from 'svelte'

/**
 * A button that opens a `role="menu"` list, with the keyboard behaviour that
 * role promises (WAI-ARIA menu button): opening moves focus to the current
 * item, arrows / Home / End move between items, Escape closes and returns to
 * the button, Tab closes and goes on.
 */
export class MenuButton {
  open = $state(false)
  /** @type {HTMLButtonElement | undefined} */
  button = $state()
  /** @type {HTMLElement | undefined} */
  menu = $state()

  toggle = () => {
    if (this.open) this.close()
    else void this.show()
  }

  async show() {
    this.open = true
    await tick()
    this.#place()
    const items = this.#items()
    const current = items.find(item => item.classList.contains('active')) ?? items[0]
    current?.focus()
    current?.scrollIntoView({ block: 'nearest' })
  }

  /** @param {{ restoreFocus?: boolean }} [options] */
  close = ({ restoreFocus = true } = {}) => {
    this.open = false
    if (restoreFocus) this.button?.focus()
  }

  /** @param {KeyboardEvent} event */
  onButtonKeydown = event => {
    if (event.key !== 'ArrowDown' || this.open) return
    event.preventDefault()
    void this.show()
  }

  /** @param {KeyboardEvent} event */
  onMenuKeydown = event => {
    if (event.key === 'Tab') {
      this.close()
      return
    }
    const items = this.#items()
    const index = items.indexOf(/** @type {HTMLElement} */ (document.activeElement))
    /** @type {Record<string, () => void>} */
    const keys = {
      Escape: () => this.close(),
      ArrowDown: () => items[(index + 1) % items.length]?.focus(),
      ArrowUp: () => items[index <= 0 ? items.length - 1 : index - 1]?.focus(),
      Home: () => items[0]?.focus(),
      End: () => items.at(-1)?.focus(),
    }
    if (!Object.hasOwn(keys, event.key)) return
    event.preventDefault()
    event.stopPropagation()
    keys[event.key]()
  }

  /**
   * Pins the menu under its button with `position: fixed`, at most as tall as
   * the room left below it. Positioned in the page instead, it hung out of
   * whatever pane holds the button (on a phone, the notebook pane above the
   * Agda panel), and moving to its last item scrolled that pane -- toolbar,
   * button and all -- out of sight.
   */
  #place() {
    const menu = this.menu, button = this.button
    if (!menu || !button) return
    const at = button.getBoundingClientRect()
    const top = at.bottom + 4
    menu.style.position = 'fixed'
    menu.style.top = `${top}px`
    menu.style.maxHeight = `${Math.max(120, Math.min(window.innerHeight * 0.7, window.innerHeight - top - 8))}px`
    const width = menu.getBoundingClientRect().width
    menu.style.left = `${Math.max(4, Math.min(at.left, window.innerWidth - width - 4))}px`
  }

  #items() {
    return /** @type {HTMLElement[]} */ ([...(this.menu?.querySelectorAll('[role="menuitem"]') ?? [])])
  }
}
