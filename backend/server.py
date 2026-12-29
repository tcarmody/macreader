"""
RSS Reader API Server

FastAPI application providing endpoints for:
- Article management (list, read, bookmark)
- Feed management (add, remove, refresh)
- Summarization
- Search
- Settings
"""

import asyncio
import logging
import os
import threading
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from starlette.middleware.sessions import SessionMiddleware

from . import house_style
from .config import config, state
from .database import Database
from .search import SearchIndex
from .cache import create_cache
from .feed_parser import FeedParser
from .fetcher import Fetcher
from .services.summarizer_selection import new_summarizer
from .services.auto_digest import AutoDigestService
from .services.brief_generator import BriefGenerator
from .services.story_groups import StoryGroupService
from .clustering import Clusterer
from dpcommon.llm import get_provider_from_env
from .routes import (
    articles_router,
    digest_router,
    feeds_router,
    summarization_router,
    misc_router,
    misc_public_router,
    standalone_router,
    notifications_router,
    statistics_router,
)
from .routes.gmail import router as gmail_router
from .routes.chat import router as chat_router
from .routes.admin import router as admin_router
from .services.chat_service import ChatService
from .rate_limit import setup_rate_limiting
from .oauth import router as oauth_router, setup_oauth
from .gmail import start_gmail_scheduler, stop_gmail_scheduler
from .services.digest_warmer import digest_warmer

logger = logging.getLogger(__name__)


# Strong references to fire-and-forget startup tasks (e.g. the search rebuild),
# so the event loop doesn't garbage-collect them mid-run.
_background_tasks: set = set()


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Initialize and cleanup application resources."""
    # Startup - skip if already initialized (e.g., by tests)
    if state.db is None:
        state.db = Database(config.DB_PATH)
        state.cache = create_cache(config.CACHE_DIR)

        # Say in the log whether summaries and briefs will get the style tool's fixes. Loading
        # the tool takes about a second, so it happens off the startup path: the health check
        # shouldn't wait on it.
        threading.Thread(
            target=lambda: logger.info(
                "Style fixes: %s", "on" if house_style.available() else "off"),
            name="style-tool-load", daemon=True,
        ).start()

        # Initialize Tantivy search index and attach it immediately. If it's
        # behind the DB we do NOT rebuild on startup by default: on a
        # capacity-constrained volume a large rebuild's transient index segments
        # can fill the disk and wedge SQLite, and a synchronous rebuild can also
        # exceed the health-check window. Search falls back to FTS5 whenever the
        # Tantivy index is empty, so it keeps working. Trigger a rebuild
        # explicitly via POST /admin/search/rebuild (or SEARCH_REBUILD_ON_START).
        search_path = config.DB_PATH.parent / "tantivy_index"
        try:
            search = SearchIndex(search_path)
            state.db.set_search(search)
            idx_count = search.count()
            art_count = state.db.count_articles()
            if idx_count >= art_count:
                logger.info("Search index ready: %d documents", idx_count)
            elif not config.SEARCH_REBUILD_ON_START:
                logger.warning(
                    "Search index behind (%d/%d docs) — using FTS5 fallback. "
                    "POST /admin/search/rebuild to populate Tantivy.",
                    idx_count, art_count,
                )
            else:
                logger.info(
                    "Search index behind (%d/%d docs) — rebuilding in background…",
                    idx_count, art_count,
                )

                async def _rebuild_search_index():
                    n = await asyncio.to_thread(state.db.rebuild_search_index)
                    if n < art_count:
                        logger.error(
                            "Search index rebuild incomplete: %d/%d docs", n, art_count
                        )
                    else:
                        logger.info("Search index rebuild complete: %d docs", n)

                # Keep a strong reference so the task isn't GC'd mid-rebuild.
                task = asyncio.create_task(_rebuild_search_index())
                _background_tasks.add(task)
                task.add_done_callback(_background_tasks.discard)
        except Exception:
            logger.exception("Failed to initialize search index — falling back to FTS5")
        state.feed_parser = FeedParser()
        state.fetcher = Fetcher()

        # Initialize enhanced fetcher if advanced features are enabled
        if config.ENABLE_JS_RENDER or config.ENABLE_ARCHIVE:
            try:
                from .advanced import EnhancedFetcher
                state.enhanced_fetcher = EnhancedFetcher(
                    enable_js_render=config.ENABLE_JS_RENDER,
                    enable_archive=config.ENABLE_ARCHIVE,
                    js_render_timeout=config.JS_RENDER_TIMEOUT,
                    archive_max_age_days=config.ARCHIVE_MAX_AGE_DAYS,
                )
                await state.enhanced_fetcher.start()
                logger.info(
                    f"Enhanced fetcher initialized (JS render: {config.ENABLE_JS_RENDER}, "
                    f"Archive: {config.ENABLE_ARCHIVE})"
                )
            except ImportError as e:
                logger.warning(f"Could not initialize enhanced fetcher: {e}")
            except Exception as e:
                logger.warning(f"Enhanced fetcher initialization failed: {e}")

        # Initialize LLM provider (supports Anthropic, OpenAI, Google)
        state.provider = get_provider_from_env(
            anthropic_key=config.ANTHROPIC_API_KEY or None,
            openai_key=config.OPENAI_API_KEY or None,
            google_key=config.GOOGLE_API_KEY or None,
            preferred_provider=config.LLM_PROVIDER or None,
            default_model=config.LLM_MODEL or None,
            workspace_id=config.ANTHROPIC_WORKSPACE_ID,
        )

        if state.provider:
            state.summarizer = new_summarizer(state.provider)
            state.clusterer = Clusterer(provider=state.provider, cache=state.cache)
            state.chat_service = ChatService(db=state.db, provider=state.provider)
            state.brief_generator = BriefGenerator(provider=state.provider, cache=state.cache)
            state.story_group_service = StoryGroupService(db=state.db, provider=state.provider, cache=state.cache)
            state.auto_digest_service = AutoDigestService(
                db=state.db,
                provider=state.provider,
                clusterer=state.clusterer,
                brief_generator=state.brief_generator,
                story_group_service=state.story_group_service,
                cache=state.cache,
            )

            # Initialize Exa search service for related links
            if config.EXA_API_KEY and config.ENABLE_RELATED_LINKS:
                from .services.related_links import ExaSearchService
                state.exa_service = ExaSearchService(
                    api_key=config.EXA_API_KEY,
                    cache=state.cache,
                    provider=state.provider
                )
                logger.info("Exa search service initialized for related links")
            elif config.ENABLE_RELATED_LINKS and not config.EXA_API_KEY:
                logger.warning(
                    "Related links feature enabled but EXA_API_KEY not configured. "
                    "Sign up at https://exa.ai for free $10 credits (~2,000 searches)."
                )

            logger.info(f"LLM provider initialized: {state.provider.name}")
        else:
            logger.warning(
                "No LLM API key configured. Set ANTHROPIC_API_KEY, OPENAI_API_KEY, "
                "or GOOGLE_API_KEY. Summarization, clustering, and chat disabled."
            )

        # Setup OAuth providers
        setup_oauth()
        if config.OAUTH_ENABLED:
            logger.info("OAuth authentication enabled")

        # Start Gmail polling scheduler
        await start_gmail_scheduler(state.db)
        # Keep today's digest warm for admins and readers
        digest_warmer.start()

    yield

    # Shutdown Gmail scheduler
    await stop_gmail_scheduler()
    await digest_warmer.stop()

    # Shutdown
    if state.enhanced_fetcher:
        try:
            await state.enhanced_fetcher.stop()
        except Exception as e:
            logger.warning(f"Error stopping enhanced fetcher: {e}")


app = FastAPI(
    title="RSS Reader API",
    version="2.0.0",
    lifespan=lifespan
)

# CORS configuration for web frontend
# Allow origins from environment variable or default to common development URLs
cors_origins = os.getenv("CORS_ORIGINS", "").split(",") if os.getenv("CORS_ORIGINS") else []
cors_origins = [origin.strip() for origin in cors_origins if origin.strip()]

# Always allow localhost for development
default_origins = [
    "http://localhost:3000",
    "http://localhost:5173",
    "http://127.0.0.1:3000",
    "http://127.0.0.1:5173",
]

# Combine configured and default origins
all_origins = list(set(cors_origins + default_origins))

# Allowed HTTP methods (restrict to what the API actually uses)
allowed_methods = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]

# Allowed headers (only what the frontend needs)
allowed_headers = [
    "Content-Type",
    "Authorization",
    "X-API-Key",           # Auth API key
    "X-Anthropic-Key",     # LLM provider keys
    "X-OpenAI-Key",
    "X-Google-Key",
    "X-Preferred-Provider",
    "X-Reader-Preview",    # Admin "view as reader" — request non-admin visibility
]

app.add_middleware(
    CORSMiddleware,
    allow_origins=all_origins,
    allow_credentials=True,
    allow_methods=allowed_methods,
    allow_headers=allowed_headers,
    expose_headers=["Retry-After"],  # For rate limiting
)

# Session middleware for OAuth state storage (required by authlib)
# Uses SESSION_SECRET for signing - falls back to a default for non-OAuth use
session_secret = config.SESSION_SECRET or "dev-session-secret-not-for-production"
# The OAuth `state` is stored here and must survive a cross-origin round-trip
# (frontend domain → backend → Google → backend callback). SameSite=Lax drops it
# on the first attempt cross-site, causing a state mismatch and the classic
# "log in twice" symptom — use None+Secure in production so it's reliably sent.
# A distinct cookie name avoids clobbering the login `session` cookie set in oauth.py.
app.add_middleware(
    SessionMiddleware,
    secret_key=session_secret,
    same_site="none" if config.SESSION_SECURE else "lax",  # None requires Secure (HTTP local → lax)
    https_only=config.SESSION_SECURE,
    session_cookie="dp_oauth_state",
)

# Setup rate limiting
setup_rate_limiting(app)
logger.info(f"Rate limiting: {config.RATE_LIMIT_PER_MINUTE} requests/minute per IP")


@app.middleware("http")
async def inject_api_keys_from_headers(request: Request, call_next):
    """
    Middleware to extract API keys from request headers and make them available.
    This allows the web frontend to pass user-provided API keys.

    Headers:
    - X-Anthropic-Key: Anthropic API key
    - X-OpenAI-Key: OpenAI API key
    - X-Google-Key: Google API key
    - X-Preferred-Provider: Preferred LLM provider
    """
    # Store original values
    original_anthropic = config.ANTHROPIC_API_KEY
    original_openai = config.OPENAI_API_KEY
    original_google = config.GOOGLE_API_KEY

    # Check for header-provided keys
    header_anthropic = request.headers.get("X-Anthropic-Key")
    header_openai = request.headers.get("X-OpenAI-Key")
    header_google = request.headers.get("X-Google-Key")

    # Temporarily override config if headers are provided
    # Only override if header is non-empty and config is empty
    if header_anthropic and not config.ANTHROPIC_API_KEY:
        config.ANTHROPIC_API_KEY = header_anthropic
    if header_openai and not config.OPENAI_API_KEY:
        config.OPENAI_API_KEY = header_openai
    if header_google and not config.GOOGLE_API_KEY:
        config.GOOGLE_API_KEY = header_google
    # X-Preferred-Provider is read per request by summarizer_selection; it no
    # longer rewrites the global config, which leaked between requests.

    # Reinitialize provider if we got new keys and don't have one yet
    if not state.provider and (header_anthropic or header_openai or header_google):
        state.provider = get_provider_from_env(
            anthropic_key=config.ANTHROPIC_API_KEY or None,
            openai_key=config.OPENAI_API_KEY or None,
            google_key=config.GOOGLE_API_KEY or None,
            preferred_provider=request.headers.get("X-Preferred-Provider") or config.LLM_PROVIDER or None,
            default_model=config.LLM_MODEL or None,
            workspace_id=config.ANTHROPIC_WORKSPACE_ID,
        )
        if state.provider:
            state.summarizer = new_summarizer(state.provider)
            state.clusterer = Clusterer(provider=state.provider, cache=state.cache)
            state.chat_service = ChatService(db=state.db, provider=state.provider)
            state.brief_generator = BriefGenerator(provider=state.provider, cache=state.cache)
            state.story_group_service = StoryGroupService(db=state.db, provider=state.provider, cache=state.cache)
            state.auto_digest_service = AutoDigestService(
                db=state.db,
                provider=state.provider,
                clusterer=state.clusterer,
                brief_generator=state.brief_generator,
                story_group_service=state.story_group_service,
                cache=state.cache,
            )
            logger.info(f"LLM provider initialized from headers: {state.provider.name}")

    try:
        response = await call_next(request)
        return response
    finally:
        # Restore original values
        config.ANTHROPIC_API_KEY = original_anthropic
        config.OPENAI_API_KEY = original_openai
        config.GOOGLE_API_KEY = original_google


# Include routers
# Public routes (no auth required)
app.include_router(misc_public_router)
app.include_router(oauth_router)  # OAuth routes are public (login/callback/status)
# Protected routes (require auth when AUTH_API_KEY or OAuth is configured)
app.include_router(misc_router)
app.include_router(articles_router)
app.include_router(feeds_router)
app.include_router(summarization_router)
app.include_router(standalone_router)
app.include_router(gmail_router)
app.include_router(notifications_router)
app.include_router(statistics_router)
app.include_router(chat_router)
app.include_router(digest_router)
app.include_router(admin_router)
