"""
Generic extraction sometimes returns a page's "related stories" list instead of
its article: trafilatura drops the body when a related section sits beside it.
The fixture is a real news page with every piece of text replaced by filler;
article paragraphs are tagged BODYnn so the test can find them.
"""

from pathlib import Path

import trafilatura

from backend.fetcher import Fetcher

FIXTURE = (Path(__file__).parent / "fixtures" / "related_list_page.html").read_text()
URL = "https://news.example.com/2026/12/10/some-story/123"


def test_fixture_still_reproduces_the_trafilatura_failure():
    raw = trafilatura.extract(FIXTURE, url=URL, output_format="html", include_links=True, favor_recall=True)
    assert "BODY03" not in (raw or "")


def test_link_list_extraction_falls_back_to_article_body():
    result = Fetcher()._extract_content(URL, FIXTURE)
    for marker in ("BODY00", "BODY03", "BODY08"):
        assert marker in result.content
    assert "RELATED01" not in result.content


def test_genuine_link_roundup_is_kept():
    items = "".join(
        f'<li><a href="https://site{i}.example/post">Headline number {i} about a model release this week</a>'
        f' <p>One-line note on item {i}.</p></li>'
        for i in range(30)
    )
    html = f"<html><body><main><article><h1>Weekly links</h1><ul>{items}</ul></article></main></body></html>"
    result = Fetcher()._extract_content("https://roundup.example.com/issue-12", html)
    assert "Headline number 29" in result.content
