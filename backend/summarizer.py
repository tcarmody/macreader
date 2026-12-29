"""
Summarizer - LLM-powered article summarization.

The prompts, the request, and the parser are dpcommon's (`dpcommon.summarize`),
shared with Composer; edit the prompts there. This module adds what only
DataPoints does:
- Automatic model selection (standard for long or technical articles)
- The critic pass on long articles and newsletters, and on a sample of the rest
  (CRITIC_SAMPLE_RATE), each run recorded for GET /statistics/critic
- Cache integration
"""

import random
import time
from dataclasses import dataclass, field
from enum import Enum
from typing import TYPE_CHECKING, Callable

from dpcommon import summarize as shared
from dpcommon.llm import LLMProvider, AnthropicProvider
from dpcommon.llm import ModelTier

from . import house_style
from .extractors import strip_html_if_present

if TYPE_CHECKING:
    from .cache import TieredCache


class Model(Enum):
    """Model tier selection for summarization."""
    SONNET = "standard"  # Default: Claude Sonnet 5.5 on Anthropic
    HAIKU = "fast"       # Quick, cheap model


@dataclass
class Summary:
    """Structured article summary."""
    title: str
    one_liner: str          # 1 sentence for feed view
    full_summary: str       # 3-5 paragraphs
    key_points: list[str]   # Bullet points
    model_used: Model
    cached: bool = False


@dataclass
class CriticRun:
    """One critic pass: why it ran and what it changed. Recorded in critic_runs."""
    url: str
    # Why it ran: "long" (over 2,000 words), "newsletter", or "sampled"
    # (CRITIC_SAMPLE_RATE picked an article the gate would have skipped)
    reason: str
    word_count: int
    content_type: str | None
    draft_tier: str              # the first pass's tier: "fast" or "standard"
    critic_model: str
    # "revised" (summary or key points changed), "headline" (only the headline
    # changed), "unchanged", or "failed" (the first pass was used)
    outcome: str
    headline_changed: bool = False
    summary_changed: bool = False
    key_points_changed: bool = False
    revisions: list[str] = field(default_factory=list)
    error: str | None = None
    latency_ms: int = 0
    input_tokens: int = 0
    output_tokens: int = 0


@dataclass
class _CriticResult:
    """What a critic call returned and took."""
    text: str | None             # None: the critic failed
    model: str
    revisions: list[str]
    error: str | None
    latency_ms: int
    input_tokens: int = 0
    output_tokens: int = 0


class Summarizer:
    """LLM-powered article summarizer with multi-provider support."""

    # Technical terms that suggest complex content
    TECHNICAL_TERMS = [
        "algorithm", "neural", "quantum", "blockchain", "protocol",
        "cryptographic", "machine learning", "artificial intelligence",
        "api", "infrastructure", "architecture", "microservices",
        "distributed", "consensus", "encryption", "compiler",
        "semiconductor", "genomic", "molecular", "theorem",
    ]

    # Shared with Composer through dpcommon; kept as attributes for callers and tests.
    MAX_CONTENT_LENGTH = shared.MAX_CONTENT_LENGTH
    MAX_OUTPUT_TOKENS = shared.MAX_OUTPUT_TOKENS
    SYSTEM_PROMPT = shared.SYSTEM_PROMPT
    INSTRUCTION_PROMPT = shared.INSTRUCTION_PROMPT
    CRITIC_PROMPT = shared.CRITIC_PROMPT

    def __init__(
        self,
        provider: LLMProvider,
        cache: "TieredCache | None" = None,
        default_model: Model = Model.SONNET,
        critic_enabled: bool = True,
        critic_sample_rate: float = 0.0,
        record_critic: Callable[[CriticRun], None] | None = None,
    ):
        """
        Initialize summarizer with an LLM provider.

        Args:
            provider: LLM provider instance (Anthropic, OpenAI, or Google)
            cache: Optional cache for storing summaries
            default_model: Default model tier for simple content
            critic_enabled: Enable critic step for long articles and newsletters
            critic_sample_rate: Share (0 to 1) of the other articles the critic
                also runs on, to measure what it would do for them
            record_critic: Called with each critic run; a failure is ignored
        """
        self.provider = provider
        self.cache = cache
        self.default_model = default_model
        self.critic_enabled = critic_enabled
        self.critic_sample_rate = min(max(critic_sample_rate, 0.0), 1.0)
        self.record_critic = record_critic

    def summarize(
        self,
        content: str,
        url: str,
        title: str = "",
        force_model: Model | None = None
    ) -> Summary:
        """
        Generate a summary for article content.

        Args:
            content: The article text to summarize
            url: URL used as cache key
            title: Optional article title
            force_model: Override automatic model selection

        Returns:
            Summary object with one-liner, full summary, and key points
        """
        # Check cache first
        if self.cache:
            if cached := self.cache.get(f"summary:{url}"):
                if isinstance(cached, dict):
                    # Handle legacy model names in cache (e.g., "claude-haiku-4-5")
                    # Convert to tier values ("fast", "standard")
                    cached_model = cached.get("model_used", self.default_model.value)
                    if cached_model not in [m.value for m in Model]:
                        cached_model = self._map_legacy_model_to_tier(cached_model)

                    return Summary(
                        title=cached.get("title", title),
                        one_liner=cached.get("one_liner", ""),
                        full_summary=cached.get("full_summary", ""),
                        key_points=cached.get("key_points", []),
                        model_used=Model(cached_model),
                        cached=True
                    )

        # Select model based on content complexity
        model = force_model or self._select_model(content)
        model_tier = ModelTier.STANDARD if model == Model.SONNET else ModelTier.FAST

        # First pass: dpcommon builds the request, with prompt caching on Anthropic
        response = shared.request_summary(
            self.provider,
            strip_html_if_present(content),
            title,
            url,
            tier=model_tier,
            max_tokens=self.MAX_OUTPUT_TOKENS,
        )

        # Check if critic step should run
        content_type = self._extract_content_type(response.text)
        reason = self._critic_reason(content, content_type) if self.critic_enabled else None
        if reason:
            critic_result = self._run_critic(response.text, title, url)
            draft = self._parse_response(response.text, model, title, url)
            summary = (self._parse_response(critic_result.text, model, title, url)
                       if critic_result.text else draft)
            self._record(critic_result, draft, summary, url=url, reason=reason,
                         content=content, content_type=content_type, tier=model_tier)
        else:
            summary = self._parse_response(response.text, model, title, url)

        # Cache the result
        if self.cache:
            self.cache.set(f"summary:{url}", {
                "title": summary.title,
                "one_liner": summary.one_liner,
                "full_summary": summary.full_summary,
                "key_points": summary.key_points,
                "model_used": summary.model_used.value
            })

        return summary

    def _map_legacy_model_to_tier(self, model_name: str) -> str:
        """
        Map legacy model names to tier values.

        Handles cached summaries from before the multi-provider update
        that stored actual model names instead of tier values.

        Args:
            model_name: Legacy model name (e.g., "claude-haiku-4-5", "gpt-5.2-mini")

        Returns:
            Tier value ("fast" or "standard")
        """
        model_lower = model_name.lower()

        # Fast tier models - check for specific patterns
        # Anthropic: claude-haiku-4-5, claude-3-haiku, etc.
        if "haiku" in model_lower:
            return Model.HAIKU.value

        # Google: gemini-4-hydrogen, gemini-3.0-flash, gemini-2.0-flash, etc.
        if "flash" in model_lower or "hydrogen" in model_lower:
            return Model.HAIKU.value

        # OpenAI: gpt-5.2-mini, gpt-4o-mini, etc.
        # Must check for "-mini" to avoid matching "gemini"
        if "-mini" in model_lower:
            return Model.HAIKU.value

        # Everything else maps to standard tier
        # (sonnet, opus, gpt-5.2, gpt-4o, gemini-pro, etc.)
        return Model.SONNET.value

    def _select_model(self, content: str) -> Model:
        """
        Select appropriate model based on content complexity.

        Uses standard tier for:
        - Long content (>2000 words)
        - Technical content
        """
        word_count = len(content.split())

        # Long content needs more capable model
        if word_count > 2000:
            return Model.SONNET

        # Check for technical terms
        content_lower = content.lower()
        technical_count = sum(
            1 for term in self.TECHNICAL_TERMS
            if term in content_lower
        )

        # More than 2 technical terms suggests complex content
        if technical_count > 2:
            return Model.SONNET

        return self.default_model

    def _build_article_content(self, content: str, title: str = "", url: str = "") -> str:
        """Build the dynamic article content portion of the prompt."""
        return shared.build_article_content(strip_html_if_present(content), title, url)

    def _extract_content_type(self, text: str) -> str | None:
        """Extract content_type from LLM response JSON."""
        data = shared.loads_json(text)
        return data.get("content_type") if data else None

    def _should_use_critic(self, content: str, content_type: str | None) -> bool:
        """Check if critic step should run based on content characteristics."""
        word_count = len(content.split())
        if word_count > 2000:
            return True
        if content_type == "newsletter":
            return True
        return False

    def _critic_reason(self, content: str, content_type: str | None) -> str | None:
        """Why the critic runs on this article, or None if it doesn't."""
        if self._should_use_critic(content, content_type):
            return "long" if len(content.split()) > 2000 else "newsletter"
        if self.critic_sample_rate and random.random() < self.critic_sample_rate:
            return "sampled"
        return None

    def _record(self, result: _CriticResult, draft: Summary, final: Summary, *,
                url: str, reason: str, content: str, content_type: str | None,
                tier: ModelTier) -> None:
        """Hand the run to record_critic. Never lets recording fail a summary."""
        if self.record_critic is None:
            return
        if result.text is None:
            outcome, changes = "failed", (False, False, False)
        else:
            changes = (
                final.one_liner != draft.one_liner,
                final.full_summary != draft.full_summary,
                final.key_points != draft.key_points,
            )
            outcome = ("revised" if changes[1] or changes[2]
                       else "headline" if changes[0] else "unchanged")
        run = CriticRun(
            url=url, reason=reason, word_count=len(content.split()),
            content_type=content_type, draft_tier=tier.value, critic_model=result.model,
            outcome=outcome, headline_changed=changes[0], summary_changed=changes[1],
            key_points_changed=changes[2], revisions=result.revisions, error=result.error,
            latency_ms=result.latency_ms, input_tokens=result.input_tokens,
            output_tokens=result.output_tokens,
        )
        try:
            self.record_critic(run)
        except Exception as e:  # noqa: BLE001
            print(f"Couldn't record the critic run: {e}")

    def _run_critic(self, step1_response: str, title: str, url: str) -> _CriticResult:
        """
        Run critic evaluation on step 1 output.

        Returns the revised response text (None on failure), with what the run took.
        """
        dynamic_content = f"Original article title: {title}\nURL: {url}\n\nFirst-pass summary:\n{step1_response}"

        # The critic rewrites prose the first pass already produced, so it runs
        # on the same tier as the draft rather than a cheaper one.
        critic_model = self.provider.get_model_for_tier(ModelTier.STANDARD)
        started = time.monotonic()
        response = None

        def took() -> int:
            return int((time.monotonic() - started) * 1000)

        try:
            if isinstance(self.provider, AnthropicProvider):
                response = self.provider.complete_with_cacheable_prefix(
                    system_prompt=self.SYSTEM_PROMPT,
                    instruction_prompt=self.CRITIC_PROMPT,
                    dynamic_content=dynamic_content,
                    model=critic_model,
                    max_tokens=self.MAX_OUTPUT_TOKENS,
                )
            else:
                user_prompt = f"{self.CRITIC_PROMPT}\n\n{dynamic_content}"
                response = self.provider.complete(
                    user_prompt=user_prompt,
                    system_prompt=self.SYSTEM_PROMPT,
                    model=critic_model,
                    max_tokens=self.MAX_OUTPUT_TOKENS,
                    json_mode=self.provider.capabilities.supports_json_mode,
                )

            # Validate the critic produced parseable JSON
            data = shared.loads_json(response.text)
            if data is None:
                raise ValueError("critic reply was not a JSON object")

            # Log revisions for observability
            revisions = data.get("revisions_made", [])
            if not isinstance(revisions, list):
                revisions = [revisions]
            revisions = [str(r) for r in revisions]
            if revisions:
                print(f"Critic made {len(revisions)} revision(s): {revisions}")
            else:
                print("Critic: no revisions to summary, headline updated")

            return _CriticResult(
                text=response.text, model=critic_model, revisions=revisions, error=None,
                latency_ms=took(), input_tokens=response.input_tokens,
                output_tokens=response.output_tokens,
            )

        except Exception as e:
            print(f"Critic step failed, using original summary: {e}")
            return _CriticResult(
                text=None, model=critic_model, revisions=[], error=str(e)[:500],
                latency_ms=took(),
                input_tokens=getattr(response, "input_tokens", 0) or 0,
                output_tokens=getattr(response, "output_tokens", 0) or 0,
            )

    def _parse_response(self, text: str, model: Model, title: str = "", url: str = "") -> Summary:
        """Parse LLM response (JSON, or the older prose format) into structured Summary."""
        parsed = shared.parse_summary(text, title)
        # The style tool's automatic fixes, on the draft and the critic's revision alike
        return Summary(
            title=title,
            one_liner=house_style.apply(parsed.headline),
            full_summary=house_style.apply(parsed.summary),
            key_points=[house_style.apply(point) for point in parsed.key_points],
            model_used=model,
            cached=False
        )

    async def summarize_async(
        self,
        content: str,
        url: str,
        title: str = "",
        force_model: Model | None = None
    ) -> Summary:
        """
        Async version of summarize.

        Note: Wraps sync call in executor for now.
        """
        import asyncio
        loop = asyncio.get_event_loop()
        return await loop.run_in_executor(
            None,
            lambda: self.summarize(content, url, title, force_model)
        )


def create_summarizer(
    provider: LLMProvider,
    cache: "TieredCache | None" = None,
    critic_enabled: bool = True,
    critic_sample_rate: float = 0.0,
    record_critic: Callable[[CriticRun], None] | None = None,
) -> Summarizer:
    """Factory function to create a Summarizer instance."""
    return Summarizer(provider=provider, cache=cache, critic_enabled=critic_enabled,
                      critic_sample_rate=critic_sample_rate, record_critic=record_critic)


# Backwards compatibility: create summarizer from API key (uses Anthropic)
def create_summarizer_from_api_key(
    api_key: str,
    cache: "TieredCache | None" = None
) -> Summarizer:
    """
    Create a Summarizer using Anthropic provider (legacy API).

    Deprecated: Use create_summarizer(provider, cache) instead.
    """
    from dpcommon.llm import AnthropicProvider
    provider = AnthropicProvider(api_key=api_key)
    return Summarizer(provider=provider, cache=cache)
