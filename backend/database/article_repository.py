"""
Article repository - CRUD operations for articles.
"""

import json
from datetime import datetime, timedelta

from .connection import DatabaseConnection
from .converters import row_to_article
from .models import DBArticle


class ArticleRepository:
    """Repository for article operations."""

    # Explicit column list for articles table, excluding is_read/is_bookmarked/read_at/bookmarked_at
    # which are now stored in user_article_state. This prevents column name conflicts when
    # joining with user_article_state and using COALESCE for per-user state.
    #
    # feed_name is derived from the feeds table (LEFT JOIN feeds fj) because the
    # denormalized articles.feed_name column is never populated on insert. Callers
    # using ARTICLE_COLUMNS must include `LEFT JOIN feeds fj ON fj.id = a.feed_id`.
    ARTICLE_COLUMNS = """
        a.id, a.feed_id, a.url, a.title, a.author, a.content, a.content_hash,
        a.summary_short, a.summary_full, a.key_points, a.model_used, a.summarized_at,
        a.published_at, a.created_at, a.source_url, a.content_type, a.file_name,
        a.file_path, a.reading_time_minutes, a.word_count, a.featured_image,
        a.has_code_blocks, a.site_name, a.user_id,
        COALESCE(a.feed_name, fj.name) AS feed_name, a.related_links,
        a.extracted_keywords, a.related_links_error, a.summary_error, a.promoted_to_composer,
        a.is_featured, a.featured_at, a.featured_by_user_id, a.featured_note
    """.strip()

    def __init__(self, db: DatabaseConnection):
        self._db = db

    def add(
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
        """Add a new article. Returns article ID or None if duplicate."""
        with self._db.conn() as conn:
            try:
                cursor = conn.execute(
                    """INSERT INTO articles
                       (feed_id, url, title, content, author, published_at, content_hash, source_url,
                        reading_time_minutes, word_count, featured_image, has_code_blocks, site_name)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (feed_id, url, title, content, author,
                     published_at.isoformat() if published_at else None,
                     content_hash, source_url,
                     reading_time_minutes, word_count, featured_image, has_code_blocks, site_name)
                )
                return cursor.lastrowid
            except Exception:
                # Duplicate URL
                return None

    def get(self, article_id: int) -> DBArticle | None:
        """Get single article by ID (without user-specific state)."""
        with self._db.conn() as conn:
            row = conn.execute(
                "SELECT * FROM articles WHERE id = ?", (article_id,)
            ).fetchone()
            return row_to_article(row) if row else None

    def get_with_user_state(self, article_id: int, user_id: int) -> DBArticle | None:
        """Get single article by ID with user-specific read/bookmark state."""
        with self._db.conn() as conn:
            row = conn.execute(f"""
                SELECT {self.ARTICLE_COLUMNS},
                       COALESCE(uas.is_read, 0) as is_read,
                       COALESCE(uas.is_bookmarked, 0) as is_bookmarked,
                       uas.read_at,
                       uas.bookmarked_at
                FROM articles a
                LEFT JOIN feeds fj ON fj.id = a.feed_id
                LEFT JOIN user_article_state uas
                    ON a.id = uas.article_id AND uas.user_id = ?
                WHERE a.id = ?
            """, (user_id, article_id)).fetchone()
            return row_to_article(row) if row else None

    def get_by_url(self, url: str) -> DBArticle | None:
        """Get article by URL."""
        with self._db.conn() as conn:
            row = conn.execute(
                "SELECT * FROM articles WHERE url = ?", (url,)
            ).fetchone()
            return row_to_article(row) if row else None

    def existing_urls(self, urls: list[str]) -> set[str]:
        """Which of these URLs already have an article. One connection, however many URLs."""
        found: set[str] = set()
        with self._db.conn() as conn:
            for start in range(0, len(urls), 500):  # stay under SQLite's variable limit
                chunk = urls[start:start + 500]
                marks = ",".join("?" * len(chunk))
                rows = conn.execute(
                    f"SELECT url FROM articles WHERE url IN ({marks})", chunk
                )
                found.update(row["url"] for row in rows)
        return found

    # Valid sort options mapped to SQL ORDER BY clauses
    # Note: is_read now comes from user_article_state via COALESCE
    SORT_OPTIONS = {
        "newest": "a.published_at DESC NULLS LAST, a.created_at DESC",
        "oldest": "a.published_at ASC NULLS LAST, a.created_at ASC",
        "unread_first": "COALESCE(uas.is_read, 0) ASC, a.published_at DESC NULLS LAST, a.created_at DESC",
        "title_asc": "a.title ASC",
        "title_desc": "a.title DESC",
        "featured": "a.featured_at DESC NULLS LAST",
    }

    # Maximum number of articles that can be Featured at once. Older entries are evicted.
    FEATURED_MAX = 32

    def get_many(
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
        """
        Get articles with optional filters, including per-user read/bookmark state.

        Args:
            user_id: The user ID for per-user state lookup
            feed_id: Optional feed ID to filter by
            unread_only: Only return unread articles (per user's state)
            bookmarked_only: Only return bookmarked articles (per user's state)
            summarized_only: Filter by summarization status
            sort_by: Sort order
            limit: Maximum number of articles to return
            offset: Number of articles to skip
            admin: When False, restrict to public feeds; featured articles are
                always visible regardless of feed visibility (the allowlist rule).
        """
        # Join with user_article_state for per-user read/bookmark status
        # Also LEFT JOIN article_briefs for the sentence-length neutral brief used in list preview
        # Use COALESCE to default to 0 (unread) when no state record exists
        # Note: We use explicit column list (ARTICLE_COLUMNS) instead of a.* to avoid
        # column name conflicts with the old is_read/is_bookmarked columns in articles table
        query = f"""
            SELECT {self.ARTICLE_COLUMNS},
                   COALESCE(uas.is_read, 0) as is_read,
                   COALESCE(uas.is_bookmarked, 0) as is_bookmarked,
                   uas.read_at,
                   uas.bookmarked_at,
                   ab.content AS brief,
                   EXISTS(SELECT 1 FROM article_chats ac WHERE ac.article_id = a.id AND ac.user_id = ?) AS has_chat
            FROM articles a
            LEFT JOIN feeds fj ON fj.id = a.feed_id
            LEFT JOIN user_article_state uas
                ON uas.article_id = a.id AND uas.user_id = ?
            LEFT JOIN article_briefs ab
                ON ab.article_id = a.id AND ab.length = 'sentence' AND ab.tone = 'neutral'
            WHERE a.user_id IS NULL
        """
        # Two user_id params: one for EXISTS(article_chats), one for user_article_state JOIN
        params: list = [user_id, user_id]

        # Non-admin allowlist: only articles from public feeds, plus any featured
        # article (so curated items from private feeds still surface on the web).
        if not admin:
            query += """ AND (
                EXISTS(SELECT 1 FROM feeds f WHERE f.id = a.feed_id AND COALESCE(f.is_public, 0) = 1)
                OR COALESCE(a.is_featured, 0) = 1
            )"""

        if feed_id is not None:
            query += " AND a.feed_id = ?"
            params.append(feed_id)
        if category is not None:
            # Bucket filter (e.g. "Companies", "Research") — fj is the feeds join.
            query += " AND fj.category = ?"
            params.append(category)
        if unread_only:
            query += " AND COALESCE(uas.is_read, 0) = 0"
        if bookmarked_only:
            query += " AND COALESCE(uas.is_bookmarked, 0) = 1"
        if featured_only:
            query += " AND COALESCE(a.is_featured, 0) = 1"
            sort_by = "featured"
        if summarized_only is True:
            query += " AND a.summary_full IS NOT NULL"
        elif summarized_only is False:
            query += " AND a.summary_full IS NULL"

        # Use validated sort option or default to newest
        order_clause = self.SORT_OPTIONS.get(sort_by, self.SORT_OPTIONS["newest"])
        query += f" ORDER BY {order_clause} LIMIT ? OFFSET ?"
        params.extend([limit, offset])

        with self._db.conn() as conn:
            rows = conn.execute(query, params).fetchall()
            return [row_to_article(row) for row in rows]

    def get_shared_since(
        self,
        since: datetime,
        feed_ids: list[int] | None = None,
        limit: int = 300,
        admin: bool = True,
        until: datetime | None = None,
    ) -> list[DBArticle]:
        """Fetch recent shared RSS articles (no per-user state needed).

        Returns articles where user_id IS NULL (shared RSS, not library items),
        published or created on or after `since`. Used by story group detection
        and the auto-digest. When admin is False, restricts to public feeds plus
        featured articles (the non-admin allowlist).
        """
        query = f"""
            SELECT {self.ARTICLE_COLUMNS},
                   0 AS is_read, 0 AS is_bookmarked,
                   NULL AS read_at, NULL AS bookmarked_at
            FROM articles a
            LEFT JOIN feeds fj ON fj.id = a.feed_id
            WHERE a.user_id IS NULL
              AND (
                  (a.published_at IS NOT NULL AND a.published_at >= ?)
                  OR (a.published_at IS NULL AND a.created_at >= ?)
              )
        """
        params: list = [since.isoformat(), since.isoformat()]

        if until is not None:
            query += " AND COALESCE(a.published_at, a.created_at) < ?"
            params.append(until.isoformat())

        if not admin:
            query += """ AND (
                EXISTS(SELECT 1 FROM feeds f WHERE f.id = a.feed_id AND COALESCE(f.is_public, 0) = 1)
                OR COALESCE(a.is_featured, 0) = 1
            )"""

        if feed_ids:
            placeholders = ",".join("?" * len(feed_ids))
            query += f" AND a.feed_id IN ({placeholders})"
            params.extend(feed_ids)

        query += " ORDER BY COALESCE(a.published_at, a.created_at) DESC LIMIT ?"
        params.append(limit)

        with self._db.conn() as conn:
            rows = conn.execute(query, params).fetchall()
            return [row_to_article(row) for row in rows]

    def update_content(self, article_id: int, content: str):
        """Update article content."""
        with self._db.conn() as conn:
            conn.execute(
                "UPDATE articles SET content = ? WHERE id = ?",
                (content, article_id)
            )

    def set_featured_image_if_missing(self, article_id: int, featured_image: str):
        """Save a story's lead image, unless it already has one."""
        with self._db.conn() as conn:
            conn.execute(
                """UPDATE articles SET featured_image = ?
                   WHERE id = ? AND (featured_image IS NULL OR featured_image = '')""",
                (featured_image, article_id)
            )

    def update_source_url(self, article_id: int, source_url: str):
        """Update article source URL (for aggregator articles)."""
        with self._db.conn() as conn:
            conn.execute(
                "UPDATE articles SET source_url = ? WHERE id = ?",
                (source_url, article_id)
            )

    def mark_promoted_to_composer(
        self, article_id: int, when: datetime | None = None
    ) -> None:
        """Stamp article as promoted to Composer."""
        ts = (when or datetime.now()).isoformat()
        with self._db.conn() as conn:
            conn.execute(
                "UPDATE articles SET promoted_to_composer = ? WHERE id = ?",
                (ts, article_id),
            )

    def update_summary(
        self,
        article_id: int,
        summary_short: str,
        summary_full: str,
        key_points: list[str],
        model_used: str
    ):
        """Update article summary."""
        with self._db.conn() as conn:
            conn.execute(
                """UPDATE articles SET
                   summary_short = ?, summary_full = ?, key_points = ?,
                   model_used = ?, summarized_at = ?, summary_error = NULL
                   WHERE id = ?""",
                (summary_short, summary_full, json.dumps(key_points),
                 model_used, datetime.now().isoformat(), article_id)
            )

    def set_summary_error(self, article_id: int, error: str | None):
        """Record why summarization failed, or clear it with None."""
        with self._db.conn() as conn:
            conn.execute(
                "UPDATE articles SET summary_error = ? WHERE id = ?",
                (error[:1000] if error else None, article_id),
            )

    # Note: mark_read, toggle_bookmark, bulk_mark_read, mark_feed_read, mark_all_read
    # have been moved to UserArticleStateRepository for per-user state management

    @staticmethod
    def _hydrate_with_feed_name(row) -> DBArticle:
        """row_to_article + fall back to the joined feeds.name (aliased
        resolved_feed_name) when the denormalized articles.feed_name is null.
        Used by `SELECT *` paths that can't alias feed_name without colliding."""
        art = row_to_article(row)
        if not art.feed_name:
            try:
                art.feed_name = row["resolved_feed_name"]
            except (IndexError, KeyError):
                pass
        return art

    def get_by_ids(self, ids: list[int]) -> list[DBArticle]:
        """Fetch articles by IDs, preserving the given order. Missing IDs are silently skipped."""
        if not ids:
            return []
        placeholders = ",".join("?" * len(ids))
        with self._db.conn() as conn:
            rows = conn.execute(
                f"""SELECT a.*, fj.name AS resolved_feed_name
                    FROM articles a
                    LEFT JOIN feeds fj ON fj.id = a.feed_id
                    WHERE a.id IN ({placeholders})""", ids
            ).fetchall()
        article_map = {row["id"]: self._hydrate_with_feed_name(row) for row in rows}
        return [article_map[i] for i in ids if i in article_map]

    def get_ids_for_archive(self, days: int) -> list[int]:
        """Return IDs of articles that archive_old(days) would delete."""
        cutoff = (datetime.now() - timedelta(days=days)).isoformat()
        with self._db.conn() as conn:
            rows = conn.execute(
                """SELECT id FROM articles
                   WHERE user_id IS NULL
                     AND (published_at < ? OR (published_at IS NULL AND created_at < ?))""",
                (cutoff, cutoff)
            ).fetchall()
            return [row["id"] for row in rows]

    def get_ids_for_feed(self, feed_id: int) -> list[int]:
        """Return all article IDs belonging to a feed."""
        with self._db.conn() as conn:
            rows = conn.execute(
                "SELECT id FROM articles WHERE feed_id = ?", (feed_id,)
            ).fetchall()
            return [row["id"] for row in rows]

    def get_ids_for_feeds(self, feed_ids: list[int]) -> list[int]:
        """Return all article IDs belonging to any of the given feeds."""
        if not feed_ids:
            return []
        placeholders = ",".join("?" * len(feed_ids))
        with self._db.conn() as conn:
            rows = conn.execute(
                f"SELECT id FROM articles WHERE feed_id IN ({placeholders})", feed_ids
            ).fetchall()
            return [row["id"] for row in rows]

    def filter_existing_ids(self, ids: list[int]) -> set[int]:
        """Return only the IDs from the given list that still exist in the database."""
        if not ids:
            return set()
        placeholders = ",".join("?" * len(ids))
        with self._db.conn() as conn:
            rows = conn.execute(
                f"SELECT id FROM articles WHERE id IN ({placeholders})", ids
            ).fetchall()
            return {row["id"] for row in rows}

    def search(self, query: str, limit: int = 20, include_summaries: bool = True) -> list[DBArticle]:
        """Full-text search across articles (FTS5)."""
        with self._db.conn() as conn:
            # When excluding summaries, restrict to title and content columns only
            if include_summaries:
                fts_query = query
            else:
                escaped = query.replace('"', '""')
                fts_query = f'title: "{escaped}" OR content: "{escaped}"'
            rows = conn.execute("""
                SELECT a.*, fj.name AS resolved_feed_name
                FROM articles a
                JOIN articles_fts fts ON a.id = fts.rowid
                LEFT JOIN feeds fj ON fj.id = a.feed_id
                WHERE articles_fts MATCH ?
                ORDER BY rank
                LIMIT ?
            """, (fts_query, limit)).fetchall()
            return [self._hydrate_with_feed_name(row) for row in rows]

    def get_duplicates(self) -> list[tuple[str, list[DBArticle]]]:
        """Find articles with duplicate content_hash across different feeds."""
        with self._db.conn() as conn:
            hash_rows = conn.execute("""
                SELECT content_hash, COUNT(*) as cnt
                FROM articles
                WHERE content_hash IS NOT NULL AND content_hash != ''
                GROUP BY content_hash
                HAVING cnt > 1
                ORDER BY cnt DESC
            """).fetchall()

            duplicates = []
            for hash_row in hash_rows:
                content_hash = hash_row["content_hash"]
                article_rows = conn.execute(
                    "SELECT * FROM articles WHERE content_hash = ? ORDER BY published_at DESC",
                    (content_hash,)
                ).fetchall()
                articles = [row_to_article(row) for row in article_rows]
                duplicates.append((content_hash, articles))

            return duplicates

    def get_duplicate_ids(self) -> set[int]:
        """Get IDs of duplicate articles (keeping the oldest/first one)."""
        duplicates = self.get_duplicates()
        ids_to_hide = set()

        for _, articles in duplicates:
            if len(articles) <= 1:
                continue
            sorted_articles = sorted(
                articles,
                key=lambda a: a.published_at or a.created_at
            )
            for article in sorted_articles[1:]:
                ids_to_hide.add(article.id)

        return ids_to_hide

    def archive_old(
        self,
        days: int = 30,
    ) -> int:
        """
        Delete shared articles older than specified days.

        Only deletes shared articles (user_id IS NULL), not library items.
        Note: With per-user state, we can no longer filter by read/bookmarked
        status since different users have different states.

        Returns count deleted.
        """
        cutoff_date = (datetime.now() - timedelta(days=days)).isoformat()

        with self._db.conn() as conn:
            # Only delete shared articles, not library items
            query = """
                DELETE FROM articles
                WHERE user_id IS NULL
                  AND (published_at < ? OR (published_at IS NULL AND created_at < ?))
            """
            cursor = conn.execute(query, (cutoff_date, cutoff_date))
            return cursor.rowcount

    def get_stats(self, user_id: int) -> dict:
        """Get statistics about articles in the database for a user."""
        now = datetime.now()
        one_week_ago = (now - timedelta(days=7)).isoformat()
        one_month_ago = (now - timedelta(days=30)).isoformat()

        with self._db.conn() as conn:
            # Total shared articles
            total = conn.execute(
                "SELECT COUNT(*) as cnt FROM articles WHERE user_id IS NULL"
            ).fetchone()["cnt"]

            # Unread articles for this user
            unread = conn.execute("""
                SELECT COUNT(*) as cnt FROM articles a
                LEFT JOIN user_article_state uas
                    ON uas.article_id = a.id AND uas.user_id = ?
                WHERE a.user_id IS NULL
                  AND COALESCE(uas.is_read, 0) = 0
            """, (user_id,)).fetchone()["cnt"]

            # Bookmarked articles for this user
            bookmarked = conn.execute("""
                SELECT COUNT(*) as cnt FROM articles a
                LEFT JOIN user_article_state uas
                    ON uas.article_id = a.id AND uas.user_id = ?
                WHERE a.user_id IS NULL
                  AND COALESCE(uas.is_bookmarked, 0) = 1
            """, (user_id,)).fetchone()["cnt"]

            last_week = conn.execute(
                "SELECT COUNT(*) as cnt FROM articles WHERE user_id IS NULL AND (published_at >= ? OR (published_at IS NULL AND created_at >= ?))",
                (one_week_ago, one_week_ago)
            ).fetchone()["cnt"]

            last_month = conn.execute(
                "SELECT COUNT(*) as cnt FROM articles WHERE user_id IS NULL AND (published_at >= ? OR (published_at IS NULL AND created_at >= ?)) AND (published_at < ? OR (published_at IS NULL AND created_at < ?))",
                (one_month_ago, one_month_ago, one_week_ago, one_week_ago)
            ).fetchone()["cnt"]

            older_than_month = conn.execute(
                "SELECT COUNT(*) as cnt FROM articles WHERE user_id IS NULL AND (published_at < ? OR (published_at IS NULL AND created_at < ?))",
                (one_month_ago, one_month_ago)
            ).fetchone()["cnt"]

            oldest = conn.execute(
                "SELECT MIN(COALESCE(published_at, created_at)) as oldest FROM articles WHERE user_id IS NULL"
            ).fetchone()["oldest"]

            return {
                "total": total,
                "unread": unread,
                "bookmarked": bookmarked,
                "last_week": last_week,
                "last_month": last_month,
                "older_than_month": older_than_month,
                "oldest_article": oldest
            }

    # Note: get_unread_count has been moved to UserArticleStateRepository

    def get_grouped_by_date(
        self,
        user_id: int,
        unread_only: bool = False,
        limit: int = 100,
        admin: bool = True
    ) -> dict[str, list[DBArticle]]:
        """Get articles grouped by date (YYYY-MM-DD)."""
        articles = self.get_many(user_id=user_id, unread_only=unread_only, limit=limit, admin=admin)
        grouped: dict[str, list[DBArticle]] = {}
        for article in articles:
            date_key = (article.published_at or article.created_at).strftime("%Y-%m-%d")
            if date_key not in grouped:
                grouped[date_key] = []
            grouped[date_key].append(article)
        return grouped

    def feature(
        self,
        article_id: int,
        user_id: int,
        note: str | None = None,
    ) -> bool:
        """
        Mark an article as featured. If already featured, refresh the note + timestamp.

        Enforces a hard cap of FEATURED_MAX: when adding a new featured article would
        exceed the cap, the oldest featured entries are unfeatured (lowest featured_at
        first) until the count is back at the limit.

        Returns True if the article exists and was (re-)featured, False if not found.
        """
        now = datetime.now().isoformat()
        with self._db.conn() as conn:
            existing = conn.execute(
                "SELECT id, COALESCE(is_featured, 0) AS is_featured FROM articles WHERE id = ?",
                (article_id,),
            ).fetchone()
            if not existing:
                return False

            already_featured = bool(existing["is_featured"])
            conn.execute(
                """UPDATE articles
                   SET is_featured = 1,
                       featured_at = ?,
                       featured_by_user_id = ?,
                       featured_note = ?
                   WHERE id = ?""",
                (now, user_id, note, article_id),
            )

            if already_featured:
                return True

            # Evict oldest featured entries if we've exceeded the cap. We exclude the
            # article we just featured to make sure it's never the one removed.
            overflow_rows = conn.execute(
                """SELECT id FROM articles
                   WHERE COALESCE(is_featured, 0) = 1 AND id != ?
                   ORDER BY featured_at ASC NULLS FIRST
                   LIMIT MAX(0,
                       (SELECT COUNT(*) FROM articles WHERE COALESCE(is_featured, 0) = 1) - ?
                   )""",
                (article_id, self.FEATURED_MAX),
            ).fetchall()
            if overflow_rows:
                ids = [row["id"] for row in overflow_rows]
                placeholders = ",".join("?" * len(ids))
                conn.execute(
                    f"""UPDATE articles
                        SET is_featured = 0,
                            featured_at = NULL,
                            featured_by_user_id = NULL,
                            featured_note = NULL
                        WHERE id IN ({placeholders})""",
                    ids,
                )
            return True

    def unfeature(self, article_id: int) -> bool:
        """Unfeature an article. Returns True if the article exists, False otherwise."""
        with self._db.conn() as conn:
            existing = conn.execute(
                "SELECT id FROM articles WHERE id = ?", (article_id,)
            ).fetchone()
            if not existing:
                return False
            conn.execute(
                """UPDATE articles
                   SET is_featured = 0,
                       featured_at = NULL,
                       featured_by_user_id = NULL,
                       featured_note = NULL
                   WHERE id = ?""",
                (article_id,),
            )
            return True

    def count_featured(self) -> int:
        with self._db.conn() as conn:
            row = conn.execute(
                "SELECT COUNT(*) AS cnt FROM articles WHERE COALESCE(is_featured, 0) = 1"
            ).fetchone()
            return int(row["cnt"]) if row else 0

    def get_grouped_by_feed(
        self,
        user_id: int,
        unread_only: bool = False,
        limit: int = 100,
        admin: bool = True
    ) -> dict[int, list[DBArticle]]:
        """Get articles grouped by feed ID."""
        articles = self.get_many(user_id=user_id, unread_only=unread_only, limit=limit, admin=admin)
        grouped: dict[int, list[DBArticle]] = {}
        for article in articles:
            if article.feed_id not in grouped:
                grouped[article.feed_id] = []
            grouped[article.feed_id].append(article)
        return grouped
