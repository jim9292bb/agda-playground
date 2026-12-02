/**
 * Groups the Messages log's lines by command, for display. A command's
 * group runs from its "<label>..." line (or "Loading <file>...") to its
 * "<label> finished." line. A failure's message can span several lines, so
 * a "failed" line does not close its group; the next command's line does.
 * Lines outside any command (startup notes, "Goal navigation failed: No
 * goals.") are groups of their own.
 *
 * @param {string} text the log as written (lines separated by newlines)
 * @returns {string[][]} the non-empty lines, in groups
 */
export function groupLogLines(text) {
  /** @type {string[][]} */
  const groups = []
  let open = false
  for (const line of text.split(/\n+/)) {
    if (!line) continue
    if (/^\S.*\.\.\.$/.test(line)) {
      groups.push([line])
      open = true
    } else if (open) {
      groups[groups.length - 1].push(line)
      if (/^\S.* finished\.$/.test(line)) open = false
    } else {
      groups.push([line])
    }
  }
  return groups
}
