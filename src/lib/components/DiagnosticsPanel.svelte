<script>
import { diagnosticToAgdaUtf8Position, focusAgdaUtf8Position } from '$lib/agda/diagnostics'

/**
 * @typedef {import('$lib/agda/diagnostics').AgdaDiagnostic} AgdaDiagnostic
 * @typedef {{ label: string, focus: () => void }} DiagnosticLocation
 */

/** @type {{
 * diagnostics: AgdaDiagnostic[],
 * agdaController: import('$lib/controller.svelte').AgdaController,
 * locateDiagnostic?: (diagnostic: AgdaDiagnostic) => DiagnosticLocation | null,
 * }} */
let { diagnostics, agdaController, locateDiagnostic = locateInEditor } = $props()

/** @param {AgdaDiagnostic} diagnostic */
function formatDiagnosticLocation(diagnostic) {
  if (diagnostic.line == null || diagnostic.column == null) return ''
  const start = `${diagnostic.filepath}:${diagnostic.line}.${diagnostic.column}`
  if (diagnostic.endLine == null || diagnostic.endColumn == null) return start
  if (diagnostic.endLine === diagnostic.line) return `${start}-${diagnostic.endColumn}`
  return `${start}-${diagnostic.endLine}.${diagnostic.endColumn}`
}

/**
 * The default for a route whose editor holds the source file itself (`/`):
 * Agda's file:line.column, and a click moves that editor's cursor there.
 * @param {AgdaDiagnostic} diagnostic
 * @returns {DiagnosticLocation | null}
 */
function locateInEditor(diagnostic) {
  const label = formatDiagnosticLocation(diagnostic)
  if (!label) return null
  const canFocus = diagnostic.filepath === agdaController.currentFilePath
  return {
    label,
    focus: () => {
      const editorView = agdaController.editorView
      if (!canFocus || !editorView) return
      focusAgdaUtf8Position(editorView, diagnosticToAgdaUtf8Position(editorView.state, diagnostic))
    },
  }
}

/**
 * Clickable only for the open file's diagnostics with a location.
 * @param {AgdaDiagnostic} diagnostic
 */
function clickableLocation(diagnostic) {
  if (diagnostic.filepath !== agdaController.currentFilePath) return null
  if (!Number.isFinite(diagnostic.line) || !Number.isFinite(diagnostic.column)) return null
  return locateDiagnostic(diagnostic)
}
</script>

<section class="diagnostics-panel" aria-label="Agda diagnostics">
  {#if diagnostics.length}
    <div class="diagnostics-list">
        {#each diagnostics as diagnostic, index (`${index}:${diagnostic.filepath}:${diagnostic.line}:${diagnostic.column}:${diagnostic.message}`)}
          {@const location = clickableLocation(diagnostic)}
          {@const locationLabel = location?.label ?? formatDiagnosticLocation(diagnostic)}
          {#snippet cardBody()}
            <div class="diagnostic-meta">
              <strong>{diagnostic.severity}</strong>
              {#if diagnostic.code}
                <code>{diagnostic.code}</code>
              {/if}
            </div>
            {#if locationLabel}
              <div class="diagnostic-location">{locationLabel}</div>
            {/if}
            <pre>{diagnostic.message}</pre>
          {/snippet}
          <!-- The card's own text (severity, code, location, message) is its
               accessible name: an aria-label would replace it and hide the
               message from screen readers. -->
          {#if location}
            <button
              class="diagnostic-card clickable"
              class:error={diagnostic.severity === 'error'}
              class:warning={diagnostic.severity === 'warning'}
              type="button"
              title={`Jump to ${location.label}`}
              onclick={location.focus}
            >
              {@render cardBody()}
            </button>
          {:else}
            <div
              class="diagnostic-card"
              class:error={diagnostic.severity === 'error'}
              class:warning={diagnostic.severity === 'warning'}
            >
              {@render cardBody()}
            </div>
          {/if}
        {/each}
    </div>
  {:else}
    <div class="diagnostics-empty">No diagnostics.</div>
  {/if}
</section>

<style>
/* Inside the Errors tab, which already names the list: cards sit at the
   top with the Log's margins; the panel's height is not shared out among
   the cards and their rows. */
.diagnostics-panel {
  display: grid;
  align-content: start;
  width: 100%;
  min-height: 0;
  box-sizing: border-box;
  padding: 8px 12px;
  overflow: auto;
}

.diagnostics-list {
  display: grid;
  align-content: start;
  gap: 8px;
}

.diagnostics-empty {
  color: var(--app-text-muted);
  font-size: .8rem;
}

.diagnostic-card {
  display: grid;
  align-content: start;
  gap: 6px;
  width: 100%;
  padding: 8px;
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-left-width: 4px;
  border-radius: 6px;
  background: var(--quiet-neutral-fill-softer);
  color: inherit;
  text-align: left;
  appearance: none;
  font: inherit;
}

.diagnostic-card.error {
  border-left-color: var(--app-danger-border);
}

.diagnostic-card.warning {
  border-left-color: var(--app-warning-border);
}

.diagnostic-card.clickable {
  cursor: pointer;
}

.diagnostic-card.clickable:hover,
.diagnostic-card.clickable:focus-visible {
  border-color: var(--app-text-muted);
  border-left-color: currentColor;
  background: var(--quiet-neutral-fill);
  outline: none;
}

.diagnostic-card:disabled {
  opacity: 1;
}

.diagnostic-meta {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  font-size: .76rem;
  text-transform: capitalize;
}

.diagnostic-meta code {
  color: var(--app-text-muted);
  font-family: JuliaMono, monospace;
  font-size: .72rem;
  text-transform: none;
}

.diagnostic-location {
  color: var(--app-text-secondary);
  font-family: JuliaMono, monospace;
  font-size: .76rem;
}

.diagnostic-card pre {
  margin: 0;
  color: var(--app-text);
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font-family: JuliaMono, monospace;
  font-size: .72rem;
}
</style>
