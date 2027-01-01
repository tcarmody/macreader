import { describe, it, expect, beforeEach } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { TYPE_THEMES, DEFAULT_TYPE_THEME, applyTypeTheme, isTypeTheme } from './type-themes'
import type { TypeTheme } from './type-themes'

describe('type themes', () => {
  beforeEach(() => {
    document.documentElement.className = 'dark design-default'
  })

  it('defaults to Front Page', () => {
    expect(DEFAULT_TYPE_THEME).toBe('front_page')
    expect(TYPE_THEMES[0].name).toBe('Front Page')
  })

  it('puts exactly one type class on the root and leaves the others alone', () => {
    applyTypeTheme('wire')
    applyTypeTheme('metro')
    const classes = [...document.documentElement.classList]
    expect(classes.filter((c) => c.startsWith('type-'))).toEqual(['type-metro'])
    expect(classes).toContain('dark')
    expect(classes).toContain('design-default')
  })

  it('falls back to the default for a stored value it does not know', () => {
    applyTypeTheme('gone' as TypeTheme)
    expect(document.documentElement.classList.contains('type-front_page')).toBe(true)
    expect(isTypeTheme('gone')).toBe(false)
  })

  it('has a CSS block for every theme but the default, which :root carries', () => {
    const css = readFileSync(resolve(__dirname, '../index.css'), 'utf8')
    for (const t of TYPE_THEMES) {
      if (t.id === DEFAULT_TYPE_THEME) continue
      expect(css, t.name).toContain(`.type-${t.id} {`)
    }
  })
})
