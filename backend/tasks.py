"""
Background tasks for feed fetching and article summarization.
"""

import asyncio
import logging
import os
from typing import TYPE_CHECKING
import re
from bs4 import BeautifulSoup

from .config import state
from .services.summarizer_selection import select_summarizer

if TYPE_CHECKING:
    from .summarizer import Summarizer
from .source_extractor import SourceExtractor
from .notification_service import NotificationService, NotificationMatch

logger = logging.getLogger(__name__)

# How many feeds a full refresh fetches at once. The server is one uvicorn worker, so this
# bounds outbound connections and memory, not CPU: parsing and extraction run on threads.
REFRESH_CONCURRENCY = int(os.getenv("REFRESH_CONCURRENCY", "6"))
# How many full-text article fetches run at once across the whole refresh, so one large
# feed of summary-only items can't open dozens of connections.
ARTICLE_FETCH_CONCURRENCY = int(os.getenv("ARTICLE_FETCH_CONCURRENCY", "4"))


def _is_usable_content(content: str) -> bool:
    """
    Check if content is usable for summarization.

    Returns False if content is just aggregator redirect links or
    other non-article content.
    """
    if not content or len(content.strip()) < 50:
        return False

    # Parse HTML to extract text
    soup = BeautifulSoup(content, "html.parser")
    text = soup.get_text(separator=" ", strip=True)

    # Check if mostly just links (common with Google News aggregator content)
    links = soup.find_all("a")
    if links:
        # Calculate ratio of link text to total text
        link_text = " ".join(a.get_text(strip=True) for a in links)
        if len(link_text) > len(text) * 0.8:
            return False

    # Check for very short text content after stripping HTML
    if len(text) < 100:
        return False

    # Check if content looks like a news aggregator list (numbered headlines)
    # Pattern: lots of short lines that look like headlines
    lines = [line.strip() for line in text.split("\n") if line.strip()]
    if len(lines) > 3:
        short_lines = sum(1 for line in lines if len(line) < 100)
        if short_lines > len(lines) * 0.8:
            # Most lines are short, check if they're numbered/bulleted
            numbered = sum(1 for line in lines if re.match(r"^\d+[\.\)]\s", line))
            if numbered > len(lines) * 0.5:
                return False

    return True


def _fetch_content_sync(url: str) -> str | None:
    """Synchronously fetch content from a URL using the configured fetcher."""
    if not state.fetcher:
        return None

    try:
        # Run async fetch in a new event loop
        loop = asyncio.new_event_loop()
        asyncio.set_event_loop(loop)
        try:
            result = loop.run_until_complete(state.fetcher.fetch(url))
            return result.content if result.content else None
        finally:
            loop.close()
    except Exception as e:
        print(f"Failed to fetch content from {url}: {e}")
        return None


def _extract_source_sync(url: str, content: str) -> str | None:
    """Synchronously extract source URL from aggregator content."""
    extractor = SourceExtractor()
    if not extractor.is_aggregator(url):
        return None

    try:
        loop = asyncio.new_event_loop()
        asyncio.set_event_loop(loop)
        try:
            result = loop.run_until_complete(extractor.extract(url, content))
            return result.source_url
        finally:
            loop.close()
    except Exception as e:
        print(f"Failed to extract source URL from {url}: {e}")
        return None


def describe_summary_error(error: Exception, provider_name: str) -> str:
    """A short message for the client; the full traceback stays in the logs."""
    text = str(error)
    status = getattr(error, "status_code", None) or getattr(error, "code", None)
    lowered = text.lower()
    label = {"anthropic": "Anthropic", "openai": "OpenAI", "google": "Google"}.get(
        provider_name, provider_name
    )
    if status in (401, 403) or "authentication" in lowered or "api key not valid" in lowered:
        return f"{label} rejected the server's API key. Check {provider_name.upper()}_API_KEY on the backend."
    if status == 429 or "rate limit" in lowered or "quota" in lowered:
        return f"{label} rate limit or quota reached. Try again later."
    if type(error).__name__ == "RefusalError":
        return f"{label} declined to summarize this article."
    return f"Summarization with {label} failed: {text[:300]}"


def summarize_article(
    article_id: int,
    content: str,
    url: str,
    title: str,
    summarizer: "Summarizer | None" = None,
):
    """
    Background task to summarize an article (sync version for BackgroundTasks).

    `summarizer` is the one the request chose (see summarizer_selection); with
    none, the `llm_provider` setting decides. A failure is stored in
    articles.summary_error, which clients poll alongside the summary.
    """
    if not state.db:
        return
    summarizer = summarizer or select_summarizer()
    if not summarizer:
        print(f"Summarizer not configured for article {article_id}")
        state.db.set_summary_error(article_id, "Summarization is not configured on the server.")
        return

    def fail(message: str):
        print(f"Article {article_id}: {message}")
        state.db.set_summary_error(article_id, message)

    # First check: basic content existence
    if not content or len(content.strip()) < 50:
        fail("Not enough article content to summarize.")
        return

    # Second check: is the content actually usable (not just aggregator links)?
    working_content = content
    if not _is_usable_content(content):
        print(f"Article {article_id} content appears to be aggregator links, trying to fetch real content")

        # Try to get source URL and fetch real content
        source_url = _extract_source_sync(url, content)
        if source_url:
            print(f"Article {article_id}: Found source URL {source_url}")
            fetched = _fetch_content_sync(source_url)
            if fetched and _is_usable_content(fetched):
                working_content = fetched
                # Update the article with fetched content
                state.db.update_article_content(article_id, fetched)
                state.db.update_article_source_url(article_id, source_url)
                print(f"Article {article_id}: Fetched content from source URL")
            else:
                fail("Couldn't fetch usable content from the source article.")
                return
        else:
            # Try fetching directly from the original URL
            fetched = _fetch_content_sync(url)
            if fetched and _is_usable_content(fetched):
                working_content = fetched
                state.db.update_article_content(article_id, fetched)
                print(f"Article {article_id}: Fetched content from original URL")
            else:
                fail("The article content is only links, so there's nothing to summarize. Try Fetch Source Article first.")
                return

    try:
        print(f"Starting summarization for article {article_id}")
        summary = summarizer.summarize(working_content, url, title)
        state.db.update_summary(
            article_id=article_id,
            summary_short=summary.one_liner,
            summary_full=summary.full_summary,
            key_points=summary.key_points,
            model_used=summary.model_used.value
        )
        print(f"Successfully summarized article {article_id}")
    except Exception as e:
        print(f"Error summarizing article {article_id} with {summarizer.provider.name}: {e}")
        import traceback
        traceback.print_exc()
        state.db.set_summary_error(article_id, describe_summary_error(e, summarizer.provider.name))


def fetch_related_links_task(article_id: int):
    """Background task to fetch related links for an article (sync version for BackgroundTasks)."""
    if not state.exa_service or not state.db:
        print(f"Exa service not configured for article {article_id}")
        return

    try:
        print(f"Fetching related links for article {article_id}")

        # Get article from database
        article = state.db.get_article(article_id)
        if not article:
            print(f"Article {article_id} not found")
            return

        # Fetch related links using Exa service
        links = state.exa_service.fetch_related_links(article, num_results=5)

        # Store results as JSON
        import json
        from datetime import datetime

        related_links_json = json.dumps({
            "links": links,
            "fetched_at": datetime.now().isoformat(),
            "source": "exa"
        })

        # Also store extracted keywords if they were generated during query construction
        # The extract_keywords_llm function caches keywords in the article object
        from .services.related_links import extract_keywords_llm
        keywords = None
        if article.content and not article.key_points:
            # Keywords may have been extracted during query construction
            keywords = extract_keywords_llm(article, state.provider)

        # Update database (clear any previous error on success)
        with state.db._connection.conn() as conn:
            if keywords:
                keywords_json = json.dumps(keywords)
                conn.execute(
                    "UPDATE articles SET related_links = ?, extracted_keywords = ?, related_links_error = NULL WHERE id = ?",
                    (related_links_json, keywords_json, article_id)
                )
            else:
                conn.execute(
                    "UPDATE articles SET related_links = ?, related_links_error = NULL WHERE id = ?",
                    (related_links_json, article_id)
                )

        print(f"Successfully fetched {len(links)} related links for article {article_id}")

    except Exception as e:
        error_message = str(e)
        print(f"Error fetching related links for article {article_id}: {error_message}")
        import traceback
        traceback.print_exc()

        # Store the error in the database so the frontend can display it
        try:
            with state.db._connection.conn() as conn:
                conn.execute(
                    "UPDATE articles SET related_links_error = ? WHERE id = ?",
                    (error_message, article_id)
                )
        except Exception as db_error:
            print(f"Failed to store error in database: {db_error}")


async def enrich_featured_article_task(article_id: int) -> None:
    """Run all available optional enrichments for a Featured article.

    Idempotent — each step skips work that's already done. Steps run sequentially
    so the brief can use a fresh summary and the related-links query can use the
    extracted keywords. Each step swallows its own errors so a downstream failure
    doesn't block earlier successes.
    """
    import asyncio

    if not state.db:
        return
    article = state.db.get_article(article_id)
    if not article:
        return

    # 1. Summarize (handles content fetching internally if needed)
    if not article.summary_full and select_summarizer() and article.content:
        url_for_summary = article.source_url or article.url
        try:
            await asyncio.to_thread(
                summarize_article,
                article_id,
                article.content,
                url_for_summary,
                article.title,
            )
        except Exception as e:
            print(f"[featured-enrich {article_id}] summarize failed: {e}")
        article = state.db.get_article(article_id) or article

    # 2. Related links via Exa
    if state.exa_service and not article.related_links:
        try:
            await asyncio.to_thread(fetch_related_links_task, article_id)
        except Exception as e:
            print(f"[featured-enrich {article_id}] related links failed: {e}")
        article = state.db.get_article(article_id) or article

    # 3. Sentence-length neutral brief (used as the list-preview blurb)
    if state.brief_generator and not state.db.briefs.get(article_id, "sentence", "neutral"):
        source_text = article.summary_full or article.content or ""
        if len(source_text.strip()) >= 50:
            try:
                from .services.brief_generator import BriefLength, BriefTone
                brief = await state.brief_generator.generate(
                    article_id=article_id,
                    title=article.title or "",
                    content=source_text,
                    length=BriefLength.SENTENCE,
                    tone=BriefTone.NEUTRAL,
                )
                state.db.briefs.upsert(
                    article_id=article_id,
                    length=brief.length.value,
                    tone=brief.tone.value,
                    content=brief.content,
                    model_used=brief.model_used,
                )
            except Exception as e:
                print(f"[featured-enrich {article_id}] brief failed: {e}")


async def refresh_all_feeds():
    """Background task to refresh all feeds."""
    if not state.db or not state.feed_parser:
        return

    state.refresh_in_progress = True
    state.last_refresh_notifications = []  # Clear previous notifications
    try:
        feeds = state.db.get_feeds()
        feed_slots = asyncio.Semaphore(REFRESH_CONCURRENCY)
        article_slots = asyncio.Semaphore(ARTICLE_FETCH_CONCURRENCY)

        async def refresh(feed) -> list[NotificationMatch]:
            async with feed_slots:
                return await refresh_single_feed(feed.id, feed.url, article_slots)

        # refresh_single_feed records its own errors, so one feed failing can't
        # stop the others; results come back in feed order.
        for matches in await asyncio.gather(*(refresh(feed) for feed in feeds)):
            state.last_refresh_notifications.extend(matches)
    finally:
        state.refresh_in_progress = False


async def refresh_single_feed(
    feed_id: int,
    feed_url: str,
    article_slots: asyncio.Semaphore | None = None,
) -> list[NotificationMatch]:
    """Refresh a single feed. Returns notification matches."""
    if not state.db or not state.feed_parser:
        return []

    # Skip newsletter feeds - they're fetched via Gmail, not RSS
    if feed_url.startswith("newsletter://"):
        logger.debug("Skipping newsletter feed %s: %s", feed_id, feed_url)
        return []

    try:
        feed = await state.feed_parser.fetch(feed_url)
        matches = await fetch_feed_articles(feed_id, feed, article_slots)
        await asyncio.to_thread(state.db.update_feed_fetched, feed_id)
        return matches
    except Exception as e:
        await asyncio.to_thread(state.db.update_feed_fetched, feed_id, error=str(e))
        logger.warning("Error refreshing feed %s: %s", feed_id, e)
        return []


def _new_items(items: list) -> list:
    """The feed's items that aren't stored yet, each once, in feed order. Touches the database."""
    unique = []
    seen: set[str] = set()
    for item in items:
        if not item.url or item.url in seen:
            continue
        seen.add(item.url)
        unique.append(item)
    if not unique:
        return []
    known = state.db.existing_article_urls([item.url for item in unique])
    return [item for item in unique if item.url not in known]


def _store_article(
    feed_id: int,
    item,
    result,
    notification_service: NotificationService,
) -> tuple[int | None, str | None, NotificationMatch | None]:
    """
    Store one new article and check it against the notification rules.

    All of this is blocking database and search-index work, so a refresh runs it on a worker
    thread. Returns the article's id (None if it was already there), the content stored, and
    the notification match if a rule matched.
    """
    content = item.content
    reading_time = None
    word_count = None
    featured_image = None
    has_code_blocks = False
    site_name = None

    if result is not None:
        content = result.content
        # Extract enhanced metadata from fetcher result
        reading_time = result.reading_time_minutes
        word_count = result.word_count
        featured_image = result.featured_image
        has_code_blocks = result.has_code_blocks
        site_name = result.site_name

    # Add article (with source_url if available from aggregator)
    article_id = state.db.add_article(
        feed_id=feed_id,
        url=item.url,
        title=item.title,
        content=content,
        author=item.author,
        published_at=item.published,
        source_url=item.source_url,
        reading_time_minutes=reading_time,
        word_count=word_count,
        featured_image=featured_image,
        has_code_blocks=has_code_blocks,
        site_name=site_name,
    )

    match = None
    if article_id:
        # Check for notification rules match
        article = state.db.get_article(article_id)
        if article:
            match = notification_service.evaluate_and_record(article)
            if match:
                logger.info("Notification match for article %s: %s", article_id, match.match_reason)
    return article_id, content, match


async def fetch_feed_articles(
    feed_id: int,
    feed,
    article_slots: asyncio.Semaphore | None = None,
) -> list[NotificationMatch]:
    """
    Add articles from a parsed feed to the database.

    Full text for summary-only items is fetched concurrently, bounded by
    `article_slots` (shared across a full refresh).

    Database and search-index writes block, so none of them run on the event loop: a feed
    with 60 new articles used to hold it for seconds, with every other request waiting. The
    new-item check is one query on a worker thread, and each article is stored on a worker
    thread, one after another within a feed. Feeds refreshing at once can write at the same
    time; SQLite makes its writers take turns, and so does `SearchIndex`.

    Returns a list of NotificationMatch objects for articles that matched
    notification rules (for the caller to handle, e.g., send to client).
    """
    if not state.db or not state.fetcher:
        return []

    notification_matches: list[NotificationMatch] = []
    notification_service = NotificationService(state.db)
    slots = article_slots or asyncio.Semaphore(ARTICLE_FETCH_CONCURRENCY)

    new_items = await asyncio.to_thread(_new_items, feed.items)
    if not new_items:
        return []

    async def full_text(item):
        """The fetcher's result for a summary-only item, or None to keep the feed's text."""
        if len(item.content) >= 500 or not state.fetcher:
            return None
        async with slots:
            try:
                return await state.fetcher.fetch(item.url)
            except Exception as e:
                logger.debug("Full-text fetch failed for %s: %s", item.url, e)
                return None  # Use feed content as fallback

    fetched = await asyncio.gather(*(full_text(item) for item in new_items))

    # Auto-summarize only if setting is enabled and API key configured
    auto_summarize = (
        await asyncio.to_thread(state.db.get_setting, "auto_summarize", "false")
    ).lower() == "true"
    summarizer = await asyncio.to_thread(select_summarizer) if auto_summarize else None

    for item, result in zip(new_items, fetched):
        article_id, content, match = await asyncio.to_thread(
            _store_article, feed_id, item, result, notification_service
        )
        if match:
            notification_matches.append(match)

        if article_id and summarizer and content:
            try:
                summary = await summarizer.summarize_async(
                    content, item.url, item.title
                )
                await asyncio.to_thread(
                    state.db.update_summary,
                    article_id=article_id,
                    summary_short=summary.one_liner,
                    summary_full=summary.full_summary,
                    key_points=summary.key_points,
                    model_used=summary.model_used.value
                )
            except Exception as e:
                logger.warning("Error summarizing article %s: %s", item.url, e)
                await asyncio.to_thread(
                    state.db.set_summary_error,
                    article_id, describe_summary_error(e, summarizer.provider.name),
                )

    return notification_matches
