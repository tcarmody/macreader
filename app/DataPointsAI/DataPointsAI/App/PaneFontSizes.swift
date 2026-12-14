import AppKit
import SwiftUI

// Per-pane text size, the same model as Composer (datapoints-common
// docs/UI-LANGUAGE.md, D3). The sidebar and the list each keep their own
// scale, so you can enlarge the list without the sidebar growing with it.
// View ▸ Bigger / Smaller / Actual Size (⌘= ⌘- ⌘0) act on whichever pane was
// used last: the one holding keyboard focus, or the one last clicked.
//
// The reader is a pane too, but its size is the reader font size setting
// (Settings ▸ Appearance, and its Reader Mode twin), so the same commands
// step that setting when the reader is the active pane. Its scale here
// stays at 1.
//
// macOS ignores `dynamicTypeSize`, so the scale can't ride on Dynamic Type.
// Every pane root installs `\.paneFontScale`, and text inside asks for its
// size through `paneFont(_:)`, which multiplies the platform point size for
// that text style.

/// A region of the window whose text size is set on its own.
enum FontPane: String, CaseIterable, Identifiable, Sendable {
    case sidebar
    case list
    case reader

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sidebar: return "Sidebar"
        case .list: return "List"
        case .reader: return "Reader"
        }
    }

    var defaultsKey: String { "fontScale.\(rawValue)" }

    /// Panes whose size is a scale kept here, rather than a setting.
    var isScaled: Bool { self != .reader }
}

/// The scale steps offered, like a browser's zoom levels.
enum FontScaleSteps {
    static let all: [Double] = [0.75, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0, 2.5]
    static let actual: Double = 1.0

    static var smallest: Double { all.first! }
    static var largest: Double { all.last! }

    static func larger(than scale: Double) -> Double? {
        all.first { $0 > scale + 0.001 }
    }

    static func smaller(than scale: Double) -> Double? {
        all.last { $0 < scale - 0.001 }
    }

    /// The nearest step, so a stray stored value can't wedge the menu.
    static func clamp(_ scale: Double) -> Double {
        guard scale.isFinite else { return actual }
        return all.min { abs($0 - scale) < abs($1 - scale) }!
    }
}

/// Stores the sidebar and list scales in user defaults and tracks which pane
/// the menu commands act on.
@MainActor
final class PaneFontSizes: ObservableObject {
    @Published private(set) var scales: [FontPane: Double]
    /// The pane the View menu's text-size commands act on.
    @Published var activePane: FontPane = .reader

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var loaded: [FontPane: Double] = [:]
        for pane in FontPane.allCases where pane.isScaled {
            let stored = defaults.object(forKey: pane.defaultsKey) as? Double
            loaded[pane] = FontScaleSteps.clamp(stored ?? FontScaleSteps.actual)
        }
        self.scales = loaded
    }

    func scale(for pane: FontPane) -> Double {
        scales[pane] ?? FontScaleSteps.actual
    }

    func canIncrease(_ pane: FontPane) -> Bool {
        FontScaleSteps.larger(than: scale(for: pane)) != nil
    }

    func canDecrease(_ pane: FontPane) -> Bool {
        FontScaleSteps.smaller(than: scale(for: pane)) != nil
    }

    func isActualSize(_ pane: FontPane) -> Bool {
        scale(for: pane) == FontScaleSteps.actual
    }

    func increase(_ pane: FontPane) {
        if let next = FontScaleSteps.larger(than: scale(for: pane)) { set(next, for: pane) }
    }

    func decrease(_ pane: FontPane) {
        if let next = FontScaleSteps.smaller(than: scale(for: pane)) { set(next, for: pane) }
    }

    func reset(_ pane: FontPane) {
        set(FontScaleSteps.actual, for: pane)
    }

    private func set(_ scale: Double, for pane: FontPane) {
        guard pane.isScaled else { return }
        scales[pane] = scale
        if scale == FontScaleSteps.actual {
            defaults.removeObject(forKey: pane.defaultsKey)
        } else {
            defaults.set(scale, forKey: pane.defaultsKey)
        }
    }
}

// MARK: - Environment

private struct PaneFontScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// The text scale of the pane this view sits in. 1 outside any pane.
    var paneFontScale: CGFloat {
        get { self[PaneFontScaleKey.self] }
        set { self[PaneFontScaleKey.self] = newValue }
    }
}

private struct FontPaneFocusKey: FocusedValueKey { typealias Value = FontPane }

extension FocusedValues {
    var fontPane: FontPane? {
        get { self[FontPaneFocusKey.self] }
        set { self[FontPaneFocusKey.self] = newValue }
    }
}

// MARK: - Pane scope

extension View {
    /// Marks this view as a pane with its own text size. Don't nest panes.
    func fontPane(_ pane: FontPane) -> some View {
        modifier(FontPaneScope(pane: pane))
    }

    /// Follows keyboard focus into panes. Call once, at the window root.
    func trackFocusedFontPane() -> some View {
        modifier(FocusedFontPaneTracker())
    }
}

private struct FontPaneScope: ViewModifier {
    @EnvironmentObject private var sizes: PaneFontSizes
    let pane: FontPane

    func body(content: Content) -> some View {
        let scale = CGFloat(sizes.scale(for: pane))
        content
            .environment(\.paneFontScale, scale)
            .font(scale == 1 ? .body : .system(size: Font.TextStyle.body.macPointSize * scale))
            .focusedValue(\.fontPane, pane)
            // Panes of static text never take keyboard focus, so a click counts too.
            .simultaneousGesture(TapGesture().onEnded {
                if sizes.activePane != pane { sizes.activePane = pane }
            })
    }
}

private struct FocusedFontPaneTracker: ViewModifier {
    @EnvironmentObject private var sizes: PaneFontSizes
    @FocusedValue(\.fontPane) private var focusedPane

    func body(content: Content) -> some View {
        content.onChange(of: focusedPane) { _, pane in
            if let pane, sizes.activePane != pane { sizes.activePane = pane }
        }
    }
}

// MARK: - Scaled fonts

extension Font.TextStyle {
    /// The point size macOS gives each text style.
    var macPointSize: CGFloat {
        switch self {
        case .largeTitle: return 26
        case .title: return 22
        case .title2: return 17
        case .title3: return 15
        case .headline: return 13
        case .subheadline: return 11
        case .body: return 13
        case .callout: return 12
        case .footnote: return 10
        case .caption: return 10
        case .caption2: return 10
        @unknown default: return 13
        }
    }
}

extension View {
    /// A text style scaled to the enclosing pane's text size.
    func paneFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
        modifier(PaneStyleFont(style: style, weight: weight))
    }
}

private struct PaneStyleFont: ViewModifier {
    @Environment(\.paneFontScale) private var scale
    let style: Font.TextStyle
    let weight: Font.Weight?

    func body(content: Content) -> some View {
        var font: Font
        if scale == 1 {
            // At actual size keep the semantic style, exactly as before.
            font = .system(style)
        } else {
            let base: Font.Weight = style == .headline ? .bold : .regular
            font = .system(size: style.macPointSize * scale, weight: weight ?? base)
        }
        if let weight { font = font.weight(weight) }
        return content.font(font)
    }
}
