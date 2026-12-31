import type { Article } from '@/types'

export function makeArticle(id: number, overrides: Partial<Article> = {}): Article {
  return {
    id,
    feed_id: 1,
    feed_name: 'Feed',
    url: `https://example.com/${id}`,
    title: `Article ${id}`,
    summary_short: null,
    brief: null,
    key_points: null,
    is_read: false,
    is_bookmarked: false,
    published_at: '2026-12-30T12:00:00Z',
    created_at: '2026-12-30T12:00:00Z',
    related_link_count: 0,
    has_chat: false,
    is_featured: false,
    featured_at: null,
    featured_note: null,
    ...overrides,
  }
}
