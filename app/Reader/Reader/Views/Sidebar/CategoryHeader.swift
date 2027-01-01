#if os(macOS)
import SwiftUI
import DPUI

/// Header for a category section with collapse toggle
struct CategoryHeader: View {
    let category: String
    let feedCount: Int
    let unreadCount: Int
    let isCollapsed: Bool
    let onToggle: () -> Void
    var isDropTarget: Bool = false

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .paneFont(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 12)

                Image(systemName: "folder.fill")
                    .foregroundStyle(.secondary)

                Text(category)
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
            .background(isDropTarget ? Color.accentColor.opacity(0.2) : Color.clear)
            .cornerRadius(4)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }
}

/// Header for uncategorized feeds section with drop target support
struct UncategorizedHeader: View {
    var isDropTarget: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Text("Feeds")
                .paneFont(.headline)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(.vertical, 2)
        .background(isDropTarget ? Color.accentColor.opacity(0.2) : Color.clear)
        .cornerRadius(4)
    }
}
#endif
