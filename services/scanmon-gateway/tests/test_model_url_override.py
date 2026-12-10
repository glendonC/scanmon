"""The model's URL: the real Messages API by default, another URL when the environment names one.

A load test points the real provider code at a local stand-in for the model this way, so the
connection pool, retries and cost ledger are exercised without a paid call.
"""

from __future__ import annotations

import json

import httpx
import pytest

from scanmon_gateway.providers.anthropic_claude import (
    ANTHROPIC_MESSAGES_URL,
    AnthropicClaudeVisionProvider,
    AnthropicSpeciesEnricher,
)
from scanmon_gateway.providers.base import (
    DEFAULT_ANTHROPIC_MESSAGES_URL,
    MODEL_URL_ENV,
    anthropic_messages_url,
    run_image_precheck,
)
from scanmon_gateway.providers.opus_genesis import (
    ANTHROPIC_MESSAGES_URL as GENESIS_MESSAGES_URL,
    DeterministicMockOpusGenesisProvider,
    OpusGenesisSynthesizer,
)
from tests.conftest import make_species_ir, make_test_webp

STAND_IN_URL = "http://127.0.0.1:8793/v1/messages"


def test_default_url_is_unchanged(monkeypatch):
    monkeypatch.delenv(MODEL_URL_ENV, raising=False)
    assert MODEL_URL_ENV == "SCANMON_ANTHROPIC_MESSAGES_URL"
    assert DEFAULT_ANTHROPIC_MESSAGES_URL == "https://api.anthropic.com/v1/messages"
    assert ANTHROPIC_MESSAGES_URL == DEFAULT_ANTHROPIC_MESSAGES_URL
    assert GENESIS_MESSAGES_URL == DEFAULT_ANTHROPIC_MESSAGES_URL
    assert anthropic_messages_url() == DEFAULT_ANTHROPIC_MESSAGES_URL
    assert AnthropicClaudeVisionProvider(api_key="k")._endpoint_url == DEFAULT_ANTHROPIC_MESSAGES_URL
    assert AnthropicSpeciesEnricher(api_key="k")._endpoint_url == DEFAULT_ANTHROPIC_MESSAGES_URL
    assert OpusGenesisSynthesizer(api_key="k")._endpoint_url == DEFAULT_ANTHROPIC_MESSAGES_URL


def test_blank_override_means_the_default(monkeypatch):
    monkeypatch.setenv(MODEL_URL_ENV, "   ")
    assert anthropic_messages_url() == DEFAULT_ANTHROPIC_MESSAGES_URL


def test_override_must_be_an_http_url(monkeypatch):
    monkeypatch.setenv(MODEL_URL_ENV, "ftp://example.test/v1/messages")
    with pytest.raises(ValueError, match=MODEL_URL_ENV):
        anthropic_messages_url()


def test_an_explicit_url_wins_over_the_environment(monkeypatch):
    monkeypatch.setenv(MODEL_URL_ENV, STAND_IN_URL)
    explicit = "http://127.0.0.1:9999/v1/messages"
    assert AnthropicClaudeVisionProvider(api_key="k", endpoint_url=explicit)._endpoint_url == explicit
    assert OpusGenesisSynthesizer(api_key="k", endpoint_url=explicit)._endpoint_url == explicit


@pytest.mark.asyncio
async def test_vision_call_goes_to_the_overridden_url(monkeypatch):
    monkeypatch.setenv(MODEL_URL_ENV, STAND_IN_URL)
    seen_urls: list[str] = []
    sample_ir = make_species_ir("kilnmug").model_dump(mode="json")

    def handler(request: httpx.Request) -> httpx.Response:
        seen_urls.append(str(request.url))
        return httpx.Response(
            200,
            json={
                "id": "msg_url_001",
                "content": [{"type": "text", "text": json.dumps(sample_ir)}],
                "usage": {"input_tokens": 10, "output_tokens": 10},
            },
        )

    provider = AnthropicClaudeVisionProvider(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler)
    )
    precheck = run_image_precheck(make_test_webp(fg_rgb=(185, 92, 62)))
    await provider.extract_ir(precheck.exif_stripped_bytes, "scn_url_test_001", precheck)
    assert seen_urls == [STAND_IN_URL]


@pytest.mark.asyncio
async def test_species_design_call_goes_to_the_overridden_url(monkeypatch):
    monkeypatch.setenv(MODEL_URL_ENV, STAND_IN_URL)
    seen_urls: list[str] = []
    ir = make_species_ir("kilnmug")
    mock = await DeterministicMockOpusGenesisProvider().synthesize_species(
        ir=ir, object_archetype_key="film_camera", shrunk_axes={}, existing_species_names=[]
    )

    def handler(request: httpx.Request) -> httpx.Response:
        seen_urls.append(str(request.url))
        return httpx.Response(
            200,
            json={
                "id": "msg_url_002",
                "content": [
                    {"type": "text", "text": json.dumps(mock.proposal.model_dump(mode="json"))}
                ],
                "usage": {"input_tokens": 10, "output_tokens": 10},
            },
        )

    synth = OpusGenesisSynthesizer(
        api_key="sk-ant-test-key", transport=httpx.MockTransport(handler)
    )
    result = await synth.synthesize_species(
        ir=ir, object_archetype_key="film_camera", shrunk_axes={}, existing_species_names=[]
    )
    assert seen_urls == [STAND_IN_URL]
    assert result.proposal.display_name == mock.proposal.display_name
