# Claude Code Project Instructions

DataPoints is an RSS reader with AI-powered summarization. It has a Python FastAPI backend, a macOS SwiftUI app, and a React web PWA.

Names: **Data Points** is the whole project (this reader, Composer, and the shared package). The Mac app in this repo is **Reader** (`Reader.app`, SwiftPM package `app/Reader/`); it was called DataPointsAI until December 2026. Its bundle identifier (`com.tcarmody.DataPointsAI`), Keychain service, and on-disk folders (`Application Support/Data Points AI/`, `~/Documents/Data Points AI Newsletters/`) keep the old name so existing settings, keys, and data carry over.

Other docs: [DOCTRINE.md](DOCTRINE.md) (architecture decisions and why), [DEPLOYMENT.md](DEPLOYMENT.md), [MACAPP.md](MACAPP.md) (the Mac app's UI decisions), [IOSAPP.md](IOSAPP.md) (the iOS app's), [WINAPP.md](WINAPP.md) (the Windows app's), [PLANS.md](PLANS.md) and [FEATURETODOS.md](FEATURETODOS.md) (what's queued), and [docs/history/](docs/history/) (finished plans, kept for their reasoning).

## Python Environment

Dependencies are managed with [uv](https://docs.astral.sh/uv/): `pyproject.toml` declares them, `uv.lock` pins them, and `.python-version` pins Python 3.14 (uv installs it if needed). Run Python commands through `uv run`, which uses `.venv` and keeps it in sync with the lockfile:

- Run tests: `uv run pytest backend/tests/ -v`
- Run server: `make run` (secrets from Railway, else `.env`)
- Install / sync deps: `uv sync`
- Add a dependency: `uv add <package>` (updates `pyproject.toml` and `uv.lock`)

There is no `requirements.txt`. The Mac app starts its local backend from `.venv/bin/python`.

## Shared package (dpcommon)

Code shared with Composer lives in [datapoints-common](https://github.com/tcarmody/datapoints-common), installed as `dpcommon` and pinned by tag in `[tool.uv.sources]`:

- `dpcommon.llm`: the LLM provider layer (Anthropic, OpenAI, Google). Import providers from here; there is no `backend/providers/`.
- `dpcommon.summarize`: the summary prompts, request, and parser (see Summarizer below). `HOUSE_STYLE` is the sentence rules of the Data Points style guide; the summary prompts and the brief generator's system prompt both carry it.
- `dpcommon.fetch`: the SSRF guard behind `backend/url_validator.py`.
- `dpcommon.ingest`: the ingest contract for promoting articles to Composer (`backend/composer_client.py` builds `IngestItem`). Promotion sends the article's stored newsletter briefs too; Composer compiles collections with them.
- `dpcommon-macapp`: the Mac app build tool behind `make app`.
- `docs/MACUX.md`: the Mac UI, UX, and accessibility guide. Read it, and [MACAPP.md](MACAPP.md) for this app's decisions, before adding UI to the Mac app.

The style guide itself, and the tool that applies it, live in the private [style](https://github.com/tcarmody/style) repository, here as the `vendor/style` submodule (`git submodule update --init`, which `make setup` runs). `backend/house_style.py` runs the tool's automatic fixes (`batchstyle.autofix`, Data Points profile, no model) over every summary and brief. Those fixes set straight quotation marks and apostrophes curly, so stored summaries and briefs carry curly marks. The submodule is optional: it is loaded from the checkout, not installed, so a run without it (CI, or a Railway build made from the bare GitHub source) leaves copy as the model wrote it. `.github/workflows/deploy-backend.yml` deploys with the submodule checked out, and a first stage in the Dockerfile copies the tool in when the build context has it; the backend logs `Style fixes: on` or `off` at startup. A guide rule that changes is changed in three places: the guide and rules in style, `HOUSE_STYLE` in datapoints-common, and the submodule pin here.

A change to any of these is made in that repo, released as a new tag, then picked up here by bumping the tag and running `uv lock`. Its README explains how to develop against a local checkout.

## Project Structure

- **backend/**: Python FastAPI server (port 5005)
  - `routes/`: API endpoints (articles, feeds, summarization, standalone, gmail, notifications, statistics, chat, digest, admin, misc)
  - `services/`: Business logic (article_service, feed_service, library_service, related_links, brief_generator, story_groups, auto_digest, digest_warmer, chat_service, summarizer_selection)
  - `database/`: Repository pattern for SQLite operations; `connection.py` owns schema + migrations
  - `site_extractors/`: Custom per-site content extraction (bloomberg, github, medium, substack, twitter, wikipedia, youtube)
  - `advanced/`: Optional JS rendering (Playwright) and archive.org fallback
  - `tests/`: Pytest test suite
- **web/**: React PWA frontend (Vite + Tailwind + TanStack Query + Zustand)
- **app/**: macOS SwiftUI application — a SwiftPM package in `app/Reader/` (no `.xcodeproj`). The app's code is the library target `ReaderKit` (sources in `app/Reader/Reader/`), so an iOS app can build from the same module; the `Reader` executable is only `ReaderMac/main.swift`. Tests import `ReaderKit`. The iPhone and iPad app is the same module: its views are in `app/Reader/Reader/iOS/`, Mac-only files are fenced with `#if os(macOS)`, and `app/Reader/ReaderiOS/` holds its entry point and XcodeGen project file (`make ios`; see IOSAPP.md)
- **windows/**: Reader for Windows, a WinUI 3 app in C#. `Reader.Core` (API client, models, view models; plain .NET, so `dotnet test windows/Reader.Core.Tests` runs on Linux) and `Reader.Windows` (XAML; compiles only on Windows, checked by the "Reader for Windows" job). See WINAPP.md
- **data/**: SQLite database (`articles.db`) and Tantivy full-text search index (`tantivy_index/`)

## Building & Running

- Setup: `make setup` (runs `uv sync`)
- Backend: `make run` (secrets from Railway's `development` environment, else `.env`; `make run-dotenv` skips Railway)
- Backend tests: `uv run pytest backend/tests/ -v` (or `make test`)
- Web dev server: `cd web && npm run dev` (runs on localhost:3000)
- Swift app: `make app` (build + sign), then `make app-run`. Builds with SwiftPM, meant for the standalone Command Line Tools; since CLT 27.2 SwiftUI's macro plugin ships only with Xcode, so the tool switches to an installed Xcode when the CLT lack it (details in BUILDING.md). Built by `dpcommon-macapp`, configured in `[tool.dpcommon.macapp]` in `pyproject.toml`. See `app/Reader/BUILDING.md`.
- iOS app: `make ios` (generate the Xcode project with XcodeGen and build for the Simulator), `make ios-run`. Needs Xcode; can't be built in a Linux cloud session.
- Deploy: Railway builds `Dockerfile` (Python 3.14 + `uv sync --frozen`), per `railway.json`. `.github/workflows/deploy-backend.yml` uploads the checkout, style submodule included, with `railway up` once its secrets are set (see DEPLOYMENT.md).

## Architecture Patterns

### Backend
- **Repository pattern**: All database ops in `backend/database/*_repository.py`; `Database` class in `database.py` is the unified facade
- **Service layer**: Business logic in `backend/services/`; routes stay thin
- **Dependency injection**: FastAPI `Depends()` for db (`get_db`), auth (`verify_api_key`, `get_current_user`, `require_admin`). Features that cost money per use (Ask, related links, on-demand summaries) are gated by `require_capability("ask" | "related" | "summarize")`, not by role; `auth.capabilities_for` grants them (admins only today) and `/auth/status` reports them so clients show those controls by capability
- **Pydantic schemas**: Request/response validation in `backend/schemas.py`
- **Async throughout**: All I/O operations use async/await
- **Tiered caching**: Memory LRU + disk cache in `backend/cache.py`
- **Full-text search**: Tantivy (Rust-based, via `tantivy-py`) as primary; SQLite FTS5 as fallback. Kept in sync on every article write, but **not** rebuilt on startup — a full rebuild runs only via `POST /admin/search/rebuild` or with `SEARCH_REBUILD_ON_START=true` (off by default; a large rebuild can fill the volume and wedge SQLite). The index directory is version-stamped, so a schema change discards it and search silently degrades to FTS5 until a rebuild runs. Matching layers: `en_stem` stemming, `phrase_prefix` on the trailing term, and fuzzy against the unstemmed `keywords_raw` field. See DOCTRINE.md for rationale.
- **Site extractors**: Per-site content extraction in `backend/site_extractors/`; auto-detected from URL. Generic pages go through trafilatura; when its result is mostly links (it sometimes picks a page's related-stories block over the article), `Fetcher._recover_article` retries without related blocks, then takes the page's largest run of paragraphs
- **Summarizer**: Two-pass critic pipeline in `backend/summarizer.py` (generate → critic for articles >2,000 words and newsletters, plus a `CRITIC_SAMPLE_RATE` share of the rest; each run is recorded in `critic_runs`). The prompts, request, and parser are `dpcommon.summarize`, shared with Composer: edit the prompts in datapoints-common. Each parsed summary (headline, summary, key points) then gets the style tool's automatic fixes through `backend/house_style.py`, as do newsletter briefs.
- **Background tasks**: FastAPI `BackgroundTasks` for related-link fetching and summarization; `backend/tasks.py` for task functions

### Web Frontend
- **State separation**: Zustand (UI/persistent state) vs TanStack Query (server state with caching)
- **API client**: `web/src/api/client.ts` — all fetch calls, auth headers, base URL
- **Hooks**: `web/src/hooks/use-queries.ts` — TanStack Query hooks and mutations
- **Store**: `web/src/store/app-store.ts` — Zustand store, persisted to localStorage
- **UI components**: shadcn/ui patterns in `web/src/components/ui/`

### macOS App
- **Observable state**: `AppState` class split into focused extensions in `State/AppState+*.swift`
- **MVVM pattern**: Models in `Models/`, views in `Views/`, state in `State/`, API in `Services/`
- **Swift concurrency**: `@MainActor` isolated `APIClient`; async/await throughout
- **API models**: Codable structs in `Services/APIModels.swift`; article models in `Models/Article.swift`
- **Filter system**: `ArticleFilter` enum (in `Models/Feed.swift`) with associated values for feed, topic, and savedSearch cases; fully Codable

## Database

SQLite at `data/articles.db`. Schema and migrations live in `backend/database/connection.py`, except `gmail_config`, which `GmailRepository` creates.

Key tables:
- `feeds`: RSS feed subscriptions
- `articles`: Article content + summaries; also stores library items (user_id set for those)
- `user_article_state`: Per-user read/bookmark state (lazy-created on first interaction); `saved_to_library_at` puts a feed article in the user's library, since URLs are unique and the library can't hold its own copy
- `users`: User accounts (OAuth or API key)
- `articles_fts`: FTS5 virtual table (fallback search when Tantivy unavailable)
- `notification_rules` / `notification_history`: Smart notification rules and delivery log
- `topic_history`: Persisted AI topic clustering results for trend analysis
- `article_chats` / `chat_messages`: Per-user per-article chat sessions
- `article_briefs`: Newsletter-ready blurbs (length × tone variants)
- `critic_runs`: One row per summary critic pass (`GET /statistics/critic` reads it)
- `story_groups` / `story_group_members`: Same-event article deduplication
- `digests`: Assembled auto-digest cache, one per audience (`all` for admins, `public` for readers), with its sections
- `saved_searches`: Per-user saved search queries
- `settings`: Application settings (key/value)
- `gmail_config`: Gmail OAuth credentials and label configuration (managed by `GmailRepository`)

## LLM Providers

Supports Anthropic (Claude), OpenAI (GPT), and Google (Gemini) through `dpcommon.llm` (the shared package; see above). Providers implement the `LLMProvider` base in `dpcommon/llm/base.py`. Anthropic is preferred — it supports prompt caching which reduces cost ~90% on repeated prefix calls.

Anthropic tiers (`dpcommon/llm/anthropic.py`): FAST → `claude-haiku-5-5`, STANDARD → `claude-sonnet-5-5`, ADVANCED → `claude-opus-5-5`. Summarization and the critic pass both default to STANDARD; only cheap side-tasks (keyword extraction for related links) use FAST.

**SDK and API version**: `anthropic` 2.x, which sends API version `2026-10-21` and the key as `Authorization: Bearer`. That version rejects `temperature` / `top_p` / `top_k` on every model, so the provider never sends them (the `temperature` arguments on `complete()` etc. are accepted and ignored).

**5.5 request shape**: all three models think by default out of the `max_tokens` budget, and each turns thinking off differently. `AnthropicProvider.prepare_request()` applies the per-model setting from `THINKING_CONFIG`: Haiku 5.5 → `disabled`; Sonnet 5.5 → `between_tools` (`disabled` is a 400); Opus 5.5 can't turn thinking off, so it runs at `low` effort (`output_config`) with extra `max_tokens` headroom. Don't send `thinking: disabled` to Sonnet/Opus 5.5, a forced `tool_choice`, or an assistant prefill — each returns a 400.

**Refusals**: the 5.5 models can decline a request (HTTP 200, `stop_reason: "refusal"`, no text). Sonnet 5.5 and Opus 5.5 requests opt into server-side fallback (`fallbacks: "default"`, beta header `server-side-fallback-2026-07-01`), which retries some declines on the previous model; Haiku 5.5 has no fallback. A refusal that survives raises `RefusalError` (a `RuntimeError` subclass, with `.category`). `fallbacks` goes through `extra_body` because the SDK doesn't type it.

## Key APIs

Routes and their prefixes:
- `GET/POST /articles` — list, grouped, bulk read, bookmark, summarize, find related
- `GET/POST /feeds` — subscribe, refresh, OPML import/export
- `POST /summarize` — AI summarization (also available as `POST /articles/{id}/summarize`)
- `POST /articles/{id}/related` — trigger Exa neural search for related links
- `GET/POST /standalone` — Library items (URLs, PDFs, DOCX, TXT, MD, HTML)
- `GET/POST /notifications/rules` — smart notification rule management
- `GET /statistics/reading-stats` — reading + summarization stats
- `GET /statistics/topics/current` — topics from most recent clustering run (used by sidebar)
- `GET /statistics/critic` — what the summary critic did (runs, outcomes, rates, latency, tokens), by why it ran; `CRITIC_SAMPLE_RATE` samples articles the gate skips
- `POST /statistics/topics/cluster` — trigger AI topic clustering
- `GET/POST /articles/{id}/chat` — per-article chat sessions
- `GET /digest/auto` — auto-assembled daily/weekly digest. Served from the 2-hour cache; a cold cache returns `status: "preparing"` at once while a background build runs, and `DIGEST_WARM_INTERVAL_HOURS` (default 2) rebuilds today's for both audiences (`services/digest_warmer.py`). `refresh=true` is admin-only. A failed background build answers 503 for five minutes, then the next request tries again
- `POST /articles/{id}/promote`, `POST /articles/promote-by-ref` — send an article, with its briefs, to Composer (`backend/composer_client.py`); by-ref is Composer's refresh round trip
- `GET /digest/story-groups` — same-event article groupings
- `POST /briefs/batch` — newsletter-ready blurbs (brief_generator)
- `GET/POST /searches/saved` — per-user saved search queries
- `GET /search` — full-text search (Tantivy primary, FTS5 fallback); supports `include_summaries` param. Always global — clients must not re-apply a sidebar/feed filter on top of the results
- `GET /admin/search/status`, `POST /admin/search/rebuild` — index health and full rebuild (API-key gated via `verify_api_key`)
- `GET/PUT /settings` — application settings
- `GET /auth/login/{provider}`, `GET /auth/callback/{provider}`, `GET /auth/status` — Google/GitHub sign-in. The web gets its session token in the redirect. A native app adds `client=apple&code_challenge=…`, comes back to `reader://auth?code=…`, and trades the one-time code and its verifier at `POST /auth/token`; `POST /auth/refresh` renews a token (`NATIVE_REDIRECTS` in `backend/oauth.py` lists the apps)

## Testing

Tests use pytest with pytest-asyncio. Test files in `backend/tests/`:
- `test_article_routes.py`, `test_feed_routes.py`, `test_summarization_routes.py`, etc.
- `test_summarizer.py` — two-pass critic pipeline tests with `MockProvider` (no API keys needed)
- `test_related_links.py` — Exa search service unit tests
- `test_house_style.py` — the style fixes on summaries and briefs; tests that run the real tool skip without the `vendor/style` submodule
- `test_auto_digest.py`, `test_brief_generator.py`, `test_story_groups.py` — newsletter pipeline tests
- `test_feed_visibility.py` — admin vs. reader feed/article visibility
- `test_reader_gates.py` — routes a signed-in reader must be refused (archive, refresh, Gmail, briefs, Composer), and by-id actions on stories a reader can't see
- Fixtures in `conftest.py` provide in-memory test database and test client

**Admin-sensitive tests must pin `ADMIN_EMAILS`.** It is empty by default, and with sign-in off (as in most fixtures) that means "no restriction" — every user, including one meant to stand in for a reader, resolves as admin and the assertions pass vacuously. Set it explicitly in the fixture (`monkeypatch.setattr(config, "ADMIN_EMAILS", {...})`), as `test_feed_visibility.py` does.

### Bug Fix Workflow

When a bug is reported:
1. **Write a reproducing test first** — create a test that fails due to the bug
2. **Fix the bug** — implement the fix
3. **Prove via passing test** — run the test to verify the fix works

## Environment Variables

Local runs (`make run`, the Mac app) get these from Railway's `development` environment through `scripts/with_secrets.py`, falling back to `.env` with a logged warning; see DEPLOYMENT.md, "Secrets for local runs". Key variables (see `.env.example`):
- `AUTH_API_KEY`: Shared API key for macOS app and direct API access
- `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `GOOGLE_API_KEY`: LLM providers
- `ANTHROPIC_WORKSPACE_ID`: Sent as the `anthropic-workspace-id` header on every Anthropic request. Required when the key isn't scoped to a workspace — the Console's default for new personal keys (`sk-ant-usr-…`), which otherwise get a 400 on every call. Leave unset for a single-workspace key.
- `ADMIN_EMAILS`: Comma-separated emails that get admin privileges (OAuth users). **No default.** Empty means every user is an admin only while Google/GitHub sign-in is off (local development); with sign-in on, empty means no OAuth user is an admin (`auth.is_admin_email`). The deployment environment (Railway service variable) is the single source of truth; never reintroduce a hardcoded default in `config.py`. API-key clients are always admin.
- `OAUTH_ALLOWED_EMAILS`: The invite list: addresses and `*@domain` wildcards that may sign in (empty = anyone with a Google or GitHub account). Checked at sign-in and on every request, so removing an address cuts off the tokens it already holds.
- `SEARCH_REBUILD_ON_START`: Rebuild the Tantivy index at startup (default false)
- `CORS_ORIGINS`: Allowed origins for web frontend
- `PORT`: Server port (default 5005)
- `DB_PATH`: SQLite database path (default `./data/articles.db`)
- `EXA_API_KEY`: Exa neural search API key (required for Related Links feature)
- `ENABLE_RELATED_LINKS`: Enable/disable Exa search (default true)
- `ENABLE_JS_RENDER`: Enable Playwright JavaScript rendering for dynamic content
- `ENABLE_ARCHIVE`: Enable archive.org fallback for paywalled content
- `REFRESH_CONCURRENCY`, `ARTICLE_FETCH_CONCURRENCY`: Feeds, and full-text article fetches, a full refresh runs at once (defaults 6 and 4)

## Related Links (Exa Neural Search)

The Related Links feature uses [Exa](https://exa.ai) neural search to discover semantically related articles.

### Setup

1. Get an Exa API key at https://exa.ai (free tier: $10 credits)
2. Add to `.env`: `EXA_API_KEY=your-key-here`
3. Restart the backend

### How It Works

**Query construction (3-tier):**
1. Title + Key Points (best — uses existing summary)
2. Title + LLM-extracted keywords (Claude Haiku, ~$0.001/article)
3. Title only (fallback)

**Flow:** User clicks "Find Related" → `POST /articles/{id}/related` triggers a background task → Exa returns top 5 results → stored in `articles.related_links` (JSON) → frontend polls until complete (up to 30s)

**Performance:** 0.35–1.2s latency; 24-hour cache on normalized query keys; ~$0.005/article

### Architecture

- `backend/services/related_links.py` — `ExaSearchService`, query construction, deduplication
- `backend/routes/articles.py` — `POST /articles/{id}/related` endpoint
- `backend/tasks.py` — `fetch_related_links_task()` background task
- `backend/config.py` — `EXA_API_KEY`, `ENABLE_RELATED_LINKS`
- `articles.related_links` — JSON column storing results
- `articles.extracted_keywords` — cached LLM keyword extraction
- macOS: `ArticleRelatedLinksSection.swift`, `AppState+Articles.swift` (`loadRelatedLinks()`), `APIClient.swift` (`findRelatedLinks()`)
