"""
GET /digest/auto end to end, on articles as feeds store them.

Pins Plan C's failure: feeds give publish times with a time zone (stored as
"...+00:00"), and scoring subtracted them from a naive datetime.now(), so any
digest with articles to score raised TypeError and the route returned 500.
"""

from datetime import datetime, timedelta, timezone

from backend.config import state
from backend.database.models import DBArticle
from backend.clustering import Topic

from .test_auto_digest import MockProvider, make_service


def _article(aid, published):
    return DBArticle(
        id=aid, feed_id=1, url=f"https://x.com/{aid}", title=f"A{aid}",
        content="x", summary_short=None, summary_full=None, key_points=None,
        is_read=False, is_bookmarked=False, published_at=published,
        created_at=published, word_count=100,
    )


def test_scoring_takes_publish_times_with_and_without_a_time_zone(test_db):
    service = make_service(MockProvider(), test_db)
    now = datetime.now(timezone.utc)
    article_map = {
        1: _article(1, now - timedelta(hours=1)),                        # aware
        2: _article(2, (now - timedelta(days=3)).replace(tzinfo=None)),  # naive
        3: _article(3, None),
    }
    topics = [Topic(id="t0", label="Tech", article_ids=[1, 2, 3])]
    selected = service._select_articles(topics, article_map, {}, max_stories=3)
    # No TypeError, and the newer dated article still outranks the older one
    assert set(selected) == {1, 2, 3}
    assert selected.index(1) < selected.index(2)


def test_the_digest_route_builds_a_digest_from_feed_articles(client, monkeypatch):
    db = state.db
    feed_id = db.add_feed(url="https://example.com/feed.xml", name="Feed")
    now = datetime.now(timezone.utc)
    for i in range(6):
        db.add_article(
            feed_id=feed_id, url=f"https://example.com/{i}", title=f"Story {i}",
            content="Something noteworthy happened today. " * 10,
            published_at=now - timedelta(hours=i + 1),   # as a feed gives it
        )
    provider = MockProvider()
    monkeypatch.setattr(state, "auto_digest_service", make_service(provider, db))

    r = client.get("/digest/auto?period=today&refresh=true")   # admin: build now
    assert r.status_code == 200, r.text
    assert r.json()["story_count"] >= 1


# -- the cache, background builds, and the warmer ------------------------------------------

import asyncio
import time

import pytest

from backend.services import digest_warmer


def _seed(db, n=6, public=True):
    feed_id = db.add_feed(url="https://example.com/feed.xml", name="Feed")
    db.update_feed(feed_id, is_public=public)   # readers see public feeds
    now = datetime.now(timezone.utc)
    for i in range(n):
        db.add_article(feed_id=feed_id, url=f"https://example.com/{i}", title=f"Story {i}",
                       content="Something noteworthy happened today. " * 10,
                       published_at=now - timedelta(hours=i + 1))
    return feed_id


def _wait_ready(client, url, tries=50):
    for _ in range(tries):
        body = client.get(url).json()
        if body["status"] == "ready":
            return body
        time.sleep(0.05)
    raise AssertionError("the digest never finished building")


def test_a_cold_digest_says_its_preparing_then_arrives_with_its_stories(client, monkeypatch):
    _seed(state.db)
    monkeypatch.setattr(state, "auto_digest_service", make_service(MockProvider(), state.db))

    first = client.get("/digest/auto?period=today").json()
    assert first["status"] == "preparing" and first["sections"] == []
    assert "being prepared" in first["intro"]

    ready = _wait_ready(client, "/digest/auto?period=today")
    assert ready["cached"] is True
    # A cached digest keeps its sections, so the reader shows its stories
    assert ready["story_count"] >= 1
    assert sum(len(s["articles"]) for s in ready["sections"]) == ready["story_count"]


def test_cold_requests_share_one_build(test_db, monkeypatch):
    _seed(test_db)
    service = make_service(MockProvider(), test_db)

    async def go():
        a = service.build("today", admin=True)
        b = service.build("today", admin=True)
        assert a is b
        await a

    asyncio.run(go())
    assert service.cached("today", admin=True) is not None


def test_readers_and_admins_have_separate_caches(test_db):
    _seed(test_db)
    service = make_service(MockProvider(), test_db)
    asyncio.run(service.generate(period="today", admin=True))
    assert service.cached("today", admin=True) is not None
    assert service.cached("today", admin=False) is None
    asyncio.run(service.generate(period="today", admin=False))
    assert service.cached("today", admin=False) is not None


def test_a_digest_filtered_by_feed_is_built_now_and_not_cached(client, monkeypatch):
    feed_id = _seed(state.db)
    service = make_service(MockProvider(), state.db)
    monkeypatch.setattr(state, "auto_digest_service", service)
    body = client.get(f"/digest/auto?period=today&feed_ids={feed_id}").json()
    assert body["status"] == "ready" and body["story_count"] >= 1
    assert service.cached("today", admin=True) is None


def test_a_failed_build_is_logged_and_the_next_request_tries_again(test_db, caplog):
    _seed(test_db)
    service = make_service(MockProvider(), test_db)

    async def boom(**kw):
        raise RuntimeError("LLM down")

    service.generate = boom

    async def go():
        assert await service.build("today", admin=True) is None
        assert service._building == {}

    asyncio.run(go())
    assert "failed" in caplog.text


def test_the_warmer_builds_today_for_admins_and_readers(test_db, monkeypatch):
    _seed(test_db)
    service = make_service(MockProvider(), test_db)
    monkeypatch.setattr(state, "auto_digest_service", service)
    asyncio.run(digest_warmer.warm_once())
    assert service.cached("today", admin=True) is not None
    assert service.cached("today", admin=False) is not None


def test_the_warmer_is_off_at_zero(monkeypatch):
    from backend.config import config

    monkeypatch.setattr(config, "DIGEST_WARM_INTERVAL_HOURS", 0)
    w = digest_warmer.DigestWarmer()
    w.start()
    assert not w.running


def test_a_digest_cached_before_sections_were_kept_still_loads(test_db):
    test_db.digests.save(period="today", period_start=datetime.now() - timedelta(days=1),
                         period_end=datetime.now(), article_ids=[1], title="T", intro="I",
                         content="# T", format="markdown", tone="neutral",
                         brief_length="short", story_count=1, word_count=2)
    service = make_service(MockProvider(), test_db)
    d = service.cached("today", admin=True)
    assert d is not None and d.sections == [] and d.raw == "# T"


def test_a_reader_with_no_public_stories_gets_an_empty_digest_not_preparing_forever(client, monkeypatch):
    _seed(state.db, public=False)
    service = make_service(MockProvider(), state.db)
    monkeypatch.setattr(state, "auto_digest_service", service)
    asyncio.run(service.generate(period="today", admin=False))
    d = service.cached("today", admin=False)
    assert d is not None and d.story_count == 0


def test_a_failed_build_is_an_error_not_preparing_forever(client, monkeypatch):
    _seed(state.db)
    service = make_service(MockProvider(), state.db)

    async def boom(**kw):
        raise RuntimeError("invalid x-api-key")

    service.generate = boom
    monkeypatch.setattr(state, "auto_digest_service", service)

    assert client.get("/digest/auto?period=today").json()["status"] == "preparing"
    for _ in range(50):
        r = client.get("/digest/auto?period=today")
        if r.status_code != 200:
            break
        time.sleep(0.05)
    assert r.status_code == 503
    # Readers get a plain message, not the provider's error
    assert "couldn't be built" in r.json()["detail"]
    assert "x-api-key" not in r.json()["detail"]


def test_after_the_hold_a_request_tries_building_again(client, monkeypatch):
    from backend.services import auto_digest

    _seed(state.db)
    service = make_service(MockProvider(), state.db)
    real_generate = service.generate
    calls = {"n": 0}

    async def flaky(**kw):
        calls["n"] += 1
        if calls["n"] == 1:
            raise RuntimeError("LLM down")
        return await real_generate(**kw)

    service.generate = flaky
    monkeypatch.setattr(state, "auto_digest_service", service)
    monkeypatch.setattr(auto_digest, "_FAILED_BUILD_HOLD_SECONDS", 0)

    client.get("/digest/auto?period=today")          # starts the build that fails
    for _ in range(50):
        if service._failed_at:
            break
        time.sleep(0.05)
    assert service._failed_at
    ready = _wait_ready(client, "/digest/auto?period=today")
    assert ready["story_count"] >= 1
    assert service._failed_at == {}                  # a good build clears the failure
