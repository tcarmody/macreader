#if os(macOS)
import SwiftUI
import DPUI

/// Header for the Newsletters section with collapse toggle
struct NewsletterHeader: View {
    let feedCount: Int
    let unreadCount: Int
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .paneFont(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 12)

                Image(systemName: "envelope.fill")
                    .foregroundStyle(.secondary)

                Text("Newsletters")
                    .paneFont(.headline)
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                if unreadCount > 0 {
                    Text("\(unreadCount)")
                        .paneFont(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                }
            }
            // Offset to align with feed row badges (section headers are wider than rows)
            .padding(.trailing, 12)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }
}
#endif
