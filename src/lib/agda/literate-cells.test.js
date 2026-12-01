/// <reference types="vitest/globals" />

import { parseLiterateBlocks } from './literate-blocks'
import {
  createMarkdownCell,
  createCodeCell,
  assembleDocument,
  computeCellContentOffsets,
  computeCellWrapperOffsets,
  cellOffsetAtPos,
  cellLocationAtPos,
  cellsFromParsedBlocks,
  normalizeLineEndings,
  neutralizeFenceLines,
} from './literate-cells'

describe('createMarkdownCell / createCodeCell', () => {
  it('assigns each cell a distinct id', () => {
    const a = createMarkdownCell('hello')
    const b = createCodeCell('foo : Set')
    expect(a.id).not.toBe(b.id)
    expect(a.type).toBe('markdown')
    expect(b.type).toBe('code')
    expect(a.text).toBe('hello')
    expect(b.text).toBe('foo : Set')
  })
})

describe('assembleDocument', () => {
  it('wraps code cells in synthesized fences and never touches markdown text with fence syntax', () => {
    const cells = [createMarkdownCell('# Title'), createCodeCell('foo : Set')]
    const doc = assembleDocument(cells)
    expect(doc).toBe('# Title\n\n```agda\nfoo : Set\n```\n\n')
  })

  it('produces a document parseLiterateBlocks resolves back into the same cell types in order', () => {
    const cells = [createMarkdownCell('intro'), createCodeCell('a : Set'), createMarkdownCell('more prose'), createCodeCell('b : Set')]
    const blocks = parseLiterateBlocks(assembleDocument(cells))
    // The document's own trailing "\n\n" after the last cell parses back as
    // one extra (blank) markdown block -- expected, same reasoning as
    // literate-blocks.test.js's newCodeBlockText() round-trip case.
    expect(blocks.map(b => b.type)).toEqual(['markdown', 'code', 'markdown', 'code', 'markdown'])
  })

  it('handles an empty cell array', () => {
    expect(assembleDocument([])).toBe('')
  })

  it('handles an empty code cell (blank interior)', () => {
    const doc = assembleDocument([createCodeCell('')])
    expect(doc).toBe('```agda\n\n```\n\n')
  })
})

describe('computeCellContentOffsets', () => {
  it('locates each cell\'s own content range, excluding fence wrappers', () => {
    const md = createMarkdownCell('intro')
    const code = createCodeCell('foo : Set')
    const doc = assembleDocument([md, code])
    const offsets = computeCellContentOffsets([md, code])

    expect(offsets).toHaveLength(2)
    expect(doc.slice(offsets[0].from, offsets[0].to)).toBe('intro')
    expect(doc.slice(offsets[1].from, offsets[1].to)).toBe('foo : Set')
  })

  it('is consistent for an empty cell array', () => {
    expect(computeCellContentOffsets([])).toEqual([])
  })

  it('handles consecutive code cells', () => {
    const a = createCodeCell('a : Set')
    const b = createCodeCell('b : Set')
    const doc = assembleDocument([a, b])
    const offsets = computeCellContentOffsets([a, b])
    expect(doc.slice(offsets[0].from, offsets[0].to)).toBe('a : Set')
    expect(doc.slice(offsets[1].from, offsets[1].to)).toBe('b : Set')
  })
})

describe('computeCellWrapperOffsets', () => {
  it('spans each cell\'s entire serialized form, fence wrapper included', () => {
    const md = createMarkdownCell('intro')
    const code = createCodeCell('foo : Set')
    const doc = assembleDocument([md, code])
    const offsets = computeCellWrapperOffsets([md, code])

    expect(offsets).toHaveLength(2)
    expect(doc.slice(offsets[0].from, offsets[0].to)).toBe(assembleDocument([md]))
    expect(doc.slice(offsets[1].from, offsets[1].to)).toBe(assembleDocument([code]))
    // The two spans partition the document with no gap or overlap.
    expect(offsets[0].to).toBe(offsets[1].from)
    expect(offsets[1].to).toBe(doc.length)
  })

  it('stays 1:1 with the cells array for consecutive code cells, unlike parseLiterateBlocks', () => {
    // Regression test: the blank line assembleDocument leaves between two
    // adjacent code cells with no markdown between them is real, non-zero-
    // length text -- parseLiterateBlocks (designed to parse arbitrary
    // .lagda.md text, not specifically this app's own assembled output)
    // correctly treats it as its own separate markdown block, so
    // parseLiterateBlocks(doc).length ends up *larger* than cells.length
    // and blocks[i] silently stops corresponding to cells[i] from that
    // point on. computeCellWrapperOffsets must not have this problem: it's
    // built directly from the cells array, never by re-parsing text.
    const a = createCodeCell('a : Set')
    const b = createCodeCell('b : Set')
    const cells = [a, b]
    const doc = assembleDocument(cells)

    const blocks = parseLiterateBlocks(doc)
    expect(blocks.length).toBeGreaterThan(cells.length) // documents the parseLiterateBlocks pitfall

    const offsets = computeCellWrapperOffsets(cells)
    expect(offsets).toHaveLength(cells.length)
    expect(doc.slice(offsets[0].from, offsets[0].to)).toBe(assembleDocument([a]))
    expect(doc.slice(offsets[1].from, offsets[1].to)).toBe(assembleDocument([b]))
  })

  it('gives an insertion point at the very end of the document when appending after the last cell', () => {
    const only = createCodeCell('a : Set')
    const cells = [only]
    const doc = assembleDocument(cells)
    const offsets = computeCellWrapperOffsets(cells)
    // "Insert after the last cell" uses offsets[cells.length]?.from, which
    // is undefined -- callers fall back to doc.length. Confirm that
    // fallback lands exactly at the end, not one character short (the
    // original bug: parseLiterateBlocks-based lookup skipped over the
    // fence's own trailing newline).
    expect(offsets[cells.length]).toBeUndefined()
    expect(offsets[cells.length - 1].to).toBe(doc.length)
  })

  it('is consistent for an empty cell array', () => {
    expect(computeCellWrapperOffsets([])).toEqual([])
  })
})

describe('cellOffsetAtPos', () => {
  const md = createMarkdownCell('intro')
  const code = createCodeCell('foo : Set')
  const cells = [md, code]
  const offsets = computeCellContentOffsets(cells)

  it('resolves a position inside a cell\'s own content', () => {
    expect(cellOffsetAtPos(offsets, offsets[1].from + 2).cellId).toBe(code.id)
  })

  it('resolves a position inside the synthesized fence wrapper to the nearest cell', () => {
    // position 0 is inside CODE_FENCE_OPEN territory conceptually, but here
    // it's within the markdown cell's own leading content -- exercise the
    // *code* cell's own fence wrapper instead, which sits between the two
    // cells' content ranges.
    const betweenCells = offsets[0].to + 1 // inside the "\n\n```agda\n" gap
    const resolved = cellOffsetAtPos(offsets, betweenCells)
    expect([md.id, code.id]).toContain(resolved.cellId)
  })

  it('returns null for an empty offsets array', () => {
    expect(cellOffsetAtPos([], 0)).toBeNull()
  })

  it('resolves EOF to the last cell', () => {
    const doc = assembleDocument(cells)
    expect(cellOffsetAtPos(offsets, doc.length).cellId).toBe(code.id)
  })
})

describe('cell offsets with adjacent markdown cells', () => {
  it('content and wrapper offsets match assembleDocument', () => {
    const cells = [createMarkdownCell('A'), createMarkdownCell('B'), createCodeCell('c'), createMarkdownCell('D')]
    const text = assembleDocument(cells)
    const content = computeCellContentOffsets(cells)
    content.forEach((o, i) => expect(text.slice(o.from, o.to)).toBe(cells[i].text))
    const wrappers = computeCellWrapperOffsets(cells)
    expect(wrappers.map(w => text.slice(w.from, w.to)).join('')).toBe(text)
    expect(text.slice(wrappers[1].from, wrappers[1].to)).toBe('<!-- cell -->\n\nB\n\n')
  })
})

describe('cellLocationAtPos', () => {
  it('gives the cell number and the line and code-point column inside it', () => {
    const md = createMarkdownCell('intro\n')
    const code = createCodeCell('module M where\n{- 𝔸𝔸 -} bad = x')
    const cells = [md, code]
    const from = computeCellContentOffsets(cells)[1].from
    const pos = from + code.text.indexOf('x')
    expect(cellLocationAtPos(cells, pos)).toEqual({
      cellId: code.id, cellNumber: 2, localPos: code.text.indexOf('x'), line: 2, column: 16,
    })
  })

  it('returns null without cells', () => {
    expect(cellLocationAtPos([], 0)).toBeNull()
  })
})

describe('cellsFromParsedBlocks', () => {
  it('strips fence syntax from imported code blocks, leaving plain content', () => {
    const text = '# Title\n\n```agda\nfoo : Set\n```\n\nDone.\n'
    const blocks = parseLiterateBlocks(text)
    const cells = cellsFromParsedBlocks(text, blocks)

    expect(cells.map(c => c.type)).toEqual(['markdown', 'code', 'markdown'])
    expect(cells[1].text).toBe('foo : Set')
    expect(cells[1].text).not.toContain('```')
  })

  it('strips trailing blank lines from imported markdown blocks', () => {
    const text = '# Title\n\nSome prose.\n\n```agda\nfoo : Set\n```\n'
    const blocks = parseLiterateBlocks(text)
    const cells = cellsFromParsedBlocks(text, blocks)
    expect(cells[0].text).toBe('# Title\n\nSome prose.')
  })

  it('is the inverse of assembleDocument for adjacent code cells and prose after code', () => {
    const before = [
      createMarkdownCell('Intro.'),
      createCodeCell('data N : Set where\n  z : N'),
      createCodeCell('a : N\na = z'),
      createMarkdownCell('Tail text.'),
      createCodeCell('b : N\nb = z'),
    ]
    let text = assembleDocument(before)
    for (let round = 0; round < 3; round++) {
      const cells = cellsFromParsedBlocks(text, parseLiterateBlocks(text))
      expect(cells.map(c => [c.type, c.text])).toEqual(before.map(c => [c.type, c.text]))
      text = assembleDocument(cells)
    }
  })

  it('keeps adjacent markdown cells apart through a cell-break line', () => {
    const before = [
      createMarkdownCell('First.'),
      createMarkdownCell('Second.\n\nStill second.'),
      createMarkdownCell(''),
      createCodeCell('a : Set₁\na = Set'),
      createMarkdownCell('Tail.'),
      createMarkdownCell('~~~\n<!-- cell -->\n~~~'),
    ]
    let text = assembleDocument(before)
    expect(text).toContain('First.\n\n<!-- cell -->\n\nSecond.')
    for (let round = 0; round < 3; round++) {
      const cells = cellsFromParsedBlocks(text, parseLiterateBlocks(text))
      expect(cells.map(c => [c.type, c.text])).toEqual(before.map(c => [c.type, c.text]))
      text = assembleDocument(cells)
    }
  })

  it('reads a file without cell breaks as before: adjacent prose is one cell', () => {
    const text = 'One.\n\nTwo.\n\n```agda\na = b\n```\n'
    const cells = cellsFromParsedBlocks(text, parseLiterateBlocks(text))
    expect(cells.map(c => c.text)).toEqual(['One.\n\nTwo.', 'a = b'])
  })

  it('keeps all content for an unterminated trailing code fence', () => {
    const text = 'prose\n\n```agda\nfoo : Set\n'
    const blocks = parseLiterateBlocks(text)
    const cells = cellsFromParsedBlocks(text, blocks)
    expect(cells[1].type).toBe('code')
    expect(cells[1].text).toBe('foo : Set')
  })

  it('round-trips through assembleDocument back into the same block structure', () => {
    const text = '# Title\n\n```agda\na : Set\n```\n\nMiddle prose.\n\n```agda\nb : Set\n```\n'
    const blocks = parseLiterateBlocks(text)
    const cells = cellsFromParsedBlocks(text, blocks)
    const reassembled = assembleDocument(cells)
    const reparsed = parseLiterateBlocks(reassembled)

    // Same trailing-blank-markdown-block caveat as above.
    expect(reparsed.map(b => b.type)).toEqual([...blocks.map(b => b.type), 'markdown'])
    expect(reassembled).toContain('a : Set')
    expect(reassembled).toContain('b : Set')
    expect(reassembled).toContain('Middle prose.')
  })

  it('handles a document with no code fences (a single markdown cell)', () => {
    const text = 'just some prose\nacross two lines\n'
    const blocks = parseLiterateBlocks(text)
    const cells = cellsFromParsedBlocks(text, blocks)
    expect(cells).toHaveLength(1)
    expect(cells[0].type).toBe('markdown')
  })
})

describe('normalizeLineEndings', () => {
  it('turns CRLF and lone CR into LF', () => {
    expect(normalizeLineEndings('a\r\nb\rc\n')).toBe('a\nb\nc\n')
  })

  it('lets a CRLF file import like the same file with LF', () => {
    const lf = '# Title\n\n```agda\nfoo : Set\n```\n\nDone.\n'
    const crlf = normalizeLineEndings(lf.replace(/\n/g, '\r\n'))
    const cells = cellsFromParsedBlocks(crlf, parseLiterateBlocks(crlf))
    expect(cells.map(c => c.text)).toEqual(cellsFromParsedBlocks(lf, parseLiterateBlocks(lf)).map(c => c.text))
    expect(cells[1].text).toBe('foo : Set')
  })
})

describe('neutralizeFenceLines', () => {
  it('turns a closing-fence line in a code cell into a comment', () => {
    expect(neutralizeFenceLines('a : N\n```\nb : N', 'code')).toBe('a : N\n-- ```\nb : N')
  })

  it('fences a plain or agda code example in prose with ~~~', () => {
    expect(neutralizeFenceLines('Run:\n```\nnpm i\n```\nthen', 'markdown')).toBe('Run:\n~~~\nnpm i\n~~~\nthen')
    expect(neutralizeFenceLines('```agda\nx = y\n```', 'markdown')).toBe('~~~agda\nx = y\n~~~')
  })

  it('leaves a code block in another language alone', () => {
    const text = '```bash\nls\n```\n\n```\nplain\n```'
    expect(neutralizeFenceLines(text, 'markdown')).toBe('```bash\nls\n```\n\n~~~\nplain\n~~~')
  })

  it('keeps every line the same length in prose', () => {
    const text = '```agda\nx\n```'
    expect(neutralizeFenceLines(text, 'markdown')).toHaveLength(text.length)
  })
})

describe('assemble and parse round trip', () => {
  it('keeps the cells of a notebook that ends in a code cell', () => {
    const cells = [createMarkdownCell('# Title'), createCodeCell('x : Set')]
    const text = assembleDocument(cells)
    const back = cellsFromParsedBlocks(text, parseLiterateBlocks(text))
    expect(back.map(c => [c.type, c.text])).toEqual([['markdown', '# Title'], ['code', 'x : Set']])
  })
})
