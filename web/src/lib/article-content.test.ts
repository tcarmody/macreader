import { describe, expect, it } from 'vitest'
import { removeRepeatedTitle } from './article-content'

describe('removeRepeatedTitle', () => {
  it("drops the article's own copy of the headline", () => {
    const html =
      '<p><a href="/llm">Large Language Models</a></p>\n<h1 class="title">Train a 291M LLM on a Laptop &amp; $30 of GPUs</h1>\n<p>Every run started.</p>'
    const out = removeRepeatedTitle(html, 'Train a 291M LLM on a Laptop & $30 of GPUs')
    expect(out).not.toContain('<h1')
    expect(out).toContain('Large Language Models')
    expect(out).toContain('Every run started.')
  })

  it('matches despite quote style, markup and a site suffix', () => {
    const html = '<h2><span>It\u2019s the \u201cyear\u201d of small models</span></h2><p>Body</p>'
    expect(removeRepeatedTitle(html, 'It\'s the "year" of small models | Example News')).toBe('<p>Body</p>')
  })

  it('keeps other headings', () => {
    const html = '<h2>Background</h2><p>Body</p><h2>Results</h2>'
    expect(removeRepeatedTitle(html, 'A study of results')).toBe(html)
  })

  it('removes only the first copy', () => {
    expect(removeRepeatedTitle('<h1>Same Words Here</h1><p>Body</p><h2>Same Words Here</h2>', 'Same Words Here')).toBe(
      '<p>Body</p><h2>Same Words Here</h2>',
    )
  })
})
