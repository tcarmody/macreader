import { describe, it, expect } from 'vitest'
import { briefing } from './briefing'

const noon = new Date(2027, 0, 1, 12)

describe('briefing', () => {
  it('counts unread and the sources it comes from, and names the top three topics', () => {
    const b = briefing(
      [{ unread_count: 1200 }, { unread_count: 0 }, { unread_count: 41 }],
      [
        { label: 'regulation', count: 4 },
        { label: 'AI chips', count: 9 },
        { label: 'open models', count: 2 },
        { label: 'robots', count: 1 },
      ],
      noon,
      'en-US'
    )
    expect(b.day).toBe('Friday, January 1')
    expect(b.count).toBe('1,241 unread from 2 sources')
    expect(b.topics).toBe('Mostly AI chips, regulation and open models')
  })

  it('says so when nothing is unread, and handles one source and no topics', () => {
    expect(briefing([{ unread_count: 0 }], [], noon, 'en-US').count).toBe('You’re caught up')
    const one = briefing([{ unread_count: 3 }], [], noon, 'en-US')
    expect(one.count).toBe('3 unread from 1 source')
    expect(one.topics).toBeNull()
  })
})
