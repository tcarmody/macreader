import { describe, expect, it } from 'vitest'
import { activeOutlineIndex, buildOutline, readingProgress } from './article-outline'

describe('buildOutline', () => {
  it('lists headings and marks them in the HTML', () => {
    const { html, items } = buildOutline(
      '<p>Intro</p><h2 class="x">Background</h2><p>a</p><h3>Earlier <em>work</em></h3><h2>Results &amp; limits</h2>',
    )
    expect(items).toEqual([
      { index: 0, text: 'Background', depth: 1 },
      { index: 1, text: 'Earlier work', depth: 2 },
      { index: 2, text: 'Results & limits', depth: 1 },
    ])
    expect(html).toContain('<h2 class="x" data-outline="0">Background</h2>')
    expect(html).toContain('<h3 data-outline="1">Earlier <em>work</em></h3>')
  })

  it('treats the shallowest level in use as the top', () => {
    const { items } = buildOutline('<h3>One</h3><h3>Two</h3>')
    expect(items.map((i) => i.depth)).toEqual([1, 1])
  })

  it('skips empty and overlong headings and leaves them unmarked', () => {
    const long = 'x'.repeat(200)
    const { html, items } = buildOutline(`<h2> </h2><h2>${long}</h2><h2>Kept</h2>`)
    expect(items).toEqual([{ index: 0, text: 'Kept', depth: 1 }])
    expect(html).toContain('<h2> </h2>')
    expect(html).toContain('<h2 data-outline="0">Kept</h2>')
  })

  it('returns the HTML untouched when there are no headings', () => {
    expect(buildOutline('<p>Only text</p>')).toEqual({ html: '<p>Only text</p>', items: [] })
  })
})

describe('readingProgress', () => {
  it('runs from 0 at the top to 1 at the end', () => {
    expect(readingProgress(100, 2000, 0, 500)).toBe(0)
    expect(readingProgress(100, 2000, 850, 500)).toBe(0.5)
    expect(readingProgress(100, 2000, 5000, 500)).toBe(1)
  })

  it('is null when the article fits on screen', () => {
    expect(readingProgress(0, 300, 0, 500)).toBeNull()
  })
})

describe('activeOutlineIndex', () => {
  it('is the last heading at or above the reading line', () => {
    const tops = [200, 900, 1600]
    expect(activeOutlineIndex(tops, 0)).toBe(-1)
    expect(activeOutlineIndex(tops, 150)).toBe(0)
    expect(activeOutlineIndex(tops, 1000)).toBe(1)
    expect(activeOutlineIndex(tops, 9000)).toBe(2)
  })
})
