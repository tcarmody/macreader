import { describe, it, expect } from 'vitest'
import { buildSections, neighbor, nextUnread, storyIndex, threadRows, visibleArticles } from './article-list'
import { makeArticle } from '@/test/factories'
import type { StoryGroup } from '@/types'

const now = new Date('2026-12-30T18:00:00Z')
const ids = (rows: { article: { id: number } }[]) => rows.map((r) => r.article.id)

describe('threadRows', () => {
  const articles = [1, 2, 3, 4, 5].map((id) => makeArticle(id))
  const storyOf = new Map([[2, 70], [4, 70], [5, 70], [3, 80]])

  it('collapses a story under its first article and leaves the rest in order', () => {
    const rows = threadRows(articles, storyOf, new Set())
    expect(ids(rows)).toEqual([1, 2, 3])
    expect(rows[1].thread).toEqual({ storyId: 70, role: 'lead', count: 3, expanded: false })
    // A story with one article in the list is not a thread.
    expect(rows[2].thread).toBeUndefined()
  })

  it('puts members under the lead when expanded', () => {
    const rows = threadRows(articles, storyOf, new Set([70]))
    expect(ids(rows)).toEqual([1, 2, 4, 5, 3])
    expect(rows.map((r) => r.thread?.role)).toEqual([undefined, 'lead', 'member', 'member', undefined])
  })
})

describe('storyIndex', () => {
  it('maps members to their story', () => {
    const member = (id: number) => ({ id, title: '', url: '', source: null, published_at: null, summary_short: null, word_count: null })
    const group = { id: 7, label: 'x', representative: member(1), members: [member(1), member(2)], member_count: 2, period_start: '', period_end: '' } satisfies StoryGroup
    expect([...storyIndex([group])]).toEqual([[1, 7], [2, 7]])
  })
})

describe('buildSections', () => {
  const base = {
    isSearching: false,
    searchResults: [],
    grouped: false,
    serverGroups: [],
    articles: [],
    groupByStory: false,
    storyOf: new Map<number, number>(),
    expandedStories: new Set<number>(),
    now,
  }

  it('buckets the flat list by date in the order given', () => {
    const sections = buildSections({
      ...base,
      articles: [
        makeArticle(1, { published_at: '2026-12-30T10:00:00Z' }),
        makeArticle(2, { published_at: '2026-12-01T10:00:00Z' }),
        makeArticle(3, { published_at: '2026-12-30T09:00:00Z' }),
      ],
    })
    expect(sections.map((s) => [s.label, ids(s.rows)])).toEqual([
      ['Today', [1, 3]],
      ['December 2026', [2]],
    ])
    expect(visibleArticles(sections).map((a) => a.id)).toEqual([1, 3, 2])
  })

  it('uses server groups when grouped, search results when searching', () => {
    const serverGroups = [{ key: 'a', label: 'A', articles: [makeArticle(5)] }]
    const grouped = buildSections({ ...base, grouped: true, serverGroups, articles: [makeArticle(1)] })
    expect(visibleArticles(grouped).map((a) => a.id)).toEqual([5])
    const searching = buildSections({ ...base, grouped: true, serverGroups, isSearching: true, searchResults: [makeArticle(9)] })
    expect(visibleArticles(searching).map((a) => a.id)).toEqual([9])
  })

  it('keeps only a topic’s articles', () => {
    const sections = buildSections({ ...base, articles: [makeArticle(1), makeArticle(2)], topicArticleIds: new Set([2]) })
    expect(visibleArticles(sections).map((a) => a.id)).toEqual([2])
  })

  it('leaves collapsed thread members out of the visible order', () => {
    const sections = buildSections({
      ...base,
      articles: [makeArticle(1), makeArticle(2), makeArticle(3)],
      groupByStory: true,
      storyOf: new Map([[1, 7], [3, 7]]),
    })
    expect(visibleArticles(sections).map((a) => a.id)).toEqual([1, 2])
  })
})

describe('neighbor and nextUnread', () => {
  const list = [makeArticle(1, { is_read: true }), makeArticle(2), makeArticle(3, { is_read: true }), makeArticle(4)]

  it('steps and stops at the ends', () => {
    expect(neighbor(list, null, 1)?.id).toBe(1)
    expect(neighbor(list, 1, 1)?.id).toBe(2)
    expect(neighbor(list, 4, 1)?.id).toBe(4)
    expect(neighbor(list, 1, -1)?.id).toBe(1)
    // A selection that is no longer listed starts from the top.
    expect(neighbor(list, 99, 1)?.id).toBe(1)
  })

  it('finds the next unread after the selection and wraps', () => {
    expect(nextUnread(list, null)?.id).toBe(2)
    expect(nextUnread(list, 2)?.id).toBe(4)
    expect(nextUnread(list, 4)?.id).toBe(2)
    expect(nextUnread([makeArticle(1)], 1)).toBeUndefined()
    expect(nextUnread([], null)).toBeUndefined()
  })
})
