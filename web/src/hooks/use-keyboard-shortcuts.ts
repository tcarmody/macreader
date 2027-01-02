import { useHotkeys } from 'react-hotkeys-hook'
import { useAppStore } from '@/store/app-store'
import { useMarkArticleRead, useToggleBookmark, useRefreshFeeds, useAuthStatus } from '@/hooks/use-queries'
import { useArticleList } from '@/hooks/use-article-list'
import { neighbor, nextUnread } from '@/lib/article-list'
import type { Article } from '@/types'

interface UseKeyboardShortcutsOptions {
  onOpenSettings?: () => void
  onOpenAddFeed?: () => void
  onOpenFeedManager?: () => void
  onOpenHelp?: () => void
}

export function useKeyboardShortcuts(options: UseKeyboardShortcutsOptions = {}) {
  const {
    selectedArticleId,
    setSelectedArticleId,
    setIsSearching,
    setSearchQuery,
    toggleInspector,
  } = useAppStore()

  // The list as shown: its sort, grouping, search results and story threads.
  const { articles } = useArticleList()
  const markRead = useMarkArticleRead()
  const toggleBookmark = useToggleBookmark()
  const refreshFeeds = useRefreshFeeds()
  const { data: authStatus } = useAuthStatus()
  const isAdmin = authStatus?.is_admin ?? false

  const open = (article: Article | undefined) => {
    if (!article) return
    setSelectedArticleId(article.id)
    if (!article.is_read) {
      markRead.mutate({ articleId: article.id, isRead: true })
    }
  }

  // Navigation - j (next article)
  useHotkeys('j', () => open(neighbor(articles, selectedArticleId, 1)),
    { preventDefault: true }, [articles, selectedArticleId, setSelectedArticleId, markRead])

  // Navigation - k (previous article)
  useHotkeys('k', () => open(neighbor(articles, selectedArticleId, -1)),
    { preventDefault: true }, [articles, selectedArticleId, setSelectedArticleId, markRead])

  // Navigation - n (next unread, wrapping to the top)
  useHotkeys('n', () => open(nextUnread(articles, selectedArticleId)),
    { preventDefault: true }, [articles, selectedArticleId, setSelectedArticleId, markRead])

  // View - i (show or hide the inspector)
  useHotkeys('i', () => toggleInspector(), { preventDefault: true }, [toggleInspector])

  // Navigation - g (go to first article)
  useHotkeys('g', () => {
    if (articles.length > 0) {
      setSelectedArticleId(articles[0].id)
    }
  }, [articles, setSelectedArticleId])

  // Action - m (toggle read)
  useHotkeys('m', () => {
    if (selectedArticleId) {
      const article = articles.find((a) => a.id === selectedArticleId)
      if (article) {
        markRead.mutate({ articleId: article.id, isRead: !article.is_read })
      }
    }
  }, { preventDefault: true }, [selectedArticleId, articles, markRead])

  // Action - s (toggle bookmark/save)
  useHotkeys('s', () => {
    if (selectedArticleId) {
      toggleBookmark.mutate(selectedArticleId)
    }
  }, { preventDefault: true }, [selectedArticleId, toggleBookmark])

  // Action - o (open in browser)
  useHotkeys('o', () => {
    if (selectedArticleId) {
      const article = articles.find((a) => a.id === selectedArticleId)
      if (article) {
        window.open(article.url, '_blank', 'noopener,noreferrer')
      }
    }
  }, { preventDefault: true }, [selectedArticleId, articles])

  // Action - r (refresh feeds)
  // Admins only: the backend refuses a refresh from a reader.
  useHotkeys('r', () => {
    if (isAdmin) refreshFeeds.mutate()
  }, { preventDefault: true }, [refreshFeeds, isAdmin])

  // Search - / (focus search)
  useHotkeys('/', () => {
    setIsSearching(true)
    const searchInput = document.querySelector('input[placeholder*="Search"]') as HTMLInputElement
    if (searchInput) {
      searchInput.focus()
    }
  }, { preventDefault: true }, [setIsSearching])

  // Escape - clear search
  useHotkeys('escape', () => {
    setIsSearching(false)
    setSearchQuery('')
  }, [setIsSearching, setSearchQuery])

  // Mod+, (Cmd/Ctrl + comma) - open settings
  useHotkeys('mod+,', () => {
    options.onOpenSettings?.()
  }, { preventDefault: true }, [options.onOpenSettings])

  // Mod+n (Cmd/Ctrl + n) - new feed
  useHotkeys('mod+n', () => {
    options.onOpenAddFeed?.()
  }, { preventDefault: true }, [options.onOpenAddFeed])

  // Mod+Shift+f (Cmd/Ctrl + Shift + f) - manage feeds
  useHotkeys('mod+shift+f', () => {
    options.onOpenFeedManager?.()
  }, { preventDefault: true }, [options.onOpenFeedManager])

  // ? - open help
  useHotkeys('shift+/', () => {
    options.onOpenHelp?.()
  }, { preventDefault: true }, [options.onOpenHelp])
}
