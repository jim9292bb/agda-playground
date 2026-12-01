/**
 * What the playground does with a file the user opens. Agda checks the
 * buffer as /source.agda (or /source.lagda.md in a notebook), so:
 * - its top-level `module Foo where` is renamed to `module source where`
 *   (otherwise Agda refuses it: ModuleNameDoesntMatchFileName);
 * - the file's kind must match the route: Agda picks plain or literate
 *   parsing from the extension (Parser.hs agdaFileExtensions).
 */

/**
 * @param {string} name file name
 * @returns {'agda' | 'lagda-md' | 'other'}
 */
export function agdaFileKind(name) {
  const lower = name.toLowerCase()
  if (lower.endsWith('.lagda.md')) return 'lagda-md'
  if (lower.endsWith('.agda')) return 'agda'
  return 'other'
}

/**
 * Renames the file's top-level module (the first `module X where` at the
 * start of a line) to `target`.
 * @param {string} text
 * @param {string} target
 * @returns {{text: string, renamedFrom: string | null}}
 */
export function renameTopLevelModule(text, target) {
  const match = /^module[ \t]+([^\s(]+)/m.exec(text)
  if (!match || match[1] === target) return { text, renamedFrom: null }
  const start = match.index + match[0].length - match[1].length
  return {
    text: text.slice(0, start) + target + text.slice(start + match[1].length),
    renamedFrom: match[1],
  }
}

/** @param {string} from @param {string} fileName */
export function moduleRenamedMessage(from, fileName) {
  return `The playground checks this file as ${fileName}, so its top-level module ${from} was renamed to source.\n`
}
