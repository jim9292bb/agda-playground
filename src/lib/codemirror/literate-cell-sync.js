import { Annotation, Prec, StateEffect, StateField, RangeSetBuilder, RangeSet } from '@codemirror/state'
import { EditorView, Decoration } from '@codemirror/view'
import { getAgdaGoals } from '$lib/agda/goal-state'
import { makeGoalMark } from '$lib/agda/goals'
import { highlightHover, highlightState } from '$lib/agda/highlight'
import { setHighlight } from '$lib/agda/effects'
import { makeDecoInvertedEffects } from '$lib/codemirror/inverted'

/** @import { ChangeSet, EditorState } from '@codemirror/state' */
/** @import { DecorationSet } from '@codemirror/view' */
/** @import { CellContentOffset } from '$lib/agda/literate-cells' */

/**
 * Pure translation logic for the Jupyter-style cell rewrite's bidirectional
 * sync between each cell's own (visible) EditorView and the hidden
 * "composite" EditorView that holds the one logical assembled `.lagda.md`
 * document -- the same document the entire existing Agda interaction
 * pipeline (goal-state.js, ranges.js, highlight.js, handlers.js,
 * editor-mutations.js, shortcut-context.js, goals.js) already assumes,
 * completely unmodified.
 *
 * The translation and projection functions work on `EditorState`,
 * `ChangeSet` and `RangeSet` alone, so they are unit-tested without a
 * mounted view (this project has no jsdom/happy-dom environment). The
 * extensions at the end of the file (cell overlays, highlighting hover) do
 * need a mounted cell editor and are covered by the browser tests.
 */

/**
 * Tags a transaction the sync listeners must not replay to the other side:
 * a replayed edit (so it doesn't echo back and forth forever), or a
 * structural change NotebookPage already applied to the cells array itself
 * (inserting, deleting or replacing cells).
 * @type {import('@codemirror/state').AnnotationType<boolean>}
 */
export const fromCellSync = Annotation.define()

/**
 * Translates a cell's own local `ChangeSet` (from a transaction on that
 * cell's visible EditorView) into global-offset change specs to replay onto
 * the hidden composite view. `changes.iterChanges` reports positions in the
 * cell's pre-change text, which line up with the hidden view's
 * not-yet-updated document once `cellContentFrom` is added. An edit inside
 * a cell doesn't move that cell's own start, so `cellContentFrom` may be
 * read from the cells array before or after the cell's text is updated.
 * @param {number} cellContentFrom
 * @param {ChangeSet} changes
 * @returns {{from: number, to: number, insert: string}[]}
 */
export function translateCellChangesToGlobal(cellContentFrom, changes) {
  /** @type {{from: number, to: number, insert: string}[]} */
  const specs = []
  changes.iterChanges((fromA, toA, _fromB, _toB, inserted) => {
    specs.push({ from: cellContentFrom + fromA, to: cellContentFrom + toA, insert: inserted.toString() })
  })
  return specs
}

/**
 * Translates the hidden composite view's `ChangeSet` (an Agda edit: Give,
 * Refine, Case split, or the `?` → `{! !}` expansion after a Load; never a
 * `fromCellSync` echo) into local change specs grouped by the cell each
 * change falls into. `cellOffsets` must be `computeCellContentOffsets`
 * computed from the cells array as it stood *before* this transaction
 * (matching `changes`' pre-change coordinate space). One transaction can
 * touch several cells (the `?` expansion does), but each single change
 * should lie inside one cell's content; a change that doesn't (e.g. it
 * touches a synthesized fence/separator) is dropped rather than corrupting
 * an unrelated cell.
 * @param {CellContentOffset[]} cellOffsets
 * @param {ChangeSet} changes
 * @returns {Map<string, {from: number, to: number, insert: string}[]>}
 */
export function translateGlobalChangesToCells(cellOffsets, changes) {
  /** @type {Map<string, {from: number, to: number, insert: string}[]>} */
  const byCell = new Map()
  changes.iterChanges((fromA, toA, _fromB, _toB, inserted) => {
    const entry = cellOffsets.find(o => fromA >= o.from && toA <= o.to)
    if (!entry) return
    const list = byCell.get(entry.cellId) ?? []
    list.push({ from: fromA - entry.from, to: toA - entry.from, insert: inserted.toString() })
    byCell.set(entry.cellId, list)
  })
  return byCell
}

/**
 * Translates a position local to one cell's own visible EditorView into the
 * corresponding position in the hidden composite document -- used by hover
 * tooltips (see lsp-hover.ts's `hoverTooltipsForCell`), which query Agda by
 * position and must speak the hidden view's coordinates, not any one cell's
 * local ones.
 * @param {CellContentOffset} cellOffset this cell's own current offset entry
 * @param {number} localPos
 * @returns {number | null} null if `localPos` falls outside this cell's content
 */
export function cellPositionToGlobal(cellOffset, localPos) {
  const globalPos = cellOffset.from + localPos
  return globalPos >= cellOffset.from && globalPos <= cellOffset.to ? globalPos : null
}

/**
 * The reverse of `cellPositionToGlobal`: translates a hidden-document
 * position back into a position local to whichever cell it falls within.
 * @param {CellContentOffset[]} cellOffsets
 * @param {number} globalPos
 * @returns {{cellId: string, localPos: number} | null} null if `globalPos`
 *   doesn't fall within any cell's content (e.g. it's inside a synthesized
 *   fence)
 */
export function globalPositionToCell(cellOffsets, globalPos) {
  const entry = cellOffsets.find(o => globalPos >= o.from && globalPos <= o.to)
  return entry ? { cellId: entry.cellId, localPos: globalPos - entry.from } : null
}

/**
 * Clips a `RangeSet<Decoration>` to `[windowFrom, windowTo)` and re-anchors
 * it so `windowFrom` becomes local position 0 -- the core operation behind
 * projecting goal/highlighting decorations computed on the hidden
 * composite view down onto the one cell they visually belong in.
 *
 * The ranges go to `RangeSet.of(_, true)`, which sorts them by `from` and
 * then `startSide`: `between()` doesn't yield one sorted order across a
 * set's layers, and highlight.js nudges the `startSide` of other-aspect
 * marks, so two marks starting at the same position can need either order.
 * @param {import('@codemirror/state').RangeSet<Decoration>} rangeSet
 * @param {number} windowFrom
 * @param {number} windowTo
 * @returns {DecorationSet}
 */
export function projectRangeSetToWindow(rangeSet, windowFrom, windowTo) {
  /** @type {{ from: number, to: number, value: Decoration }[]} */
  const raw = []
  rangeSet.between(windowFrom, windowTo, (from, to, value) => {
    const clippedFrom = Math.max(from, windowFrom)
    const clippedTo = Math.min(to, windowTo)
    // A mark can't be empty, and a range only touching the window clips
    // to nothing.
    if (clippedFrom >= clippedTo) return
    raw.push({ from: clippedFrom - windowFrom, to: clippedTo - windowFrom, value })
  })
  return RangeSet.of(raw.map(r => r.value.range(r.from, r.to)), true)
}

/**
 * Projects the hidden composite view's current goals (`agdaGoalState`,
 * read via `getAgdaGoals` -- structured `{id, outerFrom, outerTo, ...}`
 * data, not a decoration set, per goal-state.js) into a per-cell local
 * `DecorationSet`, rebuilt with the same `makeGoalMark` goals.js itself
 * uses so a projected goal decoration is indistinguishable from one built
 * directly (same classes/attributes/id).
 * @param {EditorState} state hidden composite view's state
 * @param {CellContentOffset[]} cellOffsets computed from the *current* cells
 * @returns {Map<string, DecorationSet>}
 */
export function projectGoalsToCells(state, cellOffsets) {
  const goals = getAgdaGoals(state)
  /** @type {Map<string, DecorationSet>} */
  const result = new Map()
  for (const entry of cellOffsets) {
    if (entry.type !== 'code') continue
    /** @type {RangeSetBuilder<Decoration>} */
    const builder = new RangeSetBuilder()
    for (const goal of goals) {
      if (goal.outerFrom < entry.from || goal.outerTo > entry.to) continue
      builder.add(goal.outerFrom - entry.from, goal.outerTo - entry.from, makeGoalMark(goal.id))
    }
    result.set(entry.cellId, builder.finish())
  }
  return result
}

/**
 * Projects the hidden composite view's current token/other highlighting
 * (`highlightState`'s `aspects`/`otherAspects`) into per-cell local
 * `DecorationSet`s via `projectRangeSetToWindow`.
 * @param {EditorState} state hidden composite view's state
 * @param {CellContentOffset[]} cellOffsets computed from the *current* cells
 * @returns {Map<string, {aspects: DecorationSet, otherAspects: DecorationSet}>}
 */
export function projectHighlightToCells(state, cellOffsets) {
  const { aspects, otherAspects } = state.field(highlightState)
  /** @type {Map<string, {aspects: DecorationSet, otherAspects: DecorationSet}>} */
  const result = new Map()
  for (const entry of cellOffsets) {
    if (entry.type !== 'code') continue
    result.set(entry.cellId, {
      aspects: projectRangeSetToWindow(aspects, entry.from, entry.to),
      otherAspects: projectRangeSetToWindow(otherAspects, entry.from, entry.to),
    })
  }
  return result
}

/**
 * A cell's own local goal-mark overlay -- dispatched into by the hidden
 * view's update listener in NotebookPage.svelte whenever `agdaGoalState` changes
 * there. Mapped through this cell's own local edits (`tr.changes`) so the
 * overlay stays visually consistent for the brief window between a local
 * edit and the next authoritative projection arriving back down from the
 * hidden view -- the same pattern goal-state.js/highlight.js use for their
 * own StateFields.
 * @type {import('@codemirror/state').StateEffectType<DecorationSet>}
 */
export const setCellGoalDecorations = StateEffect.define()

const cellGoalOverlayField = StateField.define({
  /** @returns {DecorationSet} */
  create() {
    return Decoration.none
  },
  update(value, tr) {
    for (const effect of tr.effects) {
      if (effect.is(setCellGoalDecorations)) value = effect.value
    }
    if (tr.docChanged) value = value.map(tr.changes)
    return value
  },
  // Outermost, like goals.js's goalsDecorations: never split by highlighting.
  provide: field => Prec.lowest(EditorView.outerDecorations.from(field)),
})

/**
 * @type {import('@codemirror/state').StateEffectType<{aspects: DecorationSet, otherAspects: DecorationSet}>}
 */
export const setCellHighlightDecorations = StateEffect.define()

const initialCellHighlight = { aspects: Decoration.none, otherAspects: Decoration.none }

const cellHighlightOverlayField = StateField.define({
  create() {
    return initialCellHighlight
  },
  update(value, tr) {
    for (const effect of tr.effects) {
      if (effect.is(setCellHighlightDecorations)) value = effect.value
    }
    if (tr.docChanged) {
      value = { aspects: value.aspects.map(tr.changes), otherAspects: value.otherAspects.map(tr.changes) }
    }
    return value
  },
  provide: field => [
    EditorView.decorations.from(field, value => value.aspects),
    EditorView.outerDecorations.from(field, value => value.otherAspects),
    // The undo history is the cell's, the highlighting the hidden document's:
    // undoing a deletion carries the deleted text's highlighting as these
    // effects, and translateCellHighlightToGlobal hands them on.
    makeDecoInvertedEffects(field, value => value.aspects, decos => [setHighlight.of({ isToken: true, decos })]),
    makeDecoInvertedEffects(field, value => value.otherAspects, decos => [setHighlight.of({ isToken: false, decos })]),
  ],
})

/**
 * The highlighting an undo or redo in a cell brings back, for the hidden
 * document.
 * @param {number} cellContentFrom
 * @param {readonly StateEffect<any>[]} effects the cell transaction's
 * @returns {StateEffect<unknown>[]}
 */
export function translateCellHighlightToGlobal(cellContentFrom, effects) {
  return effects.filter(effect => effect.is(setHighlight)).map(effect => setHighlight.of({
    ...effect.value,
    decos: effect.value.decos.map((/** @type {import('@codemirror/state').Range<Decoration>} */ { from, to, value }) =>
      value.range(cellContentFrom + from, cellContentFrom + to)),
  }))
}

/** @returns {import('@codemirror/state').Extension} */
export function cellDecorationOverlays() {
  return [cellGoalOverlayField, cellHighlightOverlayField, highlightHover(state => state.field(cellHighlightOverlayField))]
}
