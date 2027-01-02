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


@pytest.mark.parametrize("suffix", ["fetch-content", "summarize", "related"])
def test_reader_cannot_act_on_private_article(vis, suffix):
    client, _, ids = vis
    act_as(ids["reader_id"])
    resp = client.post(f"/articles/{ids['priv_article']}/{suffix}")
    assert resp.status_code == 404


def test_reader_cannot_ask_about_private_article(vis):
    client, _, ids = vis
    act_as(ids["reader_id"])
    resp = client.post(
        f"/articles/{ids['priv_article']}/chat", json={"message": "What does it say?"}
    )
    assert resp.status_code == 404


@pytest.mark.parametrize("key", ["pub_article", "priv_featured"])
def test_reader_keeps_actions_on_visible_articles(vis, key):
    """Public and Featured stories pass the check (503 = the test app has no
    summarizer or search service, which is past the gate)."""
    client, _, ids = vis
    act_as(ids["reader_id"])
    assert client.post(f"/articles/{ids[key]}/summarize").status_code != 404
    assert client.post(f"/articles/{ids[key]}/related").status_code != 404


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
    assert client.post(f"/articles/{theirs}/summarize").status_code == 404
    assert client.post(f"/articles/{mine}/summarize").status_code != 404
