import { mapRanges } from '$lib/codemirror/range-utils'
import { StateEffect } from '@codemirror/state'
import { Decoration } from '@codemirror/view'

/** @import { Range, StateEffectType } from '@codemirror/state' */

/** @type {StateEffectType<{isToken: boolean, decos: Range<Decoration>[]}>} */
export const setHighlight = StateEffect.define({
  map: (value, ch) => {
    const decos = mapRanges(value.decos, ch)
    return decos === value.decos ? value : { ...value, decos }
  }})
/**
 * @type {StateEffectType<boolean>}
 * true if intended to clean only tokenbased, all otherwise
 */
export const clearHighlight = StateEffect.define()
/**
 * The same, for what starts before `pos`: a notebook command that had Agda
 * check the cells up to its own again says nothing about the later ones.
 * @type {StateEffectType<{ pos: number, onlyTokenBased: boolean }>}
 */
export const clearHighlightBefore = StateEffect.define({
  map: (value, ch) => ({ ...value, pos: ch.mapPos(value.pos) }),
})

/** @type {StateEffectType<Range<Decoration>[]>} */
export const addGoals = StateEffect.define({ map: mapRanges })
/** @type {StateEffectType<Range<Decoration>[]>} */
export const addGoalsAfterChanges = StateEffect.define()
/** @type {StateEffectType<Range<Decoration>[]>} */
export const setGoals = StateEffect.define({ map: mapRanges })
/** @type {StateEffectType<Range<Decoration>[]>} */
export const setGoalsAfterChanges = StateEffect.define()
/** @type {StateEffectType<void>} */
export const clearGoals = StateEffect.define()

/**
 * One hypothesis of a goal's context, in Agda's own fields. `type` may span
 * several lines.
 * @typedef GoalContextEntry
 * @prop {string} name
 * @prop {string} type
 * @prop {boolean} inScope
 */

/**
 * One part of a goal's details in the Goals panel, as Agda sends it. Each
 * item is one of Agda's own entries and may span several lines: "have" is
 * the type of the goal's contents, "elaboration" the term they elaborate to.
 * @typedef {{ kind: 'have' | 'elaboration' | 'boundary' | 'constraints', items: string[] }
 *   | { kind: 'context', entries: GoalContextEntry[] }} GoalContextSection
 */

/**
 * @typedef GoalInfo
 * @prop {number | string} id
 * @prop {string} [range]
 * @prop {string} [type]
 * @prop {GoalContextSection[] | null} [context] null: forget the one known
 */
/** @type {StateEffectType<GoalInfo[]>} */
export const setGoalInfo = StateEffect.define()
/** @type {StateEffectType<number | string>} */
export const removeGoalInfo = StateEffect.define()

/** @type {StateEffectType<void>} */
export const clearRunningInfo = StateEffect.define()
/** @type {StateEffectType<{message: string, debugLevel: number}>} */
export const emitRunningInfo = StateEffect.define()
