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


# ---------------------------------------------------------------------------
# What a refresh still did on the event loop after the first fix: the DNS check on every URL,
# and every database and search-index write, one new article after another with no pause
# ---------------------------------------------------------------------------


@pytest.fixture
def slow_dns(monkeypatch):
    """Every DNS lookup takes BLOCK_SECONDS, as with a slow or failing resolver."""
    import socket

    def getaddrinfo(host, port, *args, **kwargs):
        time.sleep(BLOCK_SECONDS)
        return [(socket.AF_INET, socket.SOCK_STREAM, socket.IPPROTO_TCP, "", ("93.184.216.34", port))]

    monkeypatch.setattr(socket, "getaddrinfo", getaddrinfo)


@pytest.mark.asyncio
async def test_a_slow_dns_lookup_for_a_feed_leaves_the_event_loop_free(slow_dns):
    class CannedParser(FeedParser):
        async def _download(self, url):
            return RSS.format(name="slow", host="slow.example.com", body=LONG_BODY)

    parser = CannedParser()
    parser._min_interval = 0
    fetch = asyncio.create_task(parser.fetch("https://slow.example.com/rss"))
    lag = await _max_loop_lag(fetch)

    assert lag < 0.2, f"event loop stalled for {lag:.2f}s on a DNS lookup"
    assert (await fetch).title == "slow"


@pytest.mark.asyncio
async def test_a_slow_dns_lookup_for_an_article_leaves_the_event_loop_free(slow_dns):
    class CannedFetcher(Fetcher):
        async def _download(self, url):
            return "<html><body><article><p>" + LONG_BODY + "</p></article></body></html>", url

    fetch = asyncio.create_task(CannedFetcher().fetch("https://slow.example.com/a"))
    lag = await _max_loop_lag(fetch)

    assert lag < 0.2, f"event loop stalled for {lag:.2f}s on a DNS lookup"
    assert "sentence long enough" in (await fetch).content


@pytest.mark.asyncio
async def test_the_dns_check_still_refuses_a_private_address(monkeypatch):
    import socket

    from backend.url_validator import SSRFError

    monkeypatch.setattr(
        socket, "getaddrinfo",
        lambda host, port, *a, **k: [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("10.0.0.5", port))],
    )
    with pytest.raises(SSRFError):
        await FeedParser().fetch("https://inside.example.com/rss")
    with pytest.raises(SSRFError):
        await Fetcher().fetch("https://inside.example.com/a")


def _big_feed(count: int):
    """A parsed feed of `count` full-text stories, so nothing needs fetching."""
    items = "".join(
        f"<item><title>Story {i}</title><link>https://big.example.com/{i}</link>"
        f"<description>{LONG_BODY}</description></item>"
        for i in range(count)
    )
    xml = (
        '<?xml version="1.0"?><rss version="2.0"><channel><title>big</title>'
        f"<link>https://big.example.com/</link><description>test</description>{items}"
        "</channel></rss>"
    )
    return FeedParser()._parse("https://big.example.com/rss", xml)


WRITE_SECONDS = 0.03  # one article's database and search-index write on a slow disk


@pytest.mark.asyncio
async def test_storing_a_feed_of_new_articles_leaves_the_event_loop_free(refresh_state, monkeypatch):
    feed_id = refresh_state.add_feed("https://big.example.com/rss", "big")
    add_article = refresh_state.add_article

    def slow_add_article(*args, **kwargs):
        time.sleep(WRITE_SECONDS)
        return add_article(*args, **kwargs)

    monkeypatch.setattr(refresh_state, "add_article", slow_add_article)

    store = asyncio.create_task(tasks.fetch_feed_articles(feed_id, _big_feed(30)))
    lag = await _max_loop_lag(store)
    await store

    # 30 articles at 30 ms each is 0.9 s. Back to back on the event loop, that is one stall.
    assert lag < 0.2, f"event loop stalled for {lag:.2f}s storing new articles"
    stored = refresh_state.get_articles(user_id=1, feed_id=feed_id, limit=100)
    assert len(stored) == 30


@pytest.mark.asyncio
async def test_a_feed_with_nothing_new_asks_the_database_once(refresh_state, monkeypatch):
    feed_id = refresh_state.add_feed("https://big.example.com/rss", "big")
    feed = _big_feed(25)
    await tasks.fetch_feed_articles(feed_id, feed)

    opened = 0
    conn = refresh_state._connection.conn

    def counting_conn():
        nonlocal opened
        opened += 1
        return conn()

    monkeypatch.setattr(refresh_state._connection, "conn", counting_conn)
    await tasks.fetch_feed_articles(feed_id, feed)

    # It used to look up each of the feed's URLs with a query of its own
    assert opened == 1


@pytest.mark.asyncio
async def test_articles_keep_feed_order_and_duplicates_are_stored_once(refresh_state):
    feed_id = refresh_state.add_feed("https://big.example.com/rss", "big")
    feed = _big_feed(6)
    feed.items.append(feed.items[2])  # the same story listed twice
    refresh_state.add_article(feed_id=feed_id, url="https://big.example.com/4", title="Already here")

    await tasks.fetch_feed_articles(feed_id, feed)

    with refresh_state._connection.conn() as c:
        rows = c.execute("SELECT url, title FROM articles ORDER BY id").fetchall()
    assert [r["url"].rsplit("/", 1)[1] for r in rows] == ["4", "0", "1", "2", "3", "5"]
    assert rows[0]["title"] == "Already here"


def test_search_index_writes_from_two_threads_both_land(tmp_path):
    """A refresh now writes from a worker thread while a request may write from the loop."""
    import threading

    from backend.search import SearchIndex

    index = SearchIndex(tmp_path / "idx")
    errors: list[Exception] = []

    def write(start: int):
        try:
            for i in range(start, start + 15):
                index.add(i, 1, f"Title {i}", "Body text", None, None)
        except Exception as e:  # pragma: no cover
            errors.append(e)

    threads = [threading.Thread(target=write, args=(n * 100,)) for n in range(3)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    assert not errors
    index._index.reload()
    assert index.count() == 45
