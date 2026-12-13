"""
SSRF protection for outbound fetches: the shared guard from dpcommon.

The guard itself lives in `dpcommon.fetch` (shared with Composer). This module keeps the names
the backend has always imported, plus the FastAPI wrapper.

Use both halves:

- `validate_url(url)` before fetching a URL a user or a feed supplied, for a clear error up
  front.
- `aiohttp.ClientSession(**aiohttp_guard())` for the session that fetches it. Checking the first
  URL says nothing about where a redirect goes; the guard checks every connection and every
  redirect target.
"""

from dpcommon.fetch import (
    BLOCKED_HOSTNAMES,
    BLOCKED_NETWORKS,
    SSRFError,
    aiohttp_guard,
    ip_blocked,
    validate_url,
)
from fastapi import HTTPException

# The names this module used before the guard moved to dpcommon
BLOCKED_IP_RANGES = BLOCKED_NETWORKS
is_ip_blocked = ip_blocked

__all__ = [
    "BLOCKED_HOSTNAMES",
    "BLOCKED_IP_RANGES",
    "SSRFError",
    "aiohttp_guard",
    "is_ip_blocked",
    "validate_url",
    "validate_url_or_raise_http",
]


def validate_url_or_raise_http(url: str, resolve_dns: bool = True) -> str:
    """Validate a URL, raising HTTPException 400 on failure. For FastAPI route handlers."""
    try:
        return validate_url(url, resolve_dns=resolve_dns)
    except SSRFError as e:
        raise HTTPException(status_code=400, detail=str(e))
