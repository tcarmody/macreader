import { describe, it, expect, vi, beforeEach } from 'vitest'
import { renderHook, waitFor, fireEvent, act } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import * as api from '@/api/client'
import { useAppStore } from '@/store/app-store'
import { useKeyboardShortcuts } from './use-keyboard-shortcuts'
import { makeArticle } from '@/test/factories'

vi.mock('@/api/client')

const newest = [makeArticle(3), makeArticle(2), makeArticle(1)]

function press(key: string) {
  act(() => {
    fireEvent.keyDown(document, { key, code: `Key${key.toUpperCase()}` })
    fireEvent.keyUp(document, { key, code: `Key${key.toUpperCase()}` })
  })
}

async function mount() {
  const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const wrapper = ({ children }: { children: ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  )
  renderHook(() => useKeyboardShortcuts(), { wrapper })
  // Let the list the shortcuts walk finish loading.
  await waitFor(() => expect(queryClient.isFetching()).toBe(0))
  await act(async () => {})
}

const selected = () => useAppStore.getState().selectedArticleId

describe('useKeyboardShortcuts: j and k follow the list as shown', () => {
  beforeEach(() => {
    useAppStore.setState({
      selectedFilter: 'all',
      selectedArticleId: null,
      sortBy: 'newest',
      groupBy: 'none',
      groupByStory: false,
      hideDuplicates: false,
      isSearching: false,
      searchQuery: '',
    } as never)
    vi.mocked(api.markArticleRead).mockResolvedValue({ success: true } as never)
    vi.mocked(api.getStoryGroups).mockResolvedValue([])
    vi.mocked(api.getArticles).mockImplementation(async (params = {}) =>
      params.sort_by === 'oldest' ? [...newest].reverse() : newest
    )
  })

  it('walks the list in its sort order', async () => {
    useAppStore.setState({ sortBy: 'oldest' })
    await mount()
    press('j')
    expect(selected()).toBe(1)
    press('j')
    expect(selected()).toBe(2)
    press('k')
    expect(selected()).toBe(1)
  })

  it('walks a grouped list in group order', async () => {
    useAppStore.setState({ groupBy: 'feed' })
    vi.mocked(api.getArticlesGrouped).mockResolvedValue({
      group_by: 'feed',
      groups: [
        { key: 'a', label: 'A', articles: [makeArticle(1)] },
        { key: 'b', label: 'B', articles: [makeArticle(3), makeArticle(2)] },
      ],
    })
    await mount()
    press('j')
    expect(selected()).toBe(1)
    press('j')
    expect(selected()).toBe(3)
    // The grouped cache must not break marking the article read.
    await waitFor(() => expect(api.markArticleRead).toHaveBeenCalledWith(3, true))
  })

  it('walks search results while searching', async () => {
    useAppStore.setState({ isSearching: true, searchQuery: 'chips' })
    vi.mocked(api.searchArticles).mockResolvedValue([makeArticle(9), makeArticle(8)])
    await mount()
    press('j')
    expect(selected()).toBe(9)
    press('j')
    expect(selected()).toBe(8)
  })
})
