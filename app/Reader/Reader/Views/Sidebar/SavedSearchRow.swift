#if os(macOS)
import SwiftUI
import DPUI

/// Sidebar row for one pinned search. The unpin button shows on hover; the
/// context menu, the Go menu, and a VoiceOver action do the same.
struct SavedSearchRow: View {
    let saved: SavedSearch
    let onOpen: () -> Void
    let onUnpin: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack {
            Image(systemName: "pin.fill")
                .foregroundStyle(.secondary)
                .paneFont(.caption)
            Text(saved.name)
                .lineLimit(1)
            Spacer(minLength: 4)
            if isHovering {
                Button(action: onUnpin) {
                    Image(systemName: "xmark")
                        .paneFont(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .helpLabel("Unpin Search")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(role: .destructive, action: onUnpin) {
                Label("Unpin Search", systemImage: "pin.slash")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pinned search: \(saved.name)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onOpen)
        .accessibilityAction(named: "Unpin Search", onUnpin)
    }
}
#endif
