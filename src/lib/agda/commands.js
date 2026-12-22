/**
 * Browser-side Agda interaction command builders.
 *
 * These mirror agda-mode-vscode's Request encoder for Agda 2.8, but return
 * only the inner command because AgdaController wraps it in IOTCM.
 */

/** @typedef {'AsIs' | 'Simplified' | 'Instantiated' | 'Normalised' | 'HeadNormal'} Normalization */
/** @typedef {'DefaultCompute' | 'IgnoreAbstract' | 'UseShowInstance'} ComputeMode */

/**
 * @typedef AgdaCommandGoal
 * @prop {number} id
 */

/** @param {string} content */
function quoted(content) {
  return JSON.stringify(content)
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 */
export function goalTypeCommand(normalization, goal) {
  return `(Cmd_goal_type ${normalization} ${goal.id} noRange "")`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 */
export function contextCommand(normalization, goal) {
  return `(Cmd_context ${normalization} ${goal.id} noRange "")`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 */
export function goalTypeContextCommand(normalization, goal) {
  return `(Cmd_goal_type_context ${normalization} ${goal.id} noRange "")`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function goalTypeContextInferCommand(normalization, goal, content) {
  return `(Cmd_goal_type_context_infer ${normalization} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function goalTypeContextCheckCommand(normalization, goal, content) {
  return `(Cmd_goal_type_context_check ${normalization} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {string} content
 */
export function searchAboutToplevelCommand(normalization, content) {
  return `(Cmd_search_about_toplevel ${normalization} ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function moduleContentsCommand(normalization, goal, content) {
  return `(Cmd_show_module_contents ${normalization} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {string} content
 */
export function moduleContentsToplevelCommand(normalization, content) {
  return `(Cmd_show_module_contents_toplevel ${normalization} ${quoted(content)})`
}

/**
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function whyInScopeCommand(goal, content) {
  return `(Cmd_why_in_scope ${goal.id} noRange ${quoted(content)})`
}

/** @param {string} content */
export function whyInScopeToplevelCommand(content) {
  return `(Cmd_why_in_scope_toplevel ${quoted(content)})`
}

/**
 * @param {AgdaCommandGoal} goal
 * @param {string} range
 * @param {string} content
 */
export function giveCommand(goal, range, content) {
  return `(Cmd_give WithoutForce ${goal.id} ${range} ${quoted(content)})`
}

/**
 * @param {AgdaCommandGoal} goal
 * @param {string} range
 * @param {string} content
 * @param {boolean} [patternLambda] fill an empty goal of a function type with
 *   `λ { x → ? }`, which can be case split, instead of `λ x → ?`
 */
export function refineCommand(goal, range, content, patternLambda = false) {
  return `(Cmd_refine_or_intro ${patternLambda ? 'True' : 'False'} ${goal.id} ${range} ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} range
 * @param {string} content
 */
export function autoOneCommand(normalization, goal, range, content) {
  return `(Cmd_autoOne ${normalization} ${goal.id} ${range} ${quoted(content)})`
}

/**
 * Auto on every goal. Agda answers with one GiveAction per goal it solved,
 * and says nothing about the others.
 * @param {Normalization} normalization
 */
export function autoAllCommand(normalization) {
  return `(Cmd_autoAll ${normalization})`
}

/** @param {string} interaction */
export function isAutoAllCommand(interaction) {
  return interaction.startsWith('(Cmd_autoAll ')
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function elaborateGiveCommand(normalization, goal, content) {
  return `(Cmd_elaborate_give ${normalization} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {AgdaCommandGoal} goal
 * @param {string} range
 * @param {string} content
 */
export function makeCaseCommand(goal, range, content) {
  return `(Cmd_make_case ${goal.id} ${range} ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function helperFunctionCommand(normalization, goal, content) {
  return `(Cmd_helper_function ${normalization} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function inferCommand(normalization, goal, content) {
  return `(Cmd_infer ${normalization} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {Normalization} normalization
 * @param {string} content
 */
export function inferToplevelCommand(normalization, content) {
  return `(Cmd_infer_toplevel ${normalization} ${quoted(content)})`
}

/**
 * @param {ComputeMode} computeMode
 * @param {AgdaCommandGoal} goal
 * @param {string} content
 */
export function computeCommand(computeMode, goal, content) {
  return `(Cmd_compute ${computeMode} ${goal.id} noRange ${quoted(content)})`
}

/**
 * @param {ComputeMode} computeMode
 * @param {string} content
 */
export function computeToplevelCommand(computeMode, content) {
  return `(Cmd_compute_toplevel ${computeMode} ${quoted(content)})`
}

/** Lists the constraints Agda still has to solve. Takes no normalization
 *  before Agda 2.9 (both 2.7.0.1 and 2.8.0 declare a bare `Cmd_constraints`),
 *  which is also how agda-mode-vscode sends it to those versions. */
export function constraintsCommand() {
  return '(Cmd_constraints)'
}

/**
 * All goals and unsolved metas; answered with AllGoalsWarnings, like Load.
 * @param {Normalization} normalization
 */
export function metasCommand(normalization) {
  return `(Cmd_metas ${normalization})`
}

/**
 * Asks Agda which goals its constraints already determine. Agda sends the
 * solutions in a SolveAll response but doesn't fill them in; that is up to
 * the client (handlers.js records them, AgdaController gives them one by
 * one), as in Emacs and agda-mode-vscode.
 * @param {Normalization} normalization
 */
export function solveAllCommand(normalization) {
  return `(Cmd_solveAll ${normalization})`
}

/**
 * Like solveAllCommand, for one goal only.
 *
 * Agda lowers the level it gets here by one step (Simplified -> AsIs,
 * Instantiated -> Simplified; `Cmd_solveOne` in its InteractionTop.hs), since
 * Emacs counts this command's levels from Simplified. So send one step up,
 * and `normalization` means the same as for solveAllCommand.
 * @param {Normalization} normalization the level the solution should have
 * @param {AgdaCommandGoal} goal
 */
export function solveOneCommand(normalization, goal) {
  const level = normalization === 'AsIs' ? 'Simplified'
    : normalization === 'Simplified' ? 'Instantiated'
      : normalization
  return `(Cmd_solveOne ${level} ${goal.id} noRange "")`
}

/** Flips whether subsequent goal/query output shows implicit `{...}`
 *  arguments. agda-mode-vscode only sends the toggle; Emacs also sends
 *  `ShowImplicitArgs True/False` when given a prefix argument, which this
 *  app doesn't offer. */
export function toggleImplicitArgsCommand() {
  return '(ToggleImplicitArgs)'
}

/** Flips whether subsequent goal/query output shows irrelevant `.`-prefixed
 *  arguments -- same scope note as `toggleImplicitArgsCommand`. */
export function toggleIrrelevantArgsCommand() {
  return '(ToggleIrrelevantArgs)'
}

/** Interrupts the command Agda is currently running. Must be sent outside
 *  the controller's command queue (which would wait behind the very command
 *  being aborted), so callers wrap it in IOTCM themselves. */
export function abortCommand() {
  return '(Cmd_abort)'
}
