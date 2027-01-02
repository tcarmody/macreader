import { useState, useEffect, useRef, type ReactNode } from 'react'
import { removeRepeatedTitle } from '@/lib/article-content'
import { ArticleBody } from '@/components/ArticleBody'
import {
  BookMarked,
  ExternalLink,
  Text,
  Check,
  Circle,
  Share2,
  Loader2,
  Link2,
  Download,
  ClipboardPaste,
  X,
  Plus,
  Send,
  Star,
  PanelRight,
} from 'lucide-react'
import { cn, formatFullDate, getDomain, smartQuotes } from '@/lib/utils'
import { autoLinkText } from '@/lib/auto-link'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { ScrollArea } from '@/components/ui/scroll-area'
import { Skeleton } from '@/components/ui/skeleton'
import { Separator } from '@/components/ui/separator'
import { Tooltip } from '@/components/ui/tooltip'
import { SmartTooltip } from '@/components/ui/smart-tooltip'
import { useToast } from '@/components/ui/toast'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { useAppStore } from '@/store/app-store'
import {
  useArticle,
  useAuthStatus,
  useMarkArticleRead,
  useToggleBookmark,
  useFeatureArticle,
  useUnfeatureArticle,
  useFetchContent,
  useExtractFromHtml,
  useSummarizeArticle,
  useCapabilities,
  useFindRelatedLinks,
  usePromoteToComposer,
  useChatHistory,
} from '@/hooks/use-queries'
import { SourceTag } from '@/components/ui/source-tag'
import { ArticleChat } from './ArticleChat'
import { RelatedLinks } from './RelatedLinks'

type DetailTab = 'article' | 'ai' | 'related' | 'chat'
type InspectorTab = Exclude<DetailTab, 'article'>

const SECTION_LABELS: Record<DetailTab, string> = {
  article: 'Article',
  ai: 'Summary',
  related: 'Related',
  chat: 'Ask',
}

// The inspector needs room for itself and a readable article beside it.
const INSPECTOR_WIDTH = 300
const INSPECTOR_MIN_PANE_WIDTH = 640
// Below this the toolbar's verbs show as icons only.
const TOOLBAR_LABELS_MIN_WIDTH = 600

interface ArticleDetailProps {
  /** Offer the Summary / Related / Ask inspector beside the article. */
  inspector?: boolean
}

export function ArticleDetail({ inspector = false }: ArticleDetailProps = {}) {
  const { selectedArticleId, hasShownToast, markToastShown, markFeatureUsed, inspectorOpen, toggleInspector } = useAppStore()
  const { data: article, isLoading } = useArticle(selectedArticleId)
  const { data: authStatus } = useAuthStatus()
  const isAdmin = authStatus?.is_admin ?? false
  const can = useCapabilities()
  const markRead = useMarkArticleRead()
  const toggleBookmark = useToggleBookmark()
  const featureArticle = useFeatureArticle()
  const unfeatureArticle = useUnfeatureArticle()
  const fetchContent = useFetchContent()
  const extractFromHtml = useExtractFromHtml()
  const summarize = useSummarizeArticle()
  const findRelated = useFindRelatedLinks()
  const promoteToComposer = usePromoteToComposer()
  const { data: chatHistory } = useChatHistory(selectedArticleId)
  const { showToast } = useToast()
  const [showFeatureDialog, setShowFeatureDialog] = useState(false)
  const [featureNoteDraft, setFeatureNoteDraft] = useState('')

  const [activeTab, setActiveTab] = useState<DetailTab>('article')
  const [inspectorTab, setInspectorTab] = useState<InspectorTab>('ai')
  // The pane's own width decides whether the inspector fits: a narrow
  // window simply doesn't show it, and the section tabs come back.
  const [root, setRoot] = useState<HTMLDivElement | null>(null)
  const [paneWidth, setPaneWidth] = useState(0)
  useEffect(() => {
    if (!root || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(([entry]) => setPaneWidth(entry.contentRect.width))
    observer.observe(root)
    return () => observer.disconnect()
  }, [root])
  const inspectorFits = paneWidth >= INSPECTOR_MIN_PANE_WIDTH
  const inspectorVisible = inspector && inspectorOpen && inspectorFits
  // With the inspector open the main column always shows the article.
  const mainTab: DetailTab = inspectorVisible ? 'article' : activeTab
  // Track which article we've applied the default tab for, so we land on the
  // right tab once per article without overriding manual tab switches.
  const [defaultTabForId, setDefaultTabForId] = useState<number | null>(null)
  const [hasTriggeredRelated, setHasTriggeredRelated] = useState(false)
  const [autoSwitchAfterSummarize, setAutoSwitchAfterSummarize] = useState(false)
  const [autoSwitchAfterRelated, setAutoSwitchAfterRelated] = useState(false)
  const [showPasteDialog, setShowPasteDialog] = useState(false)
  const [pastedHtml, setPastedHtml] = useState('')
  const [showSummaryChip, setShowSummaryChip] = useState(false)
  const scrollAreaRef = useRef<HTMLDivElement>(null)

  // Show first-time toast when summarization starts
  useEffect(() => {
    if (summarize.isPending && !hasShownToast('first-summarize')) {
      showToast('Summarizing. This may take a few seconds.', 'info')
      markToastShown('first-summarize')
      markFeatureUsed('hasUsedSummarize')
    }
  }, [summarize.isPending, hasShownToast, markToastShown, showToast, markFeatureUsed])

  // Show first-time toast when finding related links starts
  useEffect(() => {
    if (findRelated.isPending && !hasShownToast('first-related')) {
      showToast('Finding related articles…', 'info')
      markToastShown('first-related')
      markFeatureUsed('hasUsedRelated')
    }
  }, [findRelated.isPending, hasShownToast, markToastShown, showToast, markFeatureUsed])

  // Auto-switch to AI tab when summary arrives after user triggered it
  useEffect(() => {
    const hasSummary = article?.summary_full || article?.summary_short
    if (hasSummary && autoSwitchAfterSummarize && !summarize.isPending) {
      if (inspectorVisible) setInspectorTab('ai')
      else setActiveTab('ai')
      setAutoSwitchAfterSummarize(false)
    }
  }, [article?.summary_full, article?.summary_short, autoSwitchAfterSummarize, summarize.isPending, inspectorVisible])

  // Auto-switch to Related tab when related links arrive after user triggered it
  useEffect(() => {
    if (article?.related_links?.length && autoSwitchAfterRelated && !findRelated.isPending) {
      if (inspectorVisible) setInspectorTab('related')
      else setActiveTab('related')
      setAutoSwitchAfterRelated(false)
    }
  }, [article?.related_links, autoSwitchAfterRelated, findRelated.isPending, inspectorVisible])

  // Reset transient state when article changes (tab default handled below)
  useEffect(() => {
    setHasTriggeredRelated(false)
    setAutoSwitchAfterSummarize(false)
    setAutoSwitchAfterRelated(false)
    setShowSummaryChip(false)
  }, [selectedArticleId])

  // Hide chip when switching away from article tab
  useEffect(() => {
    if (mainTab !== 'article' || inspectorVisible) setShowSummaryChip(false)
  }, [mainTab, inspectorVisible])

  // Attach scroll listener to the radix scroll area viewport
  useEffect(() => {
    const container = scrollAreaRef.current
    if (!container) return
    const viewport = container.querySelector('[data-radix-scroll-area-viewport]') as HTMLElement | null
    if (!viewport) return

    const handleScroll = () => {
      if (mainTab !== 'article' || inspectorVisible) return
      const { scrollTop, scrollHeight, clientHeight } = viewport
      const scrollable = scrollHeight - clientHeight
      if (scrollable <= 0) return
      const pct = scrollTop / scrollable
      setShowSummaryChip(pct >= 0.3)
    }

    viewport.addEventListener('scroll', handleScroll, { passive: true })
    return () => viewport.removeEventListener('scroll', handleScroll)
  }, [mainTab, inspectorVisible, selectedArticleId])

  // Every article opens on the article itself; when it has a summary, the
  // "At a glance" panel leads it. Applied once per article, so manual tab
  // switches afterward stick.
  if (article && article.id !== defaultTabForId) {
    setDefaultTabForId(article.id)
    setActiveTab('article')
  }

  if (!selectedArticleId) {
    return (
      <div className="h-full w-full flex items-center justify-center text-muted-foreground bg-muted/30">
        <div className="text-center">
          <ExternalLink className="h-16 w-16 mx-auto mb-4 opacity-20" />
          <p className="text-lg">Select an article to read</p>
          <p className="text-sm mt-1">Or use keyboard shortcuts: j/k to navigate</p>
        </div>
      </div>
    )
  }

  if (isLoading || !article) {
    return (
      <div className="h-full w-full p-8 space-y-4">
        <Skeleton className="h-8 w-3/4" />
        <Skeleton className="h-4 w-1/2" />
        <Skeleton className="h-32 w-full" />
        <Skeleton className="h-64 w-full" />
      </div>
    )
  }

  const hasSummary = article.summary_full || article.summary_short
  const hasContent = article.content && article.content.length > 100
  const relatedCount = article.related_links?.length ?? 0

  const handleToggleRead = () => {
    markRead.mutate({ articleId: article.id, isRead: !article.is_read })
  }

  const handleToggleBookmark = () => {
    toggleBookmark.mutate(article.id)
  }

  const handleOpenFeatureDialog = () => {
    setFeatureNoteDraft(article.featured_note ?? '')
    setShowFeatureDialog(true)
  }

  const handleSaveFeature = () => {
    featureArticle.mutate(
      { articleId: article.id, note: featureNoteDraft.trim() || null },
      {
        onSuccess: () => {
          setShowFeatureDialog(false)
          showToast(
            article.is_featured ? 'Featured note updated' : 'Featured for everyone',
            'success'
          )
        },
        onError: (error) => {
          showToast(`Couldn't feature: ${error.message}`, 'warning')
        },
      }
    )
  }

  const handleUnfeature = () => {
    unfeatureArticle.mutate(article.id, {
      onSuccess: () => {
        setShowFeatureDialog(false)
        showToast('Removed from Featured', 'success')
      },
      onError: (error) => {
        showToast(`Couldn't unfeature: ${error.message}`, 'warning')
      },
    })
  }

  const handleFetchContent = () => {
    fetchContent.mutate(article.id)
  }

  const handleExtractFromHtml = () => {
    if (!pastedHtml.trim()) return
    extractFromHtml.mutate(
      { articleId: article.id, html: pastedHtml, url: article.url },
      {
        onSuccess: () => {
          setShowPasteDialog(false)
          setPastedHtml('')
          showToast('Content extracted successfully', 'success')
        },
        onError: (error) => {
          showToast(`Failed to extract content: ${error.message}`, 'warning')
        },
      }
    )
  }

  const handleSummarize = () => {
    setAutoSwitchAfterSummarize(true)
    summarize.mutate(article.id)
  }

  // The Summarize verb: make a summary, or show the one there is.
  const handleSummarizeVerb = () => {
    if (!hasSummary) handleSummarize()
    else if (inspectorVisible) setInspectorTab('ai')
    else setActiveTab('ai')
  }

  const handleFindRelated = () => {
    setHasTriggeredRelated(true)
    setAutoSwitchAfterRelated(true)
    findRelated.mutate(article.id)
  }

  const handlePromoteToComposer = () => {
    promoteToComposer.mutate(article.id, {
      onSuccess: (res) => {
        showToast(
          res.already_existed
            ? 'Already in Composer'
            : 'Sent to Composer',
          'success'
        )
      },
      onError: (error) => {
        showToast(`Send to Composer failed: ${error.message}`, 'warning')
      },
    })
  }

  const handleShare = async () => {
    if (navigator.share) {
      await navigator.share({
        title: article.title,
        url: article.url,
      })
    } else {
      await navigator.clipboard.writeText(article.url)
    }
  }

  const handleOpenExternal = () => {
    window.open(article.url, '_blank', 'noopener,noreferrer')
  }

  const handleTabClick = (id: DetailTab) => {
    if (id === 'ai' && !hasSummary && !summarize.isPending && can.summarize) {
      handleSummarize()
    } else if (id === 'related' && relatedCount === 0 && !findRelated.isPending && !hasTriggeredRelated && can.related) {
      handleFindRelated()
    }
    setActiveTab(id)
  }

  // A generated section shows when there is something in it to read, or when
  // this account may make it. A reader without the capability never sees an
  // empty section with a button the backend would refuse.
  const sectionVisible: Record<InspectorTab, boolean> = {
    ai: !!hasSummary || can.summarize,
    related: relatedCount > 0 || can.related,
    chat: can.ask || !!chatHistory?.has_chat,
  }
  const visibleSections = (['ai', 'related', 'chat'] as const).filter((id) => sectionVisible[id])

  const allTabs: {
    id: DetailTab
    label: string
    dot?: boolean
    count?: number
    pending?: boolean
    disabled?: boolean
  }[] = [
    { id: 'article', label: SECTION_LABELS.article },
    {
      id: 'ai',
      label: SECTION_LABELS.ai,
      dot: !!hasSummary,
      pending: summarize.isPending,
    },
    {
      id: 'related',
      label: SECTION_LABELS.related,
      dot: relatedCount > 0,
      count: relatedCount > 0 ? relatedCount : undefined,
      pending: findRelated.isPending,
    },
    {
      id: 'chat',
      label: SECTION_LABELS.chat,
      dot: !!chatHistory?.has_chat,
      disabled: !hasSummary,
    },
  ]
  const tabs = allTabs.filter((tab) => tab.id === 'article' || sectionVisible[tab.id])

  const articleHeader = (
    <header className="max-w-3xl mx-auto px-8 pt-6 pb-4">
      <h1 className="mb-3 text-3xl leading-tight"><span className="headline">{article.title}</span>
      </h1>

      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-muted-foreground">
        <SourceTag name={article.feed_name} />
        {article.author && <span>by {article.author}</span>}
        <span>·</span>
        <time>{formatFullDate(article.published_at)}</time>
      </div>

      {article.source_url && article.source_url !== article.url && (
        <div className="mt-2">
          <a
            href={article.source_url}
            target="_blank"
            rel="noopener noreferrer"
            className="text-sm text-primary hover:underline inline-flex items-center gap-1"
          >
            Original source: {getDomain(article.source_url)}
            <ExternalLink className="h-3 w-3" />
          </a>
        </div>
      )}

      {article.is_featured && article.featured_note && (
        <div className="mt-4 px-4 py-3 border-l-2 border-purple-400/60 dark:border-purple-400/50 bg-purple-50/60 dark:bg-purple-950/20 rounded-r">
          <div className="flex items-center gap-1.5 text-xs uppercase tracking-wide font-semibold text-purple-600 dark:text-purple-400 mb-1.5">
            <Star className="h-3.5 w-3.5 text-purple-500/80 dark:text-purple-400/80" />
            Featured
          </div>
          <p className="text-sm text-foreground leading-relaxed">
            {autoLinkText(smartQuotes(article.featured_note))}
          </p>
        </div>
      )}
    </header>
  )

  // In a narrow pane the verbs keep their icons and drop their words.
  const compact = paneWidth < TOOLBAR_LABELS_MIN_WIDTH
  const iconClass = cn('h-4 w-4', !compact && 'mr-1')
  const verbLabel = (text: string) => (compact ? <span className="sr-only">{text}</span> : text)

  const articleToolbar = (
    <div className={cn("flex items-center px-4 py-2 border-b border-border shrink-0", compact ? "gap-0.5" : "gap-2")}>
      <Button
        variant="ghost"
        size="sm"
        onClick={handleToggleRead}
        className={cn(article.is_read && "text-muted-foreground")}
      >
        {article.is_read ? (
          <>
            <Check className={iconClass} />
            {verbLabel('Read')}
          </>
        ) : (
          <>
            <Circle className={iconClass} />
            {verbLabel('Unread')}
          </>
        )}
      </Button>

      <SmartTooltip
        hintId="bookmark-tip"
        title="Save for later"
        body="Bookmarked articles appear under the Saved filter and in your Library."
        side="bottom"
      >
        <Button
          variant="ghost"
          size="sm"
          onClick={handleToggleBookmark}
          className={cn(article.is_bookmarked && "text-amber-500")}
        >
          <BookMarked className={cn(iconClass, article.is_bookmarked && "fill-amber-500")} />
          {verbLabel(article.is_bookmarked ? 'Saved' : 'Save')}
        </Button>
      </SmartTooltip>

      {isAdmin && (
        <Tooltip
          side="bottom"
          content={
            article.is_featured
              ? 'Edit the editorial note or unfeature'
              : 'Feature this story for everyone'
          }
        >
          <Button
            variant="ghost"
            size="sm"
            onClick={handleOpenFeatureDialog}
            className={cn(article.is_featured && "text-amber-500")}
          >
            <Star className={cn(iconClass, article.is_featured && "fill-amber-400")} />
            {verbLabel(article.is_featured ? 'Featured' : 'Feature…')}
          </Button>
        </Tooltip>
      )}

      <Separator orientation="vertical" className="h-6 mx-1" />

      {sectionVisible.ai && (
        <Button
          variant="ghost"
          size="sm"
          onClick={handleSummarizeVerb}
          disabled={summarize.isPending}
          title={hasSummary ? 'Show the summary' : 'Summarize this article'}
        >
          {summarize.isPending ? (
            <Loader2 className={cn(iconClass, "animate-spin")} />
          ) : (
            <Text className={iconClass} />
          )}
          {verbLabel(summarize.isPending ? 'Summarizing…' : hasSummary ? 'Summary' : 'Summarize')}
        </Button>
      )}

      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Tooltip side="bottom" content={hasContent ? 'Refetch full content' : 'Fetch full content'}>
            <Button
              variant="ghost"
              size="icon"
              className="h-7 w-7 text-muted-foreground hover:text-foreground"
              disabled={fetchContent.isPending || extractFromHtml.isPending}
            >
              {fetchContent.isPending || extractFromHtml.isPending ? (
                <Loader2 className="h-4 w-4 animate-spin" />
              ) : (
                <Download className="h-4 w-4" />
              )}
            </Button>
          </Tooltip>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="start">
          <DropdownMenuItem onClick={handleFetchContent}>
            <Download className="h-4 w-4 mr-2" />
            Fetch Content
          </DropdownMenuItem>
          {isAdmin && (
            <DropdownMenuItem onClick={() => setShowPasteDialog(true)}>
              <ClipboardPaste className="h-4 w-4 mr-2" />
              Paste from Browser
            </DropdownMenuItem>
          )}
        </DropdownMenuContent>
      </DropdownMenu>

      <div className="ml-auto flex items-center gap-0.5">
        <Tooltip
          side="bottom"
          content={
            article.promoted_to_composer
              ? 'Already in Composer'
              : 'Send to Composer'
          }
        >
          <Button
            variant="ghost"
            size="icon"
            className="h-7 w-7 text-muted-foreground hover:text-foreground"
            onClick={handlePromoteToComposer}
            disabled={
              promoteToComposer.isPending ||
              !!article.promoted_to_composer
            }
          >
            {promoteToComposer.isPending ? (
              <Loader2 className="h-4 w-4 animate-spin" />
            ) : article.promoted_to_composer ? (
              <Check className="h-4 w-4 text-green-600" />
            ) : (
              <Send className="h-4 w-4" />
            )}
          </Button>
        </Tooltip>
        <Tooltip side="bottom" content="Share">
          <Button variant="ghost" size="icon" className="h-7 w-7 text-muted-foreground hover:text-foreground" onClick={handleShare}>
            <Share2 className="h-4 w-4" />
          </Button>
        </Tooltip>
        <Tooltip side="bottom" content="Open in browser">
          <Button variant="ghost" size="icon" className="h-7 w-7 text-muted-foreground hover:text-foreground" onClick={handleOpenExternal}>
            <ExternalLink className="h-4 w-4" />
          </Button>
        </Tooltip>
        {inspector && (
          <Tooltip
            side="left"
            content={
              !inspectorFits
                ? 'Widen this pane to show the inspector'
                : inspectorOpen ? 'Hide Inspector (I)' : 'Show Inspector (I)'
            }
          >
            <Button
              variant={inspectorVisible ? 'secondary' : 'ghost'}
              size="icon"
              className="h-7 w-7 text-muted-foreground hover:text-foreground"
              onClick={toggleInspector}
              disabled={!inspectorFits}
              aria-pressed={inspectorVisible}
              aria-label="Inspector"
            >
              <PanelRight className="h-4 w-4" />
            </Button>
          </Tooltip>
        )}
      </div>
    </div>
  )

  // The three generated sections. They show in the main column's tabs, or
  // in the inspector beside the article, never both at once.
  const sectionClass = inspectorVisible ? 'p-4' : 'max-w-3xl mx-auto p-8'

  // The first key points, for the "At a glance" panel that opens the article.
  const glancePoints = (article.key_points ?? []).slice(0, 3)

  const summarySection = (
    <div className={sectionClass}>
      {hasSummary ? (
        <div className="space-y-6">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2">
              <h2 className="text-lg font-semibold">Summary</h2>
              <Badge variant="outline" className="text-xs font-normal text-muted-foreground">
                Generated
              </Badge>
              {article.model_used && (
                <Badge variant="outline" className="text-xs">
                  {article.model_used}
                </Badge>
              )}
            </div>
            <Button
              variant="ghost"
              size="sm"
              onClick={() => {
                const text = [
                  article.summary_full,
                  article.key_points?.length
                    ? '\nKey Points:\n' + article.key_points.map(p => `• ${p}`).join('\n')
                    : '',
                  `\n${getDomain(article.url)}\n${article.url}`,
                ].filter(Boolean).join('\n')
                navigator.clipboard.writeText(text)
                showToast('Summary copied', 'success')
              }}
            >
              Copy
            </Button>
          </div>

          {article.summary_full && (
            <p className="text-base leading-relaxed">
              {smartQuotes(article.summary_full)}
            </p>
          )}

          {article.key_points && article.key_points.length > 0 && (
            <div>
              <h3 className="text-sm font-semibold mb-3">Key Points</h3>
              <ul className="space-y-2">
                {article.key_points.map((point, i) => (
                  <li key={i} className="flex gap-2 text-sm">
                    <span className="text-muted-foreground shrink-0 mt-0.5">•</span>
                    {smartQuotes(point)}
                  </li>
                ))}
              </ul>
            </div>
          )}

          <div className="pt-4 border-t border-border">
            <a
              href={article.url}
              target="_blank"
              rel="noopener noreferrer"
              className="text-xs text-muted-foreground hover:text-foreground inline-flex items-center gap-1"
            >
              Source: {getDomain(article.url)}
              <ExternalLink className="h-3 w-3" />
            </a>
          </div>
        </div>
      ) : (
        <div className="text-center py-16 text-muted-foreground">
          {summarize.isPending ? (
            <div className="flex flex-col items-center gap-3">
              <Loader2 className="h-10 w-10 animate-spin text-muted-foreground" />
              <p className="font-medium">Summarizing…</p>
              <p className="text-sm">This may take a few seconds</p>
            </div>
          ) : (
            <div className="flex flex-col items-center gap-4">
              <Text className="h-12 w-12 opacity-20" />
              <div>
                <p className="text-lg font-medium mb-1">No summary yet</p>
                <p className="text-sm">Summarize this article to see its key points.</p>
              </div>
              {article.summary_error && (
                <p role="alert" className="max-w-md text-sm text-destructive">
                  Last attempt failed: {article.summary_error}
                </p>
              )}
              <SmartTooltip
                hintId="summarize-tip"
                title="Summarize"
                body="Generates key points, a one-sentence brief, and a full summary using Claude or GPT."
                side="top"
              >
                <Button onClick={handleSummarize} disabled={!!article.summary_full}>
                  <Text className="h-4 w-4 mr-2" />
                  Summarize
                </Button>
              </SmartTooltip>
            </div>
          )}
        </div>
      )}
    </div>
  )

  const relatedSection = (
    <div className={sectionClass}>
      {hasTriggeredRelated || relatedCount > 0 || findRelated.isPending ? (
        <RelatedLinks
          relatedLinks={article.related_links}
          isLoading={findRelated.isPending}
          error={article.related_links_error || findRelated.error?.message || null}
          hasTriggered={hasTriggeredRelated}
        />
      ) : (
        <div className="text-center py-16 text-muted-foreground">
          <Link2 className="h-12 w-12 mx-auto mb-4 opacity-20" />
          <p className="text-lg font-medium mb-2">Find related articles</p>
          <p className="text-sm mb-6">
            Other coverage and background on the same subject.
          </p>
          <Button onClick={handleFindRelated}>
            <Link2 className="h-4 w-4 mr-2" />
            Find Related Articles
          </Button>
        </div>
      )}
    </div>
  )

  const askSection = hasSummary ? (
    <div className={sectionClass}>
      <ArticleChat
        articleId={article.id}
        isExpanded={true}
        readOnly={!can.ask}
      />
    </div>
  ) : (
    <div className={cn(sectionClass, 'text-center text-sm text-muted-foreground')}>
      Summarize this article first, then ask questions about it.
    </div>
  )

  const sections: Record<InspectorTab, ReactNode> = {
    ai: summarySection,
    related: relatedSection,
    chat: askSection,
  }

  return (
    <div ref={setRoot} className="h-full w-full flex flex-col bg-background">
      {/* The reader's verbs, above the article and the inspector */}
      {articleToolbar}

    <div className="flex-1 min-h-0 flex">
    <div className="flex-1 min-w-0 flex flex-col">
      {/* Always-visible article header */}
      {articleHeader}

      {/* Section tabs; the inspector takes their place when it is open */}
      {inspectorVisible ? (
        <div className="border-b border-border shrink-0" />
      ) : (
      <div className="flex items-stretch border-b border-border bg-background shrink-0">
        {tabs.map(({ id, label, dot, count, pending, disabled }) => (
          <button
            key={id}
            onClick={() => !disabled && handleTabClick(id)}
            disabled={disabled}
            className={cn(
              'flex items-center gap-1.5 px-4 py-2.5 text-sm font-medium transition-colors',
              'border-b-2 -mb-px relative',
              activeTab === id
                ? 'border-primary text-foreground'
                : 'border-transparent text-muted-foreground hover:text-foreground hover:border-border',
              disabled && 'opacity-40 cursor-not-allowed pointer-events-none'
            )}
          >
            {pending ? (
              <Loader2 className="h-2 w-2 animate-spin text-muted-foreground" />
            ) : dot ? (
              <span className="h-1.5 w-1.5 rounded-full bg-foreground/40 shrink-0" />
            ) : (id === 'ai' || id === 'related') ? (
              <Plus className="h-2.5 w-2.5 shrink-0 opacity-40" />
            ) : null}
            {label}
            {count != null && (
              <span className="text-xs text-muted-foreground">({count})</span>
            )}
          </button>
        ))}
      </div>
      )}

      {/* Tab Content */}
      <div className="flex-1 relative overflow-hidden" ref={scrollAreaRef}>
      <ScrollArea className="h-full">
        {/* Article Tab */}
        {mainTab === 'article' && (
          <>
            <article className="max-w-3xl mx-auto px-8 pt-6 pb-8">
            {hasContent && (article.summary_short || glancePoints.length > 0) && (
              <section
                aria-labelledby="at-a-glance"
                className="mb-6 rounded-md border-l-[3px] border-primary bg-muted/50 px-4 py-3"
              >
                <div className="mb-1.5 flex items-center gap-2">
                  <h2 id="at-a-glance" className="text-xs font-semibold uppercase tracking-wider">
                    At a glance
                  </h2>
                  <span className="text-xs text-muted-foreground">Generated</span>
                </div>
                {article.summary_short && (
                  <p className="text-[15px] font-medium leading-6">{smartQuotes(article.summary_short)}</p>
                )}
                {glancePoints.length > 0 && (
                  <ul className="mt-2 list-disc space-y-1 pl-5 text-sm leading-5 marker:text-muted-foreground">
                    {glancePoints.map((point) => (
                      <li key={point}>{smartQuotes(point)}</li>
                    ))}
                  </ul>
                )}
                {!inspectorVisible && (article.summary_full || (article.key_points?.length ?? 0) > glancePoints.length) && (
                  <button
                    onClick={() => setActiveTab('ai')}
                    className="mt-2 text-sm text-primary hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring rounded"
                  >
                    Full summary
                  </button>
                )}
              </section>
            )}
            {hasContent ? (
              <ArticleBody
                className="article-content prose prose-slate dark:prose-invert max-w-none"
                html={removeRepeatedTitle(article.content || '', article.title)}
              />
            ) : (
              <div className="text-center py-12 text-muted-foreground">
                <p>Content not available</p>
                <div className="mt-4 flex flex-col items-center gap-2">
                  <Button
                    variant="outline"
                    onClick={handleFetchContent}
                    disabled={fetchContent.isPending}
                  >
                    {fetchContent.isPending ? (
                      <>
                        <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                        Fetching...
                      </>
                    ) : (
                      <>
                        <Download className="h-4 w-4 mr-2" />
                        Fetch Full Article
                      </>
                    )}
                  </Button>
                  {isAdmin && (
                    <Button
                      variant="ghost"
                      size="sm"
                      onClick={() => setShowPasteDialog(true)}
                    >
                      <ClipboardPaste className="h-4 w-4 mr-2" />
                      Paste from Browser
                    </Button>
                  )}
                </div>
                <p className="mt-4 text-sm">
                  Or{' '}
                  <a
                    href={article.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="text-primary hover:underline"
                  >
                    read on {getDomain(article.url)}
                  </a>
                </p>
              </div>
            )}

            <footer className="mt-12 pt-8 border-t border-border">
              <div className="flex items-center justify-between text-sm text-muted-foreground">
                <a
                  href={article.url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="hover:text-foreground inline-flex items-center gap-1"
                >
                  View original on {getDomain(article.url)}
                  <ExternalLink className="h-3 w-3" />
                </a>
              </div>
            </footer>
          </article>
          </>
        )}

        {mainTab === 'ai' && hasContent && (
          <button
            onClick={() => setActiveTab('article')}
            className="mb-3 text-sm text-primary hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring rounded"
          >
            Back to article
          </button>
        )}
        {mainTab !== 'article' && sections[mainTab]}
      </ScrollArea>

      {/* Floating "Jump to AI Summary" chip */}
      {hasSummary && mainTab === 'article' && !inspectorVisible && showSummaryChip && (
        <div className="absolute bottom-6 right-6 z-10 pointer-events-none">
          <button
            className="pointer-events-auto flex items-center gap-2 px-4 py-2 rounded-full bg-foreground text-background text-sm font-medium shadow-lg hover:opacity-90 active:scale-95 transition-all animate-in slide-in-from-bottom-2 duration-200"
            onClick={() => setActiveTab('ai')}
          >
            <Text className="h-3.5 w-3.5" />
            Summary
          </button>
        </div>
      )}
      </div>
    </div>

      {/* Inspector: Summary, Related and Ask beside the article */}
      {inspectorVisible && (
        <aside
          aria-label="Inspector"
          className="shrink-0 border-l border-border flex flex-col bg-background"
          style={{ width: INSPECTOR_WIDTH }}
        >
          <div role="tablist" aria-label="Inspector section" className="m-2 flex gap-0.5 p-0.5 rounded-md border border-input bg-muted/30 shrink-0">
            {visibleSections.map((id) => (
              <button
                key={id}
                role="tab"
                aria-selected={inspectorTab === id}
                onClick={() => setInspectorTab(id)}
                className={cn(
                  'flex-1 px-2 py-1 text-xs rounded transition-colors',
                  inspectorTab === id
                    ? 'bg-background text-foreground shadow-sm'
                    : 'text-muted-foreground hover:text-foreground'
                )}
              >
                {SECTION_LABELS[id]}
                {id === 'related' && relatedCount > 0 && ` (${relatedCount})`}
              </button>
            ))}
          </div>
          <ScrollArea className="flex-1 border-t border-border">
            {sectionVisible[inspectorTab]
              ? sections[inspectorTab]
              : visibleSections.length > 0
                ? sections[visibleSections[0]]
                : (
                  <p className="p-6 text-center text-sm text-muted-foreground">
                    Nothing here for this story yet.
                  </p>
                )}
          </ScrollArea>
        </aside>
      )}
    </div>

      {/* Paste HTML Dialog */}
      {showPasteDialog && (
        <div className="fixed inset-0 z-50 flex items-center justify-center">
          <div
            className="absolute inset-0 bg-black/50"
            onClick={() => {
              setShowPasteDialog(false)
              setPastedHtml('')
            }}
          />
          <div className="relative bg-background border border-border rounded-lg shadow-lg w-full max-w-2xl mx-4 max-h-[80vh] flex flex-col">
            <div className="flex items-center justify-between p-4 border-b border-border">
              <div>
                <h2 className="text-lg font-semibold">Paste from Browser</h2>
                <p className="text-sm text-muted-foreground mt-1">
                  Select the article content in your browser, copy it (Ctrl/Cmd+C), then click below and paste (Ctrl/Cmd+V).
                </p>
              </div>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => {
                  setShowPasteDialog(false)
                  setPastedHtml('')
                }}
              >
                <X className="h-4 w-4" />
              </Button>
            </div>
            <div className="flex-1 p-4 overflow-hidden">
              <div
                className={cn(
                  "w-full h-64 p-3 text-sm border border-input rounded-md bg-background overflow-auto focus:outline-none focus:ring-2 focus:ring-ring cursor-text",
                  !pastedHtml && "flex items-center justify-center"
                )}
                tabIndex={0}
                onPaste={(e) => {
                  e.preventDefault()
                  const html = e.clipboardData.getData('text/html')
                  const text = e.clipboardData.getData('text/plain')
                  if (html) {
                    setPastedHtml(html)
                  } else if (text) {
                    setPastedHtml(`<div>${text.split('\n').map(line => `<p>${line}</p>`).join('')}</div>`)
                  }
                }}
              >
                {pastedHtml ? (
                  <div className="space-y-2">
                    <div className="flex items-center gap-2 text-xs text-muted-foreground pb-2 border-b border-border">
                      <Check className="h-3 w-3 text-green-500" />
                      <span>Content captured ({Math.round(pastedHtml.length / 1024)}KB)</span>
                      <Button
                        variant="ghost"
                        size="sm"
                        className="h-6 px-2 ml-auto text-xs"
                        onClick={() => setPastedHtml('')}
                      >
                        Clear
                      </Button>
                    </div>
                    <div
                      className="prose prose-sm dark:prose-invert max-w-none max-h-48 overflow-auto"
                      dangerouslySetInnerHTML={{ __html: pastedHtml }}
                    />
                  </div>
                ) : (
                  <div className="text-muted-foreground text-center">
                    <ClipboardPaste className="h-8 w-8 mx-auto mb-2 opacity-50" />
                    <p>Click here and paste (Ctrl/Cmd+V)</p>
                    <p className="text-xs mt-1 opacity-70">The HTML formatting will be preserved</p>
                  </div>
                )}
              </div>
            </div>
            <div className="flex items-center justify-end gap-2 p-4 border-t border-border">
              <Button
                variant="outline"
                onClick={() => {
                  setShowPasteDialog(false)
                  setPastedHtml('')
                }}
              >
                Cancel
              </Button>
              <Button
                onClick={handleExtractFromHtml}
                disabled={!pastedHtml.trim() || extractFromHtml.isPending}
              >
                {extractFromHtml.isPending ? (
                  <>
                    <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                    Extracting...
                  </>
                ) : (
                  'Extract Content'
                )}
              </Button>
            </div>
          </div>
        </div>
      )}

      {/* Feature Article Dialog */}
      {showFeatureDialog && (
        <div className="fixed inset-0 z-50 flex items-center justify-center">
          <div
            className="absolute inset-0 bg-black/50"
            onClick={() => setShowFeatureDialog(false)}
          />
          <div className="relative bg-background border border-border rounded-lg shadow-lg w-full max-w-md mx-4">
            <div className="flex items-center justify-between p-4 border-b border-border">
              <div>
                <h2 className="text-lg font-semibold flex items-center gap-2">
                  <Star className="h-4 w-4 text-amber-400 fill-amber-400" />
                  {article.is_featured ? 'Edit Featured note' : 'Feature this story'}
                </h2>
                <p className="text-sm text-muted-foreground mt-1">
                  Featured stories are visible to everyone with an account. Up to 32 at a time — older ones fall off automatically.
                </p>
              </div>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => setShowFeatureDialog(false)}
              >
                <X className="h-4 w-4" />
              </Button>
            </div>
            <div className="p-4 space-y-2">
              <label className="text-sm font-medium" htmlFor="feature-note">
                Editorial note <span className="text-muted-foreground font-normal">(optional)</span>
              </label>
              <textarea
                id="feature-note"
                value={featureNoteDraft}
                onChange={(e) => setFeatureNoteDraft(e.target.value)}
                maxLength={500}
                rows={4}
                placeholder="Why is this worth featuring? Shown alongside the headline."
                className="w-full p-2 text-sm border border-input rounded-md bg-background focus:outline-none focus:ring-2 focus:ring-ring resize-none"
              />
              <div className="text-xs text-muted-foreground text-right">
                {featureNoteDraft.length}/500
              </div>
            </div>
            <div className="flex items-center justify-between gap-2 p-4 border-t border-border">
              {article.is_featured ? (
                <Button
                  variant="ghost"
                  className="text-destructive hover:text-destructive"
                  onClick={handleUnfeature}
                  disabled={unfeatureArticle.isPending}
                >
                  {unfeatureArticle.isPending ? (
                    <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                  ) : null}
                  Unfeature
                </Button>
              ) : <span />}
              <div className="flex items-center gap-2">
                <Button variant="outline" onClick={() => setShowFeatureDialog(false)}>
                  Cancel
                </Button>
                <Button onClick={handleSaveFeature} disabled={featureArticle.isPending}>
                  {featureArticle.isPending ? (
                    <>
                      <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                      Saving…
                    </>
                  ) : article.is_featured ? (
                    'Save'
                  ) : (
                    'Feature'
                  )}
                </Button>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
