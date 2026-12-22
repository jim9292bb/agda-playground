<script>
import { modalDialog } from '$lib/attachments/modal-dialog'

/** @type {{
 * visible: boolean,
 * runtimeSummary: () => { label: string, value: string }[],
 * }} */
let { visible = $bindable(), runtimeSummary } = $props()
</script>

{#if visible}
  <div class="about-backdrop" role="presentation" onclick={() => { visible = false }}></div>
  <div class="about-panel" role="dialog" aria-modal="true" aria-label="About Agda Playground" tabindex="-1"
    {@attach modalDialog(() => { visible = false })}>
    <div class="about-header">
      <h2 class="about-title">Agda Playground</h2>
      <button type="button" class="about-close" aria-label="Close" title="Close" onclick={() => { visible = false }}>
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"></path></svg>
      </button>
    </div>
    <div class="about-body">
      <p class="about-desc">A browser-hosted single-file Agda playground for demonstrations, learning, and practice.</p>
      <dl class="about-meta">
        {#each runtimeSummary() as item (item.label)}
          <div class="about-meta-row"><dt>{item.label}</dt><dd>{item.value}</dd></div>
        {/each}
        <div class="about-meta-row"><dt>Commit</dt><dd><code>{APP_COMMIT_ID}</code></dd></div>
      </dl>
      <a class="about-github" href="https://github.com/jim9292bb/agda-playground" target="_blank" rel="noopener noreferrer">
        Source code on GitHub ↗
      </a>
    </div>
  </div>
{/if}

<style>
.about-backdrop {
  position: fixed;
  inset: 0;
  z-index: 300;
  background: var(--app-backdrop);
}

.about-panel {
  position: fixed;
  top: 50%;
  left: 50%;
  transform: translate(-50%, -50%);
  z-index: 301;
  width: min(380px, calc(100vw - 24px));
  box-sizing: border-box;
  background: var(--quiet-neutral-fill);
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-radius: 10px;
  box-shadow: 0 18px 60px var(--app-shadow);
  font-size: .72rem;
}

.about-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  padding: 10px 12px 10px 20px;
  border-bottom: 1px solid var(--quiet-neutral-stroke-softer);
}

.about-title {
  font-size: 1rem;
  margin: 0;
}

.about-close {
  display: grid;
  place-items: center;
  width: 32px;
  height: 32px;
  padding: 0;
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: var(--app-text-muted);
  cursor: pointer;
}

.about-close:hover {
  background: var(--quiet-neutral-fill-softer);
  color: inherit;
}

.about-panel :is(button, a):focus-visible {
  outline: 2px solid var(--quiet-primary-text);
  outline-offset: 1px;
}

.about-body {
  padding: 16px 20px 20px;
}

.about-desc {
  color: var(--app-text-muted);
  margin: 0 0 14px;
  line-height: 1.5;
}

.about-meta {
  margin: 0 0 14px;
  display: grid;
  grid-template-columns: auto 1fr;
  gap: 4px 12px;
}

.about-meta-row { display: contents; }

.about-meta dt { color: var(--app-text-muted); }

.about-meta code {
  font-family: JuliaMono, monospace;
  font-size: .9em;
  background: var(--quiet-neutral-fill-softer);
  padding: 1px 4px;
  border-radius: 3px;
}

.about-github {
  display: inline-block;
  color: var(--quiet-primary-text, #3b82f6);
}
</style>
