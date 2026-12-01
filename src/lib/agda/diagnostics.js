import { offsetTable, mapUtf8Pos } from '$lib/codemirror/offsets'

/**
 * @typedef AgdaDiagnostic
 * @prop {string} filepath empty when Agda gave no location
 * @prop {number | undefined} line undefined when Agda gave no location
 * @prop {number | undefined} column
 * @prop {number | undefined} [endLine]
 * @prop {number | undefined} [endColumn]
 * @prop {'error' | 'warning'} severity
 * @prop {string | undefined} [code]
 * @prop {string} message
 */

/**
 * Parse the common Agda diagnostic prefix. Two formats are in use across
 * supported Agda/ALS versions:
 *   Agda ≥ 2.8:   `/source.agda:7.16-17: error: [NotInScope] ...`
 *   Agda < 2.8:   `/source.agda:7,16-17\n...`  (comma-separated position,
 *                 no trailing "kind: [code]" — the caller must supply
 *                 defaultSeverity since it isn't present in the text)
 *
 * @param {string} message
 * @param {'error' | 'warning'} [defaultSeverity] used when the message has
 *   no embedded "error:"/"warning:" marker (always true for Agda < 2.8)
 * @returns {AgdaDiagnostic | null}
 */
export function parseAgdaDiagnostic(message, defaultSeverity = 'error') {
  const match = message.match(
    /^(.+?):(\d+)[.,](\d+)(?:-(?:(\d+)[.,])?(\d+))?(?::\s*(error|warning):\s*(?:\[([^\]]+)\]\s*)?)?([\s\S]*)$/i,
  )
  if (!match) return null

  const [, filepath, line, column, explicitEndLine, endColumn, severity, code, body] = match
  return {
    filepath,
    line: Number(line),
    column: Number(column),
    endLine: explicitEndLine ? Number(explicitEndLine) : endColumn ? Number(line) : undefined,
    endColumn: endColumn ? Number(endColumn) : undefined,
    severity: severity ? (severity.toLowerCase() === 'warning' ? 'warning' : 'error') : defaultSeverity,
    code,
    message: body.trim(),
  }
}

/**
 * Like parseAgdaDiagnostic, but an error or warning without a location
 * (e.g. "Failed to solve the following constraints", which Agda reports
 * with an empty range) is kept too, unlocated -- agda-mode-vscode lists
 * every error and warning, located or not.
 * @param {string} message
 * @param {'error' | 'warning'} [defaultSeverity]
 * @returns {AgdaDiagnostic}
 */
export function toAgdaDiagnostic(message, defaultSeverity = 'error') {
  const located = parseAgdaDiagnostic(message, defaultSeverity)
  if (located) return located
  // Agda >= 2.8 still opens with "error: [Code]" / "warning: -W[no]Name".
  const match = message.match(/^\s*(error|warning):\s*(?:\[([^\]]+)\]|-W\[no\](\S+))?\s*([\s\S]*)$/i)
  return {
    filepath: '',
    line: undefined,
    column: undefined,
    severity: match ? (match[1].toLowerCase() === 'warning' ? 'warning' : 'error') : defaultSeverity,
    code: match ? (match[2] ?? match[3]) : undefined,
    message: (match ? match[4] : message).trim(),
  }
}

/**
 * @param {import('@codemirror/state').EditorState} state
 * @param {number} position
 */
function clampAgdaUtf8Position(state, position) {
  const maxPosition = state.field(offsetTable).text.utf8len
  return Math.max(0, Math.min(position, maxPosition))
}

/**
 * Convert an Agda diagnostic line/column pair to an absolute Agda/ALS UTF-8
 * document offset. Agda's textual diagnostics use 1-based columns.
 *
 * @param {import('@codemirror/state').EditorState} state
 * @param {AgdaDiagnostic} diagnostic
 */
export function diagnosticToAgdaUtf8Position(state, diagnostic) {
  const { text: utf8Text, doc } = state.field(offsetTable)
  const lineNumber = Math.max(1, Math.min(diagnostic.line ?? 1, doc.lines))
  const sourceLine = doc.line(lineNumber)
  const utf8Line = utf8Text.lineUTF8(lineNumber)
  const column = Math.max(1, diagnostic.column ?? 1)
  // Agda's columns and the offset table both count code points (the "utf8"
  // in offsets.js's names notwithstanding), not UTF-8 bytes.
  const prefixLength = Math.min(column - 1, Array.from(sourceLine.text).length)
  return clampAgdaUtf8Position(state, utf8Line.from + prefixLength)
}

/**
 * The CodeMirror offset of an Agda/ALS UTF-8 (code point) document offset,
 * mapped through edits made since the text was synced to Agda.
 *
 * @param {import('@codemirror/state').EditorState} state
 * @param {number} position
 */
export function agdaUtf8PositionToCm(state, position) {
  const mappedPosition = mapUtf8Pos(state, clampAgdaUtf8Position(state, position))
  return Math.max(0, Math.min(mappedPosition ?? state.doc.length, state.doc.length))
}

/**
 * Move the editor selection to an Agda/ALS UTF-8 document offset.
 *
 * @param {import('@codemirror/view').EditorView} editorView
 * @param {number} position
 */
export function focusAgdaUtf8Position(editorView, position) {
  const cmPosition = agdaUtf8PositionToCm(editorView.state, position)
  editorView.dispatch({
    selection: { anchor: cmPosition },
    scrollIntoView: true,
  })
  editorView.focus()
  return cmPosition
}
