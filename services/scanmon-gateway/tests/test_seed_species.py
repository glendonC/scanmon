"""Seeding before an event: photos in, species in the index, and a check that they match."""

from __future__ import annotations

from pathlib import Path

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.domain.species_growth import make_mock_shell_synthesizer
from scanmon_gateway.providers.base import ImagePrecheckResult, ProviderMeta, VisionToIRResult
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from scripts import measure_new_species as measure
from scripts import seed_species as seed
from tests.conftest import make_species_ir
from tests.test_measure_new_species import BILLED_HEALTH
from tests.test_species_design_timing import BASE_URL, design_transport, guitar_ir, make_settings


class ScriptedVision(DeterministicFixtureVisionProvider):
    """A vision double that reads each photo as the next kind on its list."""

    def __init__(self, kinds: list[str]) -> None:
        super().__init__()
        self._kinds = list(kinds)

    async def extract_ir(
        self, image_bytes, scan_id, precheck: ImagePrecheckResult, **kwargs
    ) -> VisionToIRResult:
        kind = self._kinds.pop(0)
        ir = guitar_ir(scan_id) if kind == "guitar" else make_species_ir(kind, scan_id=scan_id)
        ir = ir.model_copy(
            update={
                "integrity_attestation": ir.integrity_attestation.model_copy(
                    update={"pdq_hash_hex": precheck.pdq_hash_hex}
                )
            }
        )
        return VisionToIRResult(
            ir=ir, meta=ProviderMeta("vision_stub", "stub", True, 0, 0, 0, 0, 0, 1)
        )


def write_photos(folder: Path, names: list[str]) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    for index, name in enumerate(names):
        (folder / name).write_bytes(measure.drawn_photo(index + 10))


def test_photos_are_grouped_by_object_and_the_plan_names_what_is_missing(tmp_path) -> None:
    write_photos(tmp_path, ["phone.jpg", "phone-2.jpg", "phone-other.jpg", "water_bottle.jpg"])
    (tmp_path / "notes.txt").write_text("not a photo")
    found = seed.find_photos(tmp_path)
    assert sorted(found) == ["phone", "water_bottle"]
    assert [p.name for p in found["phone"]["seed"]] == ["phone.jpg"]
    assert [p.name for p in found["phone"]["check"]] == ["phone-2.jpg", "phone-other.jpg"]
    plan = "\n".join(seed.plan_lines(found, ("phone", "water_bottle", "pen")))
    assert "phone: seed phone.jpg, 2 check photo(s)" in plan
    assert "pen: NO seed photo (pen.jpg is missing), skipped" in plan


@pytest.mark.asyncio
async def test_seeding_makes_the_species_and_a_second_photo_then_matches_it(tmp_path) -> None:
    photos = tmp_path / "photos"
    write_photos(photos, ["guitar.jpg", "guitar-2.jpg", "mug.jpg"])
    design_payloads: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path),
        provider=ScriptedVision(["guitar", "guitar", "kilnmug"]),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=design_transport(design_payloads)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    said: list[str] = []
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        rows, verdicts = await seed.seed_all(
            client,
            seed.find_photos(photos),
            ("guitar", "mug", "pen"),
            token=None,
            poll_s=0.01,
            say=said.append,
        )
        index = await seed.fetch_index(client, None)

    # One design call in all: the guitar. Its second photo and the mug cost none.
    assert len(design_payloads) == 1
    assert verdicts == {"guitar": True, "mug": True, "pen": False}
    assert said[0].startswith("guitar: new species Strumhollow (species_strumhollow)")
    assert "kind key acoustic_guitar" in said[0] and "body ready" in said[0]
    assert said[1].startswith("  check guitar-2.jpg: matched as a known kind (same species")
    assert said[2].startswith("mug: already known as")
    assert said[3] == "pen: skipped, no seed photo"
    assert index["species_strumhollow"]["first_discoverer_player_id"] == "seed_guitar"
    # The seeding scan carries the timing of the new-species path.
    assert rows[0]["new_species"] is True and rows[0]["design_ms"] is not None
    assert rows[1]["branch"] == "CORE_SPECIES_MATCH" and rows[1]["design_ms"] is None


def test_a_creature_without_a_species_is_not_reported_as_seeded() -> None:
    before = {"species_kilnmug": {"object_archetype_key": "coffee_mug", "discovery_count": 4}}
    row = {
        "status": "done",
        "branch": "CORE_SPECIES_MATCH",
        "new_species": False,
        "species_id": "species_kilnmug",
        "display_name": "Kilnmug",
    }
    # The server answered, but the index counted no sighting: the rule compiler made the creature.
    ok, line = seed.judge_seed(row, before, dict(before))
    assert ok is False and "NOT matched" in line and "budget" in line
    ok, line = seed.judge_seed({**row, "species_id": "species_gone"}, before, dict(before))
    assert ok is False and "NOT in the index" in line
    ok, line = seed.judge_seed({"status": "failed", "error": "503: busy"}, before, before)
    assert ok is False and "503: busy" in line

    # A check photo that the model reads as another kind is a failed check, and says what it made.
    after = {"species_other": {"object_archetype_key": "mobile_phone"}}
    check = {"status": "done", "branch": "FIRST_DISCOVERY_GENESIS", "new_species": True,
             "species_id": "species_other", "display_name": "Other"}  # fmt: skip
    ok, line = seed.judge_check(check, "smartphone", after)
    assert ok is False and "made a new species Other" in line


@pytest.mark.asyncio
async def test_dry_run_and_a_missing_paid_flag_send_no_photo(tmp_path, monkeypatch, capsys) -> None:
    write_photos(tmp_path, ["phone.jpg", "phone-2.jpg", "pen.jpg"])
    posted: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/health":
            return httpx.Response(200, json={**BILLED_HEALTH, "today_spend_usd": 0.0})
        posted.append(f"{request.method} {request.url.path}")
        return httpx.Response(500)

    real_client = httpx.AsyncClient

    def fake_client(**kwargs):
        return real_client(transport=httpx.MockTransport(handler), base_url="http://server.test")

    monkeypatch.setattr(seed.httpx, "AsyncClient", fake_client)
    argv = ["--photos", str(tmp_path), "--objects", "phone,pen,wallet"]

    assert await seed.main_async([*argv, "--dry-run"]) == measure.EXIT_OK
    out = capsys.readouterr().out
    assert "wallet: NO seed photo" in out
    assert "at most about $0.26" in out
    assert "Dry run: no photo was sent." in out

    assert await seed.main_async(argv) == measure.EXIT_NEEDS_PAID
    assert "Nothing was sent" in capsys.readouterr().out
    assert posted == []
