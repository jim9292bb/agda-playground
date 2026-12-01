/// <reference types="vitest/globals" />

import { agdaFileKind, renameTopLevelModule } from './open-file'

describe('agdaFileKind', () => {
  it('tells plain, literate Markdown and other files apart', () => {
    expect(agdaFileKind('Foo.agda')).toBe('agda')
    expect(agdaFileKind('Foo.lagda.md')).toBe('lagda-md')
    expect(agdaFileKind('Foo.lagda')).toBe('other')
  })
})

describe('renameTopLevelModule', () => {
  it('renames the top-level module to the playground file name', () => {
    expect(renameTopLevelModule('-- c\nmodule Data.Foo where\n\nx = y', 'source'))
      .toEqual({ text: '-- c\nmodule source where\n\nx = y', renamedFrom: 'Data.Foo' })
  })

  it('keeps a module with parameters and leaves the rest alone', () => {
    expect(renameTopLevelModule('module Foo (A : Set) where\n  module Inner where', 'source').text)
      .toBe('module source (A : Set) where\n  module Inner where')
  })

  it('changes nothing without a header or when it already matches', () => {
    expect(renameTopLevelModule('x = y', 'source')).toEqual({ text: 'x = y', renamedFrom: null })
    expect(renameTopLevelModule('module source where', 'source').renamedFrom).toBeNull()
  })
})
