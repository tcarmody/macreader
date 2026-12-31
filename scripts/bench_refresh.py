"""
Measure how slow simple requests get while a full feed refresh runs (PLANS.md, Plan A).

    uv run python scripts/bench_refresh.py                 # 110 feeds, no DNS delay
    uv run python scripts/bench_refresh.py --dns-ms 300    # every DNS lookup takes 300 ms
    uv run python scripts/bench_refresh.py --profile       # also say what held the event loop

It starts three things on this machine, touching nothing outside a temporary directory:

- an origin server with `--feeds` RSS feeds, each on its own hostname (`feedN.bench.test`),
  whose items are summary-only so the refresh fetches every article page;
- the real backend (one uvicorn worker, as on Railway) on a database seeded with
  `--seed-articles` articles and a full search index;
- a probe that asks the backend for `GET /status` and `GET /feeds` ten times a second, before
  the refresh and during it.

The backend process resolves `*.bench.test` to this machine, optionally after `--dns-ms` of
sleep to stand in for a slow resolver, and lets the SSRF guard through to loopback. Nothing
else about the backend is changed.
"""

from __future__ import annotations

import argparse
import asyncio
import os
import socket
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
BENCH_SUFFIX = ".bench.test"

PARAGRAPH = (
    "Researchers described a method that reduces the cost of training large models, and "
    "said early results held up across several benchmarks they had not tuned for. "
)


# ---------------------------------------------------------------------------
# Origin: feeds and article pages
# ---------------------------------------------------------------------------


def _article_html(feed: int, item: int) -> str:
    body = "".join(f"<p>{PARAGRAPH * 3} ({feed}-{item}-{n})</p>\n" for n in range(40))
    nav = "".join(f'<li><a href="/section/{n}">Section {n}</a></li>' for n in range(60))
    related = "".join(
        f'<li><a href="/article/{n}">Another headline number {n}</a></li>' for n in range(80)
    )
    return (
        f"<html><head><title>Story {item} from feed {feed}</title></head><body>"
        f"<nav><ul>{nav}</ul></nav><article><h1>Story {item} from feed {feed}</h1>{body}</article>"
        f"<aside><ul>{related}</ul></aside><footer>{'<div>footer</div>' * 200}</footer>"
        "</body></html>"
    )


def run_origin(port: int, items: int) -> None:
    from aiohttp import web

    async def feed(request: web.Request) -> web.Response:
        host = request.host
        n = host.split(".")[0].removeprefix("feed")
        entries = "".join(
            f"<item><title>Story {i} from feed {n}</title>"
            f"<link>http://{host}/article/{i}</link>"
            f"<description>Short teaser {i}.</description></item>"
            for i in range(items)
        )
        xml = (
            '<?xml version="1.0"?><rss version="2.0"><channel>'
            f"<title>Feed {n}</title><link>http://{host}/</link>"
            f"<description>bench</description>{entries}</channel></rss>"
        )
        return web.Response(text=xml, content_type="application/rss+xml")

    async def article(request: web.Request) -> web.Response:
        n = request.host.split(".")[0].removeprefix("feed")
        return web.Response(
            text=_article_html(int(n), int(request.match_info["item"])), content_type="text/html"
        )

    app = web.Application()
    app.router.add_get("/feed.xml", feed)
    app.router.add_get("/article/{item}", article)
    web.run_app(app, host="127.0.0.1", port=port, print=None)


# ---------------------------------------------------------------------------
# Backend: the real app, with DNS for *.bench.test pointed at this machine
# ---------------------------------------------------------------------------


def _patch_network(dns_ms: float) -> None:
    """Resolve *.bench.test to loopback (after `dns_ms`), and let the SSRF guard reach it."""
    from dpcommon.fetch import ssrf

    ssrf.BLOCKED_NETWORKS[:] = [n for n in ssrf.BLOCKED_NETWORKS if str(n) != "127.0.0.0/8"]

    real = socket.getaddrinfo

    def getaddrinfo(host, port, *args, **kwargs):
        if isinstance(host, str) and host.endswith(BENCH_SUFFIX):
            if dns_ms:
                time.sleep(dns_ms / 1000)
            return real("127.0.0.1", port, *args, **kwargs)
        return real(host, port, *args, **kwargs)

    socket.getaddrinfo = getaddrinfo


def _seed(db_path: Path, feeds: int, origin_port: int, seed_articles: int) -> None:
    import sqlite3

    from backend.database import Database
    from backend.search import SearchIndex

    db = Database(db_path)
    conn = sqlite3.connect(db_path)
    conn.execute("INSERT INTO feeds (url, name) VALUES ('newsletter://old', 'Old')")
    old_feed = conn.execute("SELECT id FROM feeds").fetchone()[0]
    body = "<p>" + PARAGRAPH * 12 + "</p>"
    conn.executemany(
        "INSERT INTO articles (feed_id, url, title, content, published_at) "
        "VALUES (?, ?, ?, ?, datetime('now', ?))",
        (
            (old_feed, f"https://old.example/{i}", f"Old story {i}", f"{body}<p>{i}</p>",
             f"-{i} minutes")
            for i in range(seed_articles)
        ),
    )
    conn.executemany(
        "INSERT INTO feeds (url, name) VALUES (?, ?)",
        (
            (f"http://feed{n}{BENCH_SUFFIX}:{origin_port}/feed.xml", f"Feed {n}")
            for n in range(feeds)
        ),
    )
    conn.commit()
    conn.close()
    db.set_search(SearchIndex(db_path.parent / "tantivy_index"))
    db.rebuild_search_index()


def _install_profile():
    """
    Time the calls a refresh makes, counting only those made on the event loop's thread.
    Returns a function that reports them.
    """
    import threading

    from backend import tasks, url_validator
    from backend.database import Database
    from backend.notification_service import NotificationService
    from backend.search import SearchIndex

    totals: dict[str, list[float]] = {}
    loop_thread = threading.get_ident()

    def timed(owner, name: str, label: str) -> None:
        original = getattr(owner, name)

        def wrapper(*args, **kwargs):
            if threading.get_ident() != loop_thread:
                return original(*args, **kwargs)
            start = time.perf_counter()
            try:
                return original(*args, **kwargs)
            finally:
                totals.setdefault(label, []).append(time.perf_counter() - start)

        setattr(owner, name, wrapper)

    timed(url_validator, "validate_url", "validate_url (DNS)")
    timed(SearchIndex, "add", "search index add")
    timed(Database, "add_article", "add_article (database + search index)")
    timed(Database, "get_article_by_url", "get_article_by_url")
    timed(Database, "get_article", "get_article")
    timed(Database, "get_setting", "get_setting")
    timed(Database, "update_feed_fetched", "update_feed_fetched")
    timed(NotificationService, "evaluate_and_record", "notification rules")
    timed(tasks, "select_summarizer", "select_summarizer")

    def report() -> dict:
        return {
            label: {
                "calls": len(times),
                "total_ms": round(sum(times) * 1000, 1),
                "max_ms": round(max(times) * 1000, 1),
            }
            for label, times in totals.items()
        }

    return report


def run_backend(args: argparse.Namespace) -> None:
    sys.path.insert(0, str(REPO))
    _patch_network(args.dns_ms)
    db_path = Path(os.environ["DB_PATH"])
    _seed(db_path, args.feeds, args.origin_port, args.seed_articles)

    import uvicorn

    from backend.server import app

    profile = _install_profile() if args.profile else dict

    # Longest gap between two turns of the event loop, reset each time the probe reads it
    lag = {"max": 0.0}

    async def watch_loop() -> None:
        tick = 0.005
        while True:
            start = time.perf_counter()
            await asyncio.sleep(tick)
            lag["max"] = max(lag["max"], time.perf_counter() - start - tick)

    @app.get("/bench/lag")
    async def read_lag() -> dict:
        from backend.config import state

        worst, lag["max"] = lag["max"], 0.0
        return {"max_lag_ms": worst * 1000, "refreshing": state.refresh_in_progress}

    @app.get("/bench/profile")
    async def read_profile() -> dict:
        return profile()

    config = uvicorn.Config(app, host="127.0.0.1", port=args.port, log_level="warning")
    server = uvicorn.Server(config)

    async def main() -> None:
        watcher = asyncio.create_task(watch_loop())
        await server.serve()
        watcher.cancel()

    asyncio.run(main())


# ---------------------------------------------------------------------------
# Probe
# ---------------------------------------------------------------------------


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _summary(samples: list[float]) -> str:
    if not samples:
        return "no samples"
    ordered = sorted(samples)
    p95 = ordered[min(len(ordered) - 1, int(len(ordered) * 0.95))]
    return (
        f"median {statistics.median(ordered):7.1f} ms   p95 {p95:7.1f} ms   "
        f"max {ordered[-1]:7.1f} ms   ({len(ordered)} requests)"
    )


async def probe(args: argparse.Namespace, base: str) -> dict:
    import aiohttp

    paths = ["/status", "/feeds"]
    idle: dict[str, list[float]] = {p: [] for p in paths}
    busy: dict[str, list[float]] = {p: [] for p in paths}
    lags: list[float] = []

    async with aiohttp.ClientSession() as session:
        async def wait_until_up() -> None:
            for _ in range(600):
                try:
                    async with session.get(base + "/status") as r:
                        if r.status == 200:
                            return
                except aiohttp.ClientError:
                    pass
                await asyncio.sleep(0.5)
            raise RuntimeError("backend did not start")

        async def one(path: str, into: dict[str, list[float]]) -> None:
            start = time.perf_counter()
            async with session.get(base + path) as r:
                await r.read()
            into[path].append((time.perf_counter() - start) * 1000)

        async def sample(into: dict[str, list[float]]) -> dict:
            # Requests go out on a fixed beat whether or not the last ones came back, so a
            # stalled server shows up as slow requests, not as fewer of them
            pending = [asyncio.create_task(one(p, into)) for p in paths]
            async with session.get(base + "/bench/lag") as r:
                state = await r.json()
            await asyncio.gather(*pending)
            return state

        await wait_until_up()
        await sample({p: [] for p in paths})  # warm up, and reset the lag counter
        for _ in range(30):
            await sample(idle)
            await asyncio.sleep(0.1)
        idle_lag = (await sample(idle))["max_lag_ms"]

        started = time.perf_counter()
        async with session.post(base + "/feeds/refresh") as r:
            await r.read()
        seen_running = False
        while True:
            state = await sample(busy)
            lags.append(state["max_lag_ms"])
            seen_running = seen_running or state["refreshing"]
            if seen_running and not state["refreshing"]:
                break
            if time.perf_counter() - started > args.max_seconds:
                print("  (gave up waiting for the refresh to finish)")
                break
            await asyncio.sleep(0.1)
        duration = time.perf_counter() - started

        async with session.get(base + "/bench/profile") as r:
            profile = await r.json()

    return {
        "idle": idle, "busy": busy, "idle_lag": idle_lag, "lags": lags,
        "duration": duration, "profile": profile,
    }


def orchestrate(args: argparse.Namespace) -> None:
    origin_port, port = _free_port(), _free_port()
    with tempfile.TemporaryDirectory(prefix="bench-refresh-") as tmp:
        env = {
            **os.environ,
            "DB_PATH": str(Path(tmp) / "articles.db"),
            "CACHE_DIR": str(Path(tmp) / "cache"),
            "AUTH_API_KEY": "",
            "ANTHROPIC_API_KEY": "", "OPENAI_API_KEY": "", "GOOGLE_API_KEY": "",
            "OAUTH_ENABLED": "false",
            "RATE_LIMIT_PER_MINUTE": "0",  # the probe sends about 30 requests a second
            "ENABLE_JS_RENDER": "false", "ENABLE_ARCHIVE": "false",
            "no_proxy": "*", "NO_PROXY": "*",
        }
        me = [sys.executable, str(Path(__file__).resolve())]
        origin = subprocess.Popen(
            [*me, "--role", "origin", "--origin-port", str(origin_port),
             "--items", str(args.items)],
            env=env, cwd=tmp,
        )
        backend = subprocess.Popen(
            [*me, "--role", "backend", "--origin-port", str(origin_port), "--port", str(port),
             "--feeds", str(args.feeds), "--seed-articles", str(args.seed_articles),
             "--dns-ms", str(args.dns_ms), *(["--profile"] if args.profile else [])],
            env=env, cwd=tmp,
        )
        try:
            result = asyncio.run(probe(args, f"http://127.0.0.1:{port}"))
        finally:
            for child in (backend, origin):
                child.terminate()
            for child in (backend, origin):
                try:
                    child.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    child.kill()

        print(
            f"\n{args.feeds} feeds x {args.items} new articles, {args.seed_articles} articles "
            f"already stored, DNS lookups take {args.dns_ms:g} ms"
        )
        print(f"Refresh took {result['duration']:.1f} s")
        for path in result["idle"]:
            print(f"  GET {path:8} idle            {_summary(result['idle'][path])}")
            print(f"  GET {path:8} during refresh  {_summary(result['busy'][path])}")
        print(
            f"  Event loop's longest stall: idle {result['idle_lag']:.1f} ms, "
            f"during refresh {max(result['lags'], default=0):.1f} ms"
        )
        if result["profile"]:
            print("  Time on the event loop, by call:")
            rows = sorted(result["profile"].items(), key=lambda kv: -kv[1]["total_ms"])
            for label, row in rows:
                print(
                    f"    {label:40} {row['calls']:6} calls   total {row['total_ms']:9.1f} ms"
                    f"   longest {row['max_ms']:8.1f} ms"
                )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--feeds", type=int, default=110)
    parser.add_argument("--items", type=int, default=5, help="new articles per feed")
    parser.add_argument("--seed-articles", type=int, default=30000)
    parser.add_argument("--dns-ms", type=float, default=0, help="delay added to each DNS lookup")
    parser.add_argument("--profile", action="store_true",
                        help="time the calls the refresh makes on the event loop")
    parser.add_argument("--max-seconds", type=float, default=600)
    parser.add_argument("--role", choices=["origin", "backend"], help=argparse.SUPPRESS)
    parser.add_argument("--origin-port", type=int, help=argparse.SUPPRESS)
    parser.add_argument("--port", type=int, help=argparse.SUPPRESS)
    args = parser.parse_args()

    if args.role == "origin":
        run_origin(args.origin_port, args.items)
    elif args.role == "backend":
        run_backend(args)
    else:
        orchestrate(args)


if __name__ == "__main__":
    main()
