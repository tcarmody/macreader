# Deploying DataPoints to the Cloud

This guide explains how to deploy the DataPoints RSS reader as a web application using **Railway** (backend) and **Vercel** (frontend).

## Architecture Overview

```
┌─────────────────┐         ┌─────────────────┐
│   Vercel        │  HTTPS  │   Railway       │
│   (Frontend)    │ ──────► │   (Backend)     │
│                 │         │                 │
│  React PWA      │         │  FastAPI        │
│  Static files   │         │  SQLite DB      │
└─────────────────┘         └─────────────────┘
```

- **Frontend**: React PWA hosted on Vercel's CDN
- **Backend**: Python FastAPI server on Railway with persistent storage
- **Database**: SQLite stored on Railway's persistent volume

## Prerequisites

- GitHub account (for connecting repositories)
- [Railway account](https://railway.app) (free tier available)
- [Vercel account](https://vercel.com) (free tier available)
- At least one LLM API key (Anthropic, OpenAI, or Google)

---

## Step 1: Deploy Backend to Railway

### 1.1 Create Railway Project

1. Go to [railway.app](https://railway.app) and sign in
2. Click **"New Project"** → **"Deploy from GitHub repo"**
3. Select your `macreader` repository
4. Railway builds the `Dockerfile` in the repo root: Python 3.14 with the dependencies locked in `uv.lock`

> **Note**: The `railway.json` file sets the builder to `DOCKERFILE`. The image installs exactly what `uv.lock` pins (`uv sync --frozen`), so a deploy runs the same dependency versions as local development and CI.

### 1.2 Configure Environment Variables

In Railway dashboard, go to your service → **Variables** tab and add:

| Variable | Value | Required |
|----------|-------|----------|
| `ANTHROPIC_API_KEY` | Your Anthropic API key | At least one LLM key |
| `OPENAI_API_KEY` | Your OpenAI API key | Optional |
| `GOOGLE_API_KEY` | Your Google AI API key | Optional |
| `EXA_API_KEY` | Your Exa API key (for Related Links) | Optional |
| `ENABLE_RELATED_LINKS` | `true` | Optional (default: true) |
| `CORS_ORIGINS` | `https://your-app.vercel.app` | Yes (after Vercel deploy) |
| `LOG_LEVEL` | `INFO` | Optional |

> **Note**: You can leave LLM keys empty if users will provide their own keys via the web UI.

#### About Related Links (Exa)

The Related Links feature uses [Exa's neural search API](https://exa.ai) to find semantically related articles. This is optional but enhances article discovery:

- **Cost**: $5 per 1,000 searches (free $10 credit available)
- **Sign up**: [exa.ai](https://exa.ai) → Get API key
- **If not configured**: Feature is disabled, no errors shown
- **Learn more**: See [DOCTRINE.md](DOCTRINE.md#related-links-via-neural-search) for technical details

### 1.3 Configure Persistent Storage

SQLite needs persistent storage to survive redeploys. See Railway's [Volumes documentation](https://docs.railway.com/guides/volumes) for the latest instructions.

**To add a volume:**

1. Open your project in Railway dashboard
2. Use the **Command Palette** (press `⌘K` or `Ctrl+K`) and search for "volume", or right-click on the project canvas
3. Select **"Create Volume"**
4. When prompted, select your service to attach the volume to
5. Set the **mount path** to `/app/data`
6. Add environment variable: `DB_PATH=/app/data/articles.db`
7. Also add: `CACHE_DIR=/app/data/cache`

> **Important**: Railway automatically provides `RAILWAY_VOLUME_MOUNT_PATH` environment variable at runtime once the volume is attached.

### 1.4 Verify Deployment

1. Railway will automatically build and deploy the `Dockerfile`
2. Once deployed, go to your service → **Settings** → **Networking** to find your service URL (e.g., `https://macreader-production.up.railway.app`)
3. Test the API: `https://your-url.railway.app/status`

You should see:
```json
{
  "status": "ok",
  "summarization_enabled": true,
  "provider": "anthropic",
  "model": "claude-sonnet-5-5"
}
```

---

## Step 2: Deploy Frontend to Vercel

### 2.1 Create Vercel Project

1. Go to [vercel.com](https://vercel.com) and sign in
2. Click **"Add New..."** → **"Project"**
3. Import your `macreader` repository
4. Vercel will auto-detect the configuration from `vercel.json` - just click **"Deploy"**

> **Note**: The root `vercel.json` tells Vercel to build from the `web/` directory automatically. No manual configuration needed.

### 2.2 Configure Environment Variables

In Vercel dashboard, go to **Settings** → **Environment Variables**:

| Variable | Value |
|----------|-------|
| `VITE_API_URL` | Your Railway backend URL (e.g., `https://macreader-production.up.railway.app`) |

> **Important**: Don't include a trailing slash in the URL.

### 2.3 Deploy

1. Click **"Deploy"**
2. Wait for the build to complete
3. Copy your Vercel URL (e.g., `https://your-app.vercel.app`)

### 2.4 Update Railway CORS

Go back to Railway and update the `CORS_ORIGINS` variable:

```
CORS_ORIGINS=https://your-app.vercel.app
```

If you have a custom domain, add it too (comma-separated):
```
CORS_ORIGINS=https://your-app.vercel.app,https://reader.yourdomain.com
```

---

## Step 3: Configure Custom Domain (Optional)

### Vercel Custom Domain

1. In Vercel dashboard → **Settings** → **Domains**
2. Add your domain (e.g., `reader.yourdomain.com`)
3. Update DNS records as instructed
4. Update Railway's `CORS_ORIGINS` to include the new domain

### Railway Custom Domain

1. In Railway dashboard → your service → **Settings** → **Networking** → **Public Networking**
2. Add your domain (e.g., `api.yourdomain.com`)
3. Update Vercel's `VITE_API_URL` to use the new domain

---

## Step 4: First-Time Setup

1. Open your Vercel URL in a browser
2. Click **"Open Settings"** when prompted
3. Enter your backend URL if not auto-detected
4. Add your LLM API key(s) for summarization
5. Click **"Save Changes"**

You're now ready to:
- Add RSS feeds
- Browse and read articles
- Generate AI summaries
- Use keyboard shortcuts (j/k to navigate, m to mark read, s to save)

---

## Troubleshooting

### "Failed to fetch" errors

1. Check that `VITE_API_URL` is set correctly in Vercel
2. Check that `CORS_ORIGINS` includes your Vercel domain in Railway
3. Verify the backend is running: visit `https://your-railway-url/status`

### Summarization not working

1. Verify at least one LLM API key is set (either in Railway env vars or in the web UI settings)
2. Check Railway logs for errors: Railway dashboard → your service → **Logs**

### Database reset on redeploy

1. Ensure you've added a persistent volume in Railway (see [Using Volumes](https://docs.railway.com/guides/volumes))
2. Verify `DB_PATH` points to the volume mount (e.g., `/app/data/articles.db`)
3. If you see "No such file or directory" errors, ensure the directory structure exists on the volume

### Build failures on Railway

1. Check that the service builds with the `Dockerfile` (set in `railway.json` or service settings), and that `uv.lock` is committed and up to date with `pyproject.toml` (`uv lock --check`)
2. Review build logs in Railway dashboard → your service → **Deployments**
3. See [Build Configuration](https://docs.railway.com/guides/build-configuration) for customization options

### Build failures on Vercel

1. Ensure the root directory is set to `web`
2. Check that Node.js version is 18+ (set in Vercel project settings)

---

## Cost Estimates

### Free Tier Usage

Both Railway and Vercel offer generous free tiers:

| Service | Free Tier |
|---------|-----------|
| Railway | $5/month credit, ~500 hours of runtime |
| Vercel | 100GB bandwidth, unlimited static deploys |

For personal use, you'll likely stay within free tiers.

### LLM API Costs

| Provider | Cost per 1M tokens (input/output) |
|----------|-----------------------------------|
| Anthropic Claude Haiku | $0.25 / $1.25 |
| OpenAI GPT-4o-mini | $0.15 / $0.60 |
| Google Gemini Flash | $0.075 / $0.30 |

A typical article summary uses ~2,000 input tokens and ~500 output tokens, costing approximately:
- **Haiku**: $0.001 per article
- **GPT-4o-mini**: $0.0006 per article
- **Gemini Flash**: $0.0003 per article

---

## Security Considerations

### Authentication Options

DataPoints supports multiple authentication methods:

#### Option 1: No Authentication (Development Only)

By default, the API is open. Suitable only for local development.

#### Option 2: API Key Authentication

Set a shared API key that all users must provide:

| Variable | Value |
|----------|-------|
| `AUTH_API_KEY` | Your secret key (generate with `python -c "import secrets; print(secrets.token_urlsafe(32))"`) |

Users enter this key in the Settings dialog to access the app.

#### Option 3: OAuth Authentication (Recommended for Production)

Enable user login via Google and/or GitHub:

| Variable | Value | Required |
|----------|-------|----------|
| `SESSION_SECRET` | Secret for signing cookies (generate with `python -c "import secrets; print(secrets.token_urlsafe(32))"`) | Yes |
| `GOOGLE_CLIENT_ID` | From [Google Cloud Console](https://console.cloud.google.com/apis/credentials) | For Google login |
| `GOOGLE_CLIENT_SECRET` | From Google Cloud Console | For Google login |
| `GITHUB_CLIENT_ID` | From [GitHub Developer Settings](https://github.com/settings/developers) | For GitHub login |
| `GITHUB_CLIENT_SECRET` | From GitHub Developer Settings | For GitHub login |
| `SESSION_SECURE` | `true` (default) or `false` for HTTP | Optional |
| `SESSION_MAX_AGE` | Session lifetime in seconds (default: 604800 = 7 days) | Optional |
| `OAUTH_ALLOWED_EMAILS` | Comma-separated list of allowed emails (empty = allow all) | Optional |
| `OAUTH_FRONTEND_URL` | URL to redirect after login (default: `/`) | Optional |

**Setting up Google OAuth:**

1. Go to [Google Cloud Console](https://console.cloud.google.com/apis/credentials)
2. Create a new OAuth 2.0 Client ID
3. Set authorized redirect URI to: `https://your-railway-url/auth/callback/google`
4. For local runs, also add `http://localhost:5005/auth/callback/google`,
   `http://127.0.0.1:5005/auth/callback/google`, and (Gmail, which shares this
   client unless `GMAIL_CLIENT_ID` is set) `http://127.0.0.1:5005/gmail/auth/callback`.
   Without them Google rejects a local sign-in with `redirect_uri_mismatch`.
5. Copy the Client ID and Client Secret to Railway environment variables

**Setting up GitHub OAuth:**

1. Go to [GitHub Developer Settings](https://github.com/settings/developers)
2. Create a new OAuth App
3. Set authorization callback URL to: `https://your-railway-url/auth/callback/github`
4. Copy the Client ID and Client Secret to Railway environment variables

**Restricting Access:**

To limit which users can log in, set `OAUTH_ALLOWED_EMAILS`:

```
OAUTH_ALLOWED_EMAILS=you@gmail.com,friend@example.com
```

Only users with emails in this list will be allowed to authenticate.

> **Note:** Due to third-party cookie blocking in modern browsers, OAuth tokens are stored in localStorage rather than cookies. The backend passes the token via URL parameter after successful OAuth, and the frontend stores it for subsequent API requests.

#### Option 4: Both API Key and OAuth

You can enable both methods simultaneously. Users can authenticate via either:
- Providing the API key in the Settings dialog
- Logging in via Google/GitHub

This is useful for programmatic API access (using the key) alongside user login (OAuth).

### API Keys

- **Server-side keys**: Set in Railway environment variables, never exposed to clients
- **User-provided keys**: Stored in browser localStorage, sent via HTTPS headers
- Keys are never logged or persisted on the server

### CORS

- Only domains listed in `CORS_ORIGINS` can access the API
- Always use HTTPS in production

### Database

- SQLite database is stored on Railway's persistent volume
- Not accessible from the internet
- Consider regular backups for important data

---

## Updating the Application

### Frontend Updates

Vercel automatically deploys when you push to the main branch.

### Backend Updates

The `Deploy backend` workflow (`.github/workflows/deploy-backend.yml`) deploys on pushes to main that touch the backend, after the tests pass. It exists because the image should include the style tool, which is the `vendor/style` submodule of a private repository, and Railway's own GitHub builds don't fetch submodules. It needs three settings in the repository's Actions settings:

| Setting | Kind | Value |
|---------|------|-------|
| `STYLE_REPO_TOKEN` | secret | A fine-grained GitHub token with read-only Contents access to `tcarmody/style` |
| `RAILWAY_TOKEN` | secret | A Railway project token for the production environment |
| `RAILWAY_SERVICE` | variable | The name of the backend's Railway service |

Until all three are set the workflow does nothing and Railway's own auto-deploy carries on. Once the workflow has deployed, turn that auto-deploy off (Railway service → Settings → Source → disconnect the repository), or each push deploys twice and the second build has no style tool. The backend's startup log says `Style fixes: on` when the tool is in the image.

To manually trigger a redeploy:
1. Railway dashboard → your service → **Deployments**
2. Click **"Redeploy"** on the latest deployment

---

## Local Development

For local development, you don't need cloud services:

```bash
# Terminal 1: Start backend
make run

# Terminal 2: Start frontend
cd web
npm run dev
```

The frontend dev server proxies `/api` requests to `localhost:5005` automatically.

### Secrets for local runs come from Railway

`make run` and the Mac app start the backend through `scripts/with_secrets.py`,
which reads the linked service's variables from a Railway environment named
`development` (override with `RAILWAY_DEV_ENVIRONMENT`), so the Google OAuth
client and API keys don't need to sit in a local `.env`. It never reads
production. One-time setup on each machine:

```bash
brew install railway
railway login
railway link        # in this repo: pick the project and the DataPoints service
```

The `development` environment should hold only secrets. `PORT`, `DB_PATH`,
`CACHE_DIR`, `CORS_ORIGINS`, `OAUTH_FRONTEND_URL` and every `RAILWAY_*` variable are
ignored locally even if set there, and anything already in the environment
(shell exports, the Mac app's Keychain keys) wins over Railway.

When the CLI is missing, logged out or offline, or the environment doesn't
exist, the backend logs `[secrets] WARNING: Railway unavailable, using .env`
with the reason and starts on `.env` alone. `make run-dotenv` (or
`SECRETS_SOURCE=dotenv`) skips Railway on purpose.

---

## References

- [Railway Volumes Documentation](https://docs.railway.com/guides/volumes)
- [Railway Build Configuration](https://docs.railway.com/guides/build-configuration)
- [Railway Deployments](https://docs.railway.com/reference/deployments)
- [Vercel Documentation](https://vercel.com/docs)
