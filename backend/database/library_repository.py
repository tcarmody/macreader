"""
Library repository - operations for standalone/library items.

Library items are per-user: each user has their own private library.
Items are stored in the articles table with user_id set to the owner.

A user can also save a feed article to their library. Article URLs are unique,
so there is no second copy: user_article_state.saved_to_library_at marks it,
and the library queries below include those articles alongside owned ones.
"""

from datetime import datetime

from .connection import DatabaseConnection
from .converters import row_to_article
from .models import DBArticle


class LibraryRepository:
    """Repository for per-user library items."""

    # Keep the standalone feed for backward compatibility during migration
    STANDALONE_FEED_URL = "local://standalone"
    STANDALONE_FEED_NAME = "Library"

    def __init__(self, db: DatabaseConnection):
        self._db = db
        self._feed_id: int | None = None  # Cached feed ID

    @property
    def feed_id(self) -> int:
        """Get the library feed ID, creating if needed. Cached after first access."""
        if self._feed_id is None:
            self._feed_id = self._ensure_feed_exists()
        return self._feed_id

    def _ensure_feed_exists(self) -> int:
        """Get or create the system feed for library items. Returns feed ID."""
        with self._db.conn() as conn:
            row = conn.execute(
                "SELECT id FROM feeds WHERE url = ?",
                (self.STANDALONE_FEED_URL,)
            ).fetchone()
            if row:
                return row["id"]

            cursor = conn.execute(
                "INSERT INTO feeds (url, name, category) VALUES (?, ?, ?)",
                (self.STANDALONE_FEED_URL, self.STANDALONE_FEED_NAME, "Library")
            )
            return cursor.lastrowid

    def get_or_create_feed(self) -> int:
        """Get the library feed ID. Deprecated: use feed_id property instead."""
        return self.feed_id

    # Library membership: an item the user owns, or a feed article they saved.
    # Queries alias articles as `a`; the join supplies `s` for the saved case.
    _LIBRARY_JOIN = (
        "LEFT JOIN user_article_state s"
        " ON s.article_id = a.id AND s.user_id = ? AND s.saved_to_library_at IS NOT NULL"
    )
    _IN_LIBRARY = "((a.feed_id = ? AND a.user_id = ?) OR s.article_id IS NOT NULL)"

    def _library_params(self, user_id: int) -> list:
        """Parameters for _LIBRARY_JOIN followed by _IN_LIBRARY."""
        return [user_id, self.feed_id, user_id]

    def add(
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
        """
        Add a library item for a user.

        Args:
            user_id: The owning user's ID
            url: URL of the item (or generated identifier for uploads)
            title: Title of the item
            content: Content text (optional)
            content_type: Type of content (url, pdf, docx, etc.)
            file_name: Original filename for uploads
            file_path: Local storage path for uploads
            author: Author name (optional)
            published_at: Publication date (optional, defaults to now)

        Returns:
            Item ID or None if duplicate URL for this user
        """
        feed_id = self.feed_id
        pub_date = published_at or datetime.now()

        with self._db.conn() as conn:
            # Check if user already has this URL
            existing = conn.execute(
                "SELECT id FROM articles WHERE user_id = ? AND url = ?",
                (user_id, url)
            ).fetchone()
            if existing:
                return None  # Duplicate for this user

            try:
                cursor = conn.execute(
                    """INSERT INTO articles
                       (feed_id, user_id, url, title, content, content_type,
                        file_name, file_path, author, published_at)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (feed_id, user_id, url, title, content, content_type,
                     file_name, file_path, author, pub_date.isoformat())
                )
                return cursor.lastrowid
            except Exception:
                return None

    def get_all(
        self,
        user_id: int,
        content_type: str | None = None,
        bookmarked_only: bool = False,
        limit: int = 100,
        offset: int = 0,
        search: str | None = None
    ) -> list[DBArticle]:
        """
        Get all library items for a user.

        Args:
            user_id: The user's ID
            content_type: Filter by content type (url, pdf, etc.)
            bookmarked_only: Only return bookmarked items
            limit: Maximum items to return
            offset: Number of items to skip
        """
        query = f"SELECT a.* FROM articles a {self._LIBRARY_JOIN} WHERE {self._IN_LIBRARY}"
        params: list = self._library_params(user_id)

        if content_type:
            query += " AND a.content_type = ?"
            params.append(content_type)
        if bookmarked_only:
            query += " AND a.is_bookmarked = 1"

        # Bind literal terms and escape LIKE metacharacters. Ownership remains
        # part of the query, including when only body or summary text matches.
        for term in (search or "").split():
            pattern = "%" + term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
            columns = ("a.title", "a.file_name", "a.content", "a.summary_short", "a.summary_full")
            query += " AND (" + " OR ".join(f"{column} LIKE ? ESCAPE '\\'" for column in columns) + ")"
            params.extend([pattern] * len(columns))

        query += " ORDER BY COALESCE(s.saved_to_library_at, a.created_at) DESC, a.id DESC LIMIT ? OFFSET ?"
        params.extend([limit, offset])

        with self._db.conn() as conn:
            rows = conn.execute(query, params).fetchall()
            return [row_to_article(row) for row in rows]

    def get_count(self, user_id: int) -> int:
        """Get count of library items for a user."""
        with self._db.conn() as conn:
            row = conn.execute(
                f"SELECT COUNT(*) as count FROM articles a {self._LIBRARY_JOIN} WHERE {self._IN_LIBRARY}",
                self._library_params(user_id)
            ).fetchone()
            return row["count"] if row else 0

    def get_item(self, user_id: int, article_id: int) -> DBArticle | None:
        """Get a specific library item (owned or saved), verifying access."""
        with self._db.conn() as conn:
            row = conn.execute(
                f"SELECT a.* FROM articles a {self._LIBRARY_JOIN} WHERE {self._IN_LIBRARY} AND a.id = ?",
                [*self._library_params(user_id), article_id]
            ).fetchone()
            return row_to_article(row) if row else None

    def delete(self, user_id: int, article_id: int) -> bool:
        """
        Delete a library item the user owns. Only the owner can delete.

        Returns True if deleted, False if not found or not owned. A saved feed
        article is not deleted here: see unsave().
        """
        feed_id = self.feed_id
        with self._db.conn() as conn:
            cursor = conn.execute(
                "DELETE FROM articles WHERE id = ? AND feed_id = ? AND user_id = ?",
                (article_id, feed_id, user_id)
            )
            return cursor.rowcount > 0

    def save(self, user_id: int, article_id: int) -> bool:
        """
        Save a feed article to the user's library.

        Returns True if it was newly saved, False if it was already saved.
        """
        with self._db.conn() as conn:
            conn.execute(
                "INSERT OR IGNORE INTO user_article_state (user_id, article_id) VALUES (?, ?)",
                (user_id, article_id)
            )
            cursor = conn.execute(
                """UPDATE user_article_state SET saved_to_library_at = ?
                   WHERE user_id = ? AND article_id = ? AND saved_to_library_at IS NULL""",
                (datetime.now().isoformat(), user_id, article_id)
            )
            return cursor.rowcount > 0

    def unsave(self, user_id: int, article_id: int) -> bool:
        """Remove a saved feed article from the user's library, keeping the article."""
        with self._db.conn() as conn:
            cursor = conn.execute(
                """UPDATE user_article_state SET saved_to_library_at = NULL
                   WHERE user_id = ? AND article_id = ? AND saved_to_library_at IS NOT NULL""",
                (user_id, article_id)
            )
            return cursor.rowcount > 0

    def is_standalone_feed(self, feed_id: int) -> bool:
        """Check if a feed ID is the library feed."""
        return feed_id == self.feed_id

    def verify_ownership(self, user_id: int, article_id: int) -> bool:
        """Check if an item is in the user's library (owned or saved)."""
        return self.get_item(user_id, article_id) is not None
