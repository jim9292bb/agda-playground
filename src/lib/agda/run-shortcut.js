import { getAgdaShortcutContext } from './shortcut-context'
import { setGoalContent } from './editor-mutations'
import { getAgdaGoalById } from './goal-state'
import { pinnedPositions, pinPosition, unpinPosition } from '$lib/codemirror/pinned-positions'

/** @import { EditorView } from '@codemirror/view' */
/** @import { AgdaController } from '$lib/controller.svelte' */
/** @import { AgdaShortcutContext } from './shortcut-context' */

/**
 * @typedef {{id: number | string, range?: string, type?: string, context?: import('./effects').GoalContextSection[]}} GoalInfo
 */

/**
 * Side effects tied to how a command run ends. Neither is called when the
 * command is never sent at all (Agda not active, or waiting on the input
 * prompt -- the prompt carries the hooks and passes them to runAgdaCommand
 * itself once submitted).
 * @typedef {object} AgdaShortcutHooks
 * @prop {() => void} [onSuccess]
 *   Called once Agda has accepted the interaction, before "<label> finished."
 *   is logged. A throw here is reported to the console, never turned into a
 *   "<label> failed" (Agda already ran the command).
 * @prop {() => void} [onFailure]
 *   Called when building or running the interaction throws.
 * @prop {boolean} [allowEmptyInput]
 *   The input prompt may be submitted empty (Case split: empty splits on
 *   the result, Emacs's "empty for split on result").
 * @prop {boolean} [writeInputToGoal]
 *   Write the prompt's input into the empty goal before running the command
 *   (Give: Agda answers a literal give by keeping the hole's own text, so it
 *   has to be there, as Emacs and agda-mode-vscode put it there too).
 */

/**
 * Runs `presync` (a notebook's prefix re-load), then resolves the command's
 * goal where the caret was when the command was issued, not where it is by
 * then: a click in another cell during the re-load must not redirect it.
 * @param {EditorView} view
 * @param {AgdaController} agdaController
 * @param {((view: EditorView) => Promise<void>) | undefined} presync
 * @returns {Promise<AgdaShortcutContext>}
 */
async function syncAndGetContext(view, agdaController, presync) {
  const contextAt = (/** @type {number | undefined} */ pos) =>
    getAgdaShortcutContext(view, agdaController.currentFilePath, agdaController.receivedNumericAgdaVersion, pos)
  if (!presync) {
    await agdaController.syncSourceFileToDrive()
    return contextAt(undefined)
  }
  const key = Symbol('agda-command')
  view.dispatch({ effects: pinPosition.of({ key, pos: view.state.selection.main.head }) })
  try {
    await presync(view)
    return contextAt(view.state.field(pinnedPositions, false)?.get(key))
  } finally {
    view.dispatch({ effects: unpinPosition.of(key) })
  }
}

/**
 * Writes `input` into goal `goalId` with the caret inside it, then syncs and
 * resolves the context afresh, so the range sent covers the new text.
 * @param {EditorView} view
 * @param {AgdaController} agdaController
 * @param {((view: EditorView) => Promise<void>) | undefined} presync
 * @param {number} goalId
 * @param {string} input
 * @returns {Promise<AgdaShortcutContext>}
 */
async function fillGoalAndGetContext(view, agdaController, presync, goalId, input) {
  if (!setGoalContent(view, goalId, input)) throw new Error(`goal ${goalId} is no longer in the editor.`)
  const goal = getAgdaGoalById(view.state, goalId)
  if (goal) view.dispatch({ selection: { anchor: goal.outerTo - 2 } })
  return syncAndGetContext(view, agdaController, presync)
}

/** @param {unknown} err */
function errorMessage(err) {
  return err instanceof Error ? err.message : String(err)
}

/**
 * Abort (C-c C-x C-a), with the log lines that say what it did.
 * @param {AgdaController} agdaController
 * @param {(text: string) => void} appendLog
 */
export async function abortAgdaCommand(agdaController, appendLog) {
  if (agdaController.alsWorkerStatus !== 'active') {
    appendLog('Abort: Agda is not active.\n')
    return
  }
  appendLog('Abort...\n')
  let result
  try {
    result = await agdaController.abortRunningCommand()
  } catch (err) {
    appendLog(`Abort failed: ${errorMessage(err)}\n`)
    return
  }
  if (result === 'idle') appendLog('Abort: no command is running.\n')
  else if (result === 'aborted') appendLog('Aborted.\n')
  else appendLog('Abort: the command ran to the end before Agda could stop it. Agda in the browser cannot interrupt a computation; use Restart to stop a long one.\n')
}

/**
 * The one place that turns "build an interaction, send it to Agda" into the
 * log lines and hook calls every command path shares: the direct shortcut
 * paths below and both pages' input-prompt submit.
 * @param {{
 *   label: string,
 *   agdaController: AgdaController,
 *   appendLog: (text: string) => void,
 *   hooks?: AgdaShortcutHooks,
 *   build: () => string | void | Promise<string | void>,
 * }} opts
 */
export async function runAgdaCommand({ label, agdaController, appendLog, hooks = {}, build }) {
  try {
    appendLog(`${label}...\n`)
    const interaction = await build()
    if (interaction) await agdaController.runAgdaInteraction(interaction)
  } catch (err) {
    hooks.onFailure?.()
    appendLog(`${label} failed: ${errorMessage(err)}\n`)
    return
  }
  try {
    hooks.onSuccess?.()
  } catch (err) {
    console.error(`${label}: onSuccess hook failed`, err)
  }
  appendLog(`${label} finished.\n`)
}

/**
 * @param {{
 *   label: string,
 *   view: EditorView,
 *   agdaController: AgdaController,
 *   appendLog: (text: string) => void,
 *   hooks?: AgdaShortcutHooks,
 *   presync?: (view: EditorView) => Promise<void>,
 *   command: (context: AgdaShortcutContext) => string | Promise<void>,
 * }} opts
 */
export async function runAgdaShortcut(opts) {
  const { label, view, agdaController, appendLog, hooks, presync, command } = opts
  if (agdaController.alsWorkerStatus !== 'active') {
    appendLog(`${label} failed: Agda is not active.\n`)
    return
  }

  await runAgdaCommand({
    label, agdaController, appendLog, hooks,
    build: async () => command(await syncAndGetContext(view, agdaController, presync)),
  })
}

/**
 * @param {{
 *   label: string,
 *   view: EditorView,
 *   agdaController: AgdaController,
 *   appendLog: (text: string) => void,
 *   hooks?: AgdaShortcutHooks,
 *   presync?: (view: EditorView) => Promise<void>,
 *   command: (context: AgdaShortcutContext, input: string) => string | Promise<void>,
 *   onNeedsInput: (
 *     label: string,
 *     view: EditorView,
 *     context: AgdaShortcutContext,
 *     command: (context: AgdaShortcutContext, input: string) => string | void | Promise<string | void>,
 *     hooks: AgdaShortcutHooks,
 *   ) => void,
 * }} opts
 */
export async function runAgdaShortcutWithInputPrompt(opts) {
  const { label, view, agdaController, appendLog, hooks = {}, presync, command, onNeedsInput } = opts
  if (agdaController.alsWorkerStatus !== 'active') {
    appendLog(`${label} failed: Agda is not active.\n`)
    return
  }

  /** @type {AgdaShortcutContext} */
  let context
  try {
    context = await syncAndGetContext(view, agdaController, presync)
  } catch (err) {
    hooks.onFailure?.()
    appendLog(`${label} failed: ${errorMessage(err)}\n`)
    return
  }

  if (!context.input.trim()) {
    const goalId = context.goal?.id
    onNeedsInput(label, view, context, hooks.writeInputToGoal && goalId !== undefined
      ? async (_context, input) => command(await fillGoalAndGetContext(view, agdaController, presync, goalId, input), input)
      : command, hooks)
    return
  }

  await runAgdaCommand({
    label, agdaController, appendLog, hooks,
    build: () => command(context, context.input),
  })
}
