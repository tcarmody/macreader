import SwiftUI

/// The three window arrangements in the View menu. The draft itself lives in
/// Composer: Quoting and Writing ask Composer for its draft window, which
/// macOS can tile beside this one.
enum ReaderLayout: String, CaseIterable, Identifiable {
    /// Sidebar, article list and reader.
    case reading
    /// The reader alone, with Composer's draft window brought up beside it.
    case quoting
    /// Over to Composer's draft window.
    case writing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reading: return "Reading Layout"
        case .quoting: return "Quoting Layout"
        case .writing: return "Writing Layout"
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .reading: return "1"
        case .quoting: return "2"
        case .writing: return "3"
        }
    }

    /// `composer://draft`: Composer opens its current draft in a window.
    static let plainDraftWindowLink = URL(string: "composer://draft")

    /// How much of the screen the draft takes, as Composer's `tile` value:
    /// half for Quoting, two thirds for Writing. Reading tiles nothing.
    var draftShare: (name: String, fraction: CGFloat)? {
        switch self {
        case .reading: return nil
        case .quoting: return ("half", 0.5)
        case .writing: return ("twoThirds", 2.0 / 3.0)
        }
    }

    /// `composer://draft?tile=…`: Composer opens its draft window on the
    /// right of the screen, at this layout's share.
    var draftWindowLink: URL? {
        guard let share = draftShare else { return Self.plainDraftWindowLink }
        return URL(string: "composer://draft?tile=\(share.name)")
    }

    /// This window's frame: the left of the screen's visible frame, leaving
    /// the draft's share to Composer.
    func readerFrame(in visible: CGRect) -> CGRect? {
        guard let share = draftShare else { return nil }
        let width = visible.width - (visible.width * share.fraction).rounded()
        return CGRect(x: visible.minX, y: visible.minY, width: width, height: visible.height)
    }
}
