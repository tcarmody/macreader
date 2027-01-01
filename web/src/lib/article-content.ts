/**
 * Article HTML without its own copy of the headline.
 *
 * Publishers often open the article body with the title as an <h1> or <h2>.
 * The reader already shows the title above the text, so the first such
 * heading near the top that says the same thing is dropped.
 */
export function removeRepeatedTitle(html: string, title: string): string {
  const wanted = comparable(title)
  if (wanted.length < 4) return html
  const heading = /<h([12])\b[^>]*>([\s\S]*?)<\/h\1\s*>/gi
  let match: RegExpExecArray | null
  while ((match = heading.exec(html)) !== null) {
    if (match.index > 6000) break
    if (sameHeadline(comparable(match[2]), wanted)) {
      return html.slice(0, match.index) + html.slice(match.index + match[0].length)
    }
  }
  return html
}

/** Equal, or one opens with the other (a feed title with " | Site Name" after it). */
function sameHeadline(a: string, b: string): boolean {
  if (a === b) return true
  const [short, long] = a.length < b.length ? [a, b] : [b, a]
  return short.length >= 20 && long.startsWith(short)
}

/** Letters and digits only, lowercased, with tags and entities removed. */
function comparable(text: string): string {
  return text
    .replace(/<[^>]+>/g, ' ')
    .replace(/&[#a-zA-Z0-9]+;/g, ' ')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]/gu, '')
}
