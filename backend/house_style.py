"""
House style for copy the app writes itself: summaries and newsletter briefs.

The Data Points style guide lives in the style repository, with the style tool
that applies it. Its sentence rules are in the prompts (`dpcommon.summarize`'s
HOUSE_STYLE). This module is the finish: the tool's automatic fixes
(`batchstyle.autofix`, the mechanical pass) under the Data Points profile, run
over what the model returns. No model call. The tool's flags, which want an
editor's reading, are dropped; Composer's style check raises them on a draft.

The style repository is private, so it is not a dependency. It is the
`vendor/style` submodule, loaded from the checkout when it is there (the tool
reads its rules from the checkout anyway). Without it, as on a build that
doesn't fetch submodules, copy is returned as written and the prompts carry the
style alone. STYLE_REPO_PATH names another checkout.
"""

from __future__ import annotations

import logging
import os
import sys
import threading
from pathlib import Path

logger = logging.getLogger(__name__)

# The style tool's profile for this publication (vendor/style/profiles/).
PROFILE = "data-points"

_REPO_ROOT = Path(__file__).resolve().parent.parent
_lock = threading.Lock()
_loaded = False
_autofix = None


def _checkout() -> Path:
    return Path(os.environ.get("STYLE_REPO_PATH") or _REPO_ROOT / "vendor" / "style")


def _load():
    """The style tool's autofix module, or None when there is no checkout of it."""
    global _loaded, _autofix
    with _lock:
        if _loaded:
            return _autofix
        _loaded = True
        checkout = _checkout()
        if not (checkout / "batchstyle" / "autofix.py").is_file():
            logger.info(
                "No style tool at %s: summaries and briefs get the prompts' house style "
                "but not the automatic fixes (git submodule update --init)", checkout)
            return None
        try:
            if str(checkout) not in sys.path:
                sys.path.append(str(checkout))
            from batchstyle import autofix, profiles

            profiles.resolve(PROFILE)  # fail here, once, if the profile is gone
            _autofix = autofix
        except Exception:
            logger.exception("The style tool at %s would not load; skipping its fixes", checkout)
            _autofix = None
        return _autofix


def available() -> bool:
    """Whether the automatic fixes will be applied."""
    return _load() is not None


def apply(text: str) -> str:
    """`text` with the Data Points automatic fixes applied. Never raises: a fault in the
    tool leaves the copy as the model wrote it."""
    if not text:
        return text
    autofix = _load()
    if autofix is None:
        return text
    try:
        return autofix.apply(text, PROFILE)
    except Exception:
        logger.exception("The style fixes failed; leaving the copy as written")
        return text


def reset() -> None:
    """Forget the loaded tool, so the next call looks for the checkout again (tests)."""
    global _loaded, _autofix
    with _lock:
        _loaded = False
        _autofix = None
