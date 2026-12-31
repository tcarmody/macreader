"""
Database facade - provides unified access to all repositories.

This class maintains backwards compatibility with the original monolithic Database class
while delegating to specialized repositories internally.
"""

from datetime import datetime
from pathlib import Path
from typing import TYPE_CHECKING

from .connection import DatabaseConnection
from .article_repository import ArticleRepository

if TYPE_CHECKING:
    from ..search import SearchIndex
from .brief_repository import BriefRepository
from .digest_repository import DigestRepository
from .story_group_repository import StoryGroupRepository
from .chat_repository import ChatRepository
from .feed_repository import FeedRepository
from .library_repository import LibraryRepository
from .settings_repository import SettingsRepository
from .gmail_repository import GmailRepository
from .notification_repository import NotificationRepository
from .statistics_repository import StatisticsRepository
from .user_repository import UserRepository
from .user_article_state_repository import UserArticleStateRepository
from .saved_search_repository import SavedSearchRepository
from .critic_repository import CriticRepository
from .models import DBArticle, DBFeed, DBNotificationRule, DBNotificationHistory


class Database:
    """
    Unified database access facade.

    Provides backwards-compatible API while using repository pattern internally.

    Multi-user support:
    - User accounts are managed via `users` repository
    - Per-user article state (read/bookmark) via `user_state` repository
    - Library items are per-user (filtered by user_id)
    - Feeds and articles are shared across all users
    """

    # Constants for standalone feed
    STANDALONE_FEED_URL = LibraryRepository.STANDALONE_FEED_URL
    STANDALONE_FEED_NAME = LibraryRepository.STANDALONE_FEED_NAME

    def __init__(self, db_path: Path):
        self._connection = DatabaseConnection(db_path)
        self._search: "SearchIndex | None" = None

        # Initialize repositories
        self.articles = ArticleRepository(self._connection)
        self.feeds = FeedRepository(self._connection)
        self.library = LibraryRepository(self._connection)
        self.settings = SettingsRepository(self._connection)
        self.gmail = GmailRepository(self._connection)
        self.notifications = NotificationRepository(self._connection)
        self.statistics = StatisticsRepository(self._connection)

        # Multi-user support repositories
        self.users = UserRepository(self._connection)
        self.user_state = UserArticleStateRepository(self._connection)

        # Chat repository for article discussions
        self.chat = ChatRepository(self._connection)

        # Newsletter brief repository
        self.briefs = BriefRepository(self._connection)

        # Story group repository (same-event deduplication)
        self.story_groups = StoryGroupRepository(self._connection)

        # Digest repository (assembled auto-digests)
        self.digests = DigestRepository(self._connection)

        # Saved search repository (per-user persistent queries)
        self.saved_searches = SavedSearchRepository(self._connection)

        # What the summarizer's critic pass did (GET /statistics/critic)
        self.critic = CriticRepository(self._connection)

    def set_search(self, search: "SearchIndex"):
        """Attach the Tantivy search index. Called once after startup rebuild."""
        self._search = search

    def search_index_doc_count(self) -> int | None:
        """Documents currently in the Tantivy index, or None if Tantivy is unavailable."""
        return self._search.count() if self._search else None

    def count_articles(self) -> int:
        """Total rows in the articles table (everything the search index covers)."""
        with self._connection.conn() as conn:
            return conn.execute("SELECT COUNT(*) FROM articles").fetchone()[0]

    def rebuild_search_index(self) -> int:
        """Wipe and rebuild the Tantivy index from all articles. Returns the doc
        count (-1 if Tantivy is unavailable). Safe to run in a worker thread."""
        if not self._search:
            return -1
        # Stream rows from the cursor (don't fetchall) so we never hold all
        # article content in memory at once — rebuild() iterates as it writes.
        with self._connection.conn() as conn:
            cursor = conn.execute(
                "SELECT id, feed_id, title, content, summary_full, summary_short FROM articles"
            )
            return self._search.rebuild(cursor)

    # ─────────────────────────────────────────────────────────────
    # Feed operations (delegated to FeedRepository)
    # ─────────────────────────────────────────────────────────────

    def add_feed(self, url: str, name: str, category: str | None = None) -> int:
        return self.feeds.add(url, name, category)

    def get_feed(self, feed_id: int, user_id: int | None = None) -> DBFeed | None:
        return self.feeds.get(feed_id, user_id)

    def get_feeds(self, user_id: int | None = None, admin: bool = True) -> list[DBFeed]:
        return self.feeds.get_all(user_id, admin)

    def get_visible_feed_ids(self, admin: bool) -> set[int] | None:
        """Feed IDs visible to the caller, or None when unrestricted (admin)."""
        return self.feeds.get_visible_feed_ids(admin)

    def update_feed(
        self,
        feed_id: int,
        name: str | None = None,
        category: str | None = None,
        clear_category: bool = False,
        is_public: bool | None = None
    ):
        return self.feeds.update(feed_id, name, category, clear_category, is_public)

    def update_feed_fetched(self, feed_id: int, error: str | None = None):
        return self.feeds.update_fetched(feed_id, error)

    def delete_feed(self, feed_id: int):
        if self._search:
            ids_before = self.articles.get_ids_for_feed(feed_id)
        self.feeds.delete(feed_id)
        if self._search and ids_before:
            # Only remove articles that were actually deleted (not moved to Archive)
            still_exist = self.articles.filter_existing_ids(ids_before)
            gone = [i for i in ids_before if i not in still_exist]
            self._search.delete_many(gone)

    def bulk_delete_feeds(self, feed_ids: list[int]):
        if self._search and feed_ids:
            ids_before = self.articles.get_ids_for_feeds(feed_ids)
        self.feeds.bulk_delete(feed_ids)
        if self._search and feed_ids and ids_before:
            still_exist = self.articles.filter_existing_ids(ids_before)
            gone = [i for i in ids_before if i not in still_exist]
            self._search.delete_many(gone)

    def get_or_create_newsletter_feed(
        self,
        sender_email: str,
        sender_name: str,
        newsletter_name: str | None = None
    ) -> int:
        """Get or create a feed for a newsletter sender."""
        return self.feeds.get_or_create_newsletter_feed(
            sender_email, sender_name, newsletter_name
        )

    def is_newsletter_feed(self, feed_id: int) -> bool:
        """Check if a feed is a newsletter feed."""
        return self.feeds.is_newsletter_feed(feed_id)

    # ─────────────────────────────────────────────────────────────
    # Standalone (Library) operations (delegated to LibraryRepository)
    # Library items are per-user - all methods require user_id
    # ─────────────────────────────────────────────────────────────

    def get_or_create_standalone_feed(self) -> int:
        return self.library.get_or_create_feed()

    def add_standalone_item(
        self,
        user_id: int,
        url: str,
        title: str,
        content: str | None = None,
        content_type: str = "url",
        file_name: str | None = None,
        file_path: str | None = None,
        author: str | None = None,
        published_at: datetime | None = None,
    ) -> int | None:
        article_id = self.library.add(
            user_id, url, title, content, content_type,
            file_name, file_path, author, published_at
        )
        if article_id and self._search:
            self._search.add(article_id, self.library.feed_id, title, content, None, None)
        return article_id

    def get_standalone_items(
        self,
        user_id: int,
        content_type: str | None = None,
        bookmarked_only: bool = False,
        limit: int = 100,
        offset: int = 0,
        search: str | None = None
    ) -> list[DBArticle]:
        return self.library.get_all(user_id, content_type, bookmarked_only, limit, offset, search)

    def get_standalone_count(self, user_id: int) -> int:
        return self.library.get_count(user_id)

    def get_standalone_item(self, user_id: int, article_id: int) -> DBArticle | None:
        return self.library.get_item(user_id, article_id)

    # Alias for routes that use get_library_item
    def get_library_item(self, user_id: int, article_id: int) -> DBArticle | None:
        return self.library.get_item(user_id, article_id)

    def delete_standalone_item(self, user_id: int, article_id: int) -> bool:
        deleted = self.library.delete(user_id, article_id)
        if deleted and self._search:
            self._search.delete(article_id)
        # A saved feed article only leaves the library; the article stays.
        return deleted or self.library.unsave(user_id, article_id)

    def save_to_library(self, user_id: int, article_id: int) -> bool:
        """Save a feed article to the user's library. True if newly saved."""
        return self.library.save(user_id, article_id)

    def is_standalone_feed(self, feed_id: int) -> bool:
        return self.library.is_standalone_feed(feed_id)

    def verify_library_ownership(self, user_id: int, article_id: int) -> bool:
        return self.library.verify_ownership(user_id, article_id)

    # ─────────────────────────────────────────────────────────────
    # Article operations (delegated to ArticleRepository)
    # Read/bookmark state is per-user via user_state repository
    # ─────────────────────────────────────────────────────────────

    def add_article(
        self,
        feed_id: int,
        url: str,
        title: str,
        content: str | None = None,
        author: str | None = None,
        published_at: datetime | None = None,
        content_hash: str | None = None,
        source_url: str | None = None,
        reading_time_minutes: int | None = None,
        word_count: int | None = None,
        featured_image: str | None = None,
        has_code_blocks: bool = False,
        site_name: str | None = None,
    ) -> int | None:
        article_id = self.articles.add(
            feed_id, url, title, content, author, published_at,
            content_hash, source_url, reading_time_minutes, word_count,
            featured_image, has_code_blocks, site_name
        )
        if article_id and self._search:
            self._search.add(article_id, feed_id, title, content, None, None)
        return article_id

    def get_articles(
        self,
        user_id: int,
        feed_id: int | None = None,
        category: str | None = None,
        unread_only: bool = False,
        bookmarked_only: bool = False,
        featured_only: bool = False,
        summarized_only: bool | None = None,
        sort_by: str = "newest",
        limit: int = 50,
        offset: int = 0,
        admin: bool = True
    ) -> list[DBArticle]:
        return self.articles.get_many(
            user_id=user_id,
            feed_id=feed_id,
            category=category,
            unread_only=unread_only,
            bookmarked_only=bookmarked_only,
            featured_only=featured_only,
            summarized_only=summarized_only,
            sort_by=sort_by,
            limit=limit,
            offset=offset,
            admin=admin,
        )

    def feature_article(self, article_id: int, user_id: int, note: str | None = None) -> bool:
        """Mark an article as featured (admin only). Enforces 32-cap; returns False if not found."""
        return self.articles.feature(article_id, user_id, note)

    def unfeature_article(self, article_id: int) -> bool:
        return self.articles.unfeature(article_id)

    def count_featured_articles(self) -> int:
        return self.articles.count_featured()

    def get_article(self, article_id: int) -> DBArticle | None:
        return self.articles.get(article_id)

    def get_article_with_state(self, article_id: int, user_id: int) -> DBArticle | None:
        """Get article with user-specific read/bookmark state."""
        return self.articles.get_with_user_state(article_id, user_id)

    # Alias for service layer compatibility
    def get_article_with_user_state(self, article_id: int, user_id: int) -> DBArticle | None:
        """Get article with user-specific read/bookmark state."""
        return self.articles.get_with_user_state(article_id, user_id)

    def get_article_by_url(self, url: str) -> DBArticle | None:
        return self.articles.get_by_url(url)

    def existing_article_urls(self, urls: list[str]) -> set[str]:
        """Which of these URLs are already stored (a feed refresh's new-item check)."""
        return self.articles.existing_urls(urls)

    def get_articles_since(
        self,
        since: datetime,
        feed_ids: list[int] | None = None,
        limit: int = 300,
        admin: bool = True,
        until: datetime | None = None,
    ) -> list[DBArticle]:
        """Fetch recent shared RSS articles for story-group detection (no user state)."""
        return self.articles.get_shared_since(since, feed_ids, limit, admin, until=until)

    def update_article_content(self, article_id: int, content: str):
        self.articles.update_content(article_id, content)
        if self._search:
            article = self.articles.get(article_id)
            if article:
                self._search.update(
                    article_id, article.feed_id or 0,
                    article.title, content,
                    article.summary_full, article.summary_short,
                )

    def update_article_source_url(self, article_id: int, source_url: str):
        return self.articles.update_source_url(article_id, source_url)

    def set_summary_error(self, article_id: int, error: str | None):
        self.articles.set_summary_error(article_id, error)

    def update_summary(
        self,
        article_id: int,
        summary_short: str,
        summary_full: str,
        key_points: list[str],
        model_used: str
    ):
        self.articles.update_summary(article_id, summary_short, summary_full, key_points, model_used)
        if self._search:
            article = self.articles.get(article_id)
            if article:
                self._search.update(
                    article_id, article.feed_id or 0,
                    article.title, article.content,
                    summary_full, summary_short,
                )

    # Per-user article state operations (delegated to UserArticleStateRepository)
    def mark_read(self, user_id: int, article_id: int, is_read: bool = True):
        return self.user_state.mark_read(user_id, article_id, is_read)

    def toggle_bookmark(self, user_id: int, article_id: int) -> bool:
        return self.user_state.toggle_bookmark(user_id, article_id)

    def bulk_mark_read(self, user_id: int, article_ids: list[int], is_read: bool = True):
        return self.user_state.bulk_mark_read(user_id, article_ids, is_read)

    def mark_feed_read(self, user_id: int, feed_id: int, is_read: bool = True) -> int:
        return self.user_state.mark_feed_read(user_id, feed_id, is_read)

    def mark_all_read(self, user_id: int, is_read: bool = True) -> int:
        return self.user_state.mark_all_read(user_id, is_read)

    def search(
        self,
        query: str,
        limit: int = 20,
        include_summaries: bool = True,
        visible_feed_ids: set[int] | None = None
    ) -> list[DBArticle]:
        """Full-text search. When visible_feed_ids is provided (non-admin), results
        are restricted to those feeds plus any featured article."""
        # Only use Tantivy when it actually has documents — an empty or
        # not-yet-rebuilt index would otherwise return zero results instead of
        # falling back to the (in-sync) FTS5 index.
        if self._search and self._search.count() > 0:
            # Over-fetch when filtering so the post-filter still returns up to `limit`.
            raw_limit = limit if visible_feed_ids is None else limit * 4
            ids = self._search.search(query, raw_limit)
            results = self.articles.get_by_ids(ids)
        else:
            # FTS5 fallback when Tantivy is unavailable or empty.
            results = self.articles.search(query, limit, include_summaries=include_summaries)

        if visible_feed_ids is not None:
            results = [
                a for a in results
                if a.feed_id in visible_feed_ids or getattr(a, "is_featured", False)
            ][:limit]
        return results

    def get_duplicate_articles(self) -> list[tuple[str, list[DBArticle]]]:
        return self.articles.get_duplicates()

    def get_duplicate_article_ids(self) -> set[int]:
        return self.articles.get_duplicate_ids()

    def archive_old_articles(self, days: int = 30) -> int:
        if self._search:
            ids = self.articles.get_ids_for_archive(days)
        count = self.articles.archive_old(days)
        if self._search and ids:
            self._search.delete_many(ids)
        return count

    def get_article_stats(self, user_id: int) -> dict:
        return self.articles.get_stats(user_id)

    def get_unread_count(self, user_id: int, feed_id: int | None = None) -> int:
        return self.user_state.get_unread_count(user_id, feed_id)

    def get_articles_grouped_by_date(
        self,
        user_id: int,
        unread_only: bool = False,
        limit: int = 100,
        admin: bool = True
    ) -> dict[str, list[DBArticle]]:
        return self.articles.get_grouped_by_date(user_id, unread_only, limit, admin)

    def get_articles_grouped_by_feed(
        self,
        user_id: int,
        unread_only: bool = False,
        limit: int = 100,
        admin: bool = True
    ) -> dict[int, list[DBArticle]]:
        return self.articles.get_grouped_by_feed(user_id, unread_only, limit, admin)

    # ─────────────────────────────────────────────────────────────
    # Settings operations (delegated to SettingsRepository)
    # ─────────────────────────────────────────────────────────────

    def get_setting(self, key: str, default: str | None = None) -> str | None:
        return self.settings.get(key, default)

    def set_setting(self, key: str, value: str):
        return self.settings.set(key, value)

    def get_all_settings(self) -> dict[str, str]:
        return self.settings.get_all()

    # ─────────────────────────────────────────────────────────────
    # Gmail operations (delegated to GmailRepository)
    # ─────────────────────────────────────────────────────────────

    def save_gmail_config(
        self,
        email: str,
        access_token: str,
        refresh_token: str,
        token_expires_at: datetime,
        monitored_label: str = "Newsletters",
        poll_interval_minutes: int = 30,
    ) -> int:
        return self.gmail.save_config(
            email, access_token, refresh_token, token_expires_at,
            monitored_label, poll_interval_minutes
        )

    def get_gmail_config(self) -> dict | None:
        return self.gmail.get_config()

    def update_gmail_tokens(
        self,
        access_token: str,
        refresh_token: str,
        expires_at: datetime,
    ):
        return self.gmail.update_tokens(access_token, refresh_token, expires_at)

    def update_gmail_config(
        self,
        monitored_label: str | None = None,
        poll_interval_minutes: int | None = None,
        is_enabled: bool | None = None,
    ):
        return self.gmail.update_config(monitored_label, poll_interval_minutes, is_enabled)

    def update_gmail_last_fetched_uid(self, uid: int):
        return self.gmail.update_last_fetched_uid(uid)

    def delete_gmail_config(self):
        return self.gmail.delete_config()

    # ─────────────────────────────────────────────────────────────
    # Notification operations (delegated to NotificationRepository)
    # ─────────────────────────────────────────────────────────────

    def add_notification_rule(
        self,
        name: str,
        feed_id: int | None = None,
        keyword: str | None = None,
        author: str | None = None,
        priority: str = "normal",
    ) -> int:
        return self.notifications.add_rule(name, feed_id, keyword, author, priority)

    def get_notification_rule(self, rule_id: int) -> DBNotificationRule | None:
        return self.notifications.get_rule(rule_id)

    def get_notification_rules(
        self, enabled_only: bool = False
    ) -> list[DBNotificationRule]:
        return self.notifications.get_all_rules(enabled_only)

    def get_notification_rules_for_feed(
        self, feed_id: int
    ) -> list[DBNotificationRule]:
        return self.notifications.get_rules_for_feed(feed_id)

    def update_notification_rule(
        self,
        rule_id: int,
        name: str | None = None,
        feed_id: int | None = None,
        clear_feed: bool = False,
        keyword: str | None = None,
        clear_keyword: bool = False,
        author: str | None = None,
        clear_author: bool = False,
        priority: str | None = None,
        enabled: bool | None = None,
    ):
        return self.notifications.update_rule(
            rule_id, name, feed_id, clear_feed, keyword,
            clear_keyword, author, clear_author, priority, enabled
        )

    def delete_notification_rule(self, rule_id: int):
        return self.notifications.delete_rule(rule_id)

    def add_notification_history(
        self, article_id: int, rule_id: int | None = None
    ) -> int:
        return self.notifications.add_history(article_id, rule_id)

    def get_notification_history(
        self,
        limit: int = 50,
        offset: int = 0,
        include_dismissed: bool = False
    ) -> list[DBNotificationHistory]:
        return self.notifications.get_history(limit, offset, include_dismissed)

    def was_article_notified(self, article_id: int) -> bool:
        return self.notifications.was_notified(article_id)

    def dismiss_notification(self, history_id: int):
        return self.notifications.dismiss_notification(history_id)

    def dismiss_all_notifications(self):
        return self.notifications.dismiss_all()

    def clear_old_notification_history(self, days: int = 30):
        return self.notifications.clear_old_history(days)
