import type { Feed, TopicInfo } from '@/types'

/** The line above the article list: the day, what is unread, what it is about. */
export interface Briefing {
  /** "Friday, January 1" */
  day: string
  /** "42 unread from 12 sources", or "You’re caught up" */
  count: string
  /** "Mostly AI chips, regulation and open models"; null with no topics */
  topics: string | null
}

function list(names: string[]): string {
  if (names.length < 2) return names[0] ?? ''
  return `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`
}

export function briefing(
  feeds: Pick<Feed, 'unread_count'>[],
  topics: Pick<TopicInfo, 'label' | 'count'>[],
  now: Date = new Date(),
  locale?: string
): Briefing {
  const unread = feeds.reduce((sum, f) => sum + f.unread_count, 0)
  const sources = feeds.filter((f) => f.unread_count > 0).length
  const names = [...topics].sort((a, b) => b.count - a.count).slice(0, 3).map((t) => t.label)
  return {
    day: now.toLocaleDateString(locale, { weekday: 'long', month: 'long', day: 'numeric' }),
    count:
      unread === 0
        ? 'You’re caught up'
        : `${unread.toLocaleString(locale)} unread from ${sources} ${sources === 1 ? 'source' : 'sources'}`,
    topics: names.length ? `Mostly ${list(names)}` : null,
  }
}
