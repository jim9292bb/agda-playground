/// <reference types="vitest/globals" />

import { EditorState } from '@codemirror/state'
import { offsetTracking } from '$lib/codemirror/offsets'
import { diagnosticToAgdaUtf8Position, parseAgdaDiagnostic, toAgdaDiagnostic } from './diagnostics'

describe('parseAgdaDiagnostic', () => {
  it('parses same-line Agda errors with a code', () => {
    expect(parseAgdaDiagnostic('/source.agda:7.16-17: error: [NotInScope]\nNot in scope:\n  a')).toEqual({
      filepath: '/source.agda',
      line: 7,
      column: 16,
      endLine: 7,
      endColumn: 17,
      severity: 'error',
      code: 'NotInScope',
      message: 'Not in scope:\n  a',
    })
  })

  it('parses multi-line ranges', () => {
    expect(parseAgdaDiagnostic('/source.agda:3.4-4.5: warning: [CoverageIssue]\nMissing cases')).toEqual({
      filepath: '/source.agda',
      line: 3,
      column: 4,
      endLine: 4,
      endColumn: 5,
      severity: 'warning',
      code: 'CoverageIssue',
      message: 'Missing cases',
    })
  })

  it('returns null for unstructured output', () => {
    expect(parseAgdaDiagnostic('Loading /source.agda...')).toBeNull()
  })

  // Agda < 2.8 (2.7.0.1; earlier also 2.6.4.3) uses a comma between line and column
  // and never embeds an "error:"/"warning:" marker or error code — the
  // caller must supply defaultSeverity. Samples captured from real ALS
  // WASM output.
  it('parses comma-separated positions from Agda < 2.8, using defaultSeverity', () => {
    expect(parseAgdaDiagnostic('/source.agda:5,7-8\nNot in scope:\n  x', 'error')).toEqual({
      filepath: '/source.agda',
      line: 5,
      column: 7,
      endLine: 5,
      endColumn: 8,
      severity: 'error',
      code: undefined,
      message: 'Not in scope:\n  x',
    })
  })

  it('defaults comma-format severity to "warning" when the caller says so', () => {
    const diagnostic = parseAgdaDiagnostic('/source.agda:6,1-9\nMissing cases', 'warning')
    expect(diagnostic?.severity).toBe('warning')
  })

  it('falls back to defaultSeverity="error" when omitted', () => {
    const diagnostic = parseAgdaDiagnostic('/source.agda:5,7-8\nNot in scope')
    expect(diagnostic?.severity).toBe('error')
  })
})

describe('toAgdaDiagnostic', () => {
  it('keeps an error without a location (Agda 2.8 form)', () => {
    expect(toAgdaDiagnostic('error: [UnsolvedConstraints]\nFailed to solve the following constraints:\n  g _17 = z : N')).toEqual({
      filepath: '',
      line: undefined,
      column: undefined,
      severity: 'error',
      code: 'UnsolvedConstraints',
      message: 'Failed to solve the following constraints:\n  g _17 = z : N',
    })
  })

  it('keeps an unlocated message as is, with the default severity (Agda 2.7 form)', () => {
    expect(toAgdaDiagnostic('Failed to solve the following constraints:', 'warning')).toMatchObject({
      line: undefined, severity: 'warning', message: 'Failed to solve the following constraints:',
    })
  })

  it('parses a located one like parseAgdaDiagnostic', () => {
    expect(toAgdaDiagnostic('/source.agda:7.16-17: error: [NotInScope]\nx')).toMatchObject({ line: 7, column: 16, code: 'NotInScope' })
  })
})

describe('diagnosticToAgdaUtf8Position', () => {
  it('counts the column in code points, not UTF-8 bytes', () => {
    const doc = 'data ℕ : Set where\nf = λ x → yy'
    const state = EditorState.create({ doc, extensions: [offsetTracking()] })
    const pos = diagnosticToAgdaUtf8Position(state, toAgdaDiagnostic('/source.agda:2.11-13: error: [NotInScope]\nyy'))
    // line 1 is 18 code points plus its newline; "yy" starts at column 11 of line 2
    expect(pos).toBe(19 + 10)
  })
})
