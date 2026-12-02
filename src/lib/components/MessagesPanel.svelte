<script>
import { untrack } from 'svelte'
import QueriesPanel from './QueriesPanel.svelte'
import DiagnosticsPanel from './DiagnosticsPanel.svelte'
import { groupLogLines } from '$lib/agda/log-groups.js'

/** @type {{
 * agdaController: import('$lib/controller.svelte').AgdaController,
 * textboxContent: string,
 * agdaDiagnostics: import('$lib/agda/diagnostics').AgdaDiagnostic[],
 * selectedMessageTab: 'log' | 'queries' | 'errors',
 * showHeading?: boolean,
 * locateDiagnostic?: import('svelte').ComponentProps<typeof DiagnosticsPanel>['locateDiagnostic'],
 * }} */
let {
  agdaController,
  textboxContent,
  agdaDiagnostics,
  selectedMessageTab = $bindable(),
  showHeading = true,
  locateDiagnostic = undefined,
} = $props()

/**
 * The copied text's location prefix: the route's own label for the open
 * file (a notebook names the cell), else Agda's file:line:column.
 * @param {import('$lib/agda/diagnostics').AgdaDiagnostic} d
 */
function diagnosticPrefix(d) {
  if (d.line == null) return ''
  const own = d.filepath === agdaController.currentFilePath ? locateDiagnostic?.(d)?.label : undefined
  return `${own ?? `${d.filepath}:${d.line}:${d.column}`}: `
}

let logGroups = $derived(groupLogLines(textboxContent))

const tabs = $derived([
  { id: /** @type {const} */ ('log'), label: 'Log', count: 0 },
  { id: /** @type {const} */ ('queries'), label: 'Queries', count: agdaController.queryResults.length },
  { id: /** @type {const} */ ('errors'), label: 'Errors', count: agdaDiagnostics.length },
])

let copied = $state(false)
/** @type {ReturnType<typeof setTimeout> | undefined} */
let copiedTimer

/** Copies what the current tab shows, as plain text. */
function copyCurrentTab() {
  const text = selectedMessageTab === 'log'
    ? textboxContent.trimEnd()
    : selectedMessageTab === 'queries'
      ? agdaController.queryResults.map(r => `${r.label}\n${r.content}`).join('\n\n')
      : agdaDiagnostics.map(d => `${diagnosticPrefix(d)}${d.severity}: ${d.message}`).join('\n\n')
  navigator.clipboard?.writeText(text).then(() => {
    copied = true
    clearTimeout(copiedTimer)
    copiedTimer = setTimeout(() => { copied = false }, 1500)
  }, () => {})
}

/** @type {HTMLDivElement | undefined} */
let tabGroup = $state()

/** Clear goes away with the results, so hand its focus to the tab. */
function clearQueries() {
  agdaController.clearQueryResults()
  const tab = /** @type {HTMLButtonElement | null | undefined} */ (tabGroup?.querySelector('button.active'))
  tab?.focus()
}

/** @type {HTMLDivElement | undefined} */
let textbox = $state(undefined)
/** @type {number | undefined} */
let raf
let needScroll = false

$effect.pre(() => {
  textboxContent
  if (textbox && textbox.scrollHeight - textbox.clientHeight - textbox.scrollTop < 50) {
    needScroll = true
  }
})

$effect(() => {
  textboxContent
  untrack(() => raf)
  if (needScroll && !raf) {
    raf = requestAnimationFrame(() => {
      if (textbox) textbox.scrollTop = textbox.scrollHeight
      raf = undefined
      needScroll = false
    })
  }
})
</script>

<section
  class="messages-panel"
  data-log-content={textboxContent}
  data-performance-entries={JSON.stringify(agdaController.performanceEntries)}
  data-query-results={agdaController.queryResults.map(r => r.content).join('\n---\n')}
  aria-label="Messages">
  {#snippet copyButton()}
    <button
      type="button"
      class="messages-copy"
      aria-label={copied ? 'Copied' : `Copy ${selectedMessageTab === 'log' ? 'log' : selectedMessageTab}`}
      title={copied ? 'Copied' : 'Copy'}
      onclick={copyCurrentTab}>
      {#if copied}
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m5 12 5 5 9-10"></path></svg>
      {:else}
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="11" height="11" rx="2"></rect><path d="M5 15V5a2 2 0 0 1 2-2h10"></path></svg>
      {/if}
    </button>
  {/snippet}

  <!-- The head (title), then the Log / Queries / Errors tabs with the
       copy button at the row's right end. On phones the panel's bar names
       the panel, so the head is left out. -->
  {#if showHeading}
    <header class="messages-header">
      <h2 class="panel-heading">Messages</h2>
    </header>
  {/if}
  <div class="messages-tabs-row">
    <div bind:this={tabGroup} class="messages-tab-group" role="group" aria-label="Message view">
      {#each tabs as tab (tab.id)}
        <button
          type="button"
          class="messages-tab"
          class:active={selectedMessageTab === tab.id}
          aria-pressed={selectedMessageTab === tab.id}
          onclick={() => { selectedMessageTab = tab.id }}>{tab.label}{#if tab.count} <span class="messages-tab-count">{tab.count}</span>{/if}</button>
      {/each}
    </div>
    <span class="messages-tabs-spacer"></span>
    {#if selectedMessageTab === 'queries' && agdaController.queryResults.length}
      <button
        type="button"
        class="messages-clear"
        aria-label="Clear query results"
        onclick={clearQueries}>Clear</button>
    {/if}
    {@render copyButton()}
  </div>

  <div class="messages-body">
    {#if selectedMessageTab === 'log'}
      <div bind:this={textbox} class="messages-log" aria-label="Agda log" role="log">
        {#if logGroups.length}
          <!-- One group per command, from its "<label>..." line to its
               result; a rule separates the groups. -->
          {#each logGroups as group, g (g)}
            <div class="messages-log-group">
              {#each group as entry, i (i)}
                <pre class="messages-log-entry">{entry}</pre>
              {/each}
            </div>
          {/each}
        {:else}
          <div class="messages-log-empty">No messages yet.</div>
        {/if}
      </div>
    {:else if selectedMessageTab === 'queries'}
      <QueriesPanel {agdaController} />
    {:else}
      <DiagnosticsPanel diagnostics={agdaDiagnostics} {agdaController} {locateDiagnostic} />
    {/if}
  </div>
</section>

<style>
.messages-panel {
  display: flex;
  flex-direction: column;
  min-height: 0;
  height: 100%;
}

.messages-header {
  flex: 0 0 auto;
  display: flex;
  align-items: center;
  gap: 7px;
  height: 32px;
  box-sizing: border-box;
  padding: 0 6px 0 12px;
  border-bottom: 1px solid var(--app-border);
  background: var(--quiet-neutral-fill-softer);
}

.panel-heading {
  margin: 0;
  font-size: .66rem;
  font-weight: 650;
  color: var(--app-text-strong);
}

.messages-tabs-spacer {
  flex: 1 1 0;
}

/* Underlined tabs: the active one in the accent. */
.messages-tabs-row {
  flex: 0 0 auto;
  display: flex;
  align-items: center;
  min-height: 30px;
  padding: 0 6px 0 10px;
  border-bottom: 1px solid var(--app-border);
}

.messages-tab-group {
  display: flex;
  align-self: stretch;
  gap: 4px;
  flex-shrink: 0;
}

.messages-tab {
  display: flex;
  align-items: center;
  gap: 5px;
  margin-bottom: -1px;
  padding: 0 8px;
  border: 0;
  border-bottom: 2px solid transparent;
  background: transparent;
  color: var(--app-text-muted);
  font-size: .64rem;
  white-space: nowrap;
  cursor: pointer;
}

.messages-tab:hover:not(.active) {
  color: var(--app-text-strong);
}

.messages-tab.active {
  border-bottom-color: var(--quiet-primary-stroke);
  color: var(--quiet-primary-text);
  font-weight: 650;
}

.messages-tab:focus-visible {
  outline: 2px solid var(--quiet-primary-text);
  outline-offset: -2px;
}

.messages-tab-count {
  padding: 0 5px;
  border-radius: 4px;
  background: var(--app-switcher-track);
  color: var(--app-text-secondary);
  font-size: .56rem;
  font-weight: 600;
  line-height: 1.6;
}

.messages-tab.active .messages-tab-count {
  background: var(--quiet-primary-fill-soft);
  color: var(--quiet-primary-text);
}

.messages-clear {
  height: 24px;
  margin-right: 2px;
  padding: 0 8px;
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: var(--app-text-secondary);
  font-size: .64rem;
  cursor: pointer;
}

.messages-clear:hover {
  background: var(--quiet-neutral-fill-softer);
  color: var(--app-text-strong);
}

.messages-clear:focus-visible,
.messages-copy:focus-visible {
  outline: 2px solid var(--quiet-primary-text);
  outline-offset: -2px;
}

.messages-copy {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 28px;
  height: 28px;
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: var(--app-text-secondary);
  cursor: pointer;
}

.messages-copy:hover {
  background: var(--quiet-neutral-fill-softer);
  color: var(--app-text-strong);
}

.messages-body {
  display: flex;
  flex: 1 1;
  min-height: 0;
}

/* The Errors and Queries tabs' margins. */
.messages-log {
  flex: 1 1;
  min-height: 0;
  width: 100%;
  box-sizing: border-box;
  overflow: auto;
  padding: 2px 12px;
}

.messages-log-group {
  padding: 6px 0;
}

.messages-log-group + .messages-log-group {
  border-top: 1px solid var(--app-border);
}

.messages-log-entry {
  margin: 0;
  padding: 1px 0;
  color: var(--app-text-secondary);
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font-family: JuliaMono, monospace;
  font-size: 12px;
  line-height: 1.5;
}

.messages-log-empty {
  padding: 6px 0;
  color: var(--app-text-muted);
  font-size: .68rem;
}
</style>
