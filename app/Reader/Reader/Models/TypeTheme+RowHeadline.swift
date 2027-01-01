import SwiftUI
import DPUI

extension TypeTheme {
    /// The weight of a headline in a list row. A row's headline is small and
    /// repeated down the column, so it sits a step lighter than an article's
    /// title: at most bold unread, at most medium once read.
    func rowHeadlineWeight(isRead: Bool) -> Font.Weight {
        let css = isRead ? min(readHeadlineCSSWeight, 500) : min(headlineCSSWeight, 700)
        switch css {
        case ..<450: return .regular
        case ..<550: return .medium
        case ..<650: return .semibold
        default: return .bold
        }
    }
}
