"""
Keeps today's digest warm: rebuilds it in the background every
DIGEST_WARM_INTERVAL_HOURS (default 2, the cache's lifetime), for admins and for
readers, so the first request of the day is answered from the cache. Same pattern
as the Gmail scheduler. 0 turns it off.
"""

import asyncio
import logging

from ..config import config, state

logger = logging.getLogger(__name__)

# Let the server finish starting before the first build
STARTUP_DELAY_SECONDS = 60


class DigestWarmer:
    def __init__(self):
        self._task: asyncio.Task | None = None

    @property
    def running(self) -> bool:
        return self._task is not None and not self._task.done()

    def start(self) -> None:
        hours = config.DIGEST_WARM_INTERVAL_HOURS
        if hours <= 0:
            logger.info("Digest warmer off (DIGEST_WARM_INTERVAL_HOURS=0)")
            return
        if self.running:
            return
        self._task = asyncio.create_task(self._loop(hours * 3600))
        logger.info("Digest warmer started (every %s hours)", hours)

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass
            self._task = None

    async def _loop(self, interval_seconds: float) -> None:
        await asyncio.sleep(STARTUP_DELAY_SECONDS)
        while True:
            await warm_once()
            await asyncio.sleep(interval_seconds)


async def warm_once() -> None:
    """Build today's digest for admins, then for readers. Each failure is logged."""
    service = state.auto_digest_service
    if service is None:
        return
    for admin in (True, False):
        try:
            await service.build("today", admin=admin)
        except asyncio.CancelledError:
            raise
        except Exception:                                          # noqa: BLE001
            logger.exception("Warming the digest failed")


digest_warmer = DigestWarmer()
