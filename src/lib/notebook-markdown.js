import MarkdownIt from 'markdown-it'
import texmath from 'markdown-it-texmath'
import katex from 'katex'

/**
 * The notebook's markdown: markdown-it with math, and the three things PLFA's
 * chapters use beyond it, which were shown as text before -- `{#id}` after a
 * heading, HTML comments (the authors' notes) and `<br/>`. Other HTML stays
 * text (markdown-it's `html: false`).
 */

/**
 * The anchor a heading without `{#id}` gets, as Pandoc makes it for the book:
 * "The best of both worlds" is `the-best-of-both-worlds`.
 * @param {string} text
 */
export function headingSlug(text) {
  return text
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s_.-]/gu, '')
    .trim()
    .replace(/\s+/g, '-')
    .replace(/^[^\p{L}]+/u, '')
}

/**
 * Headings name their anchor in `data-anchor`, not `id`: the page has ids of
 * its own ("commands-menu") that a heading must not take.
 * @param {MarkdownIt} md
 */
function headingAnchors(md) {
  md.core.ruler.push('heading_anchors', state => {
    state.tokens.forEach((token, i) => {
      if (token.type !== 'heading_open') return
      const inline = state.tokens[i + 1]
      const last = inline.children?.at(-1)
      const explicit = last?.type === 'text' ? /\s*\{#([^}\s]+)\}\s*$/.exec(last.content) : null
      if (last && explicit) last.content = last.content.slice(0, explicit.index)
      const anchor = explicit?.[1] ?? headingSlug((inline.children ?? []).map(child => child.content).join(''))
      if (anchor) token.attrSet('data-anchor', anchor)
    })
  })
}

/** @param {MarkdownIt} md */
function hiddenComments(md) {
  // A comment that starts a line runs to the line with `-->`, or to the end
  // of the cell: one may be opened in one cell and closed in a later one
  // (DeBruijn), where the closing `-->` stands on a line of its own.
  md.block.ruler.before('fence', 'html_comment', (state, startLine, endLine, silent) => {
    if (state.sCount[startLine] - state.blkIndent >= 4) return false
    /** @param {number} line */
    const lineText = line => state.src.slice(state.bMarks[line] + state.tShift[line], state.eMarks[line])
    const first = lineText(startLine)
    let next = startLine + 1
    if (first.startsWith('<!--')) {
      if (!first.includes('-->')) {
        while (next < endLine && !lineText(next).includes('-->')) next++
        next = Math.min(next + 1, endLine)
      } else if (first.slice(first.indexOf('-->') + 3).trim()) {
        return false // text follows it: the inline rule
      }
    } else if (first.trim() !== '-->') {
      return false
    }
    if (silent) return true
    state.line = next
    return true
  }, { alt: ['paragraph', 'blockquote', 'list'] })

  md.inline.ruler.before('html_inline', 'html_comment', (state, silent) => {
    if (!state.src.startsWith('<!--', state.pos)) return false
    const end = state.src.indexOf('-->', state.pos + 4)
    if (end < 0) return false
    if (!silent) state.pending += ''
    state.pos = end + 3
    return true
  })
}

/** @param {MarkdownIt} md */
function lineBreakTag(md) {
  md.inline.ruler.before('html_inline', 'br_tag', (state, silent) => {
    const tag = /^<br\s*\/?>/i.exec(state.src.slice(state.pos, state.pos + 8))
    if (!tag) return false
    if (!silent) state.push('hardbreak', 'br', 0)
    state.pos += tag[0].length
    return true
  })
}

const renderer = new MarkdownIt()
  .use(texmath, { engine: katex, delimiters: 'dollars', katexOptions: { throwOnError: false } })
  .use(headingAnchors)
  .use(hiddenComments)
  .use(lineBreakTag)

/**
 * A markdown cell as HTML. One with nothing to show still gets a line, so
 * that it can be seen and edited.
 * @param {string} text
 */
export function renderNotebookMarkdown(text) {
  if (!text.trim()) return renderer.render('_empty block_')
  const html = renderer.render(text)
  return html.trim() ? html : renderer.render('_hidden comment_')
}
