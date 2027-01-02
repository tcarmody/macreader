"""
A signed-in reader (an OAuth user who is not in ADMIN_EMAILS) must not reach
the curator's routes, and must not reach a private feed's story by its id.

These routes used to check only for a sign-in. Uses the fixture from
test_feed_visibility: admin = the shared API-key user, reader = a Google user.
"""

import pytest

from backend.tests.test_feed_visibility import act_as, vis  # noqa: F401  (fixture)


def _admin_only_routes(ids) -> list[tuple[str, str]]:
    article = ids["pub_article"]
    return [
        ("post", "/articles/archive?days=30"),
        ("get", "/articles/duplicates"),
        ("post", f"/articles/{article}/promote"),
        ("post", f"/articles/promote-by-ref?ref={article}"),
        ("post", f"/articles/{article}/brief"),
        ("post", f"/articles/{article}/extract-from-html"),
        ("post", f"/articles/{article}/extract-source"),
        ("post", "/digest/briefs/batch"),
        ("post", "/feeds/refresh"),
        ("post", f"/feeds/{ids['public_feed']}/refresh"),
        ("get", "/feeds/export-opml"),
        ("get", "/gmail/auth/url"),
        ("get", "/gmail/status"),
        ("get", "/gmail/labels"),
        ("put", "/gmail/config"),
        ("post", "/gmail/fetch"),
        ("delete", "/gmail/disconnect"),
    ]


def test_reader_is_refused_on_admin_routes(vis):
    client, _, ids = vis
    act_as(ids["reader_id"])
    allowed = []
    for method, path in _admin_only_routes(ids):
        kwargs = {} if method in ("get", "delete") else {"json": {}}
        resp = getattr(client, method)(path, **kwargs)
        if resp.status_code != 403:
            allowed.append((method, path, resp.status_code))
    assert allowed == []


def test_reader_cannot_archive_shared_articles(vis):
    client, db, ids = vis
    act_as(ids["reader_id"])
    resp = client.post("/articles/archive?days=1")
    assert resp.status_code == 403
    assert db.get_article(ids["pub_article"]) is not None


def test_admin_still_reaches_admin_routes(vis):
    client, _, ids = vis
    act_as(ids["admin_id"])
    assert client.get("/feeds/export-opml").status_code == 200
    assert client.get("/articles/duplicates").status_code == 200
    assert client.post("/articles/archive?days=365").status_code == 200
    assert client.post("/feeds/refresh").status_code == 200


@pytest.fixture
def subscriber(monkeypatch):
    """Stand in for the planned Pro subscriber: a reader who holds the paid
    capabilities. The visibility rules below must hold for them too."""
    from backend import auth

    monkeypatch.setattr(
        auth, "capabilities_for", lambda db, user_id: dict.fromkeys(auth.CAPABILITIES, True)
    )


@pytest.mark.parametrize("suffix", ["fetch-content", "summarize", "related"])
def test_reader_cannot_act_on_private_article(vis, subscriber, suffix):
    client, _, ids = vis
    act_as(ids["reader_id"])
    resp = client.post(f"/articles/{ids['priv_article']}/{suffix}")
    assert resp.status_code == 404


@pytest.mark.parametrize("key", ["pub_article", "priv_featured"])
def test_subscriber_keeps_actions_on_visible_articles(vis, subscriber, key):
    """Public and Featured stories pass the check (503 = the test app has no
    summarizer or search service, which is past both gates)."""
    client, _, ids = vis
    act_as(ids["reader_id"])
    assert client.post(f"/articles/{ids[key]}/summarize").status_code == 503
    assert client.post(f"/articles/{ids[key]}/related").status_code == 503


def test_reader_cannot_ask_about_private_article(vis, subscriber):
    client, _, ids = vis
    act_as(ids["reader_id"])
    resp = client.post(
        f"/articles/{ids['priv_article']}/chat", json={"message": "What does it say?"}
    )
    assert resp.status_code == 404


def test_reader_cannot_use_another_users_library_item(vis):
    client, db, ids = vis
    other = db.users.get_or_create(email="other@example.com", name="Other", provider="google")
    theirs = db.add_standalone_item(
        other, "https://example.com/theirs", "Their saved page", "Their private notes, long enough."
    )
    mine = db.add_standalone_item(
        ids["reader_id"], "https://example.com/mine", "My saved page", "My own notes, long enough."
    )
    act_as(ids["reader_id"])
    assert client.post(f"/articles/{theirs}/fetch-content").status_code == 404


# ─────────────────────────────────────────────────────────────
# Paid features: Ask, related links, on-demand summaries
# ─────────────────────────────────────────────────────────────

def test_reader_cannot_start_paid_features(vis):
    """Admin-only for now, even on a story the reader can open."""
    client, db, ids = vis
    mine = db.add_standalone_item(
        ids["reader_id"], "https://example.com/mine", "My saved page", "My own notes, long enough."
    )
    act_as(ids["reader_id"])
    article = ids["pub_article"]
    calls = [
        (f"/articles/{article}/summarize", None),
        (f"/articles/{article}/related", None),
        (f"/articles/{article}/chat", {"message": "What does it say?"}),
        (f"/standalone/{mine}/summarize", None),
        (f"/standalone/{mine}/related", None),
        ("/summarize", {"url": "https://example.com/a"}),
        ("/summarize/batch", {"urls": ["https://example.com/a"]}),
    ]
    allowed = [
        (path, resp.status_code)
        for path, body in calls
        if (resp := client.post(path, json=body)).status_code != 403
    ]
    assert allowed == []


def test_reader_still_reads_what_exists(vis):
    client, _, ids = vis
    act_as(ids["reader_id"])
    article = ids["pub_article"]
    assert client.get(f"/articles/{article}").status_code == 200
    assert client.get(f"/articles/{article}/chat").status_code == 200


def test_admin_keeps_paid_features(vis):
    """503 = past the gate; the test app has no summarizer or search service."""
    client, _, ids = vis
    act_as(ids["admin_id"])
    article = ids["pub_article"]
    assert client.post(f"/articles/{article}/summarize").status_code != 403
    assert client.post(f"/articles/{article}/related").status_code != 403


def test_auto_summarize_is_dropped_for_a_reader(vis):
    from backend.auth import has_capability
    from backend.routes.standalone import allowed_auto_summarize

    _, db, ids = vis
    assert allowed_auto_summarize(True, db, ids["reader_id"]) is False
    assert allowed_auto_summarize(True, db, ids["admin_id"]) is True
    assert has_capability(db, ids["reader_id"], "ask") is False


def test_status_lists_capabilities(vis):
    client, _, _ = vis
    body = client.get("/auth/status").json()
    assert set(body["capabilities"]) == {"ask", "related", "summarize"}
