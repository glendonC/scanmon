"""What a streamed model call does when the stream goes wrong: which errors are tried again,
which are not, what is charged, and how long it may run."""

from __future__ import annotations

import json

import httpx
import pytest

from scanmon_gateway.providers.base import (
    ProviderAuthError,
    ProviderSchemaError,
    ProviderTransientError,
    SpendLimitReachedError,
)
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.test_species_design_timing import (
    DESIGN_WIRE,
    GUITAR_AXES,
    design_stream_events,
    guitar_ir,
    sse,
)

WHOLE_REPLY = json.dumps(DESIGN_WIRE)


def error_event(kind: str, message: str = "x", **details) -> dict:
    """A mid-stream error in the shape the streaming docs give."""
    err: dict = {"type": kind, "message": message}
    if details:
        err["details"] = details
    return {"type": "error", "error": err}


def stream_then(*tail: dict, text: str = WHOLE_REPLY, upto: int = 6) -> list[dict]:
    """The start of a streamed design reply, cut after `upto` events, then `tail`."""
    return design_stream_events(text, finish=False)[:upto] + list(tail)


def scripted_transport(seen: list[dict], replies: list):
    """Answers request N with replies[N]: a list of stream events, or (status, json body)."""

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        reply = replies[min(len(seen), len(replies)) - 1]
        if isinstance(reply, tuple):
            return httpx.Response(reply[0], json=reply[1])
        return httpx.Response(
            200, content=sse(reply), headers={"content-type": "text/event-stream"}
        )

    return httpx.MockTransport(handler)


def designer(seen: list[dict], replies: list, slept: list[float] | None = None, **kwargs):
    async def no_sleep(seconds: float) -> None:
        if slept is not None:
            slept.append(seconds)

    return OpusGenesisSynthesizer(
        api_key="sk-ant-test-key",
        transport=scripted_transport(seen, replies),
        sleep_fn=no_sleep,
        **kwargs,
    )


async def design_once(synth: OpusGenesisSynthesizer, **kwargs):
    return await synth.synthesize_species(
        ir=guitar_ir(),
        object_archetype_key="acoustic_guitar",
        shrunk_axes=GUITAR_AXES,
        existing_species_names=[],
        **kwargs,
    )


# ---------------------------------------------------------------------------
# An `error` event after the stream has started
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
@pytest.mark.parametrize("kind", ["overloaded_error", "api_error", "timeout_error"])
async def test_a_passing_error_mid_stream_is_tried_again(kind):
    seen: list[dict] = []
    synth = designer(seen, [stream_then(error_event(kind)), design_stream_events(WHOLE_REPLY)])
    result = await design_once(synth)
    assert len(seen) == 2
    assert result.proposal.display_name == "Strumhollow"


@pytest.mark.asyncio
async def test_a_spend_limit_mid_stream_is_never_tried_again():
    seen: list[dict] = []
    spend_cap = error_event(
        "rate_limit_error",
        "You have reached your API usage limits",
        error_code="enforced_spend_limit_reached",
    )
    synth = designer(seen, [stream_then(spend_cap), design_stream_events(WHOLE_REPLY)])
    with pytest.raises(SpendLimitReachedError):
        await design_once(synth)
    assert len(seen) == 1


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("kind", "raised"),
    [
        ("invalid_request_error", ProviderSchemaError),
        ("billing_error", ProviderSchemaError),
        ("not_found_error", ProviderSchemaError),
        ("request_too_large", ProviderSchemaError),
        ("some_error_added_later", ProviderSchemaError),
        ("authentication_error", ProviderAuthError),
        ("permission_error", ProviderAuthError),
        # A rate limit is tried again only by waiting as long as it says; mid-stream it says
        # nothing, so it is not tried again.
        ("rate_limit_error", ProviderTransientError),
    ],
)
async def test_an_error_that_will_not_pass_is_never_tried_again(kind, raised):
    seen: list[dict] = []
    slept: list[float] = []
    synth = designer(
        seen, [stream_then(error_event(kind)), design_stream_events(WHOLE_REPLY)], slept
    )
    with pytest.raises(raised):
        await design_once(synth)
    assert len(seen) == 1
    assert slept == []
