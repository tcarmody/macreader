# DataPoints backend: FastAPI served by uvicorn.
#
# Python comes from the base image; uv installs the locked dependencies into
# /app/.venv. Matches local dev, where .python-version pins 3.14 too.
FROM python:3.14-slim

COPY --from=ghcr.io/astral-sh/uv:0.13.9 /uv /uvx /bin/

WORKDIR /app

# Use the base image's interpreter (never download one), compile bytecode at
# install time for faster startup, and copy rather than hardlink from the cache.
ENV UV_PYTHON_DOWNLOADS=never \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy

# Install dependencies first so the layer caches across code changes.
# --frozen: install exactly uv.lock, failing if it's out of date with pyproject.
COPY pyproject.toml uv.lock .python-version ./
RUN uv sync --frozen --no-dev --no-install-project

# Application code (the importable `backend` package).
COPY backend ./backend

# The style tool, when the build context has it: the vendor/style submodule, from a private
# repository. The deploy workflow checks it out; a build from the bare GitHub source doesn't
# have it. backend/house_style.py loads it from here, and without it summaries and briefs are
# left as the model wrote them. So this copies it if it is there and never fails the build.
RUN --mount=type=bind,source=.,target=/src \
    if [ -f /src/vendor/style/batchstyle/autofix.py ]; then \
      mkdir -p vendor/style \
      && cp -r /src/vendor/style/batchstyle /src/vendor/style/rules /src/vendor/style/profiles \
               /src/vendor/style/principles /src/vendor/style/guides /src/vendor/style/data \
               vendor/style/ \
      && echo "Style tool included."; \
    else \
      echo "No vendor/style in the build context: building without the style fixes."; \
    fi

# SQLite and the search index live on the Railway Volume mounted at /app/data
# (DB_PATH=/app/data/articles.db; see DEPLOYMENT.md).
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1

EXPOSE 5005

# Railway injects $PORT; bind 0.0.0.0 so the service is reachable. Falls back
# to 5005 for plain `docker run`.
CMD ["sh", "-c", "uvicorn backend.server:app --host 0.0.0.0 --port ${PORT:-5005}"]
