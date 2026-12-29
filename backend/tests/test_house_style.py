"""
House style on the copy the app writes: the style tool's automatic fixes over summaries
and briefs (backend/house_style.py).

The tool is the private vendor/style submodule, which CI doesn't check out, so the tests
that run the real tool skip without it. The rest stand a stub in for it.
"""

import asyncio
import json

import pytest

from backend import house_style
from backend.services import brief_generator
from backend.services.brief_generator import BriefGenerator, BriefLength, BriefTone
from backend.summarizer import Summarizer
from backend.tests.test_summarizer import MockProvider

needs_tool = pytest.mark.skipif(
    not house_style.available(), reason="the vendor/style submodule isn't checked out")

DRAFT = {
    "headline": "NVIDIA ships 24 GB card for US developers",
    "summary": (
        "NVIDIA released a card with 24 GB of memory in the US. The company said it was "
        '30 percent faster and quoted a partner: "we tested 3 cards in the US." '
        "It costs $3 per 1M input tokens to run the bundled model."
    ),
    "key_points": ["The card has 24 GB of memory.", "It was 30 percent faster, NVIDIA said."],
    "content_type": "news",
}


@pytest.fixture
def no_tool(tmp_path, monkeypatch):
    """A machine without the style checkout."""
    monkeypatch.setenv("STYLE_REPO_PATH", str(tmp_path / "nowhere"))
    house_style.reset()
    yield
    monkeypatch.undo()
    house_style.reset()


@pytest.fixture
def shouting(monkeypatch):
    """Stand a visible stub in for the fixes, to see where they are applied."""
    monkeypatch.setattr(house_style, "apply", lambda text: text.upper())


# ─── The module ───────────────────────────────────────────────────────────────

@needs_tool
def test_applies_the_data_points_fixes():
    assert house_style.apply(DRAFT["summary"]) == (
        "Nvidia released a card with 24GB of memory in the U.S. The company said it was "
        "30% faster and quoted a partner: “we tested 3 cards in the US.” "
        "It costs $3 per million input tokens to run the bundled model."
    )


@needs_tool
def test_sets_straight_quotes_and_apostrophes_curly():
    assert house_style.apply("OpenAI's model \"won't ship\" this year, the company said.") == (
        "OpenAI’s model “won’t ship” this year, the company said.")


@needs_tool
def test_leaves_conforming_copy_alone():
    copy = "Google DeepMind released an open-weight model that scored 62% in U.S. tests."
    assert house_style.apply(copy) == copy


def test_without_the_checkout_copy_is_returned_as_written(no_tool):
    assert not house_style.available()
    assert house_style.apply(DRAFT["summary"]) == DRAFT["summary"]


def test_a_fault_in_the_tool_leaves_the_copy_as_written(monkeypatch):
    class Broken:
        @staticmethod
        def apply(text, profile):
            raise RuntimeError("rules failed to load")

    monkeypatch.setattr(house_style, "_load", lambda: Broken)
    assert house_style.apply("It scored 62 percent.") == "It scored 62 percent."


def test_empty_copy():
    assert house_style.apply("") == ""


# ─── Where it runs ────────────────────────────────────────────────────────────

def test_summaries_get_the_fixes_in_every_field(shouting):
    provider = MockProvider()
    provider.queue_response(json.dumps(DRAFT))
    summary = Summarizer(provider=provider, critic_enabled=False).summarize(
        "Short article.", "https://example.com/a", title="Original")

    assert summary.one_liner == DRAFT["headline"].upper()
    assert summary.full_summary == DRAFT["summary"].upper()
    assert summary.key_points == [p.upper() for p in DRAFT["key_points"]]
    assert summary.title == "Original"  # the article's own title is not ours to restyle


@needs_tool
def test_a_summary_end_to_end():
    provider = MockProvider()
    provider.queue_response(json.dumps(DRAFT))
    summary = Summarizer(provider=provider, critic_enabled=False).summarize(
        "Short article.", "https://example.com/a", title="Original")

    assert summary.one_liner == "Nvidia ships 24GB card for U.S. developers"
    assert summary.key_points == [
        "The card has 24GB of memory.", "It was 30% faster, Nvidia said."]


def test_briefs_get_the_fixes(shouting):
    from backend.tests.test_brief_generator import MockProvider as BriefProvider

    provider = BriefProvider()
    provider.queue_response("It scored 62 percent.")
    brief = asyncio.run(BriefGenerator(provider=provider).generate(
        article_id=1, title="T", content="Body", length=BriefLength.SENTENCE,
        tone=BriefTone.NEUTRAL))

    assert brief.content == "IT SCORED 62 PERCENT."


def test_brief_prompt_carries_the_house_style():
    from dpcommon.summarize import HOUSE_STYLE

    assert HOUSE_STYLE in brief_generator.SYSTEM_PROMPT
    assert "newsletter editor" in brief_generator.SYSTEM_PROMPT
