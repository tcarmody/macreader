#if os(macOS)
import SwiftUI
import DPUI

/// Appearance settings tab
struct AppearanceSettingsView: View {
    @Binding var articleFontSize: ArticleFontSize
    @Binding var articleLineSpacing: ArticleLineSpacing
    @Binding var listDensity: ListDensity
    @Binding var appTypeface: AppTypeface
    @Binding var contentTypeface: ContentTypeface
    @Binding var typeTheme: TypeTheme
    @Binding var customTypefaces: Bool
    @Binding var articleTheme: ArticleTheme
    @Binding var readerModeFontSize: ArticleFontSize
    @Binding var readerModeLineSpacing: ArticleLineSpacing

    /// The Typefaces picker's selection: a type theme, or nil for Advanced.
    private var typeChoice: Binding<TypeTheme?> {
        Binding(
            get: { customTypefaces ? nil : typeTheme },
            set: { choice in
                if let choice { typeTheme = choice }
                customTypefaces = choice == nil
            })
    }

    var body: some View {
        Form {
            Section {
                preview
            }

            Section {
                LazyVGrid(columns: [
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible())
                ], spacing: 12) {
                    ForEach(ArticleTheme.allCases, id: \.self) { theme in
                        ThemePreviewButton(
                            theme: theme,
                            isSelected: articleTheme == theme,
                            action: { articleTheme = theme }
                        )
                    }
                }
                .padding(.vertical, 4)

                Text("\(articleTheme.description). Colors the article list and the article, not the window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Colors")
            }

            Section {
                Picker("Typefaces", selection: typeChoice) {
                    ForEach(TypeTheme.allCases) { theme in
                        Text(theme.label).tag(TypeTheme?.some(theme))
                    }
                    Divider()
                    Text("Advanced").tag(TypeTheme?.none)
                }

                if customTypefaces {
                    Picker("App typeface", selection: $appTypeface) {
                        ForEach(AppTypeface.allCases, id: \.self) { typeface in
                            Text(typeface.label)
                                .font(typeface.font(size: 13))
                                .tag(typeface)
                        }
                    }

                    Picker("Content typeface", selection: $contentTypeface) {
                        ForEach(ContentTypeface.allCases, id: \.self) { typeface in
                            Text(typeface.label).tag(typeface)
                        }
                    }

                    Text("App typeface is used for titles, summaries, and key points. Content typeface is used for the original HTML article content.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(typeTheme.description). Summaries and labels use the system font.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Typefaces")
            }

            Section {
                Picker("Font size", selection: $articleFontSize) {
                    ForEach(ArticleFontSize.allCases, id: \.self) { size in
                        Text(size.label).tag(size)
                    }
                }

                Picker("Line spacing", selection: $articleLineSpacing) {
                    ForEach(ArticleLineSpacing.allCases, id: \.self) { spacing in
                        Text(spacing.label).tag(spacing)
                    }
                }
            } header: {
                Text("Article Text")
            }

            Section {
                Picker("Font size", selection: $readerModeFontSize) {
                    ForEach(ArticleFontSize.allCases, id: \.self) { size in
                        Text(size.label).tag(size)
                    }
                }

                Picker("Line spacing", selection: $readerModeLineSpacing) {
                    ForEach(ArticleLineSpacing.allCases, id: \.self) { spacing in
                        Text(spacing.label).tag(spacing)
                    }
                }

                Text("Reader mode (f) hides the sidebar and article list for distraction-free reading.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Reader Mode")
            }

            Section {
                Picker("List density", selection: $listDensity) {
                    ForEach(ListDensity.allCases, id: \.self) { density in
                        Text(density.label).tag(density)
                    }
                }

                Text(listDensityDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Article List")
            }
        }
        .formStyle(.grouped)
    }

    /// A sample row title and article opening in the chosen colors, faces,
    /// size and spacing. First in the pane, so a change below shows at once.
    private var preview: some View {
        // Under Advanced the content typeface is a CSS list with no SwiftUI
        // font to show, so the sample text follows the app typeface.
        let bodyFace: Font = customTypefaces
            ? appTypeface.font(size: articleFontSize.bodyFontSize)
            : typeTheme.previewTextFont(size: articleFontSize.bodyFontSize * typeTheme.textScale)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Chipmakers race to secure packaging capacity")
                .font(customTypefaces
                      ? appTypeface.font(size: articleFontSize.titleFontSize, weight: .bold)
                      : typeTheme.headlineFont(size: articleFontSize.titleFontSize))
                .foregroundStyle(articleTheme.textColor)
            Text("Ars Technica · 38 minutes ago")
                .font(.caption)
                .foregroundStyle(articleTheme.secondaryTextColor)
            Text("Demand for advanced packaging has outrun supply for two years, and the largest buyers are now signing contracts that run to the end of the decade.")
                .font(bodyFace)
                .lineSpacing(articleFontSize.bodyFontSize * (articleLineSpacing.multiplier - 1))
                .foregroundStyle(articleTheme.textColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(articleTheme.backgroundColor, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview of the chosen colors and typefaces")
    }

    private var listDensityDescription: String {
        switch listDensity {
        case .compact:
            return "More articles visible, no preview text"
        case .comfortable:
            return "Balanced view with summary previews"
        case .spacious:
            return "Easy reading with extra spacing"
        }
    }
}


private extension TypeTheme {
    /// The theme's article-text face as a SwiftUI font, for the preview.
    /// (The reader itself sets article text in a web view, from CSS.)
    func previewTextFont(size: CGFloat) -> Font {
        if let face = textFace { return Font.custom(face.family, size: size).weight(.regular) }
        switch self {
        case .wire: return .custom("Charter", size: size)
        case .metro: return .custom("Avenir", size: size)
        default: return .system(size: size, design: .serif)
        }
    }
}

// MARK: - Theme Preview Button

/// Visual button for selecting an article theme
struct ThemePreviewButton: View {
    let theme: ArticleTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                // Theme preview swatch
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(theme.backgroundColor)
                        .frame(height: 50)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(
                                    isSelected ? Color.accentColor : Color(.separatorColor),
                                    lineWidth: isSelected ? 2 : 1
                                )
                        )

                    // Sample text lines
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.textColor)
                            .frame(width: 40, height: 4)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.secondaryTextColor)
                            .frame(width: 30, height: 3)
                    }
                }

                // Theme label
                Text(theme.label)
                    .font(.caption)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
    }
}
#endif
