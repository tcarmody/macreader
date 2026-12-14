import SwiftUI

/// Semantic tones for badges and banners, shared with Composer (see
/// datapoints-common docs/UI-LANGUAGE.md). Views ask for a tone rather than
/// naming a color, because the wash behind one has to be tuned per
/// appearance: a wash that reads as a soft tint on white all but disappears
/// against a dark palette.
///
/// Composer has the same type with the same values; keep the two in step
/// until both import it from one place.
enum StatusTone {
    case positive
    case caution
    case negative
    case neutral

    /// Full-strength color for glyphs and text.
    var accent: Color {
        switch self {
        case .positive: return .green
        case .caution: return .orange
        case .negative: return .red
        case .neutral: return .secondary
        }
    }

    /// Background wash behind a badge or banner.
    func fill(_ scheme: ColorScheme) -> Color {
        accent.opacity(scheme == .dark ? 0.30 : 0.18)
    }

    /// Hairline around a card or row.
    func border(_ scheme: ColorScheme) -> Color {
        accent.opacity(scheme == .dark ? 0.55 : 0.38)
    }
}

/// A full-width banner under the toolbar: tone wash over the bar material,
/// primary text, so it stays legible in every appearance and theme.
struct StatusBanner<Trailing: View>: View {
    let tone: StatusTone
    let systemImage: String?
    let message: String
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(tone.accent)
                    .accessibilityHidden(true)
            }
            Text(message)
                .font(.callout)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { tone.fill(scheme).background(.bar) }
        .overlay(alignment: .bottom) {
            // macOS 26 draws its own scroll edge effect; older systems want the hairline.
            if #unavailable(macOS 26) { Divider() }
        }
        .accessibilityElement(children: .contain)
    }
}
