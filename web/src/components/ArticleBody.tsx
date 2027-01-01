import { useEffect, useMemo, useRef, useState, type MouseEvent } from 'react'
import { cn } from '@/lib/utils'
import {
  MIN_OUTLINE_ITEMS,
  activeOutlineIndex,
  buildOutline,
  readingProgress,
} from '@/lib/article-outline'

interface ArticleBodyProps {
  /** The article's HTML, already cleaned for display. */
  html: string
  className?: string
}

/** The nearest ancestor that scrolls, or the page itself. */
function scrollParent(el: HTMLElement): HTMLElement {
  let node = el.parentElement
  while (node) {
    const overflow = getComputedStyle(node).overflowY
    if (overflow === 'auto' || overflow === 'scroll') return node
    node = node.parentElement
  }
  return document.documentElement
}

/**
 * An article's text with its outline and reading progress.
 *
 * Articles with a few headings get an "In this article" list above the text.
 * Once the reader is into the article, a thin strip holds to the top of the
 * page with the current section and how far through they are.
 */
export function ArticleBody({ html, className }: ArticleBodyProps) {
  const outline = useMemo(() => buildOutline(html), [html])
  const showOutline = outline.items.length >= MIN_OUTLINE_ITEMS
  const contentRef = useRef<HTMLDivElement>(null)
  const [progress, setProgress] = useState<number | null>(null)
  const [active, setActive] = useState(-1)

  useEffect(() => {
    const content = contentRef.current
    if (!content) return
    const scroller = scrollParent(content)
    let frame = 0

    const measure = () => {
      frame = 0
      const isPage = scroller === document.documentElement
      const viewTop = isPage ? 0 : scroller.getBoundingClientRect().top
      const viewHeight = isPage ? window.innerHeight : scroller.clientHeight
      const rect = content.getBoundingClientRect()
      setProgress(readingProgress(rect.top, rect.height, viewTop, viewHeight))
      // Looked up each time: the headings on the page are replaced whenever
      // the article's HTML is set again.
      const headings = Array.from(content.querySelectorAll<HTMLElement>('[data-outline]'))
      setActive(activeOutlineIndex(headings.map((h) => h.getBoundingClientRect().top), viewTop))
    }
    const schedule = () => {
      if (!frame) frame = requestAnimationFrame(measure)
    }

    const target: HTMLElement | Window = scroller === document.documentElement ? window : scroller
    target.addEventListener('scroll', schedule, { passive: true })
    window.addEventListener('resize', schedule)
    // Images change the article's height as they load.
    const resize = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(schedule)
    resize?.observe(content)
    measure()
    return () => {
      target.removeEventListener('scroll', schedule)
      window.removeEventListener('resize', schedule)
      resize?.disconnect()
      if (frame) cancelAnimationFrame(frame)
    }
  }, [outline.html])

  const goTo = (index: number) => {
    const heading = contentRef.current?.querySelector<HTMLElement>(`[data-outline="${index}"]`)
    if (!heading) return
    const reduced = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
    heading.scrollIntoView({ behavior: reduced ? 'auto' : 'smooth', block: 'start' })
  }

  const openLinksInNewTab = (e: MouseEvent<HTMLDivElement>) => {
    const anchor = (e.target as HTMLElement).closest('a')
    if (anchor && anchor.href) {
      e.preventDefault()
      window.open(anchor.href, '_blank', 'noopener,noreferrer')
    }
  }

  const percent = progress == null ? 0 : Math.round(progress * 100)
  const reading = progress != null && progress > 0.02
  const section = active >= 0 ? outline.items[active]?.text : undefined

  return (
    <div>
      {/* No height of its own, so showing it never moves the text. */}
      <div className="sticky top-0 z-10 h-0">
        {reading && (
          <div className="absolute inset-x-0 top-0 bg-background">
            <div className="flex items-baseline gap-3 py-1.5 text-xs text-muted-foreground">
              <span className="min-w-0 truncate">{section ?? ''}</span>
              <span className="ml-auto shrink-0 tabular-nums">{percent}% read</span>
            </div>
            <div
              role="progressbar"
              aria-label="Reading progress"
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={percent}
              className="h-0.5 bg-border"
            >
              <div className="h-full bg-primary" style={{ width: `${percent}%` }} />
            </div>
          </div>
        )}
      </div>

      {showOutline && (
        <nav aria-label="In this article" className="mb-6 border-y border-border py-3">
          <h2 className="mb-1.5 text-xs font-semibold uppercase tracking-wider text-muted-foreground">
            In this article
          </h2>
          <ol className="space-y-0.5">
            {outline.items.map((item) => (
              <li key={item.index} className={cn(item.depth === 2 && 'pl-4')}>
                <button
                  type="button"
                  onClick={() => goTo(item.index)}
                  aria-current={item.index === active ? 'location' : undefined}
                  className={cn(
                    'w-full rounded py-0.5 text-left text-sm hover:text-primary',
                    'focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
                    item.index === active && 'font-semibold text-foreground',
                    item.index < active && 'text-muted-foreground',
                  )}
                >
                  {item.text}
                </button>
              </li>
            ))}
          </ol>
        </nav>
      )}

      <div
        ref={contentRef}
        className={className}
        dangerouslySetInnerHTML={{ __html: outline.html }}
        onClick={openLinksInNewTab}
      />
    </div>
  )
}
