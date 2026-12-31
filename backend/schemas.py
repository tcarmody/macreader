"""
Pydantic models for API request/response validation.
"""

import html
import re
from datetime import datetime
from enum import Enum
from pydantic import BaseModel, field_validator

from .database import DBArticle, DBFeed
from .database.models import DBNotificationRule, DBNotificationHistory, DBSavedSearch


def serialize_datetime(dt: datetime | None) -> str | None:
    """
    Serialize datetime to ISO format with UTC indicator.

    - Timezone-aware datetimes are converted to UTC with 'Z' suffix
    - Naive datetimes are assumed to be UTC (for backward compatibility)
    - Returns None if dt is None

    This ensures JavaScript's Date() constructor interprets timestamps correctly as UTC.
    """
    if dt is None:
        return None

    # If timezone-aware, convert to UTC and format with 'Z'
    if dt.tzinfo is not None:
        from datetime import timezone
        utc_dt = dt.astimezone(timezone.utc)
        return utc_dt.isoformat().replace('+00:00', 'Z')

    # For naive datetimes, assume UTC and add 'Z' suffix
    return dt.isoformat() + 'Z'


# ─────────────────────────────────────────────────────────────
# Article Schemas
# ─────────────────────────────────────────────────────────────

class RelatedLink(BaseModel):
    """A related article link from Exa neural search."""
    url: str
    title: str
    snippet: str = ""
    domain: str = ""
    published_date: str | None = None
    score: float | None = None


_IMG_TAG = re.compile(r"<img\b[^>]*>", re.IGNORECASE)
_IMG_SRC = re.compile(r"""\bsrc\s*=\s*["']([^"']+)["']""", re.IGNORECASE)
_IMG_TINY = re.compile(r"""\b(?:width|height)\s*=\s*["']?(\d+)""", re.IGNORECASE)


def _image_url(value: str | None) -> str | None:
    """An image address a client can load: absolute http(s), or None."""
    if not value:
        return None
    value = html.unescape(value.strip())
    if value.startswith("//"):
        value = "https:" + value
    if not value.lower().startswith(("https://", "http://")) or len(value) > 2000:
        return None
    return value


def lead_image(article: DBArticle) -> str | None:
    """
    The image to show with a story: the one its page declared (og:image, saved when the
    full text was fetched), else the first real image in its content. Images sized under
    32 pixels are skipped, since those are tracking pixels and icons.
    """
    if url := _image_url(getattr(article, "featured_image", None)):
        return url
    for tag in _IMG_TAG.findall(getattr(article, "content", None) or "")[:5]:
        if any(int(n) < 32 for n in _IMG_TINY.findall(tag)):
            continue
        if (src := _IMG_SRC.search(tag)) and (url := _image_url(src.group(1))):
            return url
    return None


class ArticleResponse(BaseModel):
    """Article for list view."""
    id: int
    feed_id: int
    url: str
    source_url: str | None = None  # Original URL for aggregator articles
    title: str
    summary_short: str | None
    is_read: bool
    is_bookmarked: bool
    published_at: str | None
    created_at: str

    # Useful metadata for list view
    reading_time_minutes: int | None = None
    author: str | None = None

    # Original feed name for archived articles (when feed was deleted but article preserved)
    feed_name: str | None = None

    # Sentence-length brief from article_briefs (shown in list preview when available)
    brief: str | None = None

    # Key points for list preview (first point shown instead of snippet when summarized)
    key_points: list[str] | None = None

    # AI enrichment counts for article list badges
    related_link_count: int = 0
    has_chat: bool = False

    # Featured (admin-curated, globally visible)
    is_featured: bool = False
    featured_at: str | None = None
    featured_note: str | None = None

    # When the article was sent to Composer; rows show a marker once it has been
    promoted_to_composer: str | None = None

    # The story's lead image (see lead_image), shown with Featured stories
    featured_image: str | None = None

    @classmethod
    def from_db(cls, article: DBArticle) -> "ArticleResponse":
        # Parse related_links JSON string to get count
        related_count = 0
        if article.related_links:
            import json as _json
            try:
                related_count = len(_json.loads(article.related_links))
            except Exception:
                pass

        return cls(
            id=article.id,
            feed_id=article.feed_id,
            url=article.url,
            source_url=article.source_url,
            title=article.title,
            summary_short=article.summary_short,
            is_read=article.is_read,
            is_bookmarked=article.is_bookmarked,
            published_at=serialize_datetime(article.published_at),
            created_at=serialize_datetime(article.created_at),
            reading_time_minutes=article.reading_time_minutes,
            author=article.author,
            feed_name=article.feed_name,
            brief=article.brief,
            key_points=article.key_points,
            related_link_count=related_count,
            has_chat=getattr(article, 'has_chat', False),
            is_featured=getattr(article, 'is_featured', False),
            featured_at=serialize_datetime(getattr(article, 'featured_at', None)),
            featured_note=getattr(article, 'featured_note', None),
            promoted_to_composer=serialize_datetime(getattr(article, 'promoted_to_composer', None)),
            featured_image=lead_image(article),
        )


class ArticleDetailResponse(BaseModel):
    """Article with full summary for detail view."""
    id: int
    feed_id: int
    url: str
    source_url: str | None = None  # Original URL for aggregator articles
    title: str
    content: str | None
    summary_short: str | None
    summary_full: str | None
    key_points: list[str] | None
    is_read: bool
    is_bookmarked: bool
    published_at: str | None
    created_at: str

    # Enhanced extraction metadata
    author: str | None = None
    reading_time_minutes: int | None = None
    word_count: int | None = None
    featured_image: str | None = None
    has_code_blocks: bool = False
    site_name: str | None = None

    # Original feed name for archived articles (when feed was deleted but article preserved)
    feed_name: str | None = None

    # Related links from Exa neural search
    related_links: list[RelatedLink] | None = None
    related_links_error: str | None = None
    summary_error: str | None = None  # why the last summarization attempt failed

    # Timestamp when promoted to Composer (None = not promoted)
    promoted_to_composer: str | None = None

    # Featured (admin-curated, globally visible)
    is_featured: bool = False
    featured_at: str | None = None
    featured_note: str | None = None

    @classmethod
    def from_db(cls, article: DBArticle) -> "ArticleDetailResponse":
        # Parse related links from JSON
        related_links = None
        if article.related_links:
            try:
                import json
                data = json.loads(article.related_links)
                if isinstance(data, dict) and "links" in data:
                    related_links = [RelatedLink(**link) for link in data["links"]]
            except (json.JSONDecodeError, TypeError, KeyError):
                pass  # Invalid JSON, skip

        return cls(
            id=article.id,
            feed_id=article.feed_id,
            url=article.url,
            source_url=article.source_url,
            title=article.title,
            content=article.content,
            summary_short=article.summary_short,
            summary_full=article.summary_full,
            key_points=article.key_points,
            is_read=article.is_read,
            is_bookmarked=article.is_bookmarked,
            published_at=serialize_datetime(article.published_at),
            created_at=serialize_datetime(article.created_at),
            author=article.author,
            reading_time_minutes=article.reading_time_minutes,
            word_count=article.word_count,
            featured_image=lead_image(article),
            has_code_blocks=article.has_code_blocks,
            site_name=article.site_name,
            feed_name=article.feed_name,
            related_links=related_links,
            related_links_error=article.related_links_error,
            summary_error=article.summary_error,
            promoted_to_composer=serialize_datetime(article.promoted_to_composer),
            is_featured=getattr(article, 'is_featured', False),
            featured_at=serialize_datetime(getattr(article, 'featured_at', None)),
            featured_note=getattr(article, 'featured_note', None),
        )


class FeatureArticleRequest(BaseModel):
    """Request to feature an article. Optional editorial note shown with the story."""
    note: str | None = None

    @field_validator("note")
    @classmethod
    def trim_and_validate_note(cls, v: str | None) -> str | None:
        if v is None:
            return None
        v = v.strip()
        if not v:
            return None
        if len(v) > 500:
            raise ValueError("Featured note must be 500 characters or fewer")
        return v


class ArticleGroupResponse(BaseModel):
    """A group of articles."""
    key: str
    label: str
    articles: list[ArticleResponse]


class GroupedArticlesResponse(BaseModel):
    """Response for grouped articles."""
    group_by: str
    groups: list[ArticleGroupResponse]


class BulkMarkReadRequest(BaseModel):
    """Request to mark multiple articles as read/unread."""
    article_ids: list[int]
    is_read: bool = True


class ExtractSourceResponse(BaseModel):
    """Response from source URL extraction."""
    success: bool
    source_url: str | None = None
    aggregator: str | None = None
    confidence: float = 0.0
    error: str | None = None


# ─────────────────────────────────────────────────────────────
# Feed Schemas
# ─────────────────────────────────────────────────────────────

class FeedResponse(BaseModel):
    """Feed for list view."""
    id: int
    url: str
    name: str
    category: str | None
    unread_count: int
    last_fetched: str | None
    fetch_error: str | None = None
    is_public: bool = False

    @classmethod
    def from_db(cls, feed: DBFeed) -> "FeedResponse":
        return cls(
            id=feed.id,
            url=feed.url,
            name=feed.name,
            category=feed.category,
            unread_count=feed.unread_count,
            last_fetched=serialize_datetime(feed.last_fetched),
            fetch_error=feed.fetch_error,
            is_public=feed.is_public
        )


class AddFeedRequest(BaseModel):
    """Request to add a new feed."""
    url: str
    name: str | None = None


class UpdateFeedRequest(BaseModel):
    """Request to update a feed."""
    name: str | None = None
    category: str | None = None
    is_public: bool | None = None


class BulkDeleteFeedsRequest(BaseModel):
    """Request to delete multiple feeds."""
    feed_ids: list[int]


class DiscoverFeedsRequest(BaseModel):
    """Request to discover feeds at a URL."""
    url: str


class DiscoveredFeed(BaseModel):
    """A single discovered feed candidate."""
    url: str
    title: str | None = None


class DiscoverFeedsResponse(BaseModel):
    """Response from feed discovery."""
    feeds: list[DiscoveredFeed]


# ─────────────────────────────────────────────────────────────
# Summarization Schemas
# ─────────────────────────────────────────────────────────────

class SummarizeRequest(BaseModel):
    """Request to summarize a URL."""
    url: str


class BatchSummarizeRequest(BaseModel):
    """Request to summarize multiple URLs."""
    urls: list[str]


class BatchSummarizeResult(BaseModel):
    """Result of a single URL summarization in a batch."""
    url: str
    success: bool
    title: str | None = None
    one_liner: str | None = None
    full_summary: str | None = None
    key_points: list[str] | None = None
    model_used: str | None = None
    cached: bool = False
    error: str | None = None


class BatchSummarizeResponse(BaseModel):
    """Response from batch summarization."""
    total: int
    successful: int
    failed: int
    results: list[BatchSummarizeResult]


# ─────────────────────────────────────────────────────────────
# Settings Schemas
# ─────────────────────────────────────────────────────────────

class SettingsResponse(BaseModel):
    """Application settings."""
    refresh_interval_minutes: int = 30
    auto_summarize: bool = False
    mark_read_on_open: bool = True
    default_model: str = "haiku"
    llm_provider: str = "anthropic"  # anthropic, openai, or google


class SettingsUpdateRequest(BaseModel):
    """Request to update settings."""
    refresh_interval_minutes: int | None = None
    auto_summarize: bool | None = None
    mark_read_on_open: bool | None = None
    default_model: str | None = None
    llm_provider: str | None = None


# ─────────────────────────────────────────────────────────────
# OPML Schemas
# ─────────────────────────────────────────────────────────────

class OPMLImportRequest(BaseModel):
    """Request to import feeds from OPML."""
    opml_content: str


class OPMLImportResult(BaseModel):
    """Result of importing a single feed from OPML."""
    url: str
    name: str | None
    success: bool
    error: str | None = None
    feed_id: int | None = None


class OPMLImportResponse(BaseModel):
    """Response from OPML import."""
    total: int
    imported: int
    skipped: int
    failed: int
    results: list[OPMLImportResult]


# ─────────────────────────────────────────────────────────────
# Standalone (Library) Schemas
# ─────────────────────────────────────────────────────────────

class AddStandaloneURLRequest(BaseModel):
    """Request to add a URL to the library."""
    url: str
    title: str | None = None


class StandaloneItemResponse(BaseModel):
    """Standalone item for list view."""
    id: int
    url: str
    title: str
    summary_short: str | None
    is_read: bool
    is_bookmarked: bool
    content_type: str | None  # url, pdf, docx, txt, md, html
    file_name: str | None
    created_at: str

    @classmethod
    def from_db(cls, article: DBArticle) -> "StandaloneItemResponse":
        return cls(
            id=article.id,
            url=article.url,
            title=article.title,
            summary_short=article.summary_short,
            is_read=article.is_read,
            is_bookmarked=article.is_bookmarked,
            content_type=article.content_type,
            file_name=article.file_name,
            created_at=serialize_datetime(article.created_at)
        )


class StandaloneItemDetailResponse(BaseModel):
    """Standalone item with full content for detail view."""
    id: int
    url: str
    title: str
    content: str | None
    summary_short: str | None
    summary_full: str | None
    key_points: list[str] | None
    is_read: bool
    is_bookmarked: bool
    content_type: str | None
    file_name: str | None
    created_at: str

    # Related links from Exa neural search
    related_links: list[RelatedLink] | None = None
    related_links_error: str | None = None
    summary_error: str | None = None  # why the last summarization attempt failed

    # ISO timestamp of when this item was promoted to Composer; null if not promoted
    promoted_to_composer: str | None = None

    # Set to True when the URL was already in the database and was bookmarked instead of added
    already_existed: bool = False

    @classmethod
    def from_db(cls, article: DBArticle, already_existed: bool = False) -> "StandaloneItemDetailResponse":
        # Parse related links from JSON
        related_links = None
        if article.related_links:
            try:
                import json
                data = json.loads(article.related_links)
                if isinstance(data, dict) and "links" in data:
                    related_links = [RelatedLink(**link) for link in data["links"]]
            except (json.JSONDecodeError, TypeError, KeyError):
                pass  # Invalid JSON, skip

        return cls(
            id=article.id,
            url=article.url,
            title=article.title,
            content=article.content,
            summary_short=article.summary_short,
            summary_full=article.summary_full,
            key_points=article.key_points,
            is_read=article.is_read,
            is_bookmarked=article.is_bookmarked,
            content_type=article.content_type,
            file_name=article.file_name,
            created_at=serialize_datetime(article.created_at),
            related_links=related_links,
            related_links_error=article.related_links_error,
            summary_error=article.summary_error,
            promoted_to_composer=serialize_datetime(article.promoted_to_composer),
            already_existed=already_existed,
        )


class StandaloneListResponse(BaseModel):
    """Response for list of standalone items."""
    items: list[StandaloneItemResponse]
    total: int


class LibraryStatsResponse(BaseModel):
    """Library statistics."""
    total_items: int
    by_type: dict[str, int]  # count by content_type


# ─────────────────────────────────────────────────────────────
# Newsletter Import Schemas
# ─────────────────────────────────────────────────────────────

class NewsletterImportResult(BaseModel):
    """Result of importing a single newsletter email."""
    success: bool
    title: str | None = None
    author: str | None = None
    item_id: int | None = None
    error: str | None = None


class NewsletterImportResponse(BaseModel):
    """Response from newsletter import."""
    total: int
    imported: int
    failed: int
    results: list[NewsletterImportResult]


# ─────────────────────────────────────────────────────────────
# Gmail IMAP Schemas
# ─────────────────────────────────────────────────────────────

class GmailAuthURLResponse(BaseModel):
    """Response containing Gmail OAuth authorization URL."""
    auth_url: str
    state: str


class GmailAuthCallbackRequest(BaseModel):
    """Request to complete Gmail OAuth flow."""
    code: str
    state: str


class GmailStatusResponse(BaseModel):
    """Gmail connection status."""
    connected: bool
    email: str | None = None
    monitored_label: str | None = None
    poll_interval_minutes: int = 30
    last_fetched_uid: int = 0
    is_polling_enabled: bool = True
    last_fetch: str | None = None


class GmailConfigUpdateRequest(BaseModel):
    """Request to update Gmail configuration."""
    monitored_label: str | None = None
    poll_interval_minutes: int | None = None
    is_enabled: bool | None = None
    reset_uid: bool = False  # Reset last_fetched_uid to 0 to re-fetch all emails


class GmailLabelResponse(BaseModel):
    """Response containing available Gmail labels."""
    labels: list[str]


class GmailFetchResponse(BaseModel):
    """Response from Gmail fetch operation."""
    success: bool
    imported: int = 0
    failed: int = 0
    skipped: int = 0
    errors: list[str] | None = None
    message: str | None = None


# ─────────────────────────────────────────────────────────────
# Authenticated Fetch Schemas
# ─────────────────────────────────────────────────────────────

class ExtractFromHTMLRequest(BaseModel):
    """Request to extract article content from pre-fetched HTML.

    Used when the client fetches the page (e.g., with browser cookies)
    and sends the HTML to the backend for content extraction.
    """
    html: str
    url: str  # The URL the HTML was fetched from (for context)


# ─────────────────────────────────────────────────────────────
# Notification Schemas
# ─────────────────────────────────────────────────────────────

class NotificationRuleResponse(BaseModel):
    """Notification rule for display."""
    id: int
    name: str
    feed_id: int | None
    feed_name: str | None = None  # Populated by API
    keyword: str | None
    author: str | None
    priority: str
    enabled: bool
    created_at: str

    @classmethod
    def from_db(
        cls, rule: DBNotificationRule, feed_name: str | None = None
    ) -> "NotificationRuleResponse":
        return cls(
            id=rule.id,
            name=rule.name,
            feed_id=rule.feed_id,
            feed_name=feed_name,
            keyword=rule.keyword,
            author=rule.author,
            priority=rule.priority,
            enabled=rule.enabled,
            created_at=serialize_datetime(rule.created_at),
        )


class CreateNotificationRuleRequest(BaseModel):
    """Request to create a notification rule."""
    name: str
    feed_id: int | None = None
    keyword: str | None = None
    author: str | None = None
    priority: str = "normal"


class UpdateNotificationRuleRequest(BaseModel):
    """Request to update a notification rule."""
    name: str | None = None
    feed_id: int | None = None
    clear_feed: bool = False
    keyword: str | None = None
    clear_keyword: bool = False
    author: str | None = None
    clear_author: bool = False
    priority: str | None = None
    enabled: bool | None = None


class NotificationHistoryResponse(BaseModel):
    """Notification history entry."""
    id: int
    article_id: int
    article_title: str | None = None  # Populated by API
    rule_id: int | None
    rule_name: str | None = None  # Populated by API
    notified_at: str
    dismissed: bool

    @classmethod
    def from_db(
        cls,
        history: DBNotificationHistory,
        article_title: str | None = None,
        rule_name: str | None = None,
    ) -> "NotificationHistoryResponse":
        return cls(
            id=history.id,
            article_id=history.article_id,
            article_title=article_title,
            rule_id=history.rule_id,
            rule_name=rule_name,
            notified_at=serialize_datetime(history.notified_at),
            dismissed=history.dismissed,
        )


class NotificationMatchResponse(BaseModel):
    """Article that matched notification rules during refresh."""
    article_id: int
    article_title: str
    feed_id: int
    rule_id: int
    rule_name: str
    priority: str
    match_reason: str


class PendingNotificationsResponse(BaseModel):
    """Response containing articles that triggered notifications."""
    count: int
    notifications: list[NotificationMatchResponse]


# ─────────────────────────────────────────────────────────────
# Reading Statistics Schemas
# ─────────────────────────────────────────────────────────────

class TimePeriod(BaseModel):
    """Time period specification."""
    type: str  # 'rolling' or 'calendar'
    value: str  # '7d', '30d', '90d' for rolling; 'week', 'month', 'year' for calendar


class SummarizationStatsResponse(BaseModel):
    """Summarization statistics."""
    total_articles: int
    summarized_articles: int
    summarization_rate: float  # percentage (0.0 to 1.0)
    model_breakdown: dict[str, int]  # model_name -> count
    avg_per_day: float
    avg_per_week: float
    period_start: str | None
    period_end: str


class TopicInfo(BaseModel):
    """Single topic info."""
    label: str
    count: int
    article_ids: list[int] | None = None


class TopicTrend(BaseModel):
    """Topic with frequency data."""
    topic_hash: str
    label: str
    total_count: int
    cluster_count: int


class TopicStatsResponse(BaseModel):
    """Topic statistics."""
    current_topics: list[TopicInfo]
    topic_trends: list[TopicTrend]
    most_common: list[TopicInfo]


class ReadingActivityStats(BaseModel):
    """Reading activity statistics."""
    articles_read: int
    total_reading_time_minutes: int
    avg_reading_time_minutes: float
    bookmarks_added: int
    read_by_day: dict[str, int]  # date -> count
    read_by_feed: dict[str, int]  # feed_name -> count


class ReadingStatsResponse(BaseModel):
    """Complete reading statistics response."""
    period: TimePeriod
    period_start: str
    period_end: str
    summarization: SummarizationStatsResponse
    topics: TopicStatsResponse
    reading: ReadingActivityStats


class TopicClusteringResponse(BaseModel):
    """Response from topic clustering."""
    topics: list[TopicInfo]
    total_articles: int
    persisted: bool


class TopicTrendsResponse(BaseModel):
    """Response with topic trends."""
    trends: list[TopicTrend]
    days: int


# ─────────────────────────────────────────────────────────────
# Chat Schemas (for article summary refinement and Q&A)
# ─────────────────────────────────────────────────────────────

class ChatMessageRequest(BaseModel):
    """Request to send a chat message."""
    message: str


class ChatMessageResponse(BaseModel):
    """Single chat message."""
    id: int
    role: str  # 'user' or 'assistant'
    content: str
    model_used: str | None = None
    created_at: str

    @classmethod
    def from_db(cls, msg: "DBChatMessage") -> "ChatMessageResponse":
        return cls(
            id=msg.id,
            role=msg.role,
            content=msg.content,
            model_used=msg.model_used,
            created_at=serialize_datetime(msg.created_at),
        )


class ChatHistoryResponse(BaseModel):
    """Chat history for an article."""
    article_id: int
    messages: list[ChatMessageResponse]
    has_chat: bool = True


# Import at module level to avoid circular imports
from .database.models import DBChatMessage  # noqa: E402


# ─── Brief Generator schemas ─────────────────────────────────────────────────

class BriefLength(str, Enum):
    SENTENCE = "sentence"
    SHORT = "short"
    PARAGRAPH = "paragraph"


class BriefTone(str, Enum):
    NEUTRAL = "neutral"
    OPINIONATED = "opinionated"
    ANALYTICAL = "analytical"


class BriefRequest(BaseModel):
    length: BriefLength = BriefLength.SHORT
    tone: BriefTone = BriefTone.NEUTRAL


class BriefResponse(BaseModel):
    article_id: int
    length: str
    tone: str
    content: str
    model_used: str | None = None
    cached: bool = False


class BatchBriefRequest(BaseModel):
    article_ids: list[int]
    length: BriefLength = BriefLength.SHORT
    tone: BriefTone = BriefTone.NEUTRAL

    @field_validator("article_ids")
    @classmethod
    def limit_batch_size(cls, v: list[int]) -> list[int]:
        if len(v) > 20:
            raise ValueError("Maximum 20 articles per batch request")
        if len(v) == 0:
            raise ValueError("At least one article_id is required")
        return v


class BatchBriefResult(BaseModel):
    article_id: int
    success: bool
    content: str | None = None
    model_used: str | None = None
    cached: bool = False
    error: str | None = None


class BatchBriefResponse(BaseModel):
    total: int
    successful: int
    failed: int
    results: list[BatchBriefResult]


# ─── Story Group schemas ──────────────────────────────────────────────────────

class StoryGroupMemberResponse(BaseModel):
    id: int
    title: str
    url: str
    source: str | None = None       # site_name or feed_name
    published_at: str | None = None
    summary_short: str | None = None
    word_count: int | None = None


class StoryGroupResponse(BaseModel):
    id: int
    label: str
    representative: StoryGroupMemberResponse
    members: list[StoryGroupMemberResponse]
    member_count: int
    period_start: str
    period_end: str


# ─────────────────────────────────────────────────────────────
# Auto-Digest Schemas
# ─────────────────────────────────────────────────────────────

class DigestArticleResponse(BaseModel):
    id: int
    title: str
    url: str
    source: str | None = None
    published_at: str | None = None
    brief: str
    story_group_size: int = 1   # >1 means duplicate coverage was collapsed


class DigestSectionResponse(BaseModel):
    label: str
    articles: list[DigestArticleResponse]


class AutoDigestResponse(BaseModel):
    period: str
    period_start: str
    period_end: str
    title: str
    intro: str
    sections: list[DigestSectionResponse]
    story_count: int
    word_count: int
    format: str
    raw: str
    cached: bool
    # "ready", or "preparing": the digest is being built in the background; ask again
    status: str = "ready"


# ─────────────────────────────────────────────────────────────
# Saved Search Schemas
# ─────────────────────────────────────────────────────────────

class SavedSearchResponse(BaseModel):
    id: int
    name: str
    query: str
    include_summaries: bool
    last_used_at: str | None
    created_at: str

    @classmethod
    def from_db(cls, s: DBSavedSearch) -> "SavedSearchResponse":
        return cls(
            id=s.id,
            name=s.name,
            query=s.query,
            include_summaries=s.include_summaries,
            last_used_at=serialize_datetime(s.last_used_at),
            created_at=serialize_datetime(s.created_at),
        )


class SavedSearchCreate(BaseModel):
    name: str
    query: str
    include_summaries: bool = True
