/// <reference types="vitest/globals" />

import { KEYBOARD_CLOSE_MS, MobilePanelState, isKeyboardOpen } from './mobile-panel-state.svelte'

/** A window whose visual viewport can be shrunk by a fake on-screen keyboard. */
function fakeWindow() {
  /** @type {(() => void) | undefined} */
  let onResize
  /** @type {Record<string, string>} */
  const visible = {}
  const win = {
    innerHeight: 844,
    visualViewport: {
      height: 844,
      offsetTop: 0,
      scale: 1,
      /** @param {string} _type @param {() => void} fn */
      addEventListener: (type, fn) => { if (type === 'resize') onResize = fn },
      removeEventListener: () => { onResize = undefined },
    },
    document: {
      activeElement: /** @type {{ closest: (s: string) => unknown } | null} */ (null),
      documentElement: {
        style: {
          setProperty: (/** @type {string} */ name, /** @type {string} */ value) => { visible[name] = value },
          removeProperty: (/** @type {string} */ name) => { delete visible[name] },
        },
      },
    },
  }
  return {
    win,
    visible,
    /** @param {boolean} open @param {boolean} [inPanel] @param {number} [ms] how long it stays so */
    keyboard(open, inPanel = false, ms = KEYBOARD_CLOSE_MS) {
      win.document.activeElement = { closest: (selector) => (inPanel && selector === '.agda-side-panel' ? {} : null) }
      win.visualViewport.height = open ? 500 : 844
      win.visualViewport.offsetTop = open ? 37 : 0
      onResize?.()
      vi.advanceTimersByTime(ms)
    },
  }
}

describe('isKeyboardOpen', () => {
  it('needs the visual viewport to be well short of the window', () => {
    expect(isKeyboardOpen(844, { height: 500, scale: 1 })).toBe(true)
    expect(isKeyboardOpen(844, { height: 800, scale: 1 })).toBe(false)
  })

  it('does not take a pinch zoom for a keyboard, but sees one while zoomed in', () => {
    expect(isKeyboardOpen(844, { height: 422, scale: 2 })).toBe(false)
    expect(isKeyboardOpen(844, { height: 250, scale: 2 })).toBe(true)
  })
})

describe('MobilePanelState', () => {
  beforeEach(() => { vi.useFakeTimers() })
  afterEach(() => { vi.useRealTimers() })

  it('keeps a result shown while the keyboard only went away for a moment', () => {
    const state = new MobilePanelState()
    const { win, visible, keyboard } = fakeWindow()
    state.watchKeyboard(/** @type {any} */ (win))
    keyboard(true, true)
    keyboard(false, false, 100)
    expect(visible['--visible-height']).toBe('500px')
    state.showMessages()
    keyboard(true)
    expect(state.collapsed).toBe(false)
    expect(state.tab).toBe('messages')
  })

  it('keeps a result shown just before the keyboard comes back, but not later', () => {
    const state = new MobilePanelState()
    const { win, keyboard } = fakeWindow()
    state.watchKeyboard(/** @type {any} */ (win))
    state.showMessages()
    keyboard(true)
    expect(state.collapsed).toBe(false)
    keyboard(false)
    vi.advanceTimersByTime(5000)
    keyboard(true)
    expect(state.collapsed).toBe(true)
  })

  it('collapses while the keyboard is up and reopens after', () => {
    const state = new MobilePanelState()
    const { win, keyboard } = fakeWindow()
    state.watchKeyboard(/** @type {any} */ (win))
    expect(state.collapsed).toBe(false)
    keyboard(true)
    expect(state.collapsed).toBe(true)
    keyboard(false)
    expect(state.collapsed).toBe(false)
  })

  it('says which part of the page is above the keyboard, except when zoomed in', () => {
    const state = new MobilePanelState()
    const { win, visible, keyboard } = fakeWindow()
    const stop = state.watchKeyboard(/** @type {any} */ (win))
    expect(visible).toEqual({})
    keyboard(true)
    expect(visible).toEqual({ '--visible-top': '37px', '--visible-height': '500px' })
    keyboard(false)
    expect(visible).toEqual({})
    win.visualViewport.scale = 1.2
    keyboard(true)
    expect(state.keyboardOpen).toBe(true)
    expect(visible).toEqual({})
    win.visualViewport.scale = 1
    keyboard(true)
    stop()
    expect(visible).toEqual({})
  })

  it('stays open when the keyboard is for the panel itself (a prompt)', () => {
    const state = new MobilePanelState()
    const { win, keyboard } = fakeWindow()
    state.watchKeyboard(/** @type {any} */ (win))
    keyboard(true, true)
    expect(state.collapsed).toBe(false)
  })

  it("keeps the user's choice until the keyboard next changes", () => {
    const state = new MobilePanelState()
    const { win, keyboard } = fakeWindow()
    state.watchKeyboard(/** @type {any} */ (win))
    keyboard(true)
    state.expand()
    expect(state.collapsed).toBe(false)
    keyboard(false)
    keyboard(true)
    expect(state.collapsed).toBe(true)
  })

  it('opens on Goals for a prompt, switches to Messages for results', () => {
    const state = new MobilePanelState()
    state.toggleCollapsed()
    state.tab = 'messages'
    state.showPrompt()
    expect(state.tab).toBe('goals')
    expect(state.collapsed).toBe(false)
    state.showMessages()
    expect(state.tab).toBe('messages')
  })
})
