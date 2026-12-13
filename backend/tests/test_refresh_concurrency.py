"""
A full refresh must not stall the event loop (PLANS.md, Plan A).

On Railway the backend runs one uvicorn worker. When a refresh parsed feeds and extracted
articles on the event loop, every other request (mark read, list, status) waited behind it and
timed out as a 502. These tests pin the fix: parsing and extraction run on worker threads, feeds
refresh a few at a time, and one failing feed doesn't stop the rest.
"""

import asyncio
import time

import pytest

from backend import tasks
from backend.config import state
from backend.feed_parser import FeedParser
from backend.fetcher import Fetcher
from backend.tests.conftest import isolated_test_state

RSS = """<?xml version="1.0"?>
<rss version="2.0"><channel><title>{name}</title><link>https://{host}/</link>
<description>test</description>
<item><title>Story from {name}</title><link>https://{host}/story</link>
<description>{body}</description></item>
</channel></rss>"""

LONG_BODY = "A sentence long enough to count as article content. " * 20

BLOCK_SECONDS = 0.4  # how long each stub parse or extraction holds the CPU


async def _max_loop_lag(until: asyncio.Task, tick: float = 0.01) -> float:
    """The longest the event loop went without running this coroutine while `until` ran."""
    worst = 0.0
    while not until.done():
        start = time.perf_counter()
        await asyncio.sleep(tick)
        worst = max(worst, time.perf_counter() - start - tick)
    return worst


class SlowParseFeedParser(FeedParser):
    """Serves canned RSS, and parses it slowly, the way a large feed blocks the CPU."""

    def __init__(self):
        super().__init__()
        self._min_interval = 0  # rate limiting is tested separately

    async def _download(self, url: str) -> str:
        host = url.split("/")[2]
        return RSS.format(name=host, host=host, body=LONG_BODY)

    def _parse(self, url, content):
        time.sleep(BLOCK_SECONDS)  # stands in for feedparser on a big feed
        return super()._parse(url, content)


@pytest.fixture
def refresh_state(temp_db_path, temp_cache_dir):
    with isolated_test_state(temp_db_path, temp_cache_dir) as db:
        yield db


def _add_feeds(db, count: int, prefix: str = "feed") -> list[int]:
    return [db.add_feed(f"https://{prefix}{i}.example.com/rss", f"{prefix} {i}") for i in range(count)]


def _stored(db, count: int, prefix: str = "feed") -> int:
    """How many of the feeds' stories were saved."""
    return sum(
        db.get_article_by_url(f"https://{prefix}{i}.example.com/story") is not None
        for i in range(count)
    )


@pytest.mark.asyncio
async def test_refresh_leaves_the_event_loop_free(refresh_state):
    _add_feeds(refresh_state, 3)
    state.feed_parser = SlowParseFeedParser()

    refresh = asyncio.create_task(tasks.refresh_all_feeds())
    lag = await _max_loop_lag(refresh)
    await refresh

    # Each parse blocks for 0.4 s. On the event loop, that is a 0.4 s stall for every request.
    assert lag < 0.2, f"event loop stalled for {lag:.2f}s during a refresh"
    assert _stored(refresh_state, 3) == 3


@pytest.mark.asyncio
async def test_refresh_runs_feeds_concurrently_up_to_the_limit(refresh_state, monkeypatch):
    _add_feeds(refresh_state, 8)
    monkeypatch.setattr(tasks, "REFRESH_CONCURRENCY", 3)

    in_flight = 0
    most = 0

    class CountingParser(FeedParser):
        async def fetch(self, url):
            nonlocal in_flight, most
            in_flight += 1
            most = max(most, in_flight)
            await asyncio.sleep(0.05)
            in_flight -= 1
            host = url.split("/")[2]
            return self._parse(url, RSS.format(name=host, host=host, body=LONG_BODY))

    state.feed_parser = CountingParser()
    await tasks.refresh_all_feeds()

    assert most == 3
    assert _stored(refresh_state, 8) == 8


@pytest.mark.asyncio
async def test_a_failing_feed_records_its_error_and_the_others_still_refresh(refresh_state):
    ids = _add_feeds(refresh_state, 3)

    class OneBadFeed(SlowParseFeedParser):
        def _parse(self, url, content):
            if "feed1." in url:
                raise ValueError("Failed to parse feed: not XML")
            return FeedParser._parse(self, url, content)

    state.feed_parser = OneBadFeed()
    await tasks.refresh_all_feeds()

    bad = refresh_state.get_feed(ids[1])
    assert bad.fetch_error and "not XML" in bad.fetch_error
    assert refresh_state.get_feed(ids[0]).fetch_error is None
    assert _stored(refresh_state, 3) == 2
    assert state.refresh_in_progress is False


@pytest.mark.asyncio
async def test_article_extraction_runs_off_the_event_loop():
    class SlowExtractFetcher(Fetcher):
        async def _download(self, url):
            return "<html><body><article><p>" + LONG_BODY + "</p></article></body></html>", url

        def _extract_content(self, url, html):
            time.sleep(BLOCK_SECONDS)  # stands in for trafilatura on a heavy page
            return super()._extract_content(url, html)

    fetcher = SlowExtractFetcher()
    fetch = asyncio.create_task(fetcher.fetch("https://news.example.com/a"))
    lag = await _max_loop_lag(fetch)
    result = await fetch

    assert lag < 0.2, f"event loop stalled for {lag:.2f}s during extraction"
    assert "sentence long enough" in result.content


@pytest.mark.asyncio
async def test_requests_to_one_domain_stay_spaced_when_feeds_run_concurrently():
    parser = FeedParser()
    parser._min_interval = 0.2
    stamps: list[float] = []

    async def hit():
        await parser._rate_limit("same.example.com")
        stamps.append(time.perf_counter())

    await asyncio.gather(hit(), hit(), hit())
    stamps.sort()
    gaps = [b - a for a, b in zip(stamps, stamps[1:])]
    assert all(gap >= 0.18 for gap in gaps), f"requests to one domain came {gaps} apart"
