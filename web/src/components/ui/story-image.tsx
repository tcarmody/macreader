import { useState } from 'react'
import { cn } from '@/lib/utils'

/**
 * A Featured story's lead image, loaded from the publisher. Decorative: the
 * title beside it says what the story is. A missing or blocked image leaves
 * no gap, and the publisher is not told which page asked for it.
 */
export function StoryImage({ src, className }: { src: string | null | undefined; className?: string }) {
  const [failedSrc, setFailedSrc] = useState<string | null>(null)
  if (!src || failedSrc === src) return null

  return (
    <img
      src={src}
      alt=""
      loading="lazy"
      decoding="async"
      referrerPolicy="no-referrer"
      onError={() => setFailedSrc(src)}
      className={cn('bg-muted object-cover', className)}
    />
  )
}
