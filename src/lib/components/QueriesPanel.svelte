<script>
/** @type {{ agdaController: import('$lib/controller.svelte').AgdaController }} */
let { agdaController } = $props()
</script>

<!-- Inside the Queries tab, which already names the list (its Clear
     button sits on the tabs row): one card per result, at the top, with
     the Errors tab's margins and card look. -->
<section class="queries-panel" aria-label="Agda query results">
  {#if agdaController.queryResults.length}
    <div class="queries-list">
      {#each agdaController.queryResults as result (result.id)}
        <div class="query-result">
          <strong class="query-result-label">{result.label}</strong>
          <pre class="query-result-content">{result.content}</pre>
        </div>
      {/each}
    </div>
  {:else}
    <div class="queries-empty">No query results yet. Use C-c C-t, C-c C-,, C-c C-e, etc.</div>
  {/if}
</section>

<style>
.queries-panel {
  display: grid;
  align-content: start;
  width: 100%;
  min-height: 0;
  box-sizing: border-box;
  padding: 8px 12px;
  overflow: auto;
}

.queries-list {
  display: grid;
  align-content: start;
  gap: 8px;
}

.queries-empty {
  color: var(--app-text-muted);
  font-size: .8rem;
}

.query-result {
  display: grid;
  align-content: start;
  gap: 6px;
  padding: 8px;
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-left: 4px solid var(--quiet-primary-stroke);
  border-radius: 6px;
  background: var(--quiet-neutral-fill-softer);
}

.query-result-label {
  font-size: .76rem;
}

.query-result-content {
  margin: 0;
  color: var(--app-text);
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font-family: JuliaMono, monospace;
  font-size: .72rem;
}
</style>
