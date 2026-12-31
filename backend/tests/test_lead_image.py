"""The lead image a story's row carries: the page's og:image, else its first real image."""

import pytest

from backend.config import state
from backend.database.models import DBArticle
from backend.schemas import lead_image


def article(featured_image=None, content=None) -> DBArticle:
    from datetime import datetime
    return DBArticle(
        id=1, feed_id=1, url="https://example.com/a", title="A", content=content,
        summary_short=None, summary_full=None, key_points=None, is_read=False,
        is_bookmarked=False, published_at=None, created_at=datetime.now(),
        featured_image=featured_image,
    )


class TestLeadImage:
    def test_prefers_the_page_image(self):
        a = article("https://cdn.example.com/og.jpg", '<img src="https://example.com/inline.png">')
        assert lead_image(a) == "https://cdn.example.com/og.jpg"

    def test_falls_back_to_first_content_image(self):
        a = article(None, '<p>Hi</p><img alt="x" src="https://example.com/one.png"><img src="https://example.com/two.png">')
        assert lead_image(a) == "https://example.com/one.png"

    def test_skips_tracking_pixels(self):
        a = article(None, '<img src="https://t.example.com/p.gif" width="1" height="1"><img src="https://example.com/real.jpg" width="800">')
        assert lead_image(a) == "https://example.com/real.jpg"

    def test_protocol_relative_and_escaped_addresses(self):
        assert lead_image(article("//cdn.example.com/a.jpg?x=1&amp;y=2")) == "https://cdn.example.com/a.jpg?x=1&y=2"

    @pytest.mark.parametrize("bad", ["", "/relative.png", "data:image/png;base64,AAAA", "javascript:alert(1)"])
    def test_rejects_what_a_client_cannot_load(self, bad):
        assert lead_image(article(bad, f'<img src="{bad}">')) is None

    def test_none_without_any_image(self):
        assert lead_image(article(None, "<p>Words only.</p>")) is None


class TestLeadImageInLists:
    def test_list_rows_carry_the_image(self, client_with_data):
        client, data = client_with_data
        first, second = data["article_ids"]
        state.db.articles.set_featured_image_if_missing(first, "https://cdn.example.com/og.jpg")
        client.post(f"/articles/{first}/feature", json={"note": None})

        rows = {r["id"]: r for r in client.get("/articles").json()}
        assert rows[first]["featured_image"] == "https://cdn.example.com/og.jpg"
        assert rows[second]["featured_image"] is None

        featured = client.get("/articles?featured_only=true").json()
        assert [r["featured_image"] for r in featured] == ["https://cdn.example.com/og.jpg"]

    def test_saved_image_is_not_replaced(self, client_with_data):
        _, data = client_with_data
        first = data["article_ids"][0]
        state.db.articles.set_featured_image_if_missing(first, "https://cdn.example.com/first.jpg")
        state.db.articles.set_featured_image_if_missing(first, "https://cdn.example.com/second.jpg")
        assert state.db.get_article(first).featured_image == "https://cdn.example.com/first.jpg"
