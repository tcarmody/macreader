import { useEffect } from 'react'
import {
  Bookmark,
  ExternalLink,
  Rss,
  Brain,
  Loader2,
  Inbox,
  Plus,
  Star,
  ChevronRight,
  ChevronDown,
  CircleChevronDown,
  ArrowUpDown,
  Link2,
  MessageSquare,
  Text,
} from 'lucide-react'
import { cn, formatDate, stripHtml, smartQuotes } from '@/lib/utils'
import { autoLinkText } from '@/lib/auto-link'
import { ScrollArea } from '@/components/ui/scroll-area'
import { Skeleton } from '@/components/ui/skeleton'
import { Button } from '@/components/ui/button'
import { EmptyState } from '@/components/ui/empty-state'
import { Favicon } from '@/components/ui/favicon'
import { StoryImage } from '@/components/ui/story-image'
import {
  DropdownMenu,
  DropdownMenuCheckboxItem,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuRadioGroup,
  DropdownMenuRadioItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { useToast } from '@/components/ui/toast'
import { useAppStore } from '@/store/app-store'
import { useMarkArticleRead, useMarkAllRead, useFeeds, useTopics, useAuthStatus } from '@/hooks/use-queries'
import { briefing } from '@/lib/briefing'
import { useArticleList } from '@/hooks/use-article-list'
import { nextUnread, type StoryThread } from '@/lib/article-list'
import type { Article, SortBy, GroupBy } from '@/types'

const SORT_OPTIONS: { value: SortBy; label: string }[] = [
  { value: 'newest', label: 'Newest First' },
  { value: 'oldest', label: 'Oldest First' },
  { value: 'unread_first', label: 'Unread First' },
  { value: 'title_asc', label: 'Title A–Z' },
  { value: 'title_desc', label: 'Title Z–A' },
]

const GROUP_OPTIONS: { value: GroupBy; label: string }[] = [
  { value: 'none', label: 'None' },
  { value: 'date', label: 'Date' },
  { value: 'feed', label: 'Feed' },
  { value: 'topic', label: 'Topic' },
]

interface ArticleListProps {
  onAddFeed?: () => void
}

export function ArticleList({ onAddFeed }: ArticleListProps = {}) {
  const {
    selectedFilter,
    selectedArticleId,
    setSelectedArticleId,
    searchQuery,
    isSearching,
    searchIncludeSummaries,
    toggleSearchIncludeSummaries,
    groupBy,
    setGroupBy,
    sortBy,
    setSortBy,
    hideDuplicates,
    toggleHideDuplicates,
    groupByStory,
    toggleGroupByStory,
    toggleStory,
    hasShownToast,
    markToastShown,
  } = useAppStore()
  const { showToast } = useToast()

  // The same sections and order the j, k and n keys walk.
  const {
    sections,
    articles,
    isGrouped,
    isLoading,
    isTopicClustering,
    canLoadMore,
    isLoadingMore,
    loadMore,
  } = useArticleList()

  // The briefing line: the day, what is unread, what it is mostly about.
  // Topics are admin-only, so readers get the line without them.
  const { data: feeds = [] } = useFeeds()
  const { data: authStatus } = useAuthStatus()
  const { data: topics } = useTopics(authStatus?.is_admin ?? false)
  const today = briefing(feeds, topics ?? [])

  // Show first-time toast when Group By Topic is used
  useEffect(() => {
    if (groupBy === 'topic' && !hasShownToast('first-group-by-topic')) {
      showToast('Grouping articles by topic. This works best with 10 or more articles.', 'info')
      markToastShown('first-group-by-topic')
    }
  }, [groupBy, hasShownToast, markToastShown, showToast])

  const markRead = useMarkArticleRead()
  const markAllRead = useMarkAllRead()

  const handleSelectArticle = (article: Article) => {
    setSelectedArticleId(article.id)
    if (!article.is_read) {
      markRead.mutate({ articleId: article.id, isRead: true })
    }
  }

  const upNext = nextUnread(articles, selectedArticleId)

  const getFilterTitle = () => {
    if (isSearching) return `Search: “${searchQuery}”`
    if (typeof selectedFilter === 'string') {
      return {
        all: 'All Articles',
        unread: 'Unread',
        today: 'Today',
        bookmarked: 'Bookmarked',
        featured: 'Featured',
        summarized: 'Summarized',
      }[selectedFilter]
    }
    if (selectedFilter.type === 'topic') return selectedFilter.label
    return 'Articles'
  }

  // Show special progress card for topic clustering
  if (isTopicClustering) {
    return (
      <div className="h-full w-full flex flex-col bg-background">
        <div className="px-3 py-2 border-b border-border">
          <h2 className="text-sm font-semibold">{getFilterTitle()}</h2>
        </div>
        <div className="flex-1 flex items-center justify-center p-8">
          <div className="text-center space-y-4">
            <div className="relative mx-auto w-16 h-16">
              <Brain className="w-16 h-16 text-primary/20" />
              <Loader2 className="w-8 h-8 text-primary absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 animate-spin" />
            </div>
            <div className="space-y-2">
              <p className="font-medium text-foreground">Grouping by Topic</p>
              <p className="text-sm text-muted-foreground">
                Sorting your articles into topics…
              </p>
            </div>
            <Button
              variant="ghost"
              size="sm"
              onClick={() => setGroupBy('none')}
              className="text-muted-foreground"
            >
              Cancel
            </Button>
          </div>
        </div>
      </div>
    )
  }

  if (isLoading) {
    return (
      <div className="h-full w-full flex flex-col bg-background">
        <div className="px-3 py-2 border-b border-border">
          <Skeleton className="h-6 w-32" />
        </div>
        <div className="flex-1 px-3">
          {Array.from({ length: 8 }).map((_, i) => (
            <div key={i} className="py-2 space-y-1.5 border-b border-border/60">
              <Skeleton className="h-4 w-full" />
              <Skeleton className="h-3 w-1/3" />
            </div>
          ))}
        </div>
      </div>
    )
  }

  const totalCount = articles.length

  return (
    <div className="h-full w-full flex flex-col bg-background">
      {/* Toolbar: the title, then the list's verbs */}
      <div className="px-3 py-2 border-b border-border">
        <div className="flex items-center gap-1">
          <div className="min-w-0 flex-1">
            <h2 className="text-sm font-semibold truncate">{getFilterTitle()}</h2>
            <p className="text-xs text-muted-foreground tabular-nums">
              {isSearching
                ? `${totalCount} ${totalCount === 1 ? 'result' : 'results'} in titles and content${searchIncludeSummaries ? ', and summaries' : ''}`
                : `${totalCount} ${totalCount === 1 ? 'article' : 'articles'}`}
            </p>
          </div>

          <Button
            variant="ghost"
            size="sm"
            className="h-7 px-2 shrink-0"
            onClick={() => upNext && handleSelectArticle(upNext)}
            disabled={!upNext}
            title="Next Unread (N)"
          >
            <CircleChevronDown className="h-4 w-4 mr-1" />
            Next Unread
          </Button>

          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button
                variant="ghost"
                size="icon"
                className="h-7 w-7 shrink-0"
                title="Group and Sort"
                aria-label="Group and Sort"
              >
                <ArrowUpDown className="h-4 w-4" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="w-52">
              {!isSearching && (
                <>
                  <DropdownMenuLabel>Group By</DropdownMenuLabel>
                  <DropdownMenuRadioGroup value={groupBy} onValueChange={(v) => setGroupBy(v as GroupBy)}>
                    {GROUP_OPTIONS.map((option) => (
                      <DropdownMenuRadioItem key={option.value} value={option.value}>
                        {option.label}
                      </DropdownMenuRadioItem>
                    ))}
                  </DropdownMenuRadioGroup>
                  <DropdownMenuSeparator />
                </>
              )}
              {/* Server-side groups come in the server's order */}
              {!isGrouped && !isSearching && (
                <>
                  <DropdownMenuLabel>Sort By</DropdownMenuLabel>
                  <DropdownMenuRadioGroup value={sortBy} onValueChange={(v) => setSortBy(v as SortBy)}>
                    {SORT_OPTIONS.map((option) => (
                      <DropdownMenuRadioItem key={option.value} value={option.value}>
                        {option.label}
                      </DropdownMenuRadioItem>
                    ))}
                  </DropdownMenuRadioGroup>
                  <DropdownMenuSeparator />
                </>
              )}
              <DropdownMenuCheckboxItem checked={groupByStory} onCheckedChange={toggleGroupByStory}>
                Group by Story
              </DropdownMenuCheckboxItem>
              {isSearching ? (
                <DropdownMenuCheckboxItem
                  checked={searchIncludeSummaries}
                  onCheckedChange={toggleSearchIncludeSummaries}
                >
                  Search Summaries
                </DropdownMenuCheckboxItem>
              ) : (
                <>
                  <DropdownMenuCheckboxItem checked={hideDuplicates} onCheckedChange={toggleHideDuplicates}>
                    Hide Duplicates
                  </DropdownMenuCheckboxItem>
                  <DropdownMenuSeparator />
                  <DropdownMenuItem
                    onClick={() => markAllRead.mutate()}
                    disabled={markAllRead.isPending}
                  >
                    Mark All as Read
                  </DropdownMenuItem>
                </>
              )}
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
      </div>

      {/* Briefing line */}
      {!isSearching && feeds.length > 0 && (
        <div className="px-3 py-2 border-b border-border">
          <p className="text-[15px] leading-5"><span className="headline">{today.day}</span></p>
          <p className="text-xs text-muted-foreground tabular-nums line-clamp-2">
            {[today.count, today.topics].filter(Boolean).join(' · ')}
          </p>
        </div>
      )}

      {/* Article List */}
      <ScrollArea className="flex-1">
        {totalCount === 0 ? (
          isSearching ? (
            <EmptyState
              icon={Inbox}
              title="No results found"
              description={`No articles matched "${searchQuery}"`}
              className="p-8"
            />
          ) : selectedFilter === 'all' && onAddFeed ? (
            <EmptyState
              icon={Rss}
              title="No feeds yet"
              description="Subscribe to RSS feeds or paste any URL to get started"
              action={
                <div className="flex flex-col gap-2 w-full">
                  <Button onClick={onAddFeed} size="sm" className="w-full">
                    <Plus className="h-4 w-4 mr-1" />
                    Add Your First Feed
                  </Button>
                </div>
              }
              className="p-8"
            />
          ) : selectedFilter === 'unread' ? (
            <EmptyState
              icon={Inbox}
              title="All caught up!"
              description="You've read everything. Check back later or browse your full archive."
              action={
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => useAppStore.getState().setSelectedFilter('all')}
                >
                  Browse All Articles
                </Button>
              }
              className="p-8"
            />
          ) : (
            <EmptyState
              icon={Inbox}
              title="No articles found"
              description="No articles match this filter"
              className="p-8"
            />
          )
        ) : (
          <div>
            {sections.map((section) => (
              <section key={section.key} aria-label={section.label}>
                <h3 className="px-3 py-1 text-xs font-semibold text-muted-foreground sticky top-0 z-10 bg-background border-b border-border/60 flex items-baseline gap-2">
                  {section.label}
                  <span className="font-normal tabular-nums">{section.rows.length}</span>
                </h3>
                {section.rows.map(({ article, thread }) => (
                  <ArticleListItem
                    key={article.id}
                    article={article}
                    thread={thread}
                    isSelected={selectedArticleId === article.id}
                    onSelect={() => handleSelectArticle(article)}
                    onToggleThread={thread ? () => toggleStory(thread.storyId) : undefined}
                    searchQuery={isSearching ? searchQuery : undefined}
                    showImage={!isSearching}
                  />
                ))}
              </section>
            ))}

            {canLoadMore && (
              <div className="py-4 text-center">
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => loadMore()}
                  disabled={isLoadingMore}
                >
                  {isLoadingMore ? 'Loading…' : 'Load More'}
                </Button>
              </div>
            )}
          </div>
        )}
      </ScrollArea>
    </div>
  )
}

interface ArticleListItemProps {
  article: Article
  isSelected: boolean
  onSelect: () => void
  thread?: StoryThread
  onToggleThread?: () => void
  searchQuery?: string
  /** Trail the row with the story's image. For the Featured list. */
  showImage?: boolean
}

function HighlightedText({ text, query, className }: { text: string; query: string; className?: string }) {
  if (!query || query.length < 2) return <span className={className}>{text}</span>

  const regex = new RegExp(`(${query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')})`, 'gi')
  const parts = text.split(regex)

  return (
    <span className={className}>
      {parts.map((part, i) =>
        regex.test(part) ? (
          <mark key={i} className="bg-yellow-200 dark:bg-yellow-800/60 text-inherit rounded-sm px-0.5">
            {part}
          </mark>
        ) : (
          part
        )
      )}
    </span>
  )
}

/**
 * One row, set as Mail and NetNewsWire set theirs: unread mark, the
 * publisher's favicon, then the title with the date at its trailing edge.
 * A row, never a card. A story's lead row carries a source count and a
 * disclosure chevron; its members sit indented beneath it.
 */
function ArticleListItem({ article, isSelected, onSelect, thread, onToggleThread, searchQuery, showImage }: ArticleListItemProps) {
  // Prefer first key point when summarized (most distilled), then brief, then raw snippet
  const preview = article.key_points?.[0]
    ? article.key_points[0]
    : article.brief
      ? article.brief
      : article.summary_short
        ? stripHtml(article.summary_short)
        : null

  const isLead = thread?.role === 'lead'
  const marks = [
    article.is_featured && { icon: Star, label: 'Featured' },
    article.is_bookmarked && { icon: Bookmark, label: 'Bookmarked' },
    article.summary_short && { icon: Text, label: 'Summary available' },
    article.related_link_count > 0 && { icon: Link2, label: 'Related articles available' },
    article.has_chat && { icon: MessageSquare, label: 'Has an Ask conversation' },
  ].filter((m): m is { icon: typeof Star; label: string } => !!m)

  return (
    <div
      className={cn(
        'flex items-stretch border-b border-border/60',
        isSelected ? 'bg-accent text-accent-foreground' : 'hover:bg-muted/60',
        thread?.role === 'member' && 'pl-6'
      )}
    >
      <button
        onClick={onSelect}
        aria-current={isSelected ? 'true' : undefined}
        className="flex-1 min-w-0 text-left flex items-start gap-1.5 pl-2 pr-3 py-1.5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
      >
        <span className="w-2.5 h-5 shrink-0 flex items-center justify-center" aria-hidden>
          {!article.is_read && <span className="h-[7px] w-[7px] rounded-full bg-primary" />}
        </span>
        <span className="w-4 h-5 shrink-0 flex items-center justify-center">
          <Favicon url={article.url} />
        </span>
        <span className="flex-1 min-w-0">
          <span className="flex items-baseline gap-2">
            <span className={cn(
              'flex-1 min-w-0 text-sm leading-5 line-clamp-2',
              article.is_read && 'text-muted-foreground'
            )}>
              <span className={cn('headline headline-row', article.is_read && 'headline-read')}>
                {searchQuery ? (
                  <HighlightedText text={article.title} query={searchQuery} />
                ) : article.title}
              </span>
            </span>
            <time
              dateTime={article.published_at}
              className="shrink-0 text-xs text-muted-foreground tabular-nums whitespace-nowrap"
            >
              {formatDate(article.published_at)}
            </time>
          </span>

          <span className="flex items-center gap-1.5 text-xs text-muted-foreground">
            <span className="truncate">{article.feed_name}</span>
            {!article.is_read && <span className="sr-only">, unread</span>}
            {marks.length > 0 && (
              <span className="ml-auto flex items-center gap-1 shrink-0">
                {marks.map(({ icon: Icon, label }) => (
                  <span key={label} title={label}>
                    <Icon className="h-3 w-3" aria-hidden />
                    <span className="sr-only">{label}</span>
                  </span>
                ))}
              </span>
            )}
          </span>

          {article.is_featured && article.featured_note && (
            <span className="block mt-0.5 pl-2 border-l-2 border-border text-xs italic text-muted-foreground line-clamp-2">
              {autoLinkText(smartQuotes(article.featured_note))}
            </span>
          )}

          {preview && (
            <span className="block text-xs text-muted-foreground line-clamp-2">
              {searchQuery ? (
                <HighlightedText text={smartQuotes(preview)} query={searchQuery} />
              ) : smartQuotes(preview)}
            </span>
          )}
        </span>
        {showImage && (
          <StoryImage
            src={article.featured_image}
            className="mt-0.5 h-12 w-16 shrink-0 rounded border border-border/60"
          />
        )}
      </button>

      {isLead && thread && (
        <button
          onClick={onToggleThread}
          aria-expanded={thread.expanded}
          aria-label={`${thread.count} sources on this story`}
          title={thread.expanded ? 'Hide the other sources' : 'Show the other sources'}
          className="shrink-0 flex items-center gap-0.5 px-2 text-xs text-muted-foreground tabular-nums hover:text-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        >
          {thread.count}
          {thread.expanded ? <ChevronDown className="h-3.5 w-3.5" /> : <ChevronRight className="h-3.5 w-3.5" />}
        </button>
      )}
    </div>
  )
}

// Empty state for no selection
export function ArticleListEmpty() {
  return (
    <div className="flex-1 flex items-center justify-center text-muted-foreground">
      <div className="text-center">
        <ExternalLink className="h-12 w-12 mx-auto mb-4 opacity-20" />
        <p>Select an article to read</p>
      </div>
    </div>
  )
}
