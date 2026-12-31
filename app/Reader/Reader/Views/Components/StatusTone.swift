#if os(macOS)
import SwiftUI
import DPUI

// StatusTone itself lives in DPUI (datapoints-common), shared with Composer.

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
#endif
