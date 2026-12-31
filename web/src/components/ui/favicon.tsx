import { useState } from 'react'
import { Rss } from 'lucide-react'
import { cn } from '@/lib/utils'

/** The address of a site's icon, from the same service the Mac app tries first. */
export function faviconUrl(pageUrl: string): string | null {
  try {
    const { hostname, protocol } = new URL(pageUrl)
    if (!hostname || !protocol.startsWith('http')) return null
    return `https://www.google.com/s2/favicons?domain=${encodeURIComponent(hostname)}&sz=64`
  } catch {
    return null
  }
}

/** A publisher's favicon, 16 px, with a feed glyph when there is none. Decorative. */
export function Favicon({ url, className }: { url: string; className?: string }) {
  const src = faviconUrl(url)
  const [failedSrc, setFailedSrc] = useState<string | null>(null)

  if (!src || failedSrc === src) {
    return <Rss aria-hidden className={cn('h-3.5 w-3.5 text-muted-foreground', className)} />
  }
  return (
    <img
      src={src}
      alt=""
      aria-hidden
      width={16}
      height={16}
      loading="lazy"
      decoding="async"
      referrerPolicy="no-referrer"
      onError={() => setFailedSrc(src)}
      className={cn('h-4 w-4 rounded-sm', className)}
    />
  )
}
