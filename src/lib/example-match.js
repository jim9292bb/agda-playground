/**
 * The example the document currently is, or '' once it differs from all of
 * them (the Examples button then goes back to saying "Examples").
 * @param {{ id: string, source: string }[]} examples
 * @param {import('@codemirror/state').Text} doc
 */
export function matchingExampleId(examples, doc) {
  // Called on every edit: the lengths settle nearly all of them.
  const candidates = examples.filter(example => example.source.length === doc.length)
  if (candidates.length === 0) return ''
  const text = doc.toString()
  return candidates.find(example => example.source === text)?.id ?? ''
}
