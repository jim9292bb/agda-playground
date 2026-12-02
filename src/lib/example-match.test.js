/// <reference types="vitest/globals" />

import { Text } from '@codemirror/state'
import { matchingExampleId } from './example-match'

const examples = [{ id: 'a', source: 'one\ntwo\n' }, { id: 'b', source: 'one\nsix\n' }]
/** @param {string} text */
const doc = text => Text.of(text.split('\n'))

describe('matchingExampleId', () => {
  it('names the example the document is', () => {
    expect(matchingExampleId(examples, doc('one\nsix\n'))).toBe('b')
  })

  it('is empty once the document differs, even at the same length', () => {
    expect(matchingExampleId(examples, doc('one\nsix\n\n'))).toBe('')
    expect(matchingExampleId(examples, doc('one\nsit\n'))).toBe('')
  })
})
