/**
 * Cell model for the literate-programming route's Jupyter-style rewrite: an
 * ordered array of markdown/code cells, each with its own CodeMirror
 * EditorView, is the source of truth for the UI. A cell's own text NEVER
 * contains fence syntax -- fences are synthesized only when assembling the
 * cells into the one logical `.lagda.md` document that gets sent to Agda
 * (see `assembleDocument`). This is what lets a single fence-guard/
 * fence-hiding layer (the old single-buffer implementation's
 * literate-fence-guard.js / literate-block-borders.js) be deleted outright:
 * there is no fence text anywhere a cell's own editor could show or a user
 * could accidentally type into.
 *
 * `literate-blocks.js`'s `parseLiterateBlocks`/`isFenceLine` are still used
 * here (import parsing, see `cellsFromParsedBlocks`) and unchanged elsewhere
 * (truncation, against the assembled document's text) -- this module only
 * adds what's new for the cell array itself.
 */

/**
 * @typedef LiterateCell
 * @prop {string} id
 * @prop {'markdown' | 'code'} type
 * @prop {string} text plain content, never includes fence syntax
 */

/**
 * @typedef CellContentOffset
 * @prop {string} cellId
 * @prop {'markdown' | 'code'} type
 * @prop {number} from inclusive start of this cell's own text within the
 *   assembled document (excludes any fence wrapper)
 * @prop {number} to exclusive end of this cell's own text within the
 *   assembled document
 */

let nextCellId = 0

/** @returns {string} */
function makeCellId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID()
  nextCellId += 1
  return `cell-${nextCellId}`
}

/**
 * @param {string} [text]
 * @returns {LiterateCell}
 */
export function createMarkdownCell(text = '') {
  return { id: makeCellId(), type: 'markdown', text }
}

/**
 * @param {string} [text]
 * @returns {LiterateCell}
 */
export function createCodeCell(text = '') {
  return { id: makeCellId(), type: 'code', text }
}

const CODE_FENCE_OPEN = '```agda\n'
const CODE_FENCE_CLOSE = '\n```\n\n'
const MARKDOWN_SUFFIX = '\n\n'

/**
 * Joins the cell array into one logical `.lagda.md` document -- what gets
 * sent to Agda and what an export downloads. Every fence is synthesized
 * here; no cell's own text ever contributes fence syntax.
 * @param {LiterateCell[]} cells
 * @returns {string}
 */
export function assembleDocument(cells) {
  return cells
    .map(cell => (cell.type === 'code' ? CODE_FENCE_OPEN + cell.text + CODE_FENCE_CLOSE : cell.text + MARKDOWN_SUFFIX))
    .join('')
}

/**
 * For each cell, the `[from, to)` range its own text (excluding any fence
 * wrapper) occupies within `assembleDocument(cells)`'s output -- the lookup
 * table used to translate an absolute offset in the assembled/hidden
 * document (an Agda goal, a highlighting span, a diagnostic jump target)
 * into "which cell, and what local offset within it".
 * @param {LiterateCell[]} cells
 * @returns {CellContentOffset[]}
 */
export function computeCellContentOffsets(cells) {
  /** @type {CellContentOffset[]} */
  const offsets = []
  let pos = 0
  for (const cell of cells) {
    if (cell.type === 'code') {
      const from = pos + CODE_FENCE_OPEN.length
      const to = from + cell.text.length
      offsets.push({ cellId: cell.id, type: cell.type, from, to })
      pos = to + CODE_FENCE_CLOSE.length
    } else {
      const from = pos
      const to = from + cell.text.length
      offsets.push({ cellId: cell.id, type: cell.type, from, to })
      pos = to + MARKDOWN_SUFFIX.length
    }
  }
  return offsets
}

/**
 * Like computeCellContentOffsets, but each entry's `[from, to)` spans the
 * cell's *entire* serialized form -- fence wrapper (code) or trailing
 * separator (markdown) included, i.e. exactly what
 * `assembleDocument([cell])` alone occupies at that position. Used for
 * structural insert/delete of a whole cell, where `parseLiterateBlocks`
 * can't be relied on to line up 1:1 with the cells array: its own
 * trailing-blank-markdown-block handling (see its own doc comment) can
 * introduce one extra block that doesn't correspond to any real cell,
 * silently shifting every later block's index -- confirmed empirically to
 * corrupt an insert positioned after the last cell.
 * @param {LiterateCell[]} cells
 * @returns {CellContentOffset[]}
 */
export function computeCellWrapperOffsets(cells) {
  /** @type {CellContentOffset[]} */
  const offsets = []
  let pos = 0
  for (const cell of cells) {
    const from = pos
    const wrapped = cell.type === 'code' ? CODE_FENCE_OPEN + cell.text + CODE_FENCE_CLOSE : cell.text + MARKDOWN_SUFFIX
    pos = from + wrapped.length
    offsets.push({ cellId: cell.id, type: cell.type, from, to: pos })
  }
  return offsets
}

/**
 * @param {CellContentOffset[]} offsets
 * @param {number} pos absolute offset in the assembled document
 * @returns {CellContentOffset | null} the cell whose content range contains
 *   `pos`, clamping to the nearest cell's edge if `pos` falls inside a
 *   synthesized fence wrapper or separator (never returns null unless
 *   `offsets` is empty)
 */
export function cellOffsetAtPos(offsets, pos) {
  if (offsets.length === 0) return null
  for (let i = 0; i < offsets.length; i++) {
    const entry = offsets[i]
    if (pos < entry.to) return entry
    const next = offsets[i + 1]
    if (!next || pos < next.from) return entry
  }
  return offsets[offsets.length - 1]
}

/**
 * Where an offset of the assembled document lies, as the reader sees it:
 * the cell (1-based, counting every cell) and the 1-based line and column
 * (in code points, like Agda's) inside that cell's own text.
 * @param {LiterateCell[]} cells
 * @param {number} pos absolute offset in the assembled document
 * @returns {{ cellId: string, cellNumber: number, localPos: number, line: number, column: number } | null}
 */
export function cellLocationAtPos(cells, pos) {
  const offsets = computeCellContentOffsets(cells)
  const entry = cellOffsetAtPos(offsets, pos)
  if (!entry) return null
  const index = offsets.indexOf(entry)
  const localPos = Math.max(0, Math.min(entry.to - entry.from, pos - entry.from))
  const before = cells[index].text.slice(0, localPos)
  const lineStart = before.lastIndexOf('\n') + 1
  return {
    cellId: entry.cellId,
    cellNumber: index + 1,
    localPos,
    line: before.split('\n').length,
    column: Array.from(before.slice(lineStart)).length + 1,
  }
}

/**
 * Rewrites the lines of a cell that Agda's Markdown reader would take as a
 * fence (Literate.hs: in prose, a line ending in ``` or ```agda opens Agda
 * code; in code, a line of just ``` closes it), so a cell can't end its own
 * block or turn prose into code:
 * - code cell: a ``` line becomes the comment "-- ```";
 * - markdown cell: a ``` / ```agda code block is fenced with ~~~ instead,
 *   which Markdown renders the same and Agda ignores (same length, so
 *   offsets don't move). A ```bash-style block is left alone: Agda skips
 *   those itself.
 * @param {string} text
 * @param {'markdown' | 'code'} type
 * @returns {string}
 */
export function neutralizeFenceLines(text, type) {
  const lines = text.split('\n')
  if (type === 'code') {
    return lines.map(line => (/^\s*```\s*$/.test(line) ? line.replace('```', '-- ```') : line)).join('\n')
  }
  /** @type {null | 'agda' | 'other' | 'tilde'} */
  let open = null
  const out = lines.map(line => {
    const fence = /^(\s*)(```|~~~)([A-Za-z0-9-]*)\s*$/.exec(line)
    if (!fence) return line
    const [, , marks, lang] = fence
    if (open === null) {
      if (marks === '~~~') { open = 'tilde'; return line }
      if (lang === '' || lang === 'agda') { open = 'agda'; return line.replace('```', '~~~') }
      open = 'other'
      return line
    }
    if (lang !== '') return line
    if (open === 'agda' && marks === '```') { open = null; return line.replace('```', '~~~') }
    if ((open === 'tilde' && marks === '~~~') || (open === 'other' && marks === '```')) open = null
    return line
  })
  return out.join('\n')
}

/**
 * The edits that turn `text` into neutralizeFenceLines(text, type), one per
 * changed line (the line count never changes), as offsets into `text`.
 * @param {string} text
 * @param {'markdown' | 'code'} type
 * @returns {{from: number, to: number, insert: string}[]}
 */
export function fenceLineFixes(text, type) {
  const fixed = neutralizeFenceLines(text, type)
  if (fixed === text) return []
  const before = text.split('\n')
  const after = fixed.split('\n')
  /** @type {{from: number, to: number, insert: string}[]} */
  const changes = []
  let pos = 0
  before.forEach((line, i) => {
    if (line !== after[i]) changes.push({ from: pos, to: pos + line.length, insert: after[i] })
    pos += line.length + 1
  })
  return changes
}

/**
 * Convert CRLF and lone CR line endings to LF. Cell texts must match what
 * their CodeMirror views hold (CodeMirror normalises line breaks), and the
 * fence handling below expects `\n`; a file saved with CRLF otherwise kept
 * its closing fences inside the cells and failed to load.
 * @param {string} text
 */
export function normalizeLineEndings(text) {
  return text.replace(/\r\n?/g, '\n')
}

/**
 * Import support: turns a parsed `.lagda.md` (via `parseLiterateBlocks`
 * from literate-blocks.js) into a cell array, stripping each code block's
 * own fence wrapper down to plain content (a cell's text never includes
 * fence syntax). A code block with no closing fence (mid-edit / malformed
 * import) keeps everything after the opening fence line as content.
 * @param {string} text
 * @param {import('./literate-blocks').LiterateBlock[]} blocks
 * @returns {LiterateCell[]}
 */
export function cellsFromParsedBlocks(text, blocks) {
  /** @type {LiterateCell[]} */
  const cells = []
  blocks.forEach((block, index) => {
    let slice = text.slice(block.from, block.to)
    if (block.type === 'markdown') {
      // assembleDocument ends a code cell with a blank line, which the
      // parser puts at the start of the next block: drop it, or a reload
      // added an empty cell after each code cell (before another code cell
      // or at the end) and a markdown cell after code gained a newline on
      // every Export -> Open.
      if (blocks[index - 1]?.type === 'code') {
        slice = slice.replace(/^\n/, '')
        if (slice.trim() === '') return
      }
      cells.push(createMarkdownCell(neutralizeFenceLines(slice.replace(/\n+$/, ''), 'markdown')))
      return
    }

    const firstNewline = slice.indexOf('\n')
    const afterOpenFence = firstNewline === -1 ? slice.length : firstNewline + 1
    const closesWithFence = /\n```\n?$/.test(slice)
    const body = closesWithFence ? slice.slice(afterOpenFence).replace(/\n```\n?$/, '') : slice.slice(afterOpenFence).replace(/\n$/, '')
    cells.push(createCodeCell(body))
  })
  return cells
}
