"""
Critic runs: what the summarizer's critic pass did, for deciding whether it earns its cost.
"""

import json
from dataclasses import asdict
from typing import TYPE_CHECKING

from .connection import DatabaseConnection

if TYPE_CHECKING:
    from ..summarizer import CriticRun

REASONS = ("long", "newsletter", "sampled")
OUTCOMES = ("revised", "headline", "unchanged", "failed")


class CriticRepository:
    def __init__(self, db: DatabaseConnection):
        self._db = db

    def record(self, run: "CriticRun") -> None:
        row = asdict(run)
        row["revisions"] = json.dumps(row["revisions"])
        for flag in ("headline_changed", "summary_changed", "key_points_changed"):
            row[flag] = int(row[flag])
        cols = ", ".join(row)
        marks = ", ".join("?" for _ in row)
        with self._db.conn() as conn:
            conn.execute(f"INSERT INTO critic_runs ({cols}) VALUES ({marks})", tuple(row.values()))

    def stats(self, days: int | None = None) -> dict:
        """Totals over every run, or the last `days` days: how many, why they ran, what they
        did, and what they cost, overall and per reason."""
        where, params = "", ()
        if days is not None:
            where, params = "WHERE created_at >= datetime('now', ?)", (f"-{int(days)} days",)
        with self._db.conn() as conn:
            rows = conn.execute(
                f"""SELECT reason, outcome, COUNT(*) AS n,
                           SUM(latency_ms) AS latency, SUM(input_tokens) AS tin,
                           SUM(output_tokens) AS tout
                    FROM critic_runs {where} GROUP BY reason, outcome""",
                params,
            ).fetchall()
        overall = _empty()
        by_reason = {r: _empty() for r in REASONS}
        for row in rows:
            for bucket in (overall, by_reason[row["reason"]]):
                bucket["runs"] += row["n"]
                bucket["outcomes"][row["outcome"]] += row["n"]
                bucket["_latency"] += row["latency"] or 0
                bucket["_in"] += row["tin"] or 0
                bucket["_out"] += row["tout"] or 0
        return {**_finish(overall), "by_reason": {r: _finish(b) for r, b in by_reason.items()}}


def _empty() -> dict:
    return {"runs": 0, "outcomes": {o: 0 for o in OUTCOMES}, "_latency": 0, "_in": 0, "_out": 0}


def _finish(b: dict) -> dict:
    """Rates are out of runs that finished (not failed); averages are per run."""
    runs, o = b["runs"], b["outcomes"]
    finished = runs - o["failed"]

    def rate(n: int, out_of: int) -> float | None:
        return round(n / out_of, 4) if out_of else None

    return {
        "runs": runs,
        "outcomes": o,
        # The summary or key points changed: the critic did more than retitle
        "revision_rate": rate(o["revised"], finished),
        "headline_only_rate": rate(o["headline"], finished),
        "unchanged_rate": rate(o["unchanged"], finished),
        "failure_rate": rate(o["failed"], runs),
        "avg_latency_ms": round(b["_latency"] / runs) if runs else None,
        "avg_input_tokens": round(b["_in"] / runs) if runs else None,
        "avg_output_tokens": round(b["_out"] / runs) if runs else None,
    }
