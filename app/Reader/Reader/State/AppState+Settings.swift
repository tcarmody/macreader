import Foundation
import DPUI

// MARK: - Settings Operations
extension AppState {

    func updateSettings(_ newSettings: AppSettings) async throws {
        // Apply and keep the local settings first, so a font size or theme
        // sticks even when the server is unreachable.
        settings = newSettings
        saveLocalSettings()
        let updated = try await apiClient.updateSettings(newSettings)
        // The response carries only the server's fields; keep the rest.
        settings = settings.adoptingServerFields(from: updated)
    }

    internal func saveLocalSettings() {
        UserDefaults.standard.set(settings.articleFontSize.rawValue, forKey: "articleFontSize")
        UserDefaults.standard.set(settings.articleLineSpacing.rawValue, forKey: "articleLineSpacing")
        UserDefaults.standard.set(settings.listDensity.rawValue, forKey: "listDensity")
        UserDefaults.standard.set(settings.notificationsEnabled, forKey: "notificationsEnabled")
        UserDefaults.standard.set(settings.appTypeface.rawValue, forKey: "appTypeface")
        UserDefaults.standard.set(settings.contentTypeface.rawValue, forKey: "contentTypeface")
        UserDefaults.standard.set(settings.typeTheme.rawValue, forKey: "typeTheme")
        UserDefaults.standard.set(settings.customTypefaces, forKey: "customTypefaces")
        UserDefaults.standard.set(settings.articleTheme.rawValue, forKey: "articleTheme")
        UserDefaults.standard.set(settings.hideDuplicates, forKey: "hideDuplicates")
        UserDefaults.standard.set(settings.autoArchiveEnabled, forKey: "autoArchiveEnabled")
        UserDefaults.standard.set(settings.autoArchiveDays, forKey: "autoArchiveDays")
        UserDefaults.standard.set(settings.archiveKeepBookmarked, forKey: "archiveKeepBookmarked")
        UserDefaults.standard.set(settings.archiveKeepUnread, forKey: "archiveKeepUnread")
        UserDefaults.standard.set(settings.readerModeFontSize.rawValue, forKey: "readerModeFontSize")
        UserDefaults.standard.set(settings.readerModeLineSpacing.rawValue, forKey: "readerModeLineSpacing")
        saveWindowState()
    }

    func saveWindowState() {
        UserDefaults.standard.set(Array(collapsedCategories), forKey: "collapsedCategories")

        if let filterData = try? JSONEncoder().encode(selectedFilter) {
            UserDefaults.standard.set(filterData, forKey: "selectedFilter")
        }
    }

    internal func loadLocalSettings() {
        if let fontSizeRaw = UserDefaults.standard.string(forKey: "articleFontSize"),
           let fontSize = ArticleFontSize(rawValue: fontSizeRaw) {
            settings.articleFontSize = fontSize
        }
        if let lineSpacingRaw = UserDefaults.standard.string(forKey: "articleLineSpacing"),
           let lineSpacing = ArticleLineSpacing(rawValue: lineSpacingRaw) {
            settings.articleLineSpacing = lineSpacing
        }
        if let densityRaw = UserDefaults.standard.string(forKey: "listDensity"),
           let density = ListDensity(rawValue: densityRaw) {
            settings.listDensity = density
        }
        if UserDefaults.standard.object(forKey: "notificationsEnabled") != nil {
            settings.notificationsEnabled = UserDefaults.standard.bool(forKey: "notificationsEnabled")
        }
        if let appTypefaceRaw = UserDefaults.standard.string(forKey: "appTypeface"),
           let appTypeface = AppTypeface(rawValue: appTypefaceRaw) {
            settings.appTypeface = appTypeface
        }
        if let contentTypefaceRaw = UserDefaults.standard.string(forKey: "contentTypeface"),
           let contentTypeface = ContentTypeface(rawValue: contentTypefaceRaw) {
            settings.contentTypeface = contentTypeface
        }
        settings.typeTheme = UserDefaults.standard.string(forKey: "typeTheme")
            .flatMap(TypeTheme.init(rawValue:)) ?? .default
        // Off unless chosen: typefaces saved before type themes are kept,
        // and apply again when Advanced is picked.
        settings.customTypefaces = UserDefaults.standard.bool(forKey: "customTypefaces")
        if let articleThemeRaw = UserDefaults.standard.string(forKey: "articleTheme"),
           let articleTheme = ArticleTheme(rawValue: articleThemeRaw) {
            settings.articleTheme = articleTheme
        }
        if UserDefaults.standard.object(forKey: "hideDuplicates") != nil {
            settings.hideDuplicates = UserDefaults.standard.bool(forKey: "hideDuplicates")
        }
        if UserDefaults.standard.object(forKey: "autoArchiveEnabled") != nil {
            settings.autoArchiveEnabled = UserDefaults.standard.bool(forKey: "autoArchiveEnabled")
        }
        if UserDefaults.standard.object(forKey: "autoArchiveDays") != nil {
            settings.autoArchiveDays = UserDefaults.standard.integer(forKey: "autoArchiveDays")
        }
        if UserDefaults.standard.object(forKey: "archiveKeepBookmarked") != nil {
            settings.archiveKeepBookmarked = UserDefaults.standard.bool(forKey: "archiveKeepBookmarked")
        }
        if UserDefaults.standard.object(forKey: "archiveKeepUnread") != nil {
            settings.archiveKeepUnread = UserDefaults.standard.bool(forKey: "archiveKeepUnread")
        }
        if let raw = UserDefaults.standard.string(forKey: "readerModeFontSize"),
           let size = ArticleFontSize(rawValue: raw) {
            settings.readerModeFontSize = size
        }
        if let raw = UserDefaults.standard.string(forKey: "readerModeLineSpacing"),
           let spacing = ArticleLineSpacing(rawValue: raw) {
            settings.readerModeLineSpacing = spacing
        }

        loadWindowState()
    }

    private func loadWindowState() {
        if let categories = UserDefaults.standard.stringArray(forKey: "collapsedCategories") {
            collapsedCategories = Set(categories)
        }

        if let filterData = UserDefaults.standard.data(forKey: "selectedFilter"),
           let filter = try? JSONDecoder().decode(ArticleFilter.self, from: filterData) {
            selectedFilter = filter
        }
    }

    // MARK: - Font Size Shortcuts

    /// Increases the article font size if possible
    func increaseFontSize() {
        if let larger = (readerModeEnabled ? settings.readerModeFontSize : settings.articleFontSize).larger {
            if readerModeEnabled { settings.readerModeFontSize = larger }
            else { settings.articleFontSize = larger }
            saveLocalSettings()
        }
    }

    /// Decreases the article font size if possible
    func decreaseFontSize() {
        if let smaller = (readerModeEnabled ? settings.readerModeFontSize : settings.articleFontSize).smaller {
            if readerModeEnabled { settings.readerModeFontSize = smaller }
            else { settings.articleFontSize = smaller }
            saveLocalSettings()
        }
    }

    /// Resets the article font size to the default (medium)
    func resetFontSize() {
        if readerModeEnabled { settings.readerModeFontSize = .medium }
        else { settings.articleFontSize = .medium }
        saveLocalSettings()
    }

    // MARK: - Archive

    func archiveOldArticlesIfEnabled() async {
        // Archiving deletes shared articles; the backend refuses a reader.
        guard settings.autoArchiveEnabled, account.isAdmin else { return }

        do {
            let result = try await apiClient.archiveOldArticles(
                days: settings.autoArchiveDays,
                keepBookmarked: settings.archiveKeepBookmarked,
                keepUnread: settings.archiveKeepUnread
            )

            if result.archivedCount > 0 {
                print("Archived \(result.archivedCount) old articles")
                await reloadArticles()
            }
        } catch {
            print("Failed to archive old articles: \(error)")
        }
    }
}
