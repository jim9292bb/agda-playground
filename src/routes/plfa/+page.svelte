<script>
import { onMount } from 'svelte'
import { afterNavigate, goto, replaceState } from '$app/navigation'
import PlfaChapterPicker from '$lib/components/PlfaChapterPicker.svelte'
import NotebookPage from '$lib/components/NotebookPage.svelte'
import { deployProfiles } from '$lib/controller.svelte'
import { GENERATED_PLFA_CHAPTERS } from '../../../scripts/generated-plfa-chapters.mjs'

// Chapters have real cross-module dependencies (e.g. part2 imports part1)
// resolved via the `plfa` library mounted in this profile -- see
// deploy.config.json's "Standard Library v2.1.1 + PLFA (ALS 2.7.0.1)" entry.
// PLFA's own README pins Agda v2.7.0 + stdlib v2.1, but that exact stdlib
// snapshot fails to type-check under the whole Agda 2.7.x line (confirmed
// against both 2.7.0 and 2.7.0.1) in Data.Integer.Tactic.RingSolver, a
// module PLFA itself never imports -- stdlib v2.1.1 fixes that module
// while remaining otherwise compatible, so it's used here instead.
// Which profile counts as "the PLFA profile" is marked by deploy.config.json's
// own `plfa: true` field on that profile -- not by matching a specific label
// string, since a label is just display text a deployer is free to reword.
// AppSwitcher.svelte checks the same field to decide whether to show a
// "PLFA" link at all.
const plfaProfile = deployProfiles.find(p => p.plfa === true)

const defaultSource = `# PLFA Notebook

An interactive, editable notebook for *Programming Language Foundations in
Agda* (PLFA). Pick a chapter from **Chapters** above to load it: each
chapter's own \`module plfa.partN.Xxx where\` header is stripped so it loads
as this notebook's own top-level document, with the rest of the book
mounted as a read-only library so \`open import plfa.part1.Xxx\`-style
cross-chapter references resolve normally. Editing a chapter here never
changes what other chapters see when they import it.
`

/** @typedef {{ part: string, id: string, title: string, source: string }} PlfaChapter */
/** @type {PlfaChapter[]} */
const plfaChapters = GENERATED_PLFA_CHAPTERS

let selectedChapterId = $state(/** @type {string | null} */(null))
/** @type {NotebookPage | undefined} */
let notebook = $state()

// Each chapter keeps its own saved copy (NotebookPage.openScopedSource), so
// a student's exercise answers survive switching chapters, reloading, and
// opening a ?chapter= link again. The last chapter is remembered for a plain
// /plfa visit, and the URL follows the open chapter.
const LS_LAST_CHAPTER_KEY = 'agda-playground-plfa.last-chapter.v1'

let routerReady = false

/** Put the open chapter in the URL (?chapter=), once SvelteKit's router can
 *  take a replaceState: the first chapter is picked during mount, before it.
 *  An anchor belongs to the chapter it was given with. */
function syncChapterUrl() {
  if (!routerReady) return
  const url = new URL(window.location.href)
  if (url.searchParams.get('chapter') !== selectedChapterId) url.hash = ''
  if (selectedChapterId) url.searchParams.set('chapter', selectedChapterId)
  else url.searchParams.delete('chapter')
  if (url.href !== window.location.href) replaceState(url, {})
}

afterNavigate(navigation => {
  routerReady = true
  // A cross-chapter link in a chapter's text (?chapter=Naturals#plus)
  // navigates within this page: open the chapter it names, there. Back and
  // forward return to where the reader was in the chapter.
  if (navigation.type === 'link' || navigation.type === 'popstate' || navigation.type === 'goto') {
    const id = new URL(window.location.href).searchParams.get('chapter')
    const chapter = plfaChapters.find(c => c.id === id)
    if (chapter && chapter.id !== selectedChapterId) {
      const left = navigation.type === 'popstate' ? scrollPositions[chapter.id] : undefined
      selectPlfaChapter(chapter, left === undefined ? { anchor: urlAnchor() } : { scrollTop: left })
      return
    }
  }
  syncChapterUrl()
})

/** @param {string | null} id */
function rememberChapter(id) {
  try {
    if (id) localStorage.setItem(LS_LAST_CHAPTER_KEY, id)
    else localStorage.removeItem(LS_LAST_CHAPTER_KEY)
  } catch {
    // storage blocked: the chapter just isn't remembered
  }
  syncChapterUrl()
}

/** How far down each chapter was when the reader left it.
 *  @type {Record<string, number>} */
const scrollPositions = {}

function urlAnchor() {
  return decodeURIComponent(window.location.hash.slice(1))
}

/**
 * @param {PlfaChapter} chapter
 * @param {{ anchor?: string, scrollTop?: number }} [place]
 */
function selectPlfaChapter(chapter, place = {}) {
  if (selectedChapterId) scrollPositions[selectedChapterId] = notebook?.scrollPosition() ?? 0
  selectedChapterId = chapter.id
  notebook?.openScopedSource(chapter.id, chapter.source, place)
  rememberChapter(chapter.id)
}

/**
 * A chapter picked from Chapters is a navigation of its own, so Back returns
 * to the chapter before it (replacing the URL, as before, lost that entry).
 * afterNavigate then opens it.
 * @param {PlfaChapter} chapter
 */
function pickChapter(chapter) {
  if (!routerReady || chapter.id === selectedChapterId) {
    selectPlfaChapter(chapter)
    return
  }
  const url = new URL(window.location.href)
  url.searchParams.set('chapter', chapter.id)
  url.hash = ''
  void goto(url, { keepFocus: true, noScroll: true })
}

/** @param {PlfaChapter} chapter */
function resetPlfaChapter(chapter) {
  if (!window.confirm(`Replace your work in "${chapter.title}" with the original chapter? This cannot be undone.`)) return
  selectedChapterId = chapter.id
  notebook?.openScopedSource(chapter.id, chapter.source, { what: 'Original chapter', fresh: true })
  rememberChapter(chapter.id)
}

// Deep-link support: ?chapter=<id> (e.g. ?chapter=Naturals) opens straight
// into that chapter, mirroring plfa.github.io's own per-chapter URLs so a
// link from the official site or course material can point directly at the
// interactive version. Without one, the last chapter opened here reopens.
// An unknown id is ignored, leaving the default welcome content. Children
// mount before their parent, so `notebook` is already bound by the time
// this runs.
onMount(() => {
  let chapterId = new URL(window.location.href).searchParams.get('chapter')
  const anchor = chapterId ? urlAnchor() : ''
  if (!chapterId) {
    try {
      chapterId = localStorage.getItem(LS_LAST_CHAPTER_KEY)
    } catch {
      chapterId = null
    }
  }
  const chapter = plfaChapters.find(c => c.id === chapterId)
  if (chapter) selectPlfaChapter(chapter, { anchor })
})
</script>

<NotebookPage
  bind:this={notebook}
  title="PLFA Notebook"
  appSwitcherCurrent="plfa"
  storageNamespace="plfa"
  sourceFileName="source-plfa.lagda.md"
  initialProfileLabel={plfaProfile?.label}
  {defaultSource}
  onSourceReplaced={() => { selectedChapterId = null; rememberChapter(null) }}>
  {#snippet picker()}
    <PlfaChapterPicker chapters={plfaChapters} {selectedChapterId} onSelect={pickChapter} onReset={resetPlfaChapter} />
  {/snippet}
</NotebookPage>
