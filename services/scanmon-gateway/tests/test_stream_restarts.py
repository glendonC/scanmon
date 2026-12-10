"""A model reply that is started again: what was shared from the broken stream is withdrawn at
once, and what is stored and shown afterwards comes from one reply only."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from tests.conftest import make_test_webp
from tests.test_species_design_timing import (
    BASE_URL,
    JOB_HEADERS,
    GuitarVision,
    design_stream_events,
    make_settings,
    poll_until,
)
from tests.test_stream_failures import WHOLE_REPLY, scripted_transport

# The same design under another name, as a second attempt might give it.
RENAMED_REPLY = WHOLE_REPLY.replace("Strumhollow", "Twangbox").replace("strumhollow", "twangbox")
# The first attempt breaks off after its name has streamed.
CUT_AFTER_NAME = design_stream_events(WHOLE_REPLY[:120], finish=False)


class HeldRetry:
    """Stands in for the wait between two attempts, so a test can look at the job in between."""

    def __init__(self) -> None:
        self.waiting = asyncio.Event()
        self.go_on = asyncio.Event()

    async def sleep(self, _seconds: float) -> None:
        self.waiting.set()
        await self.go_on.wait()


async def job_now(client: httpx.AsyncClient, job_id: str) -> dict:
    return (await client.get(f"/v1/scans/jobs/{job_id}")).json()


@pytest.mark.asyncio
async def test_a_design_retry_that_renames_the_species_is_stored_whole(tmp_path):
    held = HeldRetry()
    seen: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path),
        provider=GuitarVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key",
            transport=scripted_transport(
                seen, [CUT_AFTER_NAME, design_stream_events(RENAMED_REPLY)]
            ),
            sleep_fn=held.sleep,
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        started = await client.post("/v1/scans", content=make_test_webp(), headers=JOB_HEADERS)
        job_id = started.json()["job_id"]
        await asyncio.wait_for(held.waiting.wait(), timeout=5)

        # Between the attempts: the name the broken stream gave is no longer shown.
        between = await job_now(client, job_id)
        assert between["status"] == "running"
        assert between["species_preview"] is None
        assert "species_preview_withdrawn" in between["timing"]

        held.go_on.set()
        done = await poll_until(client, job_id, lambda b: b["status"] != "running")

    assert done["status"] == "done", done["error"]
    assert len(seen) == 2
    blueprint = done["result"]["blueprint"]
    # One reply, whole: nothing of the first attempt is in what was stored.
    assert blueprint["display_name"] == "Twangbox"
    assert blueprint["species_id"] == "species_twangbox"
    assert "strumhollow" not in json.dumps(done["result"]).lower()
    # The preview was built again from the second reply and agrees with the result.
    assert done["species_preview"]["display_name"] == "Twangbox"
    assert done["species_preview"]["species_id"] == blueprint["species_id"]
