#if os(macOS)
import SwiftUI
import DPUI

/// Row for filter options
struct FilterRow: View {
    let filter: ArticleFilter
    let count: Int?
    /// When true, the count is treated as an unread/attention number (blue badge).
    /// When false (default), the count is treated as a neutral total (gray badge).
    var usesUnreadBadge: Bool = false

    var body: some View {
        Label {
            HStack {
                Text(filter.displayName)
                Spacer()
                if let count = count, count > 0 {
                    if usesUnreadBadge {
                        Text("\(count)")
                            .paneFont(.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor, in: Capsule())
                    } else {
                        Text("\(count)")
                            .paneFont(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.2))
                            .clipShape(Capsule())
                    }
                }
            }
        } icon: {
            Image(systemName: filter.systemImage)
                .foregroundStyle(filter == .unread ? Color.accentColor : Color.secondary)
        }
        .tag(filter)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityRowLabel)
    }

    private var accessibilityRowLabel: String {
        var parts: [String] = [filter.displayName]
        if let count = count, count > 0 {
            parts.append(usesUnreadBadge ? "\(count) unread" : "\(count)")
        }
        return parts.joined(separator: ", ")
    }
}
#endif
