/** One heading in an article's outline. */
export interface OutlineItem {
  /** Position in the article, and the value of the heading's data-outline attribute. */
  index: number
  text: string
  /** 1 for the article's top-level sections, 2 for those beneath them. */
  depth: 1 | 2
}

export interface Outline {
  /** The article HTML, with each outlined heading marked data-outline="n". */
  html: string
  items: OutlineItem[]
}

/** An article needs this many headings before an outline is worth showing. */
export const MIN_OUTLINE_ITEMS = 3

const ENTITIES: Record<string, string> = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ',
  rsquo: '\u2019', lsquo: '\u2018', rdquo: '\u201d', ldquo: '\u201c',
  ndash: '\u2013', mdash: '\u2014', hellip: '\u2026',
}

function plainText(html: string): string {
  return html
    .replace(/<[^>]+>/g, ' ')
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&([a-z]+);/gi, (whole, name) => ENTITIES[name.toLowerCase()] ?? whole)
    .replace(/\s+/g, ' ')
    .trim()
}

/**
 * The article's headings as an outline, and the HTML with those headings
 * marked so the reader can find them on the page.
 *
 * Headings h1 to h3 count. The shallowest level the article uses becomes
 * depth 1 and everything deeper depth 2, so an article written entirely in
 * h3s still gets a flat outline. Empty headings and ones too long to be a
 * heading are left out.
 */
export function buildOutline(html: string): Outline {
  const found: { level: number; text: string }[] = []
  const marked = html.replace(
    /<h([1-3])\b([^>]*)>([\s\S]*?)<\/h\1\s*>/gi,
    (whole, level: string, attrs: string, inner: string) => {
      const text = plainText(inner)
      if (!text || text.length > 140) return whole
      found.push({ level: Number(level), text })
      return `<h${level}${attrs} data-outline="${found.length - 1}">${inner}</h${level}>`
    },
  )
  if (found.length === 0) return { html, items: [] }
  const top = Math.min(...found.map((h) => h.level))
  return {
    html: marked,
    items: found.map((h, index) => ({ index, text: h.text, depth: h.level === top ? 1 : 2 })),
  }
}

/**
 * How far through the article the reader is, from 0 to 1.
 *
 * `contentTop` and `contentHeight` describe the article text; `viewTop` and
 * `viewHeight` the part of the page on screen, in the same coordinates. Null
 * when the whole article fits on screen and there is nothing to measure.
 */
export function readingProgress(
  contentTop: number, contentHeight: number, viewTop: number, viewHeight: number,
): number | null {
  const distance = contentHeight - viewHeight
  if (distance <= 0) return null
  return Math.min(1, Math.max(0, (viewTop - contentTop) / distance))
}

/**
 * The outline item the reader is in: the last heading at or above a line a
 * little below the top of the screen. -1 before the first heading.
 */
export function activeOutlineIndex(headingTops: number[], viewTop: number, offset = 96): number {
  let active = -1
  for (let i = 0; i < headingTops.length; i++) {
    if (headingTops[i] <= viewTop + offset) active = i
    else break
  }
  return active
}
