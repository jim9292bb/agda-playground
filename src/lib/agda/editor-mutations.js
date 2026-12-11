import { isolateHistory } from '@codemirror/commands'
import { removeGoalInfo } from './effects'
import { getGoalRangeById } from './goals'

/** @import { EditorView } from '@codemirror/view' */

/** Undo takes back Agda's edit alone, not also what was typed just before it
 *  (history joins edits made within half a second of each other). */
const ownUndoStep = isolateHistory.of('full')

/**
 * @typedef LegacyGoalRange
 * @prop {number} id
 * @prop {number} from
 * @prop {number} to
 * @prop {string} text
 */

/**
 * @param {EditorView} editorView
 * @param {{from: number, to: number}} range
 * @returns {boolean}
 */
function isValidRange(editorView, range) {
  return Number.isFinite(range.from) &&
    Number.isFinite(range.to) &&
    range.from >= 0 &&
    range.from < range.to &&
    range.to <= editorView.state.doc.length
}

/**
 * @param {EditorView} editorView
 * @param {number} interactionPoint
 * @param {LegacyGoalRange | undefined} fallbackGoal
 * @returns {{from: number, to: number} | null}
 */
function resolveGoalRange(editorView, interactionPoint, fallbackGoal) {
  const range = getGoalRangeById(editorView.state, interactionPoint)
  if (range && isValidRange(editorView, range)) return range
  if (fallbackGoal?.id === interactionPoint && isValidRange(editorView, fallbackGoal)) return fallbackGoal
  return null
}

/**
 * @param {string} goalText
 * @returns {string | null}
 */
function goalContent(goalText) {
  const match = goalText.match(/^\{!\s*([\s\S]*?)\s*!\}$/)
  return match ? match[1] : null
}

/**
 * A Give/Refine result can itself contain a bare `?` -- e.g. refining a
 * goal of type `N -> N` with the partial application `s` inserts `s ?`,
 * where `?` marks a fresh sub-goal Agda already knows about (it shows up
 * in the very next Cmd_metas-driven AllGoalsWarnings). Case split's own
 * generated clauses use the same `?` convention for their new goals (see
 * replaceGoalClause below); mirror both things it does for that: convert
 * `?` to the real `{!   !}` hole markup, and dispatch the same
 * 'agda-reload-needed' event so the app automatically reloads and Agda
 * scans + registers the new hole as a clickable interaction point --
 * without this, the `?` sat there as inert text with no Goals panel entry
 * until the user manually reloaded.
 * @param {EditorView} editorView
 * @param {string} text
 * @returns {string}
 */
function convertBareGoalMarkers(editorView, text) {
  const expanded = expandStandaloneQuestionMarks(text)
  // A `{! !}` already in the given text is a new goal too (Agda reports it
  // after the Give); the reload registers it, as for an expanded `?`.
  if (expanded === text && !text.includes('{!')) return text
  editorView.dom.dispatchEvent(new CustomEvent('agda-reload-needed', {
    bubbles: true,
    detail: { reason: 'give-with-new-goal' },
  }))
  return expanded
}

// Characters that may sit next to a `?` hole token; a `?` next to anything
// else is part of a name such as `is?` or `_≤?_`. agda-mode-vscode's set
// (Goals.res parseGoalPositionsFromRefine) minus `_`, because `_` is a name
// character in Agda and `_?_` is a valid operator name.
const HOLE_DELIMITERS = new Set([' ', '\t', '\n', '\r', '(', ')', '{', '}', ';', '.', '\\', '"', '@'])

/**
 * Where the last `word` standing alone as a token starts in `text`, or -1:
 * `where` inside `somewhere` doesn't count.
 * @param {string} text
 * @param {string} word
 */
function lastStandaloneWord(text, word) {
  for (let i = text.lastIndexOf(word); i !== -1; i = i === 0 ? -1 : text.lastIndexOf(word, i - 1)) {
    const end = i + word.length
    if ((i === 0 || HOLE_DELIMITERS.has(text[i - 1])) && (end === text.length || HOLE_DELIMITERS.has(text[end]))) return i
  }
  return -1
}

/**
 * Replace each standalone `?` (a hole) with `{!   !}`, leaving `?` inside
 * identifiers untouched.
 * @param {string} text
 * @returns {string}
 */
export function expandStandaloneQuestionMarks(text) {
  if (!text.includes('?')) return text
  let out = ''
  for (let i = 0; i < text.length; i++) {
    const ch = text[i]
    const standalone = ch === '?'
      && (i === 0 || HOLE_DELIMITERS.has(text[i - 1]))
      && (i === text.length - 1 || HOLE_DELIMITERS.has(text[i + 1]))
    out += standalone ? '{!   !}' : ch
  }
  return out
}

/**
 * @param {EditorView} editorView
 * @param {{from: number, to: number}} range
 * @param {number} interactionPoint
 * @param {string} replacement
 */
function replaceRangeAndRemoveGoal(editorView, range, interactionPoint, replacement) {
  editorView.dispatch({
    changes: { from: range.from, to: range.to, insert: replacement },
    selection: { anchor: range.from + replacement.length },
    effects: removeGoalInfo.of(interactionPoint),
    annotations: ownUndoStep,
  })
}

/**
 * @param {EditorView} editorView
 * @param {number} interactionPoint
 * @param {string} replacement
 * @param {LegacyGoalRange | undefined} fallbackGoal
 * @returns {boolean}
 */
export function replaceGoal(editorView, interactionPoint, replacement, fallbackGoal) {
  const range = resolveGoalRange(editorView, interactionPoint, fallbackGoal)
  if (!range) return false

  const indented = indentContinuationLines(replacement, goalColumnPrefix(editorView.state.doc, range.from))
  replaceRangeAndRemoveGoal(editorView, range, interactionPoint, convertBareGoalMarkers(editorView, indented))
  return true
}

/**
 * Whitespace reaching the goal's column: the line's text before the goal
 * with everything but tabs turned into spaces.
 * @param {import('@codemirror/state').Text} doc
 * @param {number} pos
 */
function goalColumnPrefix(doc, pos) {
  const line = doc.lineAt(pos)
  return doc.sliceString(line.from, pos).replace(/[^\t]/g, ' ')
}

/**
 * Agda pretty-prints long Give/Refine results over several lines, relative to
 * column 0. Indent each line after the first to the goal's column so the
 * result stays inside the clause, as Emacs's `agda2-replace-goal` does.
 * @param {string} text
 * @param {string} prefix
 */
export function indentContinuationLines(text, prefix) {
  return text.replace(/\n/g, '\n' + prefix)
}

/**
 * Replaces what is written inside a goal, keeping the goal itself -- how
 * Solve constraints puts a solution in before giving it, like
 * agda-mode-vscode's `Goals.modify`.
 * @param {EditorView} editorView
 * @param {number} interactionPoint
 * @param {string} content
 * @returns {boolean} false when the goal isn't in the editor
 */
export function setGoalContent(editorView, interactionPoint, content) {
  const range = resolveGoalRange(editorView, interactionPoint, undefined)
  if (!range || goalContent(editorView.state.doc.sliceString(range.from, range.to)) === null) return false
  editorView.dispatch({
    changes: { from: range.from + 2, to: range.to - 2, insert: ` ${content} ` },
    annotations: ownUndoStep,
  })
  return true
}

/**
 * Implements agda-mode-vscode's GiveNoParen/GiveParen behavior: keep the
 * goal content, optionally parenthesized, then remove `{!` and `!}`.
 *
 * @param {EditorView} editorView
 * @param {number} interactionPoint
 * @param {boolean} paren
 * @param {LegacyGoalRange | undefined} fallbackGoal
 * @returns {boolean}
 */
export function removeGoalBoundary(editorView, interactionPoint, paren, fallbackGoal) {
  const range = resolveGoalRange(editorView, interactionPoint, fallbackGoal)
  if (!range) return false

  const text = editorView.state.doc.sliceString(range.from, range.to)
  const content = goalContent(text)
  if (content === null) return false

  const replacement = paren ? `(${content})` : content
  const expanded = convertBareGoalMarkers(editorView, replacement)
  if (!content || expanded !== replacement) {
    replaceRangeAndRemoveGoal(editorView, range, interactionPoint, expanded)
    return true
  }
  // Take away only what surrounds the contents: Agda has just highlighted
  // them where they are, "so that the highlighting is moved together with the
  // text when the hole goes away" (InteractionTop.hs, give_gen).
  const contentFrom = range.from + text.indexOf(content, 2)
  editorView.dispatch({
    changes: [
      { from: range.from, to: contentFrom, insert: paren ? '(' : '' },
      { from: contentFrom + content.length, to: range.to, insert: paren ? ')' : '' },
    ],
    selection: { anchor: range.from + replacement.length },
    effects: removeGoalInfo.of(interactionPoint),
    annotations: ownUndoStep,
  })
  return true
}

/**
 * @param {EditorView} editorView
 * @param {{from: number, to: number}} goal
 * @param {string[]} clauses
 * @returns {{range: {from: number, to: number}, replacement: string}}
 */
function functionClauseEdit(editorView, goal, clauses) {
  const doc = editorView.state.doc
  const startLine = doc.lineAt(goal.from)
  const linePrefix = doc.sliceString(startLine.from, goal.from)
  const indentation = linePrefix.match(/^\s*/)?.[0] ?? ''
  const replacement = indentation + clauses
    .map(expandStandaloneQuestionMarks)
    .join('\n' + indentation)
  return { range: { from: startLine.from, to: reprintedClauseEnd(doc, goal.to) }, replacement }
}

/**
 * Agda's MakeCase clauses reprint the whole clause, so everything after the
 * goal on its line is replaced too (other goals, `, ?`, `+ z`), as Emacs's
 * `agda2-make-case-action` deletes to the end of the line. A trailing line
 * comment or `where` is kept, as agda-mode-vscode's `endOfReprintedCode` does.
 * @param {import('@codemirror/state').Text} doc
 * @param {number} goalTo
 */
function reprintedClauseEnd(doc, goalTo) {
  const line = doc.lineAt(goalTo)
  const rest = doc.sliceString(goalTo, line.to)
  const kept = /\s*(?:--|\bwhere\b)/.exec(rest)
  return kept ? goalTo + kept.index : line.to
}

/**
 * Ports agda-mode-vscode's `Goal.res` `caseSplitAux`: an extended-lambda
 * goal (`λ { x -> {! !} }` or `λ where\n  x -> {! !}`) sits inside a single
 * expression, not a sequence of top-level declarations, so only the current
 * clause -- found by searching backward from the goal for whichever comes
 * last among an unmatched `{`, a `;`, the `where` keyword, or a line break
 * -- gets rewritten, not the whole line. agda-mode-vscode searches for the
 * text "where" anywhere; here it must stand alone as a token.
 * @param {import('@codemirror/state').Text} doc
 * @param {number} goalFrom
 * @returns {{inWhereClause: boolean, indentWidth: number, caseStart: number, lastLineBreakOffset: number}}
 */
function findExtendedLambdaClauseStart(doc, goalFrom) {
  const textBeforeGoal = doc.sliceString(0, goalFrom)

  let lastOpenCurlyBracketOffset
  {
    let bracketCount = 0
    let i = goalFrom - 1
    while (i >= 0 && bracketCount >= 0) {
      if (i !== 0) {
        const ch = textBeforeGoal[i - 1]
        if (ch === '}') bracketCount++
        else if (ch === '{') bracketCount--
      }
      i--
    }
    lastOpenCurlyBracketOffset = i + 1
  }

  const lastSemicolonIndex = textBeforeGoal.lastIndexOf(';')
  const lastSemicolonOffset = (lastSemicolonIndex === -1 ? 0 : lastSemicolonIndex) + 1

  const lastWhereIndex = lastStandaloneWord(textBeforeGoal, 'where')
  const lastWhereTokenOffset = (lastWhereIndex === -1 ? 0 : lastWhereIndex) + 5

  const lastLineBreakOffset = Math.max(0, Math.max(
    textBeforeGoal.lastIndexOf('\r'),
    textBeforeGoal.lastIndexOf('\n'),
  )) + 1

  const inWhereClause = lastWhereTokenOffset > lastOpenCurlyBracketOffset
  const searchStart = Math.max(
    Math.max(lastLineBreakOffset, lastSemicolonOffset),
    Math.max(lastWhereTokenOffset, lastOpenCurlyBracketOffset),
  )

  let caseStart = searchStart
  while (caseStart < textBeforeGoal.length && /[ \f\t]/.test(textBeforeGoal[caseStart])) caseStart++

  return { inWhereClause, indentWidth: caseStart - lastLineBreakOffset, caseStart, lastLineBreakOffset }
}

/**
 * @param {EditorView} editorView
 * @param {{from: number, to: number}} goal
 * @param {string[]} clauses
 * @returns {{range: {from: number, to: number}, replacement: string}}
 */
function extendedLambdaClauseEdit(editorView, goal, clauses) {
  const { inWhereClause, indentWidth, caseStart } = findExtendedLambdaClauseStart(editorView.state.doc, goal.from)
  const separator = inWhereClause
    ? '\n' + ' '.repeat(Math.max(0, indentWidth))
    : '\n' + ' '.repeat(Math.max(0, indentWidth - 2)) + '; '
  const replacement = clauses
    .map(expandStandaloneQuestionMarks)
    .join(separator)
  return { range: { from: caseStart, to: goal.to }, replacement }
}

/**
 * @param {EditorView} editorView
 * @param {{from: number, to: number}} goal
 * @param {string[]} clauses
 * @param {'Function' | 'ExtendedLambda'} [variant]
 */
export function replaceGoalClause(editorView, goal, clauses, variant = 'Function') {
  const { range, replacement } = variant === 'ExtendedLambda'
    ? extendedLambdaClauseEdit(editorView, goal, clauses)
    : functionClauseEdit(editorView, goal, clauses)

  editorView.dispatch({
    changes: { from: range.from, to: range.to, insert: replacement },
    selection: { anchor: range.from },
    annotations: ownUndoStep,
  })
  editorView.dom.dispatchEvent(new CustomEvent('agda-reload-needed', {
    bubbles: true,
    detail: { reason: 'case-split' },
  }))
}
