#if os(macOS)
import SwiftUI
import DPUI

/// Header for the Topics section with collapse toggle
struct TopicsHeader: View {
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .paneFont(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 12)

                Image(systemName: "tag.fill")
                    .foregroundStyle(.secondary)

                Text("Topics")
                    .paneFont(.headline)
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)
            }
            .padding(.trailing, 12)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }
}
#endif
