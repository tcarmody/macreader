import { describe, it, expect, vi, beforeEach } from 'vitest'
import { render, screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import * as api from '@/api/client'
import { ToastProvider } from '@/components/ui/toast'
import { useAppStore } from '@/store/app-store'
import { ArticleList } from './ArticleList'
import { makeArticle } from '@/test/factories'
import type { StoryGroup } from '@/types'

vi.mock('@/api/client')

const articles = [
  makeArticle(1, { title: 'Lead headline', is_read: true }),
  makeArticle(2, { title: 'Unrelated piece' }),
  makeArticle(3, { title: 'Second source' }),
]
const member = (id: number) => ({ id, title: '', url: '', source: null, published_at: null, summary_short: null, word_count: null })
const story: StoryGroup = {
  id: 7, label: 'A generated label', representative: member(1), members: [member(1), member(3)],
  member_count: 2, period_start: '', period_end: '',
}

function renderList() {
  const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={queryClient}>
      <ToastProvider>
        <ArticleList />
      </ToastProvider>
    </QueryClientProvider>
  )
}

const titles = () => screen.getAllByRole('button', { current: true }).length

describe('ArticleList', () => {
  beforeEach(() => {
    useAppStore.setState({
      selectedFilter: 'all', selectedArticleId: null, sortBy: 'newest', groupBy: 'none',
      groupByStory: false, expandedStories: [], hideDuplicates: false, isSearching: false, searchQuery: '',
    })
    vi.mocked(api.getArticles).mockResolvedValue(articles)
    vi.mocked(api.getStoryGroups).mockResolvedValue([story])
    vi.mocked(api.markArticleRead).mockResolvedValue({ success: true } as never)
  })

  it('lists every article when Group by Story is off', async () => {
    renderList()
    expect(await screen.findByText('Lead headline')).toBeInTheDocument()
    expect(screen.getByText('Second source')).toBeInTheDocument()
    expect(screen.queryByLabelText('2 sources on this story')).not.toBeInTheDocument()
  })

  it('folds a story into its lead row, with the lead’s own headline, and opens it', async () => {
    useAppStore.setState({ groupByStory: true })
    renderList()
    expect(await screen.findByText('Lead headline')).toBeInTheDocument()
    expect(screen.queryByText('A generated label')).not.toBeInTheDocument()
    expect(screen.queryByText('Second source')).not.toBeInTheDocument()

    const disclosure = screen.getByLabelText('2 sources on this story')
    expect(disclosure).toHaveAttribute('aria-expanded', 'false')
    await userEvent.click(disclosure)
    expect(screen.getByText('Second source')).toBeInTheDocument()
    expect(disclosure).toHaveAttribute('aria-expanded', 'true')
  })

  it('Next Unread opens the next unread row and marks it read', async () => {
    renderList()
    await screen.findByText('Lead headline')
    await userEvent.click(screen.getByRole('button', { name: /Next Unread/ }))
    expect(useAppStore.getState().selectedArticleId).toBe(2)
    expect(api.markArticleRead).toHaveBeenCalledWith(2, true)
    expect(titles()).toBe(1)
    expect(within(screen.getByRole('button', { current: true })).getByText('Unrelated piece')).toBeInTheDocument()
  })

  it('shows a story image on every row that has one', async () => {
    const pictured = makeArticle(9, { title: 'Pictured', featured_image: 'https://cdn.example.com/lead.jpg' })
    vi.mocked(api.getArticles).mockResolvedValue([pictured, makeArticle(10, { title: 'Plain' })])

    renderList()
    await screen.findByText('Pictured')
    const images = document.querySelectorAll('img[src^="https://cdn.example.com/"]')
    expect(images).toHaveLength(1)
    expect(images[0].getAttribute('referrerpolicy')).toBe('no-referrer')
    expect(images[0].closest('button')).toHaveTextContent('Pictured')
  })

  it('opens with a briefing line: the day, then what is unread', async () => {
    vi.mocked(api.getFeeds).mockResolvedValue([
      { id: 1, url: 'https://a.example/feed', name: 'A', category: null, last_fetched: null, unread_count: 7, fetch_error: null, is_public: true },
      { id: 2, url: 'https://b.example/feed', name: 'B', category: null, last_fetched: null, unread_count: 0, fetch_error: null, is_public: true },
    ])
    vi.mocked(api.getArticles).mockResolvedValue([makeArticle(11, { title: 'Anything' })])

    renderList()
    expect(await screen.findByText(/7 unread from 1 source/)).toBeInTheDocument()
  })
})
