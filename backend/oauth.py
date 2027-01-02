"""
OAuth authentication module.

Provides OAuth2 authentication via Google and GitHub providers.
Uses signed cookies for session management.
"""

import base64
import hashlib
import logging
import secrets
import time
from urllib.parse import urlencode
from datetime import datetime, timedelta, timezone
from typing import Any, Optional

from authlib.integrations.starlette_client import OAuth
from fastapi import APIRouter, Header, HTTPException, Query, Request, Response, status
from fastapi.responses import RedirectResponse
from itsdangerous import URLSafeTimedSerializer, BadSignature, SignatureExpired
from pydantic import BaseModel

from .config import config, get_db

logger = logging.getLogger(__name__)

# OAuth client setup
oauth = OAuth()

# Session serializer for secure cookies
_serializer: Optional[URLSafeTimedSerializer] = None

# Serializer for the OAuth `state` parameter. Distinct salt so a state token can
# never be replayed as a session token, even though both are signed with
# SESSION_SECRET.
_state_serializer: Optional[URLSafeTimedSerializer] = None

# How long a login has to make it through the provider round-trip.
STATE_MAX_AGE = 600

# Native apps (no browser cookie, no web origin) sign in through the same
# provider round-trip, then come back to their own URL scheme. The callback
# never puts a session token in that URL: another app can claim a custom
# scheme, and URLs end up in logs. It sends a one-time code instead, which the
# app exchanges at POST /auth/token together with a verifier only it holds
# (the same idea as OAuth's PKCE). A client not in this table can't be sent
# anywhere, so the `client` parameter can't be used as an open redirect.
NATIVE_REDIRECTS: dict[str, str] = {
    "apple": "reader://auth",  # Reader on Mac, iPhone and iPad
}

# How long the app has to exchange its one-time code.
LOGIN_CODE_MAX_AGE = 120

# Codes already exchanged (id -> when it can be forgotten). In memory is
# enough: the backend runs as a single instance, and a restart only makes
# pending codes (at most two minutes old) fail, which means signing in again.
_used_login_codes: dict[str, float] = {}

_code_serializer: Optional[URLSafeTimedSerializer] = None


def get_serializer() -> URLSafeTimedSerializer:
    """Get the session serializer, creating it if needed."""
    global _serializer
    if _serializer is None:
        if not config.SESSION_SECRET:
            raise HTTPException(
                status_code=500,
                detail="SESSION_SECRET not configured"
            )
        _serializer = URLSafeTimedSerializer(config.SESSION_SECRET)
    return _serializer


def get_state_serializer() -> URLSafeTimedSerializer:
    """Get the OAuth state serializer, creating it if needed."""
    global _state_serializer
    if _state_serializer is None:
        if not config.SESSION_SECRET:
            raise HTTPException(
                status_code=500,
                detail="SESSION_SECRET not configured"
            )
        _state_serializer = URLSafeTimedSerializer(
            config.SESSION_SECRET, salt="datapoints-oauth-state"
        )
    return _state_serializer


def setup_oauth():
    """Configure OAuth providers if credentials are available."""
    if config.GOOGLE_CLIENT_ID and config.GOOGLE_CLIENT_SECRET:
        oauth.register(
            name="google",
            client_id=config.GOOGLE_CLIENT_ID,
            client_secret=config.GOOGLE_CLIENT_SECRET,
            server_metadata_url="https://accounts.google.com/.well-known/openid-configuration",
            client_kwargs={"scope": "openid email profile"},
        )
        logger.info("Google OAuth configured")

    if config.GITHUB_CLIENT_ID and config.GITHUB_CLIENT_SECRET:
        oauth.register(
            name="github",
            client_id=config.GITHUB_CLIENT_ID,
            client_secret=config.GITHUB_CLIENT_SECRET,
            authorize_url="https://github.com/login/oauth/authorize",
            access_token_url="https://github.com/login/oauth/access_token",
            api_base_url="https://api.github.com/",
            client_kwargs={"scope": "user:email"},
        )
        logger.info("GitHub OAuth configured")


def get_code_serializer() -> URLSafeTimedSerializer:
    """Serializer for native one-time login codes. Its own salt, so a code can
    never be presented as a session token or as OAuth state."""
    global _code_serializer
    if _code_serializer is None:
        if not config.SESSION_SECRET:
            raise HTTPException(
                status_code=500,
                detail="SESSION_SECRET not configured"
            )
        _code_serializer = URLSafeTimedSerializer(
            config.SESSION_SECRET, salt="datapoints-native-login-code"
        )
    return _code_serializer


def is_email_allowed(email: str) -> bool:
    """Whether this address may sign in: on the invite list, or no list is set.

    OAUTH_ALLOWED_EMAILS holds exact addresses (user@example.com) and domain
    wildcards (*@example.com). Checked at sign-in and again on every request,
    so taking someone off the list cuts off the tokens they already hold.
    """
    if not config.OAUTH_ALLOWED_EMAILS:
        return True
    email_lower = email.lower()
    email_domain = email_lower.split("@")[-1]
    for pattern in config.OAUTH_ALLOWED_EMAILS.split(","):
        pattern = pattern.strip().lower()
        if not pattern:
            continue
        if pattern.startswith("*@"):
            if email_domain == pattern[2:]:
                return True
        elif email_lower == pattern:
            return True
    return False


def _challenge_for(verifier: str) -> str:
    """The S256 challenge for a verifier (base64url of its SHA-256, unpadded)."""
    digest = hashlib.sha256(verifier.encode("ascii", "ignore")).digest()
    return base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")


class UserSession(BaseModel):
    """User session data stored in cookie."""
    email: str
    name: Optional[str] = None
    provider: str  # "google" or "github"
    created_at: str


class OAuthStatus(BaseModel):
    """OAuth configuration status."""
    enabled: bool
    google_enabled: bool
    github_enabled: bool
    user: Optional[UserSession] = None
    is_admin: bool = False
    # Paid features this caller may start: "ask", "related", "summarize".
    # Clients show those controls by capability, not by is_admin.
    capabilities: dict[str, bool] = {}


def create_session_cookie(user: UserSession, response: Response) -> None:
    """Create a signed session cookie."""
    serializer = get_serializer()
    session_data = user.model_dump()
    signed_value = serializer.dumps(session_data)

    # Set cookie with security options
    # Use samesite="none" for cross-origin requests (frontend on different domain than backend)
    # This requires secure=True (HTTPS)
    response.set_cookie(
        key="session",
        value=signed_value,
        max_age=config.SESSION_MAX_AGE,
        httponly=True,
        secure=True,  # Required for samesite="none"
        samesite="none",  # Allow cross-origin cookie sending
        path="/",
    )


def get_session_from_cookie(request: Request) -> Optional[UserSession]:
    """Extract and validate session from cookie or Authorization header.

    A valid session whose address has since left the invite list is refused.
    """
    session = _read_session(request)
    if session and not is_email_allowed(session.email):
        logger.info("Session refused: address is no longer on the invite list")
        return None
    return session


def _read_session(request: Request) -> Optional[UserSession]:
    # First try Authorization header (for cross-origin requests where cookies don't work)
    auth_header = request.headers.get("Authorization")
    if auth_header and auth_header.startswith("Bearer "):
        token = auth_header[7:]  # Remove "Bearer " prefix
        try:
            serializer = get_serializer()
            session_data = serializer.loads(token, max_age=config.SESSION_MAX_AGE)
            return UserSession(**session_data)
        except SignatureExpired:
            logger.debug("Auth token expired")
        except BadSignature:
            logger.warning("Invalid auth token signature")
        except Exception as e:
            logger.warning(f"Error parsing auth token: {e}")

    # Fall back to cookie
    session_cookie = request.cookies.get("session")
    if not session_cookie:
        return None

    try:
        serializer = get_serializer()
        session_data = serializer.loads(
            session_cookie,
            max_age=config.SESSION_MAX_AGE
        )
        return UserSession(**session_data)
    except SignatureExpired:
        logger.debug("Session cookie expired")
        return None
    except BadSignature:
        logger.warning("Invalid session cookie signature")
        return None
    except Exception as e:
        logger.warning(f"Error parsing session cookie: {e}")
        return None


def clear_session_cookie(response: Response) -> None:
    """Clear the session cookie."""
    # Attributes must mirror create_session_cookie() so the deletion matches.
    response.delete_cookie(
        key="session",
        path="/",
        httponly=True,
        secure=True,
        samesite="none",
    )


def verify_oauth_session(request: Request) -> Optional[UserSession]:
    """
    Verify OAuth session from request.

    Returns the user session if valid, None otherwise.
    Used as a FastAPI dependency for protected routes.
    """
    return get_session_from_cookie(request)


def require_oauth_session(request: Request) -> UserSession:
    """
    Require valid OAuth session.

    Raises 401 if not authenticated.
    Used as a FastAPI dependency for protected routes.
    """
    session = get_session_from_cookie(request)
    if not session:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated. Please login.",
        )
    return session


# Create OAuth router
router = APIRouter(prefix="/auth", tags=["auth"])


@router.get("/status")
async def auth_status(
    request: Request,
    x_api_key: Optional[str] = Header(default=None),
) -> OAuthStatus:
    """Get authentication status and available providers."""
    from .auth import CAPABILITIES, is_admin_email

    user = get_session_from_cookie(request)

    # Determine admin status
    is_admin = False
    if user:
        is_admin = is_admin_email(user.email)
    elif not config.OAUTH_ENABLED:
        # Dev mode or API key only - treat as admin
        is_admin = True
    elif x_api_key and config.AUTH_API_KEY and secrets.compare_digest(
        x_api_key, config.AUTH_API_KEY
    ):
        # The shared key is the curator's, with OAuth on or off.
        is_admin = True

    return OAuthStatus(
        enabled=config.OAUTH_ENABLED,
        google_enabled=bool(config.GOOGLE_CLIENT_ID and config.GOOGLE_CLIENT_SECRET),
        github_enabled=bool(config.GITHUB_CLIENT_ID and config.GITHUB_CLIENT_SECRET),
        user=user,
        is_admin=is_admin,
        # Admin-only for now; see auth.capabilities_for for what's planned.
        capabilities={name: is_admin for name in CAPABILITIES},
    )


@router.get("/login/{provider}")
async def login(
    provider: str,
    request: Request,
    client_app: Optional[str] = Query(default=None, alias="client"),
    code_challenge: Optional[str] = None,
):
    """Initiate OAuth login flow.

    A native app passes `client` (a key of NATIVE_REDIRECTS) and
    `code_challenge` (S256 of a verifier it keeps), and is sent back to its own
    URL scheme with a one-time code to exchange at POST /auth/token.
    """
    if provider not in ("google", "github"):
        raise HTTPException(status_code=400, detail=f"Unknown provider: {provider}")

    native: dict[str, str] = {}
    if client_app is not None:
        if client_app not in NATIVE_REDIRECTS:
            raise HTTPException(status_code=400, detail=f"Unknown client: {client_app}")
        if not code_challenge or not 43 <= len(code_challenge) <= 128:
            raise HTTPException(status_code=400, detail="code_challenge is required for app sign-in")
        native = {"client": client_app, "challenge": code_challenge}

    client = oauth.create_client(provider)
    if not client:
        raise HTTPException(
            status_code=400,
            detail=f"Provider {provider} not configured"
        )

    # Generate callback URL
    redirect_uri = str(request.url_for("oauth_callback", provider=provider))

    # Force HTTPS in production (behind reverse proxy like Railway/Vercel)
    if redirect_uri.startswith("http://") and not redirect_uri.startswith("http://localhost") and not redirect_uri.startswith("http://127.0.0.1"):
        redirect_uri = redirect_uri.replace("http://", "https://", 1)

    # Values authlib normally invents for itself and stashes in the session. We
    # generate them up front so they can be sealed into `state` and recovered on
    # the callback without the session cookie (see _restore_oauth_state).
    extras: dict[str, Any] = {}
    if provider == "google":
        # Google is OIDC; authlib binds the id_token's nonce to this value.
        extras["nonce"] = secrets.token_urlsafe(16)
    if client.client_kwargs.get("code_challenge_method"):
        extras["code_verifier"] = secrets.token_urlsafe(48)

    # State doubles as CSRF protection: unguessable, signed, and timestamped.
    state = get_state_serializer().dumps(
        {"provider": provider, "redirect_uri": redirect_uri, **extras, **native}
    )

    return await client.authorize_redirect(
        request, redirect_uri, state=state, **extras
    )


def _restore_oauth_state(request: Request, provider: str) -> None:
    """
    Rebuild authlib's state entry from the signed `state` query parameter.

    authlib keeps the pending login's state in the Starlette session cookie and
    fails the callback with "CSRF Warning! State not equal in request and
    response" when that cookie doesn't come back. The cookie has to survive a
    cross-site redirect chain (frontend domain → API → provider → API), which
    mobile browsers routinely break — the login then fails no matter how many
    times it's retried.

    Because `state` is minted in login() as a signed, timestamped token, the
    callback can validate it on its own and re-seed the session with what
    authlib expects. The cookie is still preferred when it does arrive.
    """
    state = request.query_params.get("state")
    if not state:
        return  # let authlib raise its own mismatch error

    key = f"_state_{provider}_{state}"
    if request.session.get(key):
        return  # cookie survived; authlib's own entry is authoritative

    try:
        payload = get_state_serializer().loads(state, max_age=STATE_MAX_AGE)
    except SignatureExpired:
        raise HTTPException(
            status_code=400,
            detail="Login took too long to complete. Please try again.",
        )
    except Exception as e:  # BadSignature, or anything malformed
        logger.warning(f"Rejected OAuth callback with unverifiable state: {e}")
        raise HTTPException(
            status_code=400,
            detail="Invalid login state. Please try again.",
        )

    if not isinstance(payload, dict) or payload.get("provider") != provider:
        logger.warning(f"OAuth state provider mismatch on {provider} callback")
        raise HTTPException(
            status_code=400,
            detail="Invalid login state. Please try again.",
        )

    data = {"redirect_uri": payload.get("redirect_uri")}
    for field in ("nonce", "code_verifier"):
        if payload.get(field):
            data[field] = payload[field]

    logger.info(f"OAuth state cookie missing on {provider} callback; using signed state")
    request.session[key] = {"data": data, "exp": time.time() + STATE_MAX_AGE}


def _native_login(request: Request, provider: str) -> Optional[dict[str, str]]:
    """The app and challenge sealed into `state` by login(), or None for a web
    login. Read from the signed state, never from the callback's own query, so
    the caller of the callback can't choose where the code goes."""
    try:
        payload = get_state_serializer().loads(
            request.query_params.get("state", ""), max_age=STATE_MAX_AGE
        )
    except Exception:
        return None
    if not isinstance(payload, dict) or payload.get("provider") != provider:
        return None
    client_app, challenge = payload.get("client"), payload.get("challenge")
    if client_app in NATIVE_REDIRECTS and challenge:
        return {"client": client_app, "challenge": challenge}
    return None


@router.get("/callback/{provider}")
async def oauth_callback(provider: str, request: Request):
    """Handle OAuth callback and create session."""
    if provider not in ("google", "github"):
        raise HTTPException(status_code=400, detail=f"Unknown provider: {provider}")

    client = oauth.create_client(provider)
    if not client:
        raise HTTPException(
            status_code=400,
            detail=f"Provider {provider} not configured"
        )

    _restore_oauth_state(request, provider)

    try:
        token = await client.authorize_access_token(request)
    except Exception as e:
        logger.error(f"OAuth callback error: {e}")
        raise HTTPException(
            status_code=400,
            detail=f"Authentication failed: {str(e)}"
        )

    # Get user info based on provider
    if provider == "google":
        user_info = token.get("userinfo")
        if not user_info:
            user_info = await client.userinfo(token=token)

        email = user_info.get("email")
        name = user_info.get("name")

    elif provider == "github":
        resp = await client.get("user", token=token)
        user_data = resp.json()

        # GitHub may not return email in user data, need separate call
        email = user_data.get("email")
        if not email:
            email_resp = await client.get("user/emails", token=token)
            emails = email_resp.json()
            primary_email = next(
                (e for e in emails if e.get("primary")),
                emails[0] if emails else None
            )
            email = primary_email.get("email") if primary_email else None

        name = user_data.get("name") or user_data.get("login")

    if not email:
        raise HTTPException(
            status_code=400,
            detail="Could not retrieve email from OAuth provider"
        )

    # Native sign-in: which app started this, and the challenge it sent.
    native = _native_login(request, provider)

    # Check the invite list (if configured)
    if not is_email_allowed(email):
        logger.warning(f"OAuth login rejected for email: {email}")
        if native:
            return RedirectResponse(
                url=f"{NATIVE_REDIRECTS[native['client']]}?{urlencode({'error': 'not_invited'})}",
                status_code=302,
            )
        raise HTTPException(
            status_code=403,
            detail="Access denied. Email not in allowed list."
        )

    # Create session
    user = UserSession(
        email=email,
        name=name,
        provider=provider,
        created_at=datetime.now(timezone.utc).isoformat(),
    )

    if native:
        # A native app gets a one-time code, never the token, in its URL.
        code = get_code_serializer().dumps({
            "user": user.model_dump(),
            "challenge": native["challenge"],
            "id": secrets.token_urlsafe(16),
        })
        logger.info(f"OAuth login successful: {email} via {provider} ({native['client']} app)")
        return RedirectResponse(
            url=f"{NATIVE_REDIRECTS[native['client']]}?{urlencode({'code': code})}",
            status_code=302,
        )

    # Create session token
    serializer = get_serializer()
    session_data = user.model_dump()
    session_token = serializer.dumps(session_data)

    # Redirect to frontend with token in URL
    # Frontend will store this and send it back on API requests
    frontend_url = config.OAUTH_FRONTEND_URL or "/"
    redirect_url = f"{frontend_url}?auth_token={session_token}"

    response = RedirectResponse(url=redirect_url, status_code=302)

    # Also try to set the cookie (may work for same-site requests)
    create_session_cookie(user, response)

    logger.info(f"OAuth login successful: {email} via {provider}")
    return response


class TokenRequest(BaseModel):
    """A native app's exchange of its one-time code."""
    code: str
    code_verifier: str


class TokenResponse(BaseModel):
    """A session token for the Authorization: Bearer header."""
    token: str
    expires_in: int
    user: UserSession
    is_admin: bool


def _token_response(user: UserSession) -> TokenResponse:
    from .auth import is_admin_email

    return TokenResponse(
        token=get_serializer().dumps(user.model_dump()),
        expires_in=config.SESSION_MAX_AGE,
        user=user,
        is_admin=is_admin_email(user.email),
    )


@router.post("/token")
async def exchange_login_code(body: TokenRequest) -> TokenResponse:
    """Exchange a native app's one-time login code for a session token.

    The code works once, for two minutes, and only with the verifier whose
    challenge the app sent when it started the login.
    """
    invalid = HTTPException(status_code=400, detail="Invalid or expired login code")
    try:
        payload = get_code_serializer().loads(body.code, max_age=LOGIN_CODE_MAX_AGE)
        user = UserSession(**payload["user"])
        challenge, code_id = payload["challenge"], payload["id"]
    except HTTPException:
        raise
    except Exception:
        raise invalid

    if not secrets.compare_digest(_challenge_for(body.code_verifier), challenge):
        raise invalid

    now = time.time()
    for used, forget_at in list(_used_login_codes.items()):
        if forget_at < now:
            _used_login_codes.pop(used, None)
    if code_id in _used_login_codes:
        logger.warning("Login code presented twice")
        raise invalid
    _used_login_codes[code_id] = now + LOGIN_CODE_MAX_AGE + 60

    if not is_email_allowed(user.email):
        raise HTTPException(status_code=403, detail="Access denied. Email not in allowed list.")

    return _token_response(user)


@router.post("/refresh")
async def refresh_token(request: Request) -> TokenResponse:
    """Trade a still-valid session token for a fresh one.

    Tokens last SESSION_MAX_AGE and can't be extended, so an app calls this
    now and then (on launch, say) to stay signed in. An expired token, or one
    whose address has left the invite list, gets 401 and the app signs in again.
    """
    user = get_session_from_cookie(request)
    if not user:
        raise HTTPException(status_code=401, detail="Not authenticated. Please login.")
    return _token_response(user)


@router.post("/logout")
async def logout(response: Response):
    """Clear session and logout."""
    clear_session_cookie(response)
    return {"message": "Logged out successfully"}


@router.get("/me")
async def get_current_user(request: Request) -> Optional[UserSession]:
    """Get current authenticated user."""
    return get_session_from_cookie(request)
