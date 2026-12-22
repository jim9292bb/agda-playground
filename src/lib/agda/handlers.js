import { clearHighlight, clearHighlightBefore, clearRunningInfo, emitRunningInfo, setGoalInfo } from './effects'
import { alsHighlightingInfosDirectSchema, alsInteractionPointsSchema } from './schema'
import { buildHighlightEffects, highlightState } from './highlight'
import { buildGoalTransaction, buildLegacyGoalTransaction } from './goals'
import { getAgdaGoalById, goalToLegacyRange } from './goal-state'
import { offsetTable } from '$lib/codemirror/offsets'
import { removeGoalBoundary, replaceGoal, replaceGoalClause } from './editor-mutations'
import { agdaUtf8PositionToCm, focusAgdaUtf8Position, toAgdaDiagnostic } from './diagnostics'
import { formatConstraintRange, formatConstraints } from './constraints'

/** @import { EditorView } from '@codemirror/view' */
/** @import { ALSMessageRouter } from './transport' */

/** @typedef Controller
 * @prop {boolean} checked
 * @prop {boolean} showImplicitArgs
 * @prop {boolean} showIrrelevantArgs
 * @prop {(options: {showImplicitArgs: boolean, showIrrelevantArgs: boolean}) => void} onDisplayOptionsChange
 * @prop {boolean} suppressAgdaInternalErrors
 * @prop {boolean} suppressDisplayInfo
 * @prop {string | null} lastAgdaInternalError
 * @prop {string | null} lastAgdaError
 * @prop {import('./diagnostics').AgdaDiagnostic[] | null} lastAgdaDiagnostics
 * @prop {{filepath: string, position: number, cmPosition?: number} | null} lastJumpToError
 * @prop {{id: number, from: number, to: number, text: string} | undefined} [pendingCaseSplitGoal]
 * @prop {{id: number, from: number, to: number, text: string} | undefined} [pendingGiveGoal]
 * @prop {{id: number, expression: string}[] | undefined} [pendingSolutions]
 * @prop {number | undefined} [autoAllGiven] set only while Auto runs on every
 *   goal: how many goals it has filled in so far
 * @prop {boolean} runDiscarded
 * @prop {boolean} [doneAborting] set when Agda reports DoneAborting
 * @prop {boolean} [replaceGoals] set for a Load: its InteractionPoints are
 *   every goal, and replace the tracked ones (agda-mode-vscode
 *   Goals.resetGoalIndicesOnLoad) instead of being merged in
 * @prop {number} [checkedUpTo] set when a notebook command has Agda check
 *   only the document's first part again: where, in the document as synced,
 *   that part ends. The highlighting after it is kept.
 * @prop {number} goalExpansions how many times a response's `?` goals were
 *   written out as `{!   !}`, each one an edit Agda already knows about
 * @prop {(label: string, content: string) => void} appendQueryResult
 * @prop {string} currentFilePath
 * @prop {((cmPosition: number) => void) | undefined} [onJumpToError] overrides
 *   focusing editorView at the error -- for routes (e.g. /literate) where
 *   editorView isn't what's visible on screen. Gets the error's CodeMirror
 *   offset in editorView's document.
 */

/** @typedef {(
 *  | 'ResponseHighlightingInfoDirect' | 'ResponseHighlightingInfoIndirect'
 *  | 'ResponseDisplayInfo' | 'ResponseStatus'
 *  | 'ResponseClearHighlightingTokenBased' | 'ResponseClearHighlightingNotOnlyTokenBased'
 *  | 'ResponseRunningInfo' | 'ResponseClearRunningInfo'
 *  | 'ResponseDoneAborting' | 'ResponseDoneExiting'
 *  | 'ResponseGiveAction' | 'ResponseInteractionPoints'
 *  | 'ResponseMakeCaseFunction' | 'ResponseMakeCaseExtendedLambda'
 *  | 'ResponseSolveAll' | 'ResponseMimer'
 *  | 'ResponseJumpToError' | 'ResponseJSONRaw')} ALSResponseType */

/**
 * @param {Controller} controller
 * @param {EditorView} editorView */
export function makeLSPResponseHandlerMap(controller, editorView) {
  /**
   * @param {string | undefined | null} message
   * @param {number} [debugLevel]
   */
  function emitMessage(message, debugLevel = 1) {
    if (message) {
      if (!message.endsWith('\n')) message += '\n'
      editorView.dispatch({ effects: emitRunningInfo.of({ message, debugLevel }) })
    }
  }

  /**
   * Edits made while a command runs no longer drop its responses: Agda's
   * positions are relative to the text last synced to it, and offsets.js
   * maps them through every edit since (offsetTable's `uncommitted`), as
   * goals move with the text -- the way Emacs and agda-mode-vscode keep
   * applying responses while the user types. Only a document replaced
   * wholesale (runDiscarded) has nothing left to apply them to.
   * @param {string} responseKind
   */
  function shouldAcceptEditorResponse(responseKind) {
    if (!controller.runDiscarded) return true
    console.warn(`Ignored Agda ${responseKind} response: the document was replaced while the command ran`)
    return false
  }

  /** Clears the highlighting of the text the running command has checked.
   *  @param {boolean} onlyTokenBased */
  function clearHighlighting(onlyTokenBased) {
    const { checkedUpTo } = controller
    editorView.dispatch({
      effects: checkedUpTo === undefined
        ? clearHighlight.of(onlyTokenBased)
        : clearHighlightBefore.of({
          pos: editorView.state.field(offsetTable).uncommitted.mapPos(checkedUpTo),
          onlyTokenBased,
        }),
    })
  }

  /** Prefixes with the goal's own id, matching upstream's `"?N : type"` /
   *  `"Sort ?N"` rendering (`BasicOps.hs`'s `Pretty (OutputConstraint ...)`
   *  instance, mirrored by agda-mode-vscode's `Agda.res`) -- without this,
   *  a goal's AllGoalsWarnings entry is indistinguishable from any other.
   *  An unsolved meta that isn't a goal (an invisible goal) already comes
   *  with its own name, e.g. `_17`, and is printed as is, with where it is:
   *  nothing else in the app says so.
   *  @param {any} constraint */
  function formatConstraint(constraint) {
    const id = 'id' in (constraint.constraintObj ?? {})
      ? `?${constraint.constraintObj.id}`
      : String(getConstraintId(constraint.constraintObj))
    // JustSort (an interaction point whose type is only known to be some
    // Set, not further constrained) carries no separate `sort` field --
    // upstream's own `Pretty (OutputConstraint ...)` instance
    // (BasicOps.hs) renders it as "Sort <the goal itself>", not
    // "<goal> : Sort <value>".
    const range = 'id' in (constraint.constraintObj ?? {}) ? '' : formatConstraintRange(constraint.constraintObj?.range)
    const location = range && ` [ at ${range} ]`
    if (constraint.type) return `${id} : ${constraint.type}${location}`
    if (constraint.kind === 'JustSort') return `Sort ${id}${location}`
    return JSON.stringify(constraint)
  }

  /** @param {Agda._Range | undefined} range */
  function formatRange(range) {
    if (!range) return undefined
    const { start, end } = range
    if (start.line === end.line) return `${start.line}:${start.col}-${end.col}`
    return `${start.line}:${start.col}-${end.line}:${end.col}`
  }

  /** @param {Agda._ConstraintObj | undefined} constraintObj */
  function getConstraintId(constraintObj) {
    if (!constraintObj) return '?'
    if ('id' in constraintObj) return constraintObj.id
    return constraintObj.name
  }

  /** @param {Agda.OfType | Agda.JustSort} goal */
  function summarizeGoal(goal) {
    return {
      id: getConstraintId(goal.constraintObj),
      range: formatRange(goal.constraintObj.range?.[0]),
      type: 'type' in goal ? goal.type : undefined,
      // AllGoalsWarnings carries types but no contexts; a context fetched
      // earlier may name a goal that is gone now (x : ?0 after ?0 was
      // given), so drop it and let the Goals panel fetch it again.
      context: null,
    }
  }

  /** Entries with `inScope: false` are names Agda marks out of scope (an
   *  implicit `{A : Set}` the clause doesn't bind by name, a shadowed
   *  variable, ...). Agda's own EmacsTop.hs still lists them, suffixed
   *  " (not in scope)", rather than dropping them.
   *  @param {Agda._ContextEntry[]} entries */
  function formatContextEntries(entries) {
    return entries
      .map(entry => `${entry.reifiedName || entry.originalName} : ${entry.binding}${entry.inScope ? '' : ' (not in scope)'}`)
      .join('\n')
  }

  /** A goal already containing a partial term (e.g. `{! n !}`) reports it
   *  back via `typeAux` -- Agda's own EmacsTop.hs renders this as a "Have:"
   *  (or, for an elaborated term, "Elaborates to:") line alongside the
   *  goal type, rather than silently ignoring the goal's current contents.
   *  @param {Agda._GoalTypeAux | undefined} typeAux */
  function formatGoalAux(typeAux) {
    switch (typeAux?.kind) {
      case 'GoalAndHave':         return `Have: ${typeAux.expr}`
      case 'GoalAndElaboration':  return `Elaborates to: ${typeAux.term}`
      default:                    return ''
    }
  }

  /** `boundary` (Cubical partial-element face constraints) and
   *  `outputForms` (leftover unification constraints) are already sent by
   *  ALS's JSON on every GoalType response -- EmacsTop.hs's Goal_GoalType
   *  rendering shows them as "Boundary (wanted)"/"Constraints" sections
   *  rather than dropping them, which is what this app did before.
   *  @param {string[] | undefined} lines
   *  @param {string} heading */
  function formatGoalSection(lines, heading) {
    return lines?.length ? `${heading}:\n${lines.join('\n')}` : ''
  }

  /** The Goals panel's details for a goal, kept in Agda's own pieces (the
   *  fields of each context entry, one item per boundary face and per
   *  constraint) so the panel can lay them out. Empty parts are left out.
   *  @param {Agda._GoalInfo | undefined} goalInfo
   *  @returns {{ type?: string, context?: import('./effects').GoalContextSection[] }} */
  function summarizeGoalInfo(goalInfo) {
    if (goalInfo?.kind !== 'GoalType') return {}
    const { typeAux, boundary, entries, outputForms } = goalInfo
    /** @type {import('./effects').GoalContextSection[]} */
    const context = []
    if (typeAux?.kind === 'GoalAndHave') context.push({ kind: 'have', items: [typeAux.expr] })
    if (typeAux?.kind === 'GoalAndElaboration') context.push({ kind: 'elaboration', items: [typeAux.term] })
    if (boundary?.length) context.push({ kind: 'boundary', items: boundary })
    if (entries?.length) {
      context.push({
        kind: 'context',
        entries: entries.map(entry => ({
          name: entry.reifiedName || entry.originalName,
          type: entry.binding,
          inScope: entry.inScope,
        })),
      })
    }
    if (outputForms?.length) context.push({ kind: 'constraints', items: outputForms })
    return { type: goalInfo.type, context }
  }

  /** Column-aligns the `:` across entries, matching agda-mode-vscode's own
   *  rendering (e.g. `_+_     : N -> N -> N` / `bar : N`, names padded to
   *  the widest one) rather than a flat unaligned `name : term` per line.
   *  @param {Array<{name: string, term: string}>} items */
  function formatNameTermList(items) {
    const entries = items ?? []
    const width = Math.max(0, ...entries.map(({ name }) => name.length))
    return entries.map(({ name, term }) => `${name.padEnd(width)} : ${term}`).join('\n')
  }

  /** ALS's ModuleContents response sends `names` (the module's own
   *  submodules) alongside `contents` (its typed names) -- EmacsTop.hs's
   *  Info_ModuleContents renders both as a "Modules" section above a
   *  "Names" section, but `names` was declared in app.d.ts and never read.
   *  Only add the "Modules" section when there actually are submodules, so
   *  a plain module-contents query (the common case) renders unchanged.
   *  @param {Agda.ModuleContents} info */
  function formatModuleContents(info) {
    const names = formatNameTermList(info.contents)
    if (!info.names?.length) return names
    return `Modules:\n${info.names.join('\n')}\n\nNames:\n${names}`
  }

  /** Matches EmacsTop.hs's `mkOr` + `punctuate comma` rendering exactly:
   *  the last two names are joined with "or", everything before that with
   *  commas -- e.g. `['z', 's']` -> "z or s", `['a', 'b', 'c']` -> "a, b or c".
   *  @param {string[]} constructors */
  function formatIntroConstructors(constructors) {
    if (constructors.length <= 1) return `Don't know which constructor to introduce of ${constructors.join('')}`
    const init = constructors.slice(0, -2)
    const lastTwo = constructors.slice(-2).join(' or ')
    return `Don't know which constructor to introduce of ${[...init, lastTwo].join(', ')}`
  }

  const QUERY_SEPARATOR = '────────────────────────────────────────────────────────────'

  /**
   * Returns { label, content } if this DisplayInfo is a query result,
   * or null if it should stay in the log.
   * @param {Agda._Info} info
   * @returns {{ label: string, content: string } | null}
   */
  function getQueryResult(info) {
    if (info.kind === 'GoalSpecific') {
      const gi = info.goalInfo
      if (!gi) return null
      switch (gi.kind) {
        case 'GoalType': {
          const boundary = formatGoalSection(gi.boundary, 'Boundary (wanted)')
          const aux = formatGoalAux(gi.typeAux)
          const context = formatContextEntries(gi.entries ?? [])
          const constraints = formatGoalSection(gi.outputForms, 'Constraints')
          const label = context ? 'Goal Type and Context' : 'Goal Type'
          const header = [gi.type ?? '', boundary, aux].filter(Boolean).join('\n')
          const content = context ? `${header}\n${QUERY_SEPARATOR}\n${context}` : header
          return { label, content: constraints ? `${content}\n${constraints}` : content }
        }
        case 'NormalForm':    return { label: 'Normal Form', content: gi.expr ?? '' }
        case 'InferredType':  return { label: 'Inferred Type', content: gi.expr ?? '' }
        case 'CurrentGoal':   return { label: 'Current Goal', content: gi.type ?? '' }
        case 'HelperFunction':return { label: 'Helper Function', content: gi.signature ?? '' }
        default: return null
      }
    }
    switch (info.kind) {
      case 'Context':        return { label: 'Context', content: formatContextEntries(info.context ?? []) }
      case 'IntroNotFound':  return { label: 'Intro', content: 'No introduction forms found.' }
      case 'IntroConstructorUnknown': return { label: 'Intro', content: formatIntroConstructors(info.constructors) }
      case 'WhyInScope':     return { label: 'Why in Scope', content: info.message ?? '' }
      case 'SearchAbout':    return { label: 'Search About', content: formatNameTermList(info.results) || `No definitions about ${info.search.trim().split(/\s+/).join(', ')}.` }
      case 'ModuleContents': return { label: 'Module Contents', content: formatModuleContents(info) }
      case 'NormalForm':     return { label: 'Normal Form', content: info.expr ?? '' }
      case 'InferredType':   return { label: 'Inferred Type', content: info.expr ?? '' }
      case 'Constraints':    return { label: 'Constraints', content: formatConstraints(info.constraints) }
      default: return null
    }
  }

  /**
   * The warnings that come with an Error (JSONTop: getAllWarningsOfTCErr).
   * @param {{warnings?: unknown[]}} info
   * @returns {string[]}
   */
  function errorWarningMessages(info) {
    return (info.warnings ?? [])
      .map(w => typeof w === 'string' ? w : /** @type {{message?: unknown}} */ (w)?.message)
      .filter(/** @returns {m is string} */ m => typeof m === 'string' && m.length > 0)
  }

  /** @param {Agda._Info} info */
  function formatDisplayInfo(info) {
    switch (info.kind) {
      case 'Error': {
        // Agda reports the warnings it had met with the error (native Emacs
        // mode shows them under "Warnings" in the same *Error* buffer).
        const warnings = errorWarningMessages(info)
        return [info.error.message, ...warnings].join('\n\n')
      }
      case 'AllGoalsWarnings': {
        const parts = []
        for (const err of info.errors ?? []) parts.push(err.message)
        for (const warning of info.warnings ?? []) parts.push(warning.message)
        for (const goal of info.visibleGoals ?? []) parts.push(formatConstraint(goal))
        for (const goal of info.invisibleGoals ?? []) parts.push(formatConstraint(goal))
        return parts.join('\n\n')
      }
      case 'Version':
        return info.version
      case 'Auto':
        return info.info ?? ''
      default: {
        const q = getQueryResult(info)
        if (q) return q.content
        return JSON.stringify(info)
      }
    }
  }

  /** @param {string} message */
  function isAgdaInternalErrorMessage(message) {
    return message.includes('An internal error has occurred') ||
      message.includes('__IMPOSSIBLE_VERBOSE__')
  }

  /** @param {number | Agda._InteractionPoint} interactionPoint */
  function getInteractionPointId(interactionPoint) {
    return typeof interactionPoint === 'number' ? interactionPoint : interactionPoint.id
  }

  /** @type {Partial<Record<ALSResponseType, (this: ALSMessageRouter, contents: any) => void>>} */
  const handlers = {
    ResponseDoneAborting() {
      controller.doneAborting = true
    },
    ResponseStatus([checked, showImplicitArgs]) {
      controller.checked = checked
      controller.showImplicitArgs = showImplicitArgs
      // The non-raw ResponseStatus doesn't carry showIrrelevantArgs.
      controller.onDisplayOptionsChange({ showImplicitArgs, showIrrelevantArgs: controller.showIrrelevantArgs })
    },
    ResponseClearHighlightingTokenBased() {
      // @ts-expect-error: synthetic response object omits the schema's `kind` discriminant
      return rawJsonHandlers.ClearHighlighting({ tokenBased: 'TokenBased' })
    },
    ResponseClearHighlightingNotOnlyTokenBased() {
      // @ts-expect-error: synthetic response object omits the schema's `kind` discriminant
      return rawJsonHandlers.ClearHighlighting({ tokenBased: 'NotOnlyTokenBased' })
    },
    ResponseHighlightingInfoDirect(contents) {
      const infos = alsHighlightingInfosDirectSchema.decode(contents)
      // @ts-expect-error: the decoder's `kind` is typed as string, not the 'HighlightingInfo' literal
      return rawJsonHandlers.HighlightingInfo(infos)
    },
    ResponseInteractionPoints(contents) {
      if (!shouldAcceptEditorResponse('InteractionPoints')) return
      const ids = alsInteractionPointsSchema.decode(contents)

      // we can map CM's data back to Agda's ranges but it is too much work
      const holes = editorView.state.field(highlightState).otherAspects.update({
        filter: (_ff, _tt, value) => value.spec.isHole
      })

      editorView.dispatch({
        ...buildLegacyGoalTransaction(editorView.state, holes, ids, { replace: controller.replaceGoals }),
      })
    },
    ResponseJSONRaw(/** @type {Agda._Resp} */contents) {
      const handler = rawJsonHandlers[contents.kind]
      if (handler) {
        return handler(/** @type {any} */(contents))
      }
      console.warn('unrecognized raw response', contents)
    }
  }

  /** @type {Partial<{[k in Agda._Resp['kind']]: (resp: Extract<Agda._Resp, {kind: k}>) => void}>} */
  const rawJsonHandlers = {
    Status({ status: { checked, showImplicitArguments, showIrrelevantArguments }}) {
      controller.checked = checked
      controller.showImplicitArgs = showImplicitArguments
      controller.showIrrelevantArgs = showIrrelevantArguments
      controller.onDisplayOptionsChange({ showImplicitArgs: showImplicitArguments, showIrrelevantArgs: showIrrelevantArguments })
    },
    DoneAborting() {
      controller.doneAborting = true
    },
    ClearRunningInfo() {
      editorView.dispatch({ effects: clearRunningInfo.of() })
    },
    RunningInfo({ message, debugLevel }) {
      editorView.dispatch({ effects: emitRunningInfo.of({ message, debugLevel }) })
    },
    DisplayInfo({ info }) {
      const stale = !shouldAcceptEditorResponse('DisplayInfo')
      if (info.kind === 'AllGoalsWarnings') {
        if (!stale) {
          editorView.dispatch({
            effects: setGoalInfo.of([
              ...(info.visibleGoals ?? []),
              ...(info.invisibleGoals ?? []),
            ].map(summarizeGoal)),
          })
        }
      } else if (info.kind === 'GoalSpecific') {
        if (!stale) {
          const goalInfo = summarizeGoalInfo(info.goalInfo)
          editorView.dispatch({
            effects: setGoalInfo.of([{
              id: info.interactionPoint.id,
              range: formatRange(info.interactionPoint.range?.[0]),
              ...goalInfo,
            }]),
          })
        }
      }
      const message = formatDisplayInfo(info)
      if (stale) return
      if (isAgdaInternalErrorMessage(message)) {
        controller.lastAgdaInternalError = message
        console.warn('Suppressed Agda internal error:', message)
        return
      }
      if (info.kind === 'Error') {
        controller.lastAgdaError = message
        controller.lastAgdaDiagnostics = [
          toAgdaDiagnostic(info.error.message, 'error'),
          ...errorWarningMessages(info).map(w => toAgdaDiagnostic(w, 'warning')),
        ]
        // Not logged here: the caller reports it once (the shortcut runner
        // logs "Give failed: …"; background fetches don't log).
        return
      } else if (info.kind === 'AllGoalsWarnings') {
        // Agda's non-fatal errors (unsolved metas or constraints) and its
        // warnings: listed in the Errors tab, but the command that reported
        // them still did its job -- a Give that worked, or Show goals itself
        // -- so they don't fail it, as in agda-mode-vscode's "All Goals,
        // Errors" panel. A warnings-only Load lists its warnings too.
        controller.lastAgdaDiagnostics = [
          ...(info.errors ?? []).map(e => toAgdaDiagnostic(e.message, 'error')),
          ...(info.warnings ?? []).map(w => toAgdaDiagnostic(w.message, 'warning')),
        ]
      }
      if (!controller.suppressDisplayInfo) {
        const queryResult = getQueryResult(info)
        if (queryResult) {
          controller.appendQueryResult(queryResult.label, queryResult.content)
        } else {
          emitMessage(message)
        }
      }
    },
    JumpToError({ filepath, position }) {
      if (!shouldAcceptEditorResponse('JumpToError')) return
      if (filepath !== controller.currentFilePath) {
        controller.lastJumpToError = { filepath, position }
        return
      }
      // Agda's position is posPos, counted from 1 (Emacs goto-char;
      // agda-mode-vscode State__Response.res subtracts 1).
      const agdaPosition = Math.max(0, position - 1)
      if (controller.onJumpToError) {
        const cmPosition = agdaUtf8PositionToCm(editorView.state, agdaPosition)
        controller.onJumpToError(cmPosition)
        controller.lastJumpToError = { filepath, position, cmPosition }
        return
      }
      const cmPosition = focusAgdaUtf8Position(editorView, agdaPosition)
      controller.lastJumpToError = { filepath, position, cmPosition }
    },
    ClearHighlighting() {
      if (!shouldAcceptEditorResponse('ClearHighlighting')) return
      // agda-mode-vscode does not distinguish TokenBased from
      // NotOnlyTokenBased -- its protocol parser collapses both into the
      // same ClearHighlighting response and always does a full reset
      // (Response.res, State__Response.res). Match that here rather than
      // treating them differently.
      clearHighlighting(false)
    },
    HighlightingInfo({ direct, info }) {
      if (!shouldAcceptEditorResponse('HighlightingInfo')) return
      if (!direct) {
        throw new Error('indrect highlighting is not implemented')
      }
      if (info.remove) clearHighlighting(true)
      editorView.dispatch({
        effects: buildHighlightEffects(editorView.state, info.payload)
      })
    },
    InteractionPoints({ interactionPoints }) {
      if (!shouldAcceptEditorResponse('InteractionPoints')) return
      const transaction = buildGoalTransaction(editorView.state, interactionPoints, { replace: controller.replaceGoals })
      const before = editorView.state.doc
      editorView.dispatch({
        ...transaction,
      })
      if (editorView.state.doc !== before) controller.goalExpansions++
    },
    GiveAction({ interactionPoint, giveResult }) {
      if (!shouldAcceptEditorResponse('GiveAction')) {
        controller.pendingGiveGoal = undefined
        return
      }
      const interactionPointId = getInteractionPointId(interactionPoint)
      const fallbackGoal = controller.pendingGiveGoal?.id === interactionPointId
        ? controller.pendingGiveGoal
        : undefined
      let replaced = true
      if ('str' in giveResult) {
        replaced = replaceGoal(editorView, interactionPointId, giveResult.str, fallbackGoal)
      } else if ('paren' in giveResult) {
        replaced = removeGoalBoundary(editorView, interactionPointId, Boolean(giveResult.paren), fallbackGoal)
      } else {
        console.warn('unhandled give action', giveResult)
      }
      if (controller.autoAllGiven !== undefined) {
        // A goal that is gone is no error here: run again without a Load,
        // Agda 2.7 and 2.8 also give the goals the last run solved.
        if (replaced) controller.autoAllGiven++
        return
      }
      if (!replaced) emitMessage(`Could not find goal ${interactionPointId} in the editor.`)
      controller.pendingGiveGoal = undefined
    },
    /** Solve constraints' answer: which goals Agda's constraints already
     *  determine. Only recorded here -- the controller gives each one once
     *  the command is done, as Emacs and agda-mode-vscode do. */
    SolveAll({ solutions }) {
      if (!shouldAcceptEditorResponse('SolveAll')) return
      controller.pendingSolutions = solutions.map(({ interactionPoint, expression }) => ({
        id: getInteractionPointId(interactionPoint),
        expression,
      }))
    },
    MakeCase({ variant, clauses }) {
      if (!shouldAcceptEditorResponse('MakeCase')) {
        controller.pendingCaseSplitGoal = undefined
        return
      }
      const renderedClauses = clauses.map(String)
      if (!renderedClauses.length) return

      // The goal as it is now (it moves with edits made while Agda worked),
      // falling back to where it was when the command was issued.
      const pending = controller.pendingCaseSplitGoal
      controller.pendingCaseSplitGoal = undefined
      const live = pending ? getAgdaGoalById(editorView.state, pending.id) : undefined
      const goal = live ? goalToLegacyRange(live) : pending
      if (goal) {
        replaceGoalClause(editorView, goal, renderedClauses, variant)
      } else {
        emitMessage(renderedClauses.join('\n'))
      }
    }
  }

  return handlers
}
