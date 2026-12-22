<script>
import { tick } from 'svelte'
import { modalDialog } from '$lib/attachments/modal-dialog'
import { appearance } from '$lib/appearance.svelte'
import { describeEnvironment } from '$lib/agda/environments'
import { agdaShortcutRegistry, formatAgdaShortcutHelpBinding } from '$lib/agda/shortcuts'

/**
 * The Settings dialog of every route. Each change takes effect at once;
 * there is no Save button.
 * @type {{
 * visible: boolean,
 * onClose: () => void,
 * agdaController: import('$lib/controller.svelte').AgdaController,
 * onToggleImplicitArgs: () => void,
 * onToggleIrrelevantArgs: () => void,
 * deployProfiles: import('$lib/controller.svelte').DeployProfile[],
 * onDeploymentProfileChange: (profileLabel: string) => void,
 * shortcuts: import('$lib/agda/shortcut-overrides-state.svelte').ShortcutOverridesState,
 * }} */
let {
  visible,
  onClose,
  agdaController,
  onToggleImplicitArgs,
  onToggleIrrelevantArgs,
  deployProfiles,
  onDeploymentProfileChange,
  shortcuts,
} = $props()

const agdaActive = $derived(agdaController.alsWorkerStatus === 'active')
const switching = $derived(agdaController.alsWorkerStatus === 'loading' || agdaController.alsWorkerStatus === 'deactivating')
const environments = $derived(deployProfiles.map(describeEnvironment))

const settingsSegments = [
  { id: 'general', label: 'General' },
  { id: 'shortcuts', label: 'Shortcuts' },
  { id: 'environment', label: 'Environment' },
]

let selectedSettingsSegment = $state('general')
let shortcutSearch = $state('')

const shownShortcuts = $derived.by(() => {
  const words = shortcutSearch.toLowerCase().split(/\s+/).filter(Boolean)
  return agdaShortcutRegistry.filter(shortcut => {
    const active = shortcuts.registry.find(active => active.id === shortcut.id) ?? shortcut
    const text = `${shortcut.label} ${formatAgdaShortcutHelpBinding(shortcut)} ${formatAgdaShortcutHelpBinding(active)}`.toLowerCase()
    return words.every(word => text.includes(word))
  })
})

const hasOverrides = $derived(Object.values(shortcuts.drafts).some(draft => draft.trim()))

/** The keys `role="tab"` promises: arrows, Home and End. @param {KeyboardEvent} event */
function onTabKeydown(event) {
  const index = settingsSegments.findIndex(segment => segment.id === selectedSettingsSegment)
  const count = settingsSegments.length
  const next = (index + 1) % count
  const previous = (index + count - 1) % count
  /** @type {Record<string, number>} */
  const targets = { ArrowRight: next, ArrowDown: next, ArrowLeft: previous, ArrowUp: previous, Home: 0, End: count - 1 }
  if (!Object.hasOwn(targets, event.key)) return
  event.preventDefault()
  const { id } = settingsSegments[targets[event.key]]
  selectedSettingsSegment = id
  document.getElementById(`settings-tab-${id}`)?.focus()
}

/** @param {string} id */
const overrideInput = id => document.getElementById(`shortcut-override-${id}`)

/** Closes, unless a shortcut being edited can't be saved: then show it once. */
async function requestClose() {
  if (shortcuts.finishEditing()) {
    onClose()
    return
  }
  selectedSettingsSegment = 'shortcuts'
  shortcutSearch = ''
  await tick()
  const input = overrideInput(Object.keys(shortcuts.rejected)[0])
  input?.focus()
  // It may have the focus already, and then focus() doesn't scroll, while
  // the message that just appeared pushed it out of view.
  input?.scrollIntoView({ block: 'center' })
}

/** The button goes away with the override, so hand its focus on. @param {string} id */
function clearOverride(id) {
  shortcuts.clearDraft(id)
  overrideInput(id)?.focus()
}

/** @param {string} label */
function switchEnvironment(label) {
  if (switching || label === agdaController.selectedProfileLabel) return
  onDeploymentProfileChange(label)
}

// Start over each time the panel opens.
$effect(() => {
  if (!visible) return
  selectedSettingsSegment = 'general'
  shortcutSearch = ''
})
</script>

{#if visible}
  <div class="settings-backdrop" role="presentation" onclick={requestClose}></div>
  <div
    class="settings-panel"
    role="dialog"
    aria-modal="true"
    aria-labelledby="settings-panel-title"
    tabindex="-1"
    {@attach modalDialog(requestClose)}>
    <header class="settings-panel-header">
      <h2 id="settings-panel-title">Settings</h2>
      <button type="button" class="settings-close-button" aria-label="Close settings" title="Close" onclick={requestClose}>
        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"></path></svg>
      </button>
    </header>

    <div class="settings-panel-main">
      <div class="settings-segmented-control" role="tablist" aria-label="Settings sections">
        {#each settingsSegments as segment (segment.id)}
          {@const selected = selectedSettingsSegment === segment.id}
          <button
            type="button"
            class:active={selected}
            role="tab"
            id={`settings-tab-${segment.id}`}
            tabindex={selected ? 0 : -1}
            onkeydown={onTabKeydown}
            aria-selected={selected}
            aria-controls={selected ? `settings-panel-${segment.id}` : undefined}
            onclick={() => { selectedSettingsSegment = segment.id }}>
            {segment.label}
          </button>
        {/each}
      </div>

      <div class="settings-panel-body">
        {#if selectedSettingsSegment === 'general'}
          <div id="settings-panel-general" role="tabpanel" aria-labelledby="settings-tab-general">
            <label class="settings-row">
              <span>Appearance</span>
              <select value={appearance.preference} onchange={(event) => appearance.set(/** @type {import('$lib/appearance.svelte').AppearancePreference} */ (event.currentTarget.value))}>
                <option value="system">Match system</option>
                <option value="light">Light</option>
                <option value="dark">Dark</option>
              </select>
            </label>
            <!-- Both checkboxes show Agda's own setting as last reported by
                 its Status response (AgdaController.showImplicitArgs), so a
                 click only sends the toggle: preventDefault keeps the
                 browser from checking the box before Agda has answered. -->
            <label class="settings-row">
              <span>Show implicit arguments <kbd>C-c C-x C-h</kbd></span>
              <input type="checkbox" checked={agdaController.showImplicitArgs} disabled={!agdaActive} onclick={event => { event.preventDefault(); onToggleImplicitArgs() }} />
            </label>
            <label class="settings-row">
              <span>Show irrelevant arguments <kbd>C-c C-x C-i</kbd></span>
              <input type="checkbox" checked={agdaController.showIrrelevantArgs} disabled={!agdaActive} onclick={event => { event.preventDefault(); onToggleIrrelevantArgs() }} />
            </label>
            {#if !agdaActive}
              <p class="settings-note">The argument display can be changed once Agda has started.</p>
            {/if}
            <p class="settings-note">Your work in <code>{agdaController.currentFilePath}</code> is saved in this browser as you type. For Unicode symbols, type their Agda input names: <code>\to</code> gives →.</p>
          </div>
        {:else if selectedSettingsSegment === 'shortcuts'}
          <div id="settings-panel-shortcuts" role="tabpanel" aria-labelledby="settings-tab-shortcuts">
            <p class="settings-note">Type a chord such as <code>C-c C-g</code> or <code>C-c C-x C-r</code> to replace a shortcut. <code>C-</code> is Ctrl, <code>SPC</code> the space bar.</p>
            <div class="shortcut-settings-tools">
              <input type="search" placeholder="Search shortcuts" aria-label="Search shortcuts" bind:value={shortcutSearch} />
              <button type="button" class="settings-action-button" disabled={!hasOverrides} onclick={shortcuts.reset}>Reset all</button>
            </div>
            <p class="settings-message" role="status">{shortcuts.message}</p>
            <div class="shortcut-settings-list">
              {#each shownShortcuts as shortcut (shortcut.id)}
                {@const draft = shortcuts.drafts[shortcut.id] ?? ''}
                {@const rejected = shortcuts.rejected[shortcut.id]}
                <div class="shortcut-settings-row">
                  <div class="shortcut-settings-name">
                    <strong>{shortcut.label}</strong>
                    {#if draft.trim()}<span>Default {formatAgdaShortcutHelpBinding(shortcut)}</span>{/if}
                  </div>
                  <input
                    id={`shortcut-override-${shortcut.id}`}
                    type="text"
                    autocomplete="off"
                    autocapitalize="off"
                    spellcheck="false"
                    placeholder={formatAgdaShortcutHelpBinding(shortcut)}
                    aria-label="{shortcut.label} shortcut"
                    aria-invalid={rejected ? 'true' : undefined}
                    aria-describedby={rejected ? `shortcut-error-${shortcut.id}` : undefined}
                    value={draft}
                    oninput={event => shortcuts.setDraft(shortcut.id, event.currentTarget.value)}
                    onchange={shortcuts.commit} />
                  {#if draft}
                    <button type="button" class="settings-action-button" aria-label="Reset {shortcut.label} shortcut" onclick={() => clearOverride(shortcut.id)}>Reset</button>
                  {/if}
                  {#if rejected}
                    <p id={`shortcut-error-${shortcut.id}`} class="shortcut-settings-error" role="alert">Not saved. {rejected}</p>
                  {/if}
                </div>
              {:else}
                <p class="settings-note">No shortcut matches “{shortcutSearch}”.</p>
              {/each}
            </div>
          </div>
        {:else}
          <div id="settings-panel-environment" role="tabpanel" aria-labelledby="settings-tab-environment">
            <p class="settings-note">The Agda version and libraries your code is checked with.{environments.length > 1 ? ' Switching restarts Agda.' : ''}</p>
            <ul class="settings-environments">
              {#each environments as env (env.label)}
                {@const current = env.label === agdaController.selectedProfileLabel}
                <li class="settings-row" class:current aria-current={current ? 'true' : undefined}>
                  <span class="settings-environment-text">
                    <strong>{env.name}</strong>
                    <span>{env.libs}</span>
                  </span>
                  {#if environments.length > 1}
                    <!-- aria-disabled, not disabled: the button keeps its
                         focus while Agda restarts. -->
                    <button
                      type="button"
                      class="settings-action-button"
                      data-profile-label={env.label}
                      aria-disabled={current || switching}
                      aria-label={current ? `${env.summary}: in use` : `Switch to ${env.summary}`}
                      onclick={() => switchEnvironment(env.label)}>
                      {current ? (switching ? 'Starting…' : 'In use') : 'Switch'}
                    </button>
                  {/if}
                </li>
              {/each}
            </ul>
          </div>
        {/if}
      </div>
    </div>
  </div>
{/if}

<style>
.settings-backdrop {
  position: fixed;
  inset: 0;
  z-index: 40;
  background: var(--app-backdrop);
}

.settings-panel {
  position: fixed;
  z-index: 41;
  top: calc(var(--visible-top, 0px) + var(--visible-height, 100dvh) / 2);
  left: 50%;
  transform: translate(-50%, -50%);
  display: flex;
  flex-direction: column;
  width: min(720px, calc(100vw - 24px));
  height: min(560px, calc(var(--visible-height, 100dvh) - 48px));
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-radius: 10px;
  background: var(--quiet-neutral-fill, #fff);
  box-shadow: 0 18px 60px var(--app-shadow);
  font-size: .72rem;
  overflow: hidden;
}

.settings-panel :is(button, input, select):focus-visible {
  outline: 2px solid var(--quiet-primary-text);
  outline-offset: 1px;
}

.settings-panel-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  padding: 10px 12px 10px 20px;
  border-bottom: 1px solid var(--quiet-neutral-stroke-softer);
}

.settings-panel-header h2 {
  margin: 0;
  font-size: 1rem;
}

.settings-close-button {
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

.settings-close-button:hover {
  background: var(--quiet-neutral-fill-softer);
  color: inherit;
}

.settings-panel-main {
  display: grid;
  grid-template-columns: 150px minmax(0, 1fr);
  min-height: 0;
  flex: 1 1;
}

.settings-segmented-control {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-height: 0;
  overflow-y: auto;
  padding: 10px;
  border-right: 1px solid var(--quiet-neutral-stroke-softer);
  background: color-mix(in srgb, var(--quiet-neutral-fill-softer) 84%, transparent);
}

.settings-segmented-control button {
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: var(--app-text-secondary);
  cursor: pointer;
  font: inherit;
  padding: 7px 10px;
  text-align: start;
}

.settings-segmented-control button:hover {
  background: var(--quiet-neutral-fill-softer);
}

.settings-segmented-control button.active {
  background: var(--quiet-primary-fill-soft);
  color: var(--quiet-primary-text);
  font-weight: 600;
}

.settings-panel-body {
  min-height: 0;
  overflow-y: auto;
  padding: 8px 20px 20px;
}

.settings-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  min-height: 40px;
  box-sizing: border-box;
  padding: 5px 0;
  border-bottom: 1px solid var(--quiet-neutral-stroke-softer);
}

.settings-row kbd,
.settings-note code {
  font-family: JuliaMono, monospace;
  font-size: .9em;
}

.settings-row kbd {
  margin-left: 6px;
  color: var(--app-text-muted);
  white-space: nowrap;
}

.settings-row input[type="checkbox"] {
  flex: 0 0 auto;
  width: 16px;
  height: 16px;
  margin: 0;
}

.settings-row select,
.shortcut-settings-tools input,
.shortcut-settings-row input {
  box-sizing: border-box;
  min-width: 0;
  height: 28px;
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-radius: 6px;
  padding: 0 8px;
  background: var(--app-surface);
  color: inherit;
  font: inherit;
}

.settings-note {
  margin: 12px 0;
  color: var(--app-text-muted);
  line-height: 1.5;
}

.settings-note code {
  color: var(--app-text);
}

.settings-action-button {
  flex: 0 0 auto;
  height: 28px;
  border: 1px solid var(--quiet-neutral-stroke-softer);
  border-radius: 6px;
  background: var(--app-surface);
  color: inherit;
  cursor: pointer;
  font: inherit;
  padding: 0 10px;
  white-space: nowrap;
}

.settings-action-button:hover:not(:disabled, [aria-disabled="true"]) {
  border-color: var(--quiet-primary-stroke-soft);
  background: var(--quiet-primary-fill-soft);
}

.settings-action-button:is(:disabled, [aria-disabled="true"]) {
  cursor: default;
  color: var(--app-text-muted);
}

.shortcut-settings-tools {
  display: flex;
  gap: 8px;
}

.shortcut-settings-tools input {
  flex: 1 1 auto;
}

.settings-message {
  margin: 8px 0;
  color: var(--app-text-secondary);
}

.settings-message:empty {
  margin: 0;
}

.shortcut-settings-row {
  display: grid;
  grid-template-columns: minmax(0, 1fr) 150px 64px;
  align-items: center;
  gap: 4px 8px;
  padding: 5px 0;
  border-bottom: 1px solid var(--quiet-neutral-stroke-softer);
}

.shortcut-settings-name {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0 10px;
  min-width: 0;
}

.shortcut-settings-name strong {
  font-weight: 500;
}

.shortcut-settings-name span {
  color: var(--app-text-muted);
  font-size: .66rem;
}

.shortcut-settings-row input {
  font-family: JuliaMono, monospace;
}

.shortcut-settings-row input::placeholder {
  color: var(--app-text-muted);
  opacity: 1;
}

.shortcut-settings-row input[aria-invalid="true"] {
  border-color: var(--app-danger-border);
}

.shortcut-settings-error {
  grid-column: 1 / -1;
  margin: 0 0 4px;
  color: var(--app-danger-text);
}

.settings-environments {
  margin: 0;
  padding: 0;
  list-style: none;
}

.settings-environment-text {
  display: grid;
  gap: 2px;
  min-width: 0;
}

.settings-environment-text span {
  color: var(--app-text-secondary);
}

@media (max-width: 620px) {
  .settings-panel-main {
    grid-template-columns: minmax(0, 1fr);
    grid-template-rows: auto minmax(0, 1fr);
  }

  .settings-segmented-control {
    flex-direction: row;
    padding: 8px;
    border-right: 0;
    border-bottom: 1px solid var(--quiet-neutral-stroke-softer);
  }

  .settings-segmented-control button {
    flex: 1 1 auto;
    text-align: center;
  }

  .settings-panel-body {
    padding: 4px 16px 16px;
  }

  .shortcut-settings-row {
    grid-template-columns: minmax(0, 1fr) 124px 60px;
  }

  .settings-row select,
  .shortcut-settings-tools input,
  .shortcut-settings-row input,
  .settings-action-button {
    height: 32px;
  }

  /* iOS zooms the page into a field whose text is under 16px. */
  .settings-row select,
  .shortcut-settings-tools input,
  .shortcut-settings-row input {
    font-size: 16px;
  }
}
</style>
