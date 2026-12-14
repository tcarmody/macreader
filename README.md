# DataPoints

A modern RSS reader with AI-powered summarization, available as a native macOS app and Progressive Web App.

![macOS](https://img.shields.io/badge/macOS-15.7%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6.2-orange)
![Python](https://img.shields.io/badge/Python-3.14-green)
![React](https://img.shields.io/badge/React-19-61DAFB)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

## Features

### Core
- **RSS Feed Management** - Subscribe to feeds, organize by category, import/export OPML
- **AI Summarization** - Automatic article summaries with key points extraction, defaulting to Claude Sonnet 5.5
- **Related Links** - Neural search-powered discovery of semantically related articles via Exa
- **Multi-Provider LLM Support** - Choose between Anthropic Claude, OpenAI GPT, or Google Gemini
- **Library** - Save URLs and upload documents (PDF, DOCX, TXT) for summarization
- **Full-Text Search** - Tantivy-backed search across all articles with stemming, as-you-type prefix matching, and typo tolerance (SQLite FTS5 as fallback)
- **Multi-User Support** - Per-user read/bookmark state and library items with OAuth
- **Role-Based Access** - Admin/reader tiers via an email allowlist; readers get a simplified casual UI
- **Digest** - A daily or weekly digest of the top stories, built in the background and shown in the reader's Digest tab
- **Newsletter Briefs** - Newsletter-ready briefs for an article at three lengths and three tones
- **Quote to Draft** - Select a passage in an article and send it to Composer's current draft as a cited blockquote (⇧⌘')
- **Send to Composer** - Promote an article, with its summary and briefs, to [Composer](https://github.com/tcarmody/composer), the writing workbench

### Reading Experience
- **Article Themes (macOS)** - 7 reading themes: Auto, Manuscript, Noir, Ember, Forest, Ocean, Midnight
- **Design Styles (Web)** - 9 visual variants including accessibility-focused High Contrast, Sepia, and Mono
- **Typography Options (macOS)** - 28 fonts across sans-serif, serif, slab-serif, and monospace families
- **Article Organization** - Group by date/feed/topic, sort options, hide read articles toggle
- **Infinite Scroll** - Paginated article loading for large feeds

### Analytics
- **Reading Statistics** - Track articles read, reading time, bookmarks, and top feeds
- **Summarization Metrics** - Articles summarized, rate, model usage breakdown
- **Topic Trends** - AI-powered topic clustering with historical trend analysis

### Platform
- **Native macOS App** - SwiftUI interface with Keychain, Spotlight, and notification integration
- **Web PWA** - Cross-platform Progressive Web App with offline support and keyboard shortcuts
- **Security** - API key auth, OAuth login (Google/GitHub), rate limiting, SSRF protection

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│            macOS SwiftUI App  /  Web React PWA              │
│  ┌─────────┐  ┌─────────────┐  ┌──────────────────────────┐ │
│  │ Sidebar │  │ Article List│  │     Article Detail       │ │
│  │ (Feeds) │  │ (Grouped)   │  │  (Content + AI Summary)  │ │
│  └─────────┘  └─────────────┘  └──────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                   Python FastAPI Backend                     │
│  ┌──────────┐  ┌────────────┐  ┌─────────────────────────┐  │
│  │ Feed     │  │ Article    │  │    LLM Providers        │  │
│  │ Parser   │  │ Summarizer │  │  (Claude/GPT/Gemini)    │  │
│  └──────────┘  └────────────┘  └─────────────────────────┘  │
│                      │                                       │
│                      ▼                                       │
│              ┌──────────────┐                               │
│              │   SQLite DB  │                               │
│              │   (+ FTS5)   │                               │
│              └──────────────┘                               │
└─────────────────────────────────────────────────────────────┘
```

## Quick Start

### Option 1: Local Development

```bash
# Clone the repository
git clone https://github.com/yourusername/macreader.git
cd macreader

# Install dependencies (uv installs Python 3.14 into .venv if needed;
# get uv with `brew install uv`)
make setup

# Create .env file with your API key
cp .env.example .env
# Edit .env with your API keys

# Start the backend
make run
```

The backend runs on `http://localhost:5005`.

### Option 2: Cloud Deployment

See [DEPLOYMENT.md](DEPLOYMENT.md) for deploying to Railway (backend) and Vercel (frontend).

## Clients

### macOS App

A SwiftPM package — Xcode is not required, only the Command Line Tools
(`xcode-select --install`) and Swift 6.2+.

```bash
make app        # compile + assemble + sign build/DataPointsAI.app
make app-run    # launch it, with logs on the terminal
```

On first launch, configure API keys via the setup wizard.

Build options (universal binaries, signing identity, `#Preview` support) are
documented in [app/DataPointsAI/BUILDING.md](app/DataPointsAI/BUILDING.md).

### Web PWA

```bash
cd web
npm install
npm run dev
```

The web app runs on `http://localhost:3000` and proxies API requests to the backend.

## Configuration

Create a `.env` file from `.env.example`:

```bash
# LLM Provider (at least one required)
ANTHROPIC_API_KEY=sk-ant-...
# OPENAI_API_KEY=sk-...
# GOOGLE_API_KEY=AI...

# Related Links (optional)
# EXA_API_KEY=your-exa-key    # Neural search for related articles
# ENABLE_RELATED_LINKS=true   # Default: true

# Server settings
PORT=5005
LOG_LEVEL=INFO

# Authentication (choose one or both)
# AUTH_API_KEY=your-secret-key   # Simple API key auth
# See DEPLOYMENT.md for OAuth setup (Google/GitHub login)

# Access control (OAuth users)
# OAUTH_ALLOWED_EMAILS=you@example.com,*@example.com   # Who may log in at all
# ADMIN_EMAILS=you@example.com,teammate@example.com    # Who gets admin privileges
#   There is no default. Empty means NO restriction — every logged-in user is an
#   admin. Set this in any deployment with more than one user. API key clients
#   are always admin. In production, set it in the hosting environment (Railway),
#   which is the single source of truth; the value is replaced wholesale, so
#   include existing admins when adding one.

# Advanced features (optional)
ENABLE_JS_RENDER=true       # JavaScript rendering for dynamic content
ENABLE_ARCHIVE=true         # Archive service for paywalled content
```

## Security

DataPoints supports multiple authentication methods for production deployment:

- **No Auth** - Default for local development
- **API Key** - Simple shared key via `AUTH_API_KEY` environment variable
- **OAuth** - User login via Google and/or GitHub (recommended for multi-user)
- **Both** - API key for programmatic access + OAuth for user login

Authorization is a second, separate layer. `OAUTH_ALLOWED_EMAILS` controls who may log in (exact addresses or `*@domain` wildcards); `ADMIN_EMAILS` controls who gets admin privileges — managing feeds, settings, and notification rules. Non-admins get a read-focused UI and see only public feeds plus individually featured articles. **`ADMIN_EMAILS` has no default and fails open: if it is empty, every authenticated user is an admin.**

Additional security features:
- **Rate Limiting** - Configurable requests per minute per IP
- **SSRF Protection** - Blocks requests to private networks and cloud metadata
- **CORS** - Configurable allowed origins for cross-origin requests

See [DEPLOYMENT.md](DEPLOYMENT.md) for detailed security configuration.

## Project Structure

```
macreader/
├── app/                    # macOS SwiftUI application
│   └── DataPointsAI/
├── backend/                # Python FastAPI server
│   ├── routes/             # API endpoints
│   ├── advanced/           # JS rendering, archive fallbacks
│   └── tests/              # Test suite
├── web/                    # React PWA frontend
│   ├── src/
│   │   ├── api/            # API client
│   │   ├── components/     # React components
│   │   ├── hooks/          # Custom hooks
│   │   └── store/          # Zustand state
│   └── public/
├── data/                   # SQLite database (local)
├── docs/history/           # Working logs from past sessions
├── CLAUDE.md               # Orientation for working in this repo
├── DEPLOYMENT.md           # Cloud deployment guide
├── DOCTRINE.md             # Architecture decisions
├── MACAPP.md               # The Mac app's UI decisions
└── SUMMARIZATION_PROMPTS.md  # AI prompt engineering
```

Code shared with Composer (the LLM provider layer, the summary prompts, the ingest contract
for promoting to Composer, the SSRF guard, and the Mac app build tool) lives in
[datapoints-common](https://github.com/tcarmody/datapoints-common), installed as `dpcommon`
and pinned to a release tag in `pyproject.toml`. So does the Mac UI guide both apps follow,
[docs/MACUX.md](https://github.com/tcarmody/datapoints-common/blob/main/docs/MACUX.md).

## API Endpoints

| Endpoint | Description |
|----------|-------------|
| `GET /articles` | List articles with filtering |
| `POST /articles/{id}/summarize` | Trigger AI summarization |
| `POST /articles/{id}/related` | Find semantically related articles |
| `GET /feeds` | List subscribed feeds |
| `POST /feeds` | Subscribe to a new feed |
| `POST /feeds/refresh` | Refresh all feeds |
| `POST /feeds/import-opml` | Import OPML |
| `GET /feeds/export-opml` | Export OPML |
| `GET /standalone` | List library items |
| `POST /standalone/url` | Add URL to library |
| `GET /search` | Full-text search (global; `include_summaries` toggles summary fields) |
| `GET /admin/search/status` | Search index health and document count (API key) |
| `POST /admin/search/rebuild` | Rebuild the Tantivy index from SQLite (API key) |
| `GET /statistics/reading-stats` | Reading and summarization statistics |
| `POST /statistics/topics/cluster` | Trigger topic clustering |
| `GET /statistics/topics/trends` | Historical topic trends |
| `GET /statistics/critic` | What the summary critic did: runs, outcomes, rates, latency, and tokens (set `CRITIC_SAMPLE_RATE` to sample short articles too) |
| `GET /status` | Health check |
| `GET /auth/status` | OAuth status |
| `GET /auth/login/{provider}` | OAuth login (google/github) |

## Keyboard Shortcuts

### macOS App

#### File & Feeds
| Shortcut | Action |
|----------|--------|
| `⌘N` | Add new feed |
| `⌘⇧R` | Refresh all feeds |
| `⌘⇧I` | Import OPML |
| `⌘⇧E` | Export OPML |
| `⌘,` | Settings |

#### Navigation
| Shortcut | Action |
|----------|--------|
| `⌘K` | Quick open |
| `⌘]` | Next article |
| `⌘[` | Previous article |
| `j` / `k` | Navigate articles (vim-style) |
| `n` | Next unread |

#### Filters
| Shortcut | Action |
|----------|--------|
| `⌘1` | Show All |
| `⌘2` | Show Unread |
| `⌘3` | Show Saved |
| `⌘4` | Show Today |

#### Article Actions
| Shortcut | Action |
|----------|--------|
| `⌘↩` | Open in browser |
| `⌘O` | Open original |
| `⌘⇧S` | Summarize article |
| `⌘B` | Toggle bookmark |
| `⌘L` | Copy link |
| `⌘⇧C` | Copy article URL |
| `⌘R` | Mark as read |
| `⌘U` | Mark as unread |
| `⌘⇧K` | Mark all as read |

#### View
| Shortcut | Action |
|----------|--------|
| `⌘⇧F` | Toggle reader mode |
| `⌘+` | Increase font size |
| `⌘-` | Decrease font size |
| `⌘0` | Reset font size |

#### Selection
| Shortcut | Action |
|----------|--------|
| `⌘A` | Select all articles |
| `Esc` | Clear selection |

### Web App

| Shortcut | Action |
|----------|--------|
| `j` / `k` | Navigate articles |
| `g` | Go to first article |
| `m` | Toggle read/unread |
| `s` | Toggle bookmark |
| `o` | Open in browser |
| `r` | Refresh feeds |
| `/` | Focus search |
| `Esc` | Clear search |
| `⌘,` | Open settings |
| `⌘N` | Add new feed |

## Documentation

- [DEPLOYMENT.md](DEPLOYMENT.md) - Cloud deployment to Railway + Vercel
- [DOCTRINE.md](DOCTRINE.md) - Architecture and design decisions
- [SUMMARIZATION_PROMPTS.md](SUMMARIZATION_PROMPTS.md) - AI prompt engineering
- [web/README.md](web/README.md) - Web PWA documentation

## License

MIT
