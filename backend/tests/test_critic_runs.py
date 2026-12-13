"""
Measuring the critic: every critic run is recorded with why it ran and what it changed,
CRITIC_SAMPLE_RATE runs it on a share of the articles the gate skips, and
GET /statistics/critic reports the totals.
"""

import json

from backend.summarizer import CriticRun, Summarizer

from .test_summarizer import MockProvider, _make_critic_response, _make_step1_response

LONG = "word " * 2500
SHORT = "Short article content. " * 50


def summarizer(provider, **kw):
    runs: list[CriticRun] = []
    s = Summarizer(provider=provider, record_critic=runs.append, **kw)
    return s, runs


def test_a_revising_run_is_recorded_with_what_changed():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    p.queue_response(_make_critic_response(revisions=["tightened the lede"]))
    s, runs = summarizer(p)
    s.summarize(LONG, "https://example.com/long")
    (run,) = runs
    assert (run.reason, run.outcome) == ("long", "revised")
    assert run.headline_changed and run.summary_changed and run.key_points_changed
    assert run.revisions == ["tightened the lede"]
    assert run.url == "https://example.com/long"
    assert run.word_count == 2500
    assert run.draft_tier == "standard" and run.critic_model == "mock-standard"
    assert run.error is None and run.latency_ms >= 0


def test_a_headline_only_run():
    p = MockProvider()
    p.queue_response(_make_step1_response(content_type="newsletter"))
    p.queue_response(json.dumps({
        "headline": "A better headline",
        "summary": "This is the summary from step 1.",
        "key_points": ["Point one", "Point two", "Point three"],
        "revisions_made": [],
    }))
    s, runs = summarizer(p)
    s.summarize(SHORT, "https://example.com/nl")
    assert (runs[0].reason, runs[0].outcome) == ("newsletter", "headline")
    assert not runs[0].summary_changed and not runs[0].key_points_changed


def test_an_unchanged_run():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    p.queue_response(_make_step1_response())
    s, runs = summarizer(p)
    s.summarize(LONG, "https://example.com/long")
    assert runs[0].outcome == "unchanged"


def test_a_failed_run_is_recorded_and_the_first_pass_used():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    p.queue_response("not valid json at all")
    s, runs = summarizer(p)
    summary = s.summarize(LONG, "https://example.com/long")
    assert summary.full_summary == "This is the summary from step 1."
    assert runs[0].outcome == "failed" and "JSON" in runs[0].error


def test_a_skipped_article_records_nothing():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    s, runs = summarizer(p)
    s.summarize(SHORT, "https://example.com/short")
    assert runs == [] and len(p.calls) == 1


def test_the_sample_rate_runs_the_critic_on_articles_the_gate_skips():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    p.queue_response(_make_critic_response())
    s, runs = summarizer(p, critic_sample_rate=1.0)
    summary = s.summarize(SHORT, "https://example.com/short")
    assert len(p.calls) == 2
    assert runs[0].reason == "sampled"
    assert summary.one_liner == "Critic improved headline for article"


def test_no_sampling_when_the_critic_is_off():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    s, runs = summarizer(p, critic_sample_rate=1.0, critic_enabled=False)
    s.summarize(LONG, "https://example.com/long")
    assert runs == [] and len(p.calls) == 1


def test_a_recorder_that_fails_never_fails_the_summary():
    p = MockProvider()
    p.queue_response(_make_step1_response())
    p.queue_response(_make_critic_response())

    def broken(_run):
        raise RuntimeError("disk full")

    s = Summarizer(provider=p, record_critic=broken)
    assert s.summarize(LONG, "https://example.com/long").one_liner


def run(**kw):
    base = dict(url="https://example.com/a", reason="long", word_count=3000,
                content_type="news", draft_tier="standard", critic_model="m",
                outcome="revised", latency_ms=1000, input_tokens=400, output_tokens=200)
    return CriticRun(**{**base, **kw})


def test_stats_count_each_outcome_and_reason(test_db):
    for r in (run(), run(outcome="headline"), run(outcome="unchanged", latency_ms=3000),
              run(outcome="failed", error="boom"),
              run(reason="sampled", outcome="headline"), run(reason="sampled", outcome="unchanged")):
        test_db.critic.record(r)
    s = test_db.critic.stats()
    assert s["runs"] == 6
    assert s["outcomes"] == {"revised": 1, "headline": 2, "unchanged": 2, "failed": 1}
    assert s["revision_rate"] == 0.2          # out of the 5 that finished
    assert s["headline_only_rate"] == 0.4
    assert s["failure_rate"] == round(1 / 6, 4)
    assert s["avg_latency_ms"] == round(8000 / 6)
    assert s["avg_input_tokens"] == 400
    sampled = s["by_reason"]["sampled"]
    assert sampled["runs"] == 2 and sampled["revision_rate"] == 0.0
    assert s["by_reason"]["newsletter"]["runs"] == 0
    assert s["by_reason"]["newsletter"]["revision_rate"] is None


def test_stats_over_the_last_30_days_leave_older_runs_out(test_db):
    test_db.critic.record(run())
    test_db.critic.record(run(outcome="unchanged"))
    with test_db._connection.conn() as conn:
        conn.execute("UPDATE critic_runs SET created_at = datetime('now', '-40 days') "
                     "WHERE outcome = 'unchanged'")
    assert test_db.critic.stats()["runs"] == 2
    assert test_db.critic.stats(days=30)["runs"] == 1


def test_the_stats_route(client, monkeypatch):
    from backend.config import config, state

    monkeypatch.setattr(config, "CRITIC_SAMPLE_RATE", 0.25)
    state.db.critic.record(run())
    data = client.get("/statistics/critic").json()
    assert data["sample_rate"] == 0.25
    assert data["all_time"]["runs"] == 1
    assert data["last_30_days"]["outcomes"]["revised"] == 1


def test_the_server_summarizer_records_to_the_database(test_db, monkeypatch):
    from backend.config import state
    from backend.services.summarizer_selection import new_summarizer

    monkeypatch.setattr(state, "db", test_db)
    p = MockProvider()
    p.queue_response(_make_step1_response())
    p.queue_response(_make_critic_response())
    new_summarizer(p).summarize(LONG, "https://example.com/long")
    assert test_db.critic.stats()["outcomes"]["revised"] == 1
