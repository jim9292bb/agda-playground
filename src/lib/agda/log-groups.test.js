import { describe, expect, it } from 'vitest'
import { groupLogLines } from './log-groups.js'

describe('groupLogLines', () => {
  it('groups a command from its "..." line to its "finished." line', () => {
    expect(groupLogLines('Loading /source.agda...\nChecking source (/source.agda).\nLoad finished.\nGive...\nGive finished.\n'))
      .toEqual([
        ['Loading /source.agda...', 'Checking source (/source.agda).', 'Load finished.'],
        ['Give...', 'Give finished.'],
      ])
  })

  it("keeps a failure's message lines with its command", () => {
    expect(groupLogLines('Give...\nGive failed: /source.agda:1.1-2: error: [UnequalTerms]\nA != B\nwhen checking that\n  x : A\nRefine...\n'))
      .toEqual([
        ['Give...', 'Give failed: /source.agda:1.1-2: error: [UnequalTerms]', 'A != B', 'when checking that', '  x : A'],
        ['Refine...'],
      ])
  })

  it('puts lines outside any command in groups of their own', () => {
    expect(groupLogLines('File loaded into editor. Click Load to type-check it.\nGive...\nGive finished.\nGoal navigation failed: No goals.\nAbort: no command is running.\n'))
      .toEqual([
        ['File loaded into editor. Click Load to type-check it.'],
        ['Give...', 'Give finished.'],
        ['Goal navigation failed: No goals.'],
        ['Abort: no command is running.'],
      ])
  })

  it('drops blank lines and returns nothing for an empty log', () => {
    expect(groupLogLines('')).toEqual([])
    expect(groupLogLines('Give...\n\n\nGive finished.\n')).toEqual([['Give...', 'Give finished.']])
  })
})
