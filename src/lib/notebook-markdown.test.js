/// <reference types="vitest/globals" />

import { headingSlug, renderNotebookMarkdown } from './notebook-markdown'

describe('headings', () => {
  it('take their anchor from {#id}, which is not shown', () => {
    expect(renderNotebookMarkdown('## Exercise `seven` (practice) {#seven}'))
      .toBe('<h2 data-anchor="seven">Exercise <code>seven</code> (practice)</h2>\n')
  })

  it('get the anchor the book gives them when they name none', () => {
    expect(headingSlug('The best of both worlds')).toBe('the-best-of-both-worlds')
    expect(headingSlug('Decidables from booleans, and booleans from decidables')).toBe('decidables-from-booleans-and-booleans-from-decidables')
    expect(renderNotebookMarkdown('# Even and odd')).toContain('data-anchor="even-and-odd"')
  })
})

describe('HTML comments', () => {
  it('are not shown, over several lines and inside a line', () => {
    const html = renderNotebookMarkdown('Before\n\n<!-- a note\n\n  on it -->\n\nAfter <!-- here --> it.')
    expect(html).toBe('<p>Before</p>\n<p>After  it.</p>\n')
  })

  it('may be opened in one cell and closed in another', () => {
    expect(renderNotebookMarkdown('Text\n\n<!--\nomitted')).toBe('<p>Text</p>\n')
    expect(renderNotebookMarkdown('-->\n\nText')).toBe('<p>Text</p>\n')
  })

  it('stay in code', () => {
    expect(renderNotebookMarkdown('`<!-- x -->`')).toContain('&lt;!-- x --&gt;')
    expect(renderNotebookMarkdown('~~~\n<!-- x -->\n~~~')).toContain('&lt;!-- x --&gt;')
  })

  it('leave a cell with nothing else visible', () => {
    expect(renderNotebookMarkdown('<!-- x -->')).toContain('hidden comment')
    expect(renderNotebookMarkdown(' \n\n')).toContain('empty block')
  })
})

describe('other HTML', () => {
  it('stays text, except a line break', () => {
    expect(renderNotebookMarkdown('a <br/> b')).toContain('<br>')
    expect(renderNotebookMarkdown('<img src=x onerror=alert(1)>')).not.toContain('<img')
  })
})
