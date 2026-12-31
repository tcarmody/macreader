#if os(macOS)
import SwiftUI
import DPUI

/// Header for the Pinned Searches section with collapse toggle
struct SavedSearchesHeader: View {
    let count: Int
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .paneFont(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 12)

                Image(systemName: "pin.fill")
                    .foregroundStyle(.secondary)

                Text("Pinned Searches")
                    .paneFont(.headline)
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                Text("\(count)")
                    .paneFont(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.trailing, 12)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pinned Searches, \(count)")
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .padding(.bottom, 4)
    }
}
#endif
