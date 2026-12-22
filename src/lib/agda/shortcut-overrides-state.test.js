/// <reference types="vitest/globals" />

import { ShortcutOverridesState } from './shortcut-overrides-state.svelte'

const KEY = 'test.shortcut-overrides'
/** @type {Map<string, string>} */
let store

/** @param {Record<string, string>} [saved] */
function open(saved) {
  store = new Map(saved ? [[KEY, JSON.stringify(saved)]] : [])
  vi.stubGlobal('localStorage', {
    getItem: (/** @type {string} */ k) => store.get(k) ?? null,
    setItem: (/** @type {string} */ k, /** @type {string} */ v) => store.set(k, v),
    removeItem: (/** @type {string} */ k) => store.delete(k),
  })
  const state = new ShortcutOverridesState(KEY)
  state.beginEditing()
  return state
}

const stored = () => JSON.parse(store.get(KEY) ?? 'null')

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('ShortcutOverridesState', () => {
  it('saves a draft when the field is left, not while it is typed', () => {
    const state = open()
    state.setDraft('load', 'C-c C-g')
    expect(stored()).toBeNull()
    state.commit()
    expect(stored()).toEqual({ load: 'C-c C-g' })
    expect(state.overrides).toEqual({ load: 'C-c C-g' })
  })

  it('saves what is still being typed when the dialog closes', () => {
    const state = open()
    state.setDraft('load', 'C-c C-g')
    expect(state.finishEditing()).toBe(true)
    expect(stored()).toEqual({ load: 'C-c C-g' })
  })

  it('rejects a conflicting draft, keeping what the shortcut had and saving the others', () => {
    const state = open({ refine: 'C-c C-y' })
    state.setDraft('refine', 'C-c C-c')
    state.setDraft('load', 'C-c C-g')
    state.commit()
    expect(stored()).toEqual({ refine: 'C-c C-y', load: 'C-c C-g' })
    expect(Object.keys(state.rejected)).toEqual(['refine'])
    expect(state.rejected.refine).toContain('Case split')
  })

  it('refuses to close once over a rejected draft, then discards it', () => {
    const state = open()
    state.setDraft('refine', 'C-c C-c')
    state.commit()
    expect(state.finishEditing()).toBe(false)
    expect(state.finishEditing()).toBe(true)
    state.beginEditing()
    expect(state.drafts).toEqual({})
    expect(state.rejected).toEqual({})
  })

  it('swaps two shortcuts in two edits', () => {
    const state = open()
    state.setDraft('refine', 'C-c C-a')
    state.commit()
    expect(Object.keys(state.rejected)).toEqual(['refine'])
    state.setDraft('auto', 'C-c C-r')
    state.commit()
    expect(state.rejected).toEqual({})
    expect(stored()).toEqual({ refine: 'C-c C-a', auto: 'C-c C-r' })
  })

  it('puts one shortcut back to its default', () => {
    const state = open({ load: 'C-c C-g' })
    state.clearDraft('load')
    expect(state.overrides).toEqual({})
    expect(stored()).toBeNull()
  })

  it('keeps a saved override that is not in use until it is edited', () => {
    const state = open({ 'toggle-implicit-args': 'C-c C-=' })
    expect(state.finishEditing()).toBe(true)
    state.setDraft('load', 'C-c C-g')
    state.commit()
    expect(stored()).toEqual({ 'toggle-implicit-args': 'C-c C-=', load: 'C-c C-g' })
    expect(state.unusable).toHaveLength(1)
    state.clearDraft('toggle-implicit-args')
    expect(stored()).toEqual({ load: 'C-c C-g' })
    expect(state.unusable).toEqual([])
  })

  it("does not undo what another tab saved meanwhile", () => {
    const state = open()
    /** @type {any} */
    let listener
    state.watchOtherTabs(/** @type {any} */ ({ addEventListener: (/** @type {string} */ _, /** @type {any} */ l) => { listener = l }, removeEventListener() {} }))
    state.setDraft('load', 'C-c C-g')
    store.set(KEY, JSON.stringify({ give: 'C-c C-y' }))
    listener({ key: KEY })
    state.commit()
    expect(stored()).toEqual({ give: 'C-c C-y', load: 'C-c C-g' })
  })
})
