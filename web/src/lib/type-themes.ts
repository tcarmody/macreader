// Type themes: a named pairing of a headline face and an article-text face.
// Labels, summaries and controls keep the system font in every theme.
// The ids, names and pairings match `TypeTheme` in datapoints-common (DPUI),
// which the Mac and iOS apps use; the faces themselves are set in index.css
// ("Typefaces"), one `.type-<id>` block per theme.

export const TYPE_THEMES = [
  { id: 'front_page', name: 'Front Page', desc: 'Libre Franklin headlines, Newsreader text' },
  { id: 'bulletin', name: 'Bulletin', desc: 'Quieter Schibsted Grotesk, Literata text' },
  { id: 'wire', name: 'Wire', desc: 'Bold Schibsted Grotesk, Charter text' },
  { id: 'standard', name: 'Standard', desc: 'The system serif throughout' },
  { id: 'metro', name: 'Metro', desc: 'Heavy system sans, Avenir text' },
  { id: 'paperback', name: 'Paperback', desc: 'EB Garamond throughout' },
] as const

export type TypeTheme = (typeof TYPE_THEMES)[number]['id']

export const DEFAULT_TYPE_THEME: TypeTheme = 'front_page'

export function isTypeTheme(value: unknown): value is TypeTheme {
  return TYPE_THEMES.some((t) => t.id === value)
}

/** Put the theme's class on the root element; index.css does the rest. */
export function applyTypeTheme(theme: TypeTheme) {
  const root = window.document.documentElement
  for (const t of TYPE_THEMES) root.classList.remove(`type-${t.id}`)
  root.classList.add(`type-${isTypeTheme(theme) ? theme : DEFAULT_TYPE_THEME}`)
}
