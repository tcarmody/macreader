import { describe, it, expect, vi, beforeEach } from 'vitest'
import { renderHook, act } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import * as api from '@/api/client'
import { queryKeys, useMarkArticleRead } from './use-queries'
import type { Article, GroupedArticlesResponse } from '@/types'
import { makeArticle as article } from '@/test/factories'

vi.mock('@/api/client')

function setup() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  })
  const wrapper = ({ children }: { children: ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  )
  const { result } = renderHook(() => useMarkArticleRead(), { wrapper })
  return { queryClient, result }
}

describe('useMarkArticleRead', () => {
  beforeEach(() => {
    vi.mocked(api.markArticleRead).mockResolvedValue({ success: true } as never)
  })

  it('marks an article read while a grouped list is cached', async () => {
    const { queryClient, result } = setup()
    const grouped: GroupedArticlesResponse = {
      group_by: 'feed',
      groups: [{ key: '1', label: 'Feed', articles: [article(1), article(2)] }],
    }
    queryClient.setQueryData(queryKeys.articlesGrouped('feed'), grouped)

    await act(async () => {
      await result.current.mutateAsync({ articleId: 2, isRead: true })
    })

    expect(api.markArticleRead).toHaveBeenCalledWith(2, true)
    const after = queryClient.getQueryData<GroupedArticlesResponse>(queryKeys.articlesGrouped('feed'))
    expect(after?.groups[0].articles.map((a) => a.is_read)).toEqual([false, true])
  })

  it('updates the flat list and search results', async () => {
    const { queryClient, result } = setup()
    const flatKey = [...queryKeys.articles('unread', 'newest'), false]
    queryClient.setQueryData(flatKey, { pages: [[article(1), article(2)]], pageParams: [0] })
    queryClient.setQueryData(['search', 'chips', true], [article(2), article(3)])

    await act(async () => {
      await result.current.mutateAsync({ articleId: 2, isRead: true })
    })

    const flat = queryClient.getQueryData<{ pages: Article[][] }>(flatKey)
    expect(flat?.pages[0].map((a) => a.is_read)).toEqual([false, true])
    const search = queryClient.getQueryData<Article[]>(['search', 'chips', true])
    expect(search?.map((a) => a.is_read)).toEqual([true, false])
  })
})
