// The article list as the reader sees it: sections, story threads, and the
// flat order that the keyboard and Next Unread walk. Pure functions, so the
// list and the shortcuts cannot disagree about what comes next.
import type { Article, StoryGroup } from '@/types'

/** Where a row sits in a story thread (BLUESKY.md, "Story groups as threads"). */
export interface StoryThread {
  storyId: number
  role: 'lead' | 'member'
  /** Articles of this story in the section, the lead included. */
  count: number
  expanded: boolean
}

export interface ListRow {
  article: Article
  thread?: StoryThread
}

export interface ListSection {
  key: string
  label: string
  rows: ListRow[]
}

interface ArticleBucket {
  key: string
  label: string
  articles: Article[]
}

function dateLabel(publishedAt: string, now: Date): string {
  const date = new Date(publishedAt)
  const yesterday = new Date(now)
  yesterday.setDate(yesterday.getDate() - 1)
  if (date.toDateString() === now.toDateString()) return 'Today'
  if (date.toDateString() === yesterday.toDateString()) return 'Yesterday'
  if (date > new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000)) return 'This Week'
  return date.toLocaleDateString('en-US', { month: 'long', year: 'numeric' })
}

/** Buckets articles by date, keeping the order they arrive in. */
export function groupByDate(articles: Article[], now: Date = new Date()): ArticleBucket[] {
  const buckets = new Map<string, ArticleBucket>()
  for (const article of articles) {
    const label = dateLabel(article.published_at, now)
    let bucket = buckets.get(label)
    if (!bucket) {
      bucket = { key: label, label, articles: [] }
      buckets.set(label, bucket)
    }
    bucket.articles.push(article)
  }
  return [...buckets.values()]
}

/** Maps each article id to the story it belongs to. */
export function storyIndex(groups: StoryGroup[]): Map<number, number> {
  const storyOf = new Map<number, number>()
  for (const group of groups) {
    for (const member of group.members) storyOf.set(member.id, group.id)
  }
  return storyOf
}

/**
 * Folds same-story articles into threads. The first article of a story in
 * list order leads, so the list keeps its order and the row shows a real
 * headline. The rest follow the lead when its thread is expanded, and are
 * left out when it is collapsed. A story with one article here is no thread.
 */
export function threadRows(
  articles: Article[],
  storyOf: Map<number, number>,
  expanded: ReadonlySet<number>
): ListRow[] {
  const byStory = new Map<number, Article[]>()
  for (const article of articles) {
    const story = storyOf.get(article.id)
    if (story === undefined) continue
    const members = byStory.get(story)
    if (members) members.push(article)
    else byStory.set(story, [article])
  }

  const rows: ListRow[] = []
  for (const article of articles) {
    const storyId = storyOf.get(article.id)
    const members = storyId === undefined ? undefined : byStory.get(storyId)
    if (storyId === undefined || !members || members.length < 2) {
      rows.push({ article })
      continue
    }
    if (members[0].id !== article.id) continue // placed under its lead
    const isExpanded = expanded.has(storyId)
    const thread = { storyId, count: members.length, expanded: isExpanded }
    rows.push({ article, thread: { ...thread, role: 'lead' } })
    if (isExpanded) {
      for (const member of members.slice(1)) {
        rows.push({ article: member, thread: { ...thread, role: 'member' } })
      }
    }
  }
  return rows
}

export interface ListInput {
  isSearching: boolean
  searchResults: Article[]
  /** Server-side groups; used when `grouped` is true and not searching. */
  grouped: boolean
  serverGroups: ArticleBucket[]
  /** The flat list, already sorted by the server. */
  articles: Article[]
  /** Limits the flat list to a topic's articles. */
  topicArticleIds?: ReadonlySet<number> | null
  groupByStory: boolean
  storyOf: Map<number, number>
  expandedStories: ReadonlySet<number>
  now?: Date
}

/** The sections the list shows, in order. */
export function buildSections(input: ListInput): ListSection[] {
  let buckets: ArticleBucket[]
  if (input.isSearching) {
    buckets = groupByDate(input.searchResults, input.now)
  } else if (input.grouped) {
    buckets = input.serverGroups
  } else {
    const ids = input.topicArticleIds
    const articles = ids ? input.articles.filter((a) => ids.has(a.id)) : input.articles
    buckets = groupByDate(articles, input.now)
  }
  return buckets.map((bucket) => ({
    key: bucket.key,
    label: bucket.label,
    rows: input.groupByStory
      ? threadRows(bucket.articles, input.storyOf, input.expandedStories)
      : bucket.articles.map((article) => ({ article })),
  }))
}

/** Every article with a row on screen, top to bottom. */
export function visibleArticles(sections: ListSection[]): Article[] {
  return sections.flatMap((section) => section.rows.map((row) => row.article))
}

/** The article `step` rows from the selection, stopping at either end. */
export function neighbor(articles: Article[], selectedId: number | null, step: 1 | -1): Article | undefined {
  if (articles.length === 0) return undefined
  const index = selectedId === null ? -1 : articles.findIndex((a) => a.id === selectedId)
  if (index === -1) return articles[0]
  return articles[Math.min(Math.max(index + step, 0), articles.length - 1)]
}

/**
 * The next unread article after the selection, wrapping to the top, as the
 * Mac app's Next Unread does. The selection itself never counts.
 */
export function nextUnread(articles: Article[], selectedId: number | null): Article | undefined {
  const start = (selectedId === null ? -1 : articles.findIndex((a) => a.id === selectedId)) + 1
  return [...articles.slice(start), ...articles.slice(0, start)].find(
    (a) => !a.is_read && a.id !== selectedId
  )
}
