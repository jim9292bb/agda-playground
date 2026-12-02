<script>
import { attachAgdaIM } from '$lib/codemirror/agda-input-dom'

/**
 * The Goals section of the Agda side panel: every goal as `?n type`, the
 * active one expanded with its context; and the command-input prompt for
 * commands that need an expression.
 * @type {{
 * commandInputPrompt: null | {
 *   label: string,
 *   value: string,
 *   documentVersion: number,
 *   context: import('$lib/agda/shortcut-context').AgdaShortcutContext,
 *   command: (context: import('$lib/agda/shortcut-context').AgdaShortcutContext, input: string) => string | Promise<void>,
 *   hooks: import('$lib/agda/run-shortcut').AgdaShortcutHooks,
 * },
 * commandInputError: string,
 * panelGoalInfos: { id: number | string, range?: string, type?: string, context?: import('$lib/agda/effects').GoalContextSection[] }[],
 * activeGoalId: number | string | null,
 * activeGoalDetailStatus: 'idle' | 'loading' | 'ready' | 'error',
 * activeGoalDetailError: string,
 * commandInputElement: HTMLInputElement | undefined,
 * onSubmitCommandInput: () => void,
 * onCancelCommandInput: () => void,
 * onFocusGoal: (id: number | string) => void,
 * showHeader?: boolean,
 * }} */
let {
  commandInputPrompt,
  commandInputError,
  panelGoalInfos,
  activeGoalId,
  activeGoalDetailStatus,
  activeGoalDetailError,
  commandInputElement = $bindable(),
  onSubmitCommandInput,
  onCancelCommandInput,
  onFocusGoal,
  showHeader = true,
} = $props()

/** @param {HTMLInputElement} el */
function agdaInputAction(el) {
  const cleanup = attachAgdaIM(el)
  return { destroy: cleanup }
}

// Kept while the panel lives, so a collapsed Constraints stays collapsed in
// the next goal.
let constraintsOpen = $state(true)

/** How far a line is indented by Agda itself. @param {string} line */
function indentOf(line) {
  return line.length - line.trimStart().length
}

// Emacs mode's rule (EmacsTop.hs, `align 10`): names shorter than this share
// a column; a longer one stands on its own line, its type under that column.
const LONG_NAME = 10

/** @param {string} name */
function nameLength(name) {
  return Array.from(name).length
}

/** @param {import('$lib/agda/effects').GoalContextEntry[]} entries */
function nameColumn(entries) {
  return Math.max(0, ...entries.map(entry => nameLength(entry.name)).filter(length => length < LONG_NAME))
}
</script>

<!-- Agda's text, one block per line of Agda's own: a line the panel has to
     wrap continues 2ch further in than it started. -->
{#snippet agdaLines(/** @type {string} */ text)}
  {#each text.split('\n') as line, i (i)}{i ? '\n' : ''}<span class="agda-line" style:--indent={indentOf(line)}>{line}</span>{/each}
{/snippet}

<!-- The same for a text whose first line follows a label (a goal's number,
     "Have"): its later lines start where the first one's text does. -->
{#snippet labelledLines(/** @type {string} */ text, /** @type {import('svelte').Snippet} */ label)}
  {#each text.split('\n') as line, i (i)}{i ? '\n' : ''}<span class="agda-line" class:continued={i > 0} style:--indent={i ? indentOf(line) : 0}>{#if i === 0}<span class="line-label">{@render label()}</span>{' '}{/if}{line}</span>{/each}
{/snippet}

<!-- Inline text rather than a grid, so that copying gives `name : type`. -->
{#snippet contextEntries(/** @type {import('$lib/agda/effects').GoalContextEntry[]} */ entries)}
  <div class="goal-context-section" style:--name-column={nameColumn(entries)}>
    {#if entries.length}
      <div class="goal-context-heading">Context</div>
      {#each entries as entry, e (e)}
        {@const lines = entry.type.split('\n')}
        <div class="goal-context-item">{#each lines as line, i (i)}{i ? '\n' : ''}<span class="agda-line" class:entry-start={i === 0} class:entry-rest={i > 0} class:long-name={nameLength(entry.name) >= LONG_NAME} style:--indent={i ? indentOf(line) : 0}>{#if i === 0}<span class="entry-name">{entry.name}</span>{' '}<span class="entry-colon">:</span>{' '}{/if}{line}{#if i === lines.length - 1 && !entry.inScope}<span class="not-in-scope">{' (not in scope)'}</span>{/if}</span>{/each}</div>
      {/each}
    {:else}
      <div class="goal-context-none"><span class="goal-context-heading">Context</span> No local bindings.</div>
    {/if}
  </div>
{/snippet}

<section class="goals-section" aria-label="Goals">
  {#if showHeader}
    <header class="goals-header">
      <h2 class="panel-heading">Goals</h2>
    </header>
  {/if}
  {#if commandInputPrompt}
    <form class="command-input-panel" onsubmit={(event) => { event.preventDefault(); onSubmitCommandInput() }}>
      <label for="command-input">Input for {commandInputPrompt.label}</label>
      <div class="command-input-row">
        <input
          id="command-input"
          use:agdaInputAction
          bind:this={commandInputElement}
          bind:value={commandInputPrompt.value}
          autocomplete="off"
          spellcheck="false"
          placeholder="Agda expression or name"
          onkeydown={(/** @type {KeyboardEvent} */ event) => { if (event.key === 'Escape') { event.preventDefault(); onCancelCommandInput() } }} />
        <button type="submit">Run</button>
        <button type="button" onclick={onCancelCommandInput}>Cancel</button>
      </div>
      {#if commandInputError}
        <div class="command-input-error">{commandInputError}</div>
      {/if}
    </form>
  {/if}
  <div class="goals-list">
    {#if panelGoalInfos.length === 0}
      <div class="goals-empty">No goals.</div>
    {:else}
      <ul class="goals-items" aria-label="All goals">
        {#each panelGoalInfos as goal (`${goal.id}-${goal.range ?? ''}`)}
          {@const active = goal.id === activeGoalId}
          {@const details = active ? goal.context : undefined}
          <li class="goal-entry" class:active style:--id-length={String(goal.id).length + 1}>
            <button
              type="button"
              class="goal-row"
              aria-expanded={active}
              aria-label={`Focus goal ${goal.id}${goal.type ? `: ${goal.type}` : ''}`}
              onclick={() => onFocusGoal(goal.id)}>
              <svg class="goal-chevron" viewBox="0 0 12 12" aria-hidden="true"><path d="m4 2 4 4-4 4" /></svg>
              {#snippet goalId()}<span class="goal-id">?{goal.id}</span>{/snippet}
              {#if goal.type}
                {@render labelledLines(goal.type, goalId)}
              {:else}
                <span class="goal-type-muted">{@render labelledLines(active && activeGoalDetailStatus === 'loading' ? '…' : '?', goalId)}</span>
              {/if}
            </button>
            {#if details}
              <!-- The goal and what its contents have are read against each
                   other, so the rule comes after both. -->
              {#each details as section (section.kind)}
                {#if section.kind === 'have'}
                  <div class="goal-aux">
                    {#snippet haveLabel()}<span class="goal-context-heading">Have</span>{/snippet}
                    {@render labelledLines(section.items[0], haveLabel)}
                  </div>
                {:else if section.kind === 'elaboration'}
                  <div class="goal-aux">
                    <div class="goal-context-heading">Elaborates to</div>
                    {@render agdaLines(section.items[0])}
                  </div>
                {/if}
              {/each}
              <div class="goal-context">
                {#each details as section (section.kind)}
                  {#if section.kind === 'boundary'}
                    <div class="goal-context-section">
                      <div class="goal-context-heading">Boundary (wanted)</div>
                      {#each section.items as item, i (i)}
                        <div class="goal-context-item">{@render agdaLines(item)}</div>
                      {/each}
                    </div>
                  {/if}
                {/each}
                {@render contextEntries(details.find(section => section.kind === 'context')?.entries ?? [])}
                {#each details as section (section.kind)}
                  {#if section.kind === 'constraints'}
                    <details class="goal-context-section goal-constraints" bind:open={constraintsOpen}>
                      <summary class="goal-context-heading">
                        <svg class="goal-chevron" viewBox="0 0 12 12" aria-hidden="true"><path d="m4 2 4 4-4 4" /></svg>
                        Constraints
                      </summary>
                      {#each section.items as item, i (i)}
                        <div class="goal-context-item">{@render agdaLines(item)}</div>
                      {/each}
                    </details>
                  {/if}
                {/each}
              </div>
            {:else if active && activeGoalDetailStatus === 'loading'}
              <div class="goal-context goal-context-empty">Loading…</div>
            {:else if active && activeGoalDetailStatus === 'error'}
              <div class="goal-context goal-context-empty">{activeGoalDetailError}</div>
            {/if}
          </li>
        {/each}
      </ul>
    {/if}
  </div>
</section>

<style>
.goals-section {
  display: flex;
  flex-direction: column;
  height: 100%;
  min-height: 0;
}

.goals-header {
  flex: 0 0 auto;
  display: flex;
  align-items: center;
  gap: 7px;
  height: 32px;
  box-sizing: border-box;
  padding: 0 12px;
  border-bottom: 1px solid var(--app-border);
  background: var(--quiet-neutral-fill-softer);
}

.panel-heading {
  margin: 0;
  font-size: .66rem;
  font-weight: 650;
  color: var(--app-text-strong);
}

.command-input-panel {
  flex: 0 0 auto;
  border-bottom: 1px solid var(--app-border);
  padding: 8px 14px;
  background: color-mix(in srgb, var(--quiet-primary-fill-soft) 30%, var(--quiet-neutral-fill-softer));
}

.command-input-panel label {
  display: block;
  margin-bottom: 6px;
  color: var(--app-text-muted);
  font-size: .66rem;
  font-weight: 700;
}

.command-input-row {
  display: flex;
  gap: 6px;
}

.command-input-row input {
  min-width: 0;
  flex: 1 1;
  border: 1px solid var(--app-border-strong);
  border-radius: 6px;
  padding: 4px 8px;
  background: var(--app-surface);
  color: inherit;
  font-family: JuliaMono, monospace;
}

.command-input-row button {
  border: 1px solid var(--app-border);
  border-radius: 6px;
  padding: 4px 10px;
  background: var(--app-surface);
  color: inherit;
  cursor: pointer;
}

.command-input-row button:hover,
.command-input-row button:focus-visible {
  border-color: var(--quiet-primary-stroke-soft);
  outline: none;
}

.command-input-error {
  margin-top: 6px;
  color: var(--quiet-destructive-text, #a33);
  font-size: .66rem;
}

.goals-list {
  flex: 1 1 0;
  min-height: 0;
  overflow-y: auto;
  overscroll-behavior: contain;
  padding: 8px 10px 12px;
}

.goals-items {
  display: flex;
  flex-direction: column;
  gap: 4px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.goals-empty {
  color: var(--app-text-muted);
  font-size: .68rem;
  padding: 4px 4px;
}

/* Every goal has a light frame (the border was always there, transparent,
   so the list keeps its spacing); the active one adds its accent bar,
   surface and shadow. */
.goal-entry {
  /* The room for "?0" or "Have" before a type (in the widest system fonts,
     such as DejaVu Sans, "Have" needs the half); wider for longer numbers
     (.goal-id: 12px text and its padding, then a gap). */
  --label-width: max(5.5ch, var(--id-length) * 7.2px + 20px);
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-radius: 8px;
  font-family: JuliaMono, monospace;
  font-size: 13px;
  line-height: 1.5;
}

.goal-entry.active {
  border-color: var(--app-border);
  background: var(--app-surface);
  box-shadow: inset 3px 0 0 var(--quiet-primary-text), 0 1px 2px var(--app-shadow);
}

.goal-row {
  display: block;
  width: 100%;
  padding: 5px 10px;
  border: 0;
  border-radius: 7px;
  background: transparent;
  color: var(--app-text-strong);
  font: inherit;
  text-align: start;
  cursor: pointer;
}

.goal-row:hover {
  background: color-mix(in srgb, var(--quiet-neutral-stroke-softer) 45%, transparent);
}

.goal-row:focus-visible {
  outline: 2px solid var(--quiet-primary-text);
  outline-offset: -2px;
}

/* Floated, so only the first line gives up width for it. */
.goal-chevron {
  width: 14px;
  height: 14px;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.5;
  color: var(--app-text-secondary);
}

.goal-row .goal-chevron {
  float: inline-end;
  margin: 2.75px 0 0 6px;
}

.goal-entry.active .goal-row .goal-chevron,
.goal-constraints[open] .goal-chevron {
  transform: rotate(90deg);
}

/* One line of Agda's own. --indent is its own indentation (kept as spaces in
   the text); a wrapped rest hangs 2ch further in, at most half the width. */
.agda-line {
  --hang: min((var(--indent, 0) + 2) * 1ch, 50%);
  display: block;
  padding-inline-start: var(--hang);
  text-indent: calc(-1 * var(--hang));
  white-space: pre-wrap;
  overflow-wrap: anywhere;
}

.agda-line.continued {
  margin-inline-start: var(--label-width);
}

.line-label {
  display: inline-block;
  min-width: calc(var(--label-width) - 1ch);
  text-indent: 0;
}

/* A context entry: the name's column, then ": type", wrapping under the type. */
.agda-line.entry-start {
  --hang: calc((var(--name-column) + 3) * 1ch);
}

.agda-line.entry-rest {
  margin-inline-start: calc((var(--name-column) + 3) * 1ch);
}

.entry-name {
  display: inline-block;
  min-width: calc(var(--name-column) * 1ch);
  text-indent: 0;
}

/* Fills its line, so that ": type" goes to the next, back in the column. */
.long-name .entry-name {
  width: calc(100% + var(--hang));
}

.long-name .entry-colon {
  margin-inline-start: -2ch;
}

.not-in-scope {
  color: var(--app-text-muted);
}

.goal-id {
  padding: 0 6px;
  border-radius: 4px;
  background: var(--app-switcher-track);
  color: var(--app-text-secondary);
  font-size: 12px;
  font-weight: 600;
}

.goal-entry.active .goal-id {
  background: var(--quiet-primary-fill-soft);
  color: var(--quiet-primary-text);
}

.goal-type-muted {
  color: var(--app-text-muted);
}

.goal-aux {
  padding: 0 10px 5px;
  color: var(--app-text-strong);
}

.goal-context {
  margin: 0 10px;
  padding: 6px 0 8px;
  border-top: 1px solid var(--app-border);
  overflow-wrap: anywhere;
  color: var(--app-text-strong);
}

.goal-context-section + .goal-context-section {
  margin-top: 6px;
}

.goal-context-heading {
  color: var(--app-text-secondary);
  font-family: Inter, system-ui, sans-serif;
  font-size: .64rem;
  font-weight: 650;
}

.goal-context-none {
  color: var(--app-text-secondary);
  font-family: Inter, system-ui, sans-serif;
  font-size: .68rem;
}

.goal-context-none .goal-context-heading {
  margin-inline-end: 4px;
}

.goal-constraints {
  padding-top: 4px;
  border-top: 1px solid var(--app-border);
  color: var(--app-text-secondary);
}

.goal-constraints summary {
  display: flex;
  align-items: center;
  gap: 4px;
  border-radius: 4px;
  list-style: none;
  cursor: pointer;
}

.goal-constraints summary::-webkit-details-marker {
  display: none;
}

.goal-constraints summary:focus-visible {
  outline: 2px solid var(--quiet-primary-text);
  outline-offset: -2px;
}

.goal-constraints .goal-context-item {
  padding: 3px 0;
}

.goal-constraints .goal-context-item + .goal-context-item {
  border-top: 1px solid var(--quiet-neutral-stroke-softer);
}

@media (pointer: coarse) {
  .goal-row,
  .goal-constraints summary {
    min-height: 44px;
  }
}

.goal-context-empty {
  white-space: pre-wrap;
  color: var(--app-text-muted);
  font-family: inherit;
}
</style>
