import Foundation

/// The SF Symbol for each model-backed feature. There is no shared "AI"
/// mark (no `sparkles`): a feature shows the symbol for what it does
/// (datapoints-common docs/UI-LANGUAGE.md, principle 6). Composer keeps
/// the same table.
enum FeatureSymbol {
    /// `text.line.3.summary` arrived with macOS 26; earlier systems would
    /// draw nothing for it, so they get the nearest older symbol.
    static let summarize: String = {
        if #available(macOS 26, *) { return "text.line.3.summary" }
        return "list.bullet.rectangle"
    }()
    /// Articles that have no summary yet.
    static let unsummarized = "doc.plaintext"
    static let ask = "bubble.left.and.text.bubble.right"
    static let related = "link"
    /// Topic clustering and the groups it makes.
    static let topics = "circle.hexagongrid"
    /// The Settings pane for providers and models.
    static let modelSettings = "cpu"
}
