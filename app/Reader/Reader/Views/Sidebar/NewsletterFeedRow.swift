#if os(macOS)
import SwiftUI
import DPUI

/// Row for a newsletter feed with mail icon
struct NewsletterFeedRow: View {
    let feed: Feed
    var isSelected: Bool = false

    var body: some View {
        Label {
            HStack(spacing: 6) {
                Text(feed.name)
                    .lineLimit(1)

                Spacer()

                if feed.unreadCount > 0 {
                    Text("\(feed.unreadCount)")
                        .paneFont(.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                }
            }
        } icon: {
            Image(systemName: "envelope.fill")
                .foregroundStyle(.secondary)
                .font(.system(size: 14))
        }
        .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
        .cornerRadius(4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityRowLabel)
    }

    private var accessibilityRowLabel: String {
        var parts: [String] = ["Newsletter: \(feed.name)"]
        if feed.unreadCount > 0 {
            parts.append("\(feed.unreadCount) unread")
        }
        if isSelected { parts.append("Selected") }
        return parts.joined(separator: ", ")
    }
}
#endif
