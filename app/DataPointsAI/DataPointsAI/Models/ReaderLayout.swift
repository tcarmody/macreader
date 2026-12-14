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
    static let draftWindowLink = URL(string: "composer://draft")
}
