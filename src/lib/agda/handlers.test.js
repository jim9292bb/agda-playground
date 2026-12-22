/// <reference types="vitest/globals" />

import { EditorState } from '@codemirror/state'
import { offsetTracking } from '$lib/codemirror/offsets'
import { agdaGoalState, getAgdaGoals } from './goal-state'
import { highlightState } from './highlight'
import { buildGoalTransaction } from './goals'
import { makeLSPResponseHandlerMap } from './handlers'

// See editor-mutations.test.js: none of these handlers touch any
// DOM-specific EditorView API beyond `.state` and `.dispatch`.
class FakeEditorView {
  /** @param {import('@codemirror/state').EditorState} state */
  constructor(state) {
    this.state = state
    /** @type {import('@codemirror/state').TransactionSpec[]} */
    this.dispatchLog = []
    /** @type {Event[]} */
    this.dispatchedEvents = []
    this.dom = { dispatchEvent: (/** @type {Event} */ e) => this.dispatchedEvents.push(e) }
  }
  /** @param {import('@codemirror/state').TransactionSpec} spec */
  dispatch(spec) {
    this.dispatchLog.push(spec)
    this.state = this.state.update(spec).state
  }
}

function makeController() {
  return {
    checked: false,
    showImplicitArgs: false,
    showIrrelevantArgs: false,
    suppressAgdaInternalErrors: false,
    suppressDisplayInfo: false,
    lastAgdaInternalError: /** @type {string | null} */ (null),
    lastAgdaError: /** @type {string | null} */ (null),
    lastAgdaDiagnostics: /** @type {any[]} */ ([]),
    lastJumpToError: /** @type {any} */ (null),
    pendingCaseSplitGoal: /** @type {any} */ (undefined),
    pendingGiveGoal: /** @type {any} */ (undefined),
    autoAllGiven: /** @type {number | undefined} */ (undefined),
    runDiscarded: false,
    checkedUpTo: /** @type {number | undefined} */ (undefined),
    goalExpansions: 0,
    /** @type {{label: string, content: string}[]} */
    queryResults: [],
    appendQueryResult(/** @type {string} */ label, /** @type {string} */ content) {
      this.queryResults.push({ label, content })
    },
    /** @type {{showImplicitArgs: boolean, showIrrelevantArgs: boolean}[]} */
    displayOptionChanges: [],
    onDisplayOptionsChange(/** @type {{showImplicitArgs: boolean, showIrrelevantArgs: boolean}} */ options) {
      this.displayOptionChanges.push(options)
    },
  }
}

/** @param {string} doc */
function makeSetup(doc) {
  const state = EditorState.create({ doc, extensions: [offsetTracking(), agdaGoalState, highlightState] })
  const view = new FakeEditorView(state)
  const controller = makeController()
  const handlers = makeLSPResponseHandlerMap(controller, /** @type {any} */ (view))
  return { view, controller, handlers }
}

describe('ResponseStatus', () => {
  it('copies checked/showImplicitArgs onto the controller', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseStatus?.([true, true])
    expect(controller.checked).toBe(true)
    expect(controller.showImplicitArgs).toBe(true)
  })

  it('reports the display options, keeping the irrelevant flag it lacks', () => {
    const { controller, handlers } = makeSetup('')
    controller.showIrrelevantArgs = true
    handlers.ResponseStatus?.([false, true])
    expect(controller.displayOptionChanges).toEqual([{ showImplicitArgs: true, showIrrelevantArgs: true }])
  })
})

describe('ResponseJSONRaw > Status', () => {
  it('copies all three status flags', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'Status',
      status: { checked: true, showImplicitArguments: false, showIrrelevantArguments: true },
    }))
    expect(controller.checked).toBe(true)
    expect(controller.showImplicitArgs).toBe(false)
    expect(controller.showIrrelevantArgs).toBe(true)
    expect(controller.displayOptionChanges).toEqual([{ showImplicitArgs: false, showIrrelevantArgs: true }])
  })
})

describe('ResponseJSONRaw > DisplayInfo', () => {
  it('records an Error message as lastAgdaError with a parsed diagnostic', () => {
    const { controller, handlers } = makeSetup('')
    const message = '/source.agda:1.1-2: error: [Foo] Something went wrong'
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'Error', error: { message } },
    }))
    expect(controller.lastAgdaError).toBe(message)
    expect(controller.lastAgdaDiagnostics).toHaveLength(1)
  })

  it('suppresses an internal-error message instead of surfacing it as a normal error', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'Error', error: { message: 'An internal error has occurred: boom' } },
    }))
    expect(controller.lastAgdaInternalError).toContain('boom')
    expect(controller.lastAgdaError).toBeNull()
  })

  it('prefixes AllGoalsWarnings goal entries with their own ?id, not just the bare type', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'AllGoalsWarnings',
        errors: [],
        warnings: [],
        visibleGoals: [{ kind: 'OfType', constraintObj: { id: 0 }, type: 'N' }],
        invisibleGoals: [{ kind: 'JustSort', constraintObj: { id: 1 } }],
      },
    }))
    const emitSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.message?.includes('?0'))
    expect(/** @type {any} */ (emitSpec?.effects).value.message).toContain('?0 : N')
    expect(/** @type {any} */ (emitSpec?.effects).value.message).toContain('Sort ?1')
  })

  it('shows Boundary (wanted) and Constraints sections when a GoalType response carries them', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 0 },
        goalInfo: {
          kind: 'GoalType',
          type: 'N',
          boundary: ['i0 = z'],
          outputForms: ['n =?= m : N'],
          entries: [],
        },
      },
    }))
    expect(controller.queryResults).toEqual([
      {
        label: 'Goal Type',
        content: 'N\nBoundary (wanted):\ni0 = z\nConstraints:\nn =?= m : N',
      },
    ])
  })

  it('routes a GoalSpecific/GoalType result to appendQueryResult, combining type and context', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 0 },
        goalInfo: {
          kind: 'GoalType',
          type: 'Nat',
          entries: [{ inScope: true, reifiedName: 'n', originalName: 'n', binding: 'Nat' }],
        },
      },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Goal Type and Context', content: expect.stringContaining('Nat') },
    ])
  })

  it('keeps out-of-scope context entries, suffixed "(not in scope)", instead of dropping them', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 0 },
        goalInfo: {
          kind: 'GoalType',
          type: 'eq y x',
          entries: [
            { inScope: true, reifiedName: 'e', originalName: 'e', binding: 'eq x y' },
            { inScope: false, reifiedName: 'y', originalName: 'y', binding: 'A' },
            { inScope: false, reifiedName: 'x', originalName: 'x', binding: 'A' },
            { inScope: false, reifiedName: 'A', originalName: 'A', binding: 'Set' },
          ],
        },
      },
    }))
    expect(controller.queryResults).toEqual([
      {
        label: 'Goal Type and Context',
        content: expect.stringContaining(
          'e : eq x y\ny : A (not in scope)\nx : A (not in scope)\nA : Set (not in scope)',
        ),
      },
    ])
  })

  it('shows a "Have:" line for a goal that already contains a partial term', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 0 },
        goalInfo: {
          kind: 'GoalType',
          type: 'N',
          typeAux: { kind: 'GoalAndHave', expr: 'n' },
          entries: [{ inScope: true, reifiedName: 'n', originalName: 'n', binding: 'N' }],
        },
      },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Goal Type and Context', content: 'N\nHave: n\n────────────────────────────────────────────────────────────\nn : N' },
    ])
  })

  it('shows an "Elaborates to:" line for a goal with an elaborated term', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 0 },
        goalInfo: {
          kind: 'GoalType',
          type: 'N',
          typeAux: { kind: 'GoalAndElaboration', term: 'suc zero' },
          entries: [],
        },
      },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Goal Type', content: 'N\nElaborates to: suc zero' },
    ])
  })

  it('includes the Have type in the Goals panel context, not just the query result', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 0 },
        goalInfo: {
          kind: 'GoalType',
          type: 'N',
          typeAux: { kind: 'GoalAndHave', expr: 'n' },
          entries: [{ inScope: true, reifiedName: 'n', originalName: 'n', binding: 'N' }],
        },
      },
    }))
    const setGoalInfoSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.[0]?.id === 0)
    expect(/** @type {any} */ (setGoalInfoSpec?.effects).value[0].context).toEqual([
      { kind: 'have', items: ['n'] },
      { kind: 'context', entries: [{ name: 'n', type: 'N', inScope: true }] },
    ])
  })

  it('keeps each context entry, constraint and boundary face whole, under its own section', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 3 },
        goalInfo: {
          kind: 'GoalType',
          type: 'N → Set',
          entries: [
            { inScope: true, reifiedName: 'x', originalName: 'x', binding: 'N' },
            { inScope: false, reifiedName: 'y', originalName: 'y', binding: 'N →\n  N' },
          ],
          boundary: ['i = i0 ⊢ z'],
          outputForms: ['?0 (suc x) =< suc x ≡ x\n  (blocked on _120)', '_122 := λ x → ?0 x'],
        },
      },
    }))
    const setGoalInfoSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.[0]?.id === 3)
    expect(/** @type {any} */ (setGoalInfoSpec?.effects).value[0].context).toEqual([
      { kind: 'boundary', items: ['i = i0 ⊢ z'] },
      {
        kind: 'context',
        entries: [
          { name: 'x', type: 'N', inScope: true },
          { name: 'y', type: 'N →\n  N', inScope: false },
        ],
      },
      { kind: 'constraints', items: ['?0 (suc x) =< suc x ≡ x\n  (blocked on _120)', '_122 := λ x → ?0 x'] },
    ])
  })

  it('gives a goal with nothing to show an empty, known context', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 4 },
        goalInfo: { kind: 'GoalType', type: 'Bool', entries: [] },
      },
    }))
    const setGoalInfoSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.[0]?.id === 4)
    expect(/** @type {any} */ (setGoalInfoSpec?.effects).value[0].context).toEqual([])
  })

  it('dispatches setGoalInfo with the goal type/context for a GoalSpecific response', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'GoalSpecific',
        interactionPoint: { id: 7 },
        goalInfo: { kind: 'GoalType', type: 'Bool', entries: [] },
      },
    }))
    const setGoalInfoSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.[0]?.id === 7)
    expect(setGoalInfoSpec).toBeDefined()
  })

  it('discards everything (no controller mutation, no dispatch) when the document was replaced', () => {
    const { view, controller, handlers } = makeSetup('')
    controller.runDiscarded = true
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'Error', error: { message: 'stale error' } },
    }))
    expect(controller.lastAgdaError).toBeNull()
    expect(view.dispatchLog).toEqual([])
  })

  it('prints an unsolved meta that is not a goal by its own name, as Agda does', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'AllGoalsWarnings',
        errors: [],
        warnings: [],
        visibleGoals: [{ kind: 'OfType', constraintObj: { id: 0 }, type: 'N' }],
        invisibleGoals: [{ kind: 'OfType', constraintObj: { name: '_17' }, type: 'N' }],
      },
    }))
    const emitSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.message?.includes('?0'))
    expect(/** @type {any} */ (emitSpec?.effects).value.message).toBe('?0 : N\n\n_17 : N\n')
  })

  it("marks AllGoalsWarnings' non-fatal errors in the editor without failing the command", () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'AllGoalsWarnings',
        errors: [{ message: '/source.agda:19,7-8\nFailed to solve the following constraints:\n  g _17 = z : N (blocked on _17)' }],
        warnings: [],
        visibleGoals: [],
        invisibleGoals: [],
      },
    }))
    expect(controller.lastAgdaError).toBeNull()
    expect(controller.lastAgdaDiagnostics).toHaveLength(1)
  })

  it('lists the warnings of a Load that has no errors', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'AllGoalsWarnings',
        errors: [],
        warnings: [{ message: '/source.agda:9,1-8\nUnreachable clause' }],
        visibleGoals: [],
        invisibleGoals: [],
      },
    }))
    expect(controller.lastAgdaDiagnostics).toMatchObject([{ severity: 'warning', line: 9 }])
  })

  it('keeps an error without a location in the diagnostics', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'AllGoalsWarnings',
        errors: [{ message: 'error: [UnsolvedConstraints]\nFailed to solve the following constraints:' }],
        warnings: [],
        visibleGoals: [],
        invisibleGoals: [],
      },
    }))
    expect(controller.lastAgdaDiagnostics).toMatchObject([{ severity: 'error', line: undefined, code: 'UnsolvedConstraints' }])
  })

  it('shows and lists the warnings that come with a fatal error', () => {
    const { view, controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'Error',
        error: { message: '/source.agda:12,7-10\nSet₁ !=< Bool' },
        warnings: [{ message: '/source.agda:9,1-8\nUnreachable clause' }],
      },
    }))
    expect(controller.lastAgdaDiagnostics).toMatchObject([{ severity: 'error', line: 12 }, { severity: 'warning', line: 9 }])
    // Whoever ran the command logs lastAgdaError; here it would come twice.
    expect(controller.lastAgdaError).toContain('Unreachable clause')
    expect(view.dispatchLog).toEqual([])
  })

  it("records Solve's SolveAll answer for the controller to give", () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'SolveAll',
      solutions: [{ interactionPoint: 0, expression: 'z' }, { interactionPoint: { id: 2 }, expression: 's z' }],
    }))
    expect(/** @type {any} */ (controller).pendingSolutions).toEqual([
      { id: 0, expression: 'z' },
      { id: 2, expression: 's z' },
    ])
  })

  it('routes Show constraints to the Queries panel as Agda-formatted text', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'Constraints',
        constraints: [{
          constraint: { kind: 'Assign', constraintObj: '?0', value: 'z' },
          problems: [], range: [], unblocker: { kind: 'UnblockOnAll', blockers: [] },
        }],
      },
    }))
    expect(controller.queryResults).toEqual([{ label: 'Constraints', content: '?0 := z' }])
  })

  it('appends query results instead of the running-info log when not suppressed', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'NormalForm', expr: '42' },
    }))
    expect(controller.queryResults).toEqual([{ label: 'Normal Form', content: '42' }])
  })

  it('routes a top-level Context response to the Queries panel instead of dumping raw JSON into the log', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'Context',
        interactionPoint: { id: 0 },
        context: [
          { inScope: true, reifiedName: 'n', originalName: 'n', binding: 'Nat' },
          { inScope: false, reifiedName: 'A', originalName: 'A', binding: 'Set' },
        ],
      },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Context', content: 'n : Nat\nA : Set (not in scope)' },
    ])
  })

  it('routes IntroNotFound (Refine on an empty goal with no constructor candidates) to the Queries panel', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'IntroNotFound' },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Intro', content: 'No introduction forms found.' },
    ])
  })

  it('routes IntroConstructorUnknown (Refine on an ambiguous empty goal) to the Queries panel', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'IntroConstructorUnknown', constructors: ['z', 's'] },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Intro', content: "Don't know which constructor to introduce of z or s" },
    ])
  })

  it('joins three or more IntroConstructorUnknown candidates with commas before the final "or", matching EmacsTop.hs', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'IntroConstructorUnknown', constructors: ['a', 'b', 'c'] },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Intro', content: "Don't know which constructor to introduce of a, b or c" },
    ])
  })

  it('renders only the Names section when a module has no submodules', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'ModuleContents',
        names: [],
        telescope: [],
        contents: [{ name: 'refl', term: 'x ≡ x' }],
      },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Module Contents', content: 'refl : x ≡ x' },
    ])
  })

  it('adds a "Modules" section above "Names" when the queried module has submodules', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'ModuleContents',
        names: ['Data.Nat.Base.Sub', 'Data.Nat.Base.Add'],
        telescope: [],
        contents: [{ name: 'zero', term: 'ℕ' }],
      },
    }))
    expect(controller.queryResults).toEqual([
      {
        label: 'Module Contents',
        content: 'Modules:\nData.Nat.Base.Sub\nData.Nat.Base.Add\n\nNames:\nzero : ℕ',
      },
    ])
  })

  it('column-aligns Names entries by padding names to the widest one, matching agda-mode-vscode', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'ModuleContents',
        names: [],
        telescope: [],
        contents: [
          { name: '_+_', term: 'N -> N -> N' },
          { name: 'bar', term: 'N' },
          { name: 's', term: 'N -> N' },
          { name: 'z', term: 'N' },
        ],
      },
    }))
    expect(controller.queryResults).toEqual([
      {
        label: 'Module Contents',
        content: '_+_ : N -> N -> N\nbar : N\ns   : N -> N\nz   : N',
      },
    ])
  })

  it('column-aligns Search About results the same way', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: {
        kind: 'SearchAbout',
        search: 'N',
        results: [
          { name: 'isZero', term: 'N -> Bool' },
          { name: 'zero', term: 'N' },
        ],
      },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Search About', content: 'isZero : N -> Bool\nzero   : N' },
    ])
  })
})

describe('ResponseJSONRaw > DisplayInfo without results or goals', () => {
  it('says what a Search About without hits looked for', () => {
    const { controller, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'DisplayInfo',
      info: { kind: 'SearchAbout', search: 'Nat Bool', results: [] },
    }))
    expect(controller.queryResults).toEqual([
      { label: 'Search About', content: 'No definitions about Nat, Bool.' },
    ])
  })
})

describe('ResponseJSONRaw > ClearRunningInfo / RunningInfo', () => {
  it('dispatches a clearRunningInfo effect', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'ClearRunningInfo' }))
    expect(view.dispatchLog).toHaveLength(1)
  })

  it('dispatches an emitRunningInfo effect carrying the message/debugLevel', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'RunningInfo', message: 'checking...', debugLevel: 2 }))
    const spec = /** @type {any} */ (view.dispatchLog[0])
    expect(spec.effects.value).toEqual({ message: 'checking...', debugLevel: 2 })
  })
})

describe('ResponseJSONRaw > ClearHighlighting', () => {
  // agda-mode-vscode doesn't distinguish TokenBased from NotOnlyTokenBased --
  // both collapse into the same ClearHighlighting response and always do a
  // full reset (Response.res, State__Response.res) -- match that.
  it.each(['TokenBased', 'NotOnlyTokenBased'])(
    'dispatches clearHighlight for %s',
    tokenBased => {
      const { view, handlers } = makeSetup('')
      handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'ClearHighlighting', tokenBased }))
      expect(view.dispatchLog).toHaveLength(1)
    }
  )
})

describe('ResponseJSONRaw > InteractionPoints', () => {
  it('registers a tracked goal for each interaction point', () => {
    const { view, handlers } = makeSetup('foo = ?')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'InteractionPoints',
      interactionPoints: [
        { id: 0, range: [{ start: { pos: 7, line: 1, col: 7 }, end: { pos: 8, line: 1, col: 8 } }] },
      ],
    }))
    expect(view.state.doc.toString()).toBe('foo = {!   !}')
    expect(getAgdaGoals(view.state)).toHaveLength(1)
  })
})

describe('ResponseJSONRaw > GiveAction', () => {
  it('replaces the goal content on success', () => {
    const state = EditorState.create({ doc: 'foo = ?', extensions: [offsetTracking(), agdaGoalState, highlightState] })
    const view = new FakeEditorView(state)
    const controller = makeController()
    const handlers = makeLSPResponseHandlerMap(controller, /** @type {any} */ (view))
    view.dispatch(buildGoalTransaction(view.state, [
      { id: 0, range: [{ start: { pos: 7, line: 1, col: 7 }, end: { pos: 8, line: 1, col: 8 } }] },
    ]))

    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'GiveAction',
      interactionPoint: { id: 0 },
      giveResult: { str: 'zero' },
    }))
    expect(view.state.doc.toString()).toBe('foo = zero')
  })

  it('emits a "could not find goal" message when the goal is gone', () => {
    const { view, handlers } = makeSetup('foo = bar')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'GiveAction',
      interactionPoint: { id: 3 },
      giveResult: { str: 'zero' },
    }))
    const emitSpec = view.dispatchLog.find(spec =>
      /** @type {any} */ (spec.effects)?.value?.message?.includes('Could not find goal'))
    expect(emitSpec).toBeDefined()
  })

  it('counts the goals Auto fills in across goals, passing over the ones that are gone', () => {
    const { view, controller, handlers } = makeSetup('a = ?\nb = ?')
    view.dispatch(buildGoalTransaction(view.state, [
      { id: 0, range: [{ start: { pos: 5, line: 1, col: 5 }, end: { pos: 6, line: 1, col: 6 } }] },
      { id: 1, range: [{ start: { pos: 11, line: 2, col: 5 }, end: { pos: 12, line: 2, col: 6 } }] },
    ]))
    controller.autoAllGiven = 0
    for (const [id, str] of [[0, 'zero'], [7, 'gone'], [1, 'suc zero']]) {
      handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'GiveAction', interactionPoint: { id }, giveResult: { str } }))
    }
    expect(view.state.doc.toString()).toBe('a = zero\nb = suc zero')
    expect(controller.autoAllGiven).toBe(2)
    expect(view.dispatchLog.some(spec => /** @type {any} */ (spec.effects)?.value?.message)).toBe(false)
  })
})

describe('ResponseJSONRaw > MakeCase', () => {
  it('emits the joined clauses as a message when there is no pending case-split goal', () => {
    const { view, handlers } = makeSetup('')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'MakeCase', clauses: ['zero -> ?', 'suc n -> ?'] }))
    const spec = /** @type {any} */ (view.dispatchLog[0])
    expect(spec.effects.value.message).toBe('zero -> ?\nsuc n -> ?\n')
  })

  it('rewrites only the enclosing clause for an ExtendedLambda goal, not the whole line', () => {
    const { view, controller, handlers } = makeSetup('bar = λ { x → {! !} }')
    const goalFrom = 'bar = λ { x → '.length
    controller.pendingCaseSplitGoal = { from: goalFrom, to: goalFrom + '{! !}'.length }
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'MakeCase',
      variant: 'ExtendedLambda',
      clauses: ['zero → ?', 'suc n → ?'],
    }))
    expect(view.state.doc.toString()).toBe('bar = λ { zero → {!   !}\n       ; suc n → {!   !} }')
  })

  it('rewrites the whole line for a Function goal (default variant)', () => {
    const { view, controller, handlers } = makeSetup('  foo x = {! !}')
    controller.pendingCaseSplitGoal = { from: 10, to: 15 }
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'MakeCase',
      variant: 'Function',
      clauses: ['zero -> ?', 'suc n -> ?'],
    }))
    expect(view.state.doc.toString()).toBe('  zero -> {!   !}\n  suc n -> {!   !}')
  })
})

describe('a notebook command that has Agda check only the first cells again', () => {
  /** @param {import('@codemirror/state').EditorState} state */
  const highlighted = state => {
    /** @type {string[]} */
    const found = []
    state.field(highlightState).aspects.between(0, state.doc.length, (from, to) => { found.push(state.sliceDoc(from, to)) })
    return found
  }
  /** @param {[number, number]} range */
  const token = range => ({ range, atoms: ['function'], tokenBased: 'NotOnlyTokenBased', note: '', definitionSite: null })

  it('clears the highlighting of those cells alone, also after an edit', () => {
    const { view, controller, handlers } = makeSetup('one two')
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({
      kind: 'HighlightingInfo', direct: true, info: { remove: false, payload: [token([1, 4]), token([5, 8])] },
    }))
    expect(highlighted(view.state)).toEqual(['one', 'two'])
    controller.checkedUpTo = 3
    view.dispatch({ changes: { from: 0, insert: '-- typed meanwhile ' } })
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'ClearHighlighting', tokenBased: 'NotOnlyTokenBased' }))
    expect(highlighted(view.state)).toEqual(['two'])
  })

  it('counts the edits that write a `?` out as a hole', () => {
    const { view, controller, handlers } = makeSetup('a = ?')
    const interactionPoints = [{ id: 0, range: [{ start: { pos: 5, line: 1, col: 5 }, end: { pos: 6, line: 1, col: 6 } }] }]
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'InteractionPoints', interactionPoints }))
    expect(view.state.doc.toString()).toBe('a = {!   !}')
    expect(controller.goalExpansions).toBe(1)
    handlers.ResponseJSONRaw?.(/** @type {any} */ ({ kind: 'InteractionPoints', interactionPoints }))
    expect(controller.goalExpansions).toBe(1)
  })
})
