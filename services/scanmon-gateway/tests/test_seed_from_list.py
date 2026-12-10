"""Seeding from a list of kinds: no photos, a typical reading per kind, the same growth path."""

from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.domain.species_growth import (
    SPACE_A_MATCH_THRESHOLD,
    build_semantic_vector,
    build_topology_vector,
    compute_space_a_similarity,
    make_mock_shell_synthesizer,
    normalize_object_archetype,
)
from scanmon_gateway.providers.anthropic_claude import ir_from_reading
from scanmon_gateway.providers.base import (
    ImagePrecheckResult,
    ProviderMeta,
    VisionToIRResult,
    run_image_precheck,
)
from scanmon_gateway.providers.deterministic_fixture import DeterministicFixtureVisionProvider
from scanmon_gateway.providers.opus_genesis import OpusGenesisSynthesizer
from scripts import measure_new_species as measure
from scripts import seed_species as seed
from tests.test_measure_new_species import BILLED_HEALTH
from tests.test_species_design_timing import BASE_URL, GUITAR_AXES, design_transport, make_settings
from tests.test_species_growth import _mk_ir

# The list the owner asked for, as the lead wrote it down.
ASKED_FOR = (
    "backpack, laptop, smartphone, tablet, water bottle, coffee cup, paper cup, "
    "energy drink can, soda can, pizza slice, pizza box, donut, chip bag, banana, apple, chair, "
    "table, eyeglasses, sunglasses, headphones, earbuds case, keyboard, computer mouse, monitor, "
    "charging cable, power bank, usb drive, notebook, book, pen, marker, sticker, lanyard badge, "
    "t-shirt, hoodie, sneaker, baseball cap, wristwatch, wallet, keys, tote bag, umbrella, "
    "microphone, speaker, potted plant"
).split(", ")
KILNMUG = {
    "species_kilnmug": {"object_archetype_key": "coffee_mug", "dominant_material": "ceramic_mineral"}
}


def entry(label: str) -> dict:
    return next(k for k in seed.load_kinds(seed.DEFAULT_KINDS_FILE) if k["label"] == label)


# ---------------------------------------------------------------------------
# The list
# ---------------------------------------------------------------------------


def test_the_default_list_holds_every_kind_asked_for_under_the_servers_own_key() -> None:
    kinds = seed.load_kinds(seed.DEFAULT_KINDS_FILE)
    assert sorted(k["label"] for k in kinds) == sorted(ASKED_FOR)
    for kind in kinds:
        # The key the server forms from what it is sent, and from the plain label alone: the
        # other names beside a label never move it to another key.
        assert normalize_object_archetype(seed.kind_label(kind))[0] == kind["key"]
        assert normalize_object_archetype(kind["label"])[0] == kind["key"]
        assert len(seed.kind_label(kind)) <= seed.MAX_LABEL_CHARS
    # Labels the server files under one key, which the list says and does not hide.
    by_key: dict[str, list[str]] = {}
    for kind in kinds:
        by_key.setdefault(kind["key"], []).append(kind["label"])
    assert {k: v for k, v in by_key.items() if len(v) > 1} == {
        "coffee_mug": ["coffee cup", "paper cup"],
        "headphones": ["headphones", "earbuds case"],
        "hardcover_book": ["book", "notebook"],
    }


def test_two_kinds_of_the_list_are_never_taken_for_each_other() -> None:
    kinds = seed.load_kinds(seed.DEFAULT_KINDS_FILE)
    first_of_key = {k["key"]: k for k in reversed(kinds)}
    made = [
        (
            kind["key"],
            build_semantic_vector(*normalize_object_archetype(seed.kind_label(kind))),
            build_topology_vector(list(kind["tags"])),
        )
        for kind in first_of_key.values()
    ]
    for key_a, sem_a, topo_a in made:
        for key_b, sem_b, topo_b in made:
            if key_a == key_b:
                continue
            combined, _sem, _topo = compute_space_a_similarity(
                query_key=key_a,
                query_sem_vec=sem_a,
                query_topo_vec=topo_a,
                candidate_key=key_b,
                candidate_sem_vec=sem_b,
                candidate_topo_vec=topo_b,
            )
            assert combined < SPACE_A_MATCH_THRESHOLD, (key_a, key_b, combined)


def test_other_names_are_shown_beside_the_key_and_do_not_change_it() -> None:
    phone = entry("smartphone")
    key, words = normalize_object_archetype(seed.kind_label(phone))
    assert key == "smartphone"
    assert {"mobile", "phone", "cell"} <= set(words)
    # Alone, each other name would be another key: the list of known kinds is what joins them.
    assert normalize_object_archetype("mobile phone")[0] == "mobile_phone"
    assert normalize_object_archetype("cell phone")[0] == "cell_phone"


def test_every_kind_has_a_reading_and_a_picture_the_server_takes() -> None:
    for kind in seed.load_kinds(seed.DEFAULT_KINDS_FILE):
        precheck = run_image_precheck(seed.kind_picture(kind), require_exact_784=True)
        ir = ir_from_reading(seed.reading_for(kind), scan_id="scn_seed_test_0001", precheck=precheck)
        assert ir.observed.object_category_generic == seed.kind_label(kind)
        assert ir.inferred.material_family_dist.dominant_family() == kind["material"]
        assert [t.tag for t in ir.observed.structural_topology] == kind["tags"]
        assert ir.observed.scale_cues.estimated_longest_axis_cm == float(kind["size_cm"])
        assert ir.integrity_attestation.safety_verdict == "safe"
        assert ir.pipeline_versions.vision_extractor == "seed_reading"
    # The same kind draws the same picture every time.
    assert seed.kind_picture(entry("pen")) == seed.kind_picture(entry("pen"))


def test_a_list_with_a_wrong_key_or_reading_is_refused_and_says_why(tmp_path) -> None:
    path = tmp_path / "kinds.json"
    good = {"label": "pen", "key": "pen", "material": "polymer_plastic",
            "tags": ["elongated_filament"], "colour": "#1f3fbf", "size_cm": 14}  # fmt: skip
    path.write_text(
        json.dumps(
            {
                "kinds": [
                    good,
                    {**good, "label": "baseball cap", "key": "baseball_cap"},
                    {**good, "label": "laptop, notebook computer", "key": "laptop"},
                    {**good, "label": "mug", "key": "coffee_mug", "material": "pottery"},
                    {**good, "label": "fork", "key": "fork", "tags": ["pointy"], "colour": "nope"},
                    {**good, "label": "anvil", "key": "anvil", "size_cm": 0},
                    {"key": "nothing"},
                ]
            }
        )
    )
    with pytest.raises(ValueError) as refused:
        seed.load_kinds(path)
    said = str(refused.value)
    assert "baseball cap: the server files this under the key 'baseball', the list says 'baseball_cap'" in said
    # An other name that is itself a known phrase would move the kind to that phrase's key.
    assert "the server files this under the key 'hardcover_book', the list says 'laptop'" in said
    assert "mug: material is not one of" in said
    assert "fork: tags must be one or more of" in said and "fork: colour is not a colour" in said
    assert "anvil: size_cm is not a length" in said
    assert "entry 7: no label" in said
    assert "pen:" not in said

    path.write_text(json.dumps({"kinds": [good]}))
    assert [k["key"] for k in seed.load_kinds(path)] == ["pen"]


def test_the_plan_says_what_each_kind_will_cost_before_anything_is_sent() -> None:
    plan = seed.plan_kinds(seed.load_kinds(seed.DEFAULT_KINDS_FILE), KILNMUG)
    action = {p["label"]: p["action"] for p in plan}
    assert action["coffee cup"] == "known"  # the ceramic cup the index is born with
    assert action["paper cup"] == "variant"  # the same kind in paper: no design call
    assert action["headphones"] == "new" and action["earbuds case"] == "known"
    assert action["book"] == "new" and action["notebook"] == "known"
    assert sum(1 for a in action.values() if a == "new") == 41
    lines = "\n".join(seed.kinds_plan_lines(plan))
    assert "  backpack (key backpack, organic_fibrous): new kind: one species design" in lines
    assert "  coffee cup (key coffee_mug, ceramic_mineral): already known: skipped, no cost" in lines
    assert "  paper cup (key coffee_mug, organic_fibrous): known kind in a new material: a variant, no model call" in lines


# ---------------------------------------------------------------------------
# The server
# ---------------------------------------------------------------------------


class KnownKindVision(DeterministicFixtureVisionProvider):
    """A vision double that is shown the known kinds and names the next one on its script.

    Each script item is (label, material, key picked from the known kinds).
    """

    supports_known_kinds = True

    def __init__(self, script: list[tuple[str, str, str | None]] | None = None) -> None:
        super().__init__()
        self.script = list(script or [])
        self.shown: list[list[tuple[str, str]]] = []
        self.calls = 0

    async def extract_ir(
        self, image_bytes, scan_id, precheck: ImagePrecheckResult, **kwargs
    ) -> VisionToIRResult:
        self.calls += 1
        self.shown.append(list(kwargs.get("known_kinds") or []))
        label, material, picked = self.script.pop(0)
        ir = _mk_ir(
            scan_id=scan_id,
            category=label,
            dominant_material=material,
            topologies=[("soft_cushioned", 0.9)],
            axes=GUITAR_AXES,
            longest_cm=40.0,
        )
        ir = ir.model_copy(
            update={
                "integrity_attestation": ir.integrity_attestation.model_copy(
                    update={"pdq_hash_hex": precheck.pdq_hash_hex}
                )
            }
        )
        return VisionToIRResult(
            ir=ir,
            meta=ProviderMeta("vision_stub", "stub", True, 0, 0, 0, 0, 0, 1),
            known_kind=picked,
        )


def seeding_app(tmp_path: Path, vision: KnownKindVision, designs: list[dict], **settings):
    return create_app(
        settings=make_settings(tmp_path, seeding=True, **settings),
        provider=vision,
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=design_transport(designs)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )


async def guest_scan(client: httpx.AsyncClient, photo: bytes, player: str) -> dict:
    resp = await client.post(
        "/v1/scans",
        content=photo,
        headers={"Content-Type": "image/jpeg", "X-Player-Id": player},
    )
    assert resp.status_code == 200, resp.text
    return resp.json()


@pytest.mark.asyncio
async def test_a_kind_from_the_list_becomes_a_species_and_a_real_scan_then_matches_it(
    tmp_path,
) -> None:
    designs: list[dict] = []
    vision = KnownKindVision(
        [
            # A guest's backpack, read in other words; the model picks the seeded key.
            ("grey rucksack", "organic_fibrous", "backpack"),
            # The same kind in another material.
            ("hard shell rucksack", "polymer_plastic", "backpack"),
            # A guest's phone, read as "mobile phone".
            ("mobile phone", "glass_crystalline", "smartphone"),
        ]
    )
    app = seeding_app(tmp_path, vision, designs)
    kinds = [entry(n) for n in ("backpack", "coffee cup", "paper cup", "smartphone")]
    said: list[str] = []
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url=BASE_URL
    ) as client:
        rows, verdicts = await seed.seed_kinds(
            client, kinds, token=None, poll_s=0.01, say=said.append
        )
        index = await seed.fetch_index(client, None)

        # Two design calls: the backpack and the smartphone. No photo was read.
        assert len(designs) == 2 and vision.calls == 0
        assert verdicts == {"backpack": True, "coffee cup": True, "paper cup": True, "smartphone": True}
        assert said[0].startswith("backpack: new species Strumhollow (species_strumhollow)")
        assert "kind key backpack" in said[0] and "body ready" in said[0]
        assert said[1] == (
            "coffee cup: already known (kind key coffee_mug, ceramic_mineral), skipped at no cost"
        )
        assert said[2].startswith("paper cup: already a known kind (coffee_mug); this material made the variant")
        assert said[3].startswith("smartphone: new species") and "kind key smartphone" in said[3]
        # Three scans were sent; the known kind was not.
        assert [r["label"] for r in rows] == ["backpack", "paper cup", "smartphone"]
        assert rows[0]["new_species"] and rows[0]["design_ms"] is not None
        assert rows[1]["branch"] == "MATERIAL_FORM_VARIANT" and rows[1]["cost_usd"] == 0
        # The design was asked for the kind under its key, with the typed label.
        assert "backpack, rucksack" in json.dumps(designs[0])

        backpack = next(s for s in index.values() if s["object_archetype_key"] == "backpack")
        assert backpack["species_id"] == "species_strumhollow"
        assert backpack["dominant_material"] == "organic_fibrous"
        # The seeding id is the first discoverer, never a guest.
        assert backpack["first_discoverer_player_id"] == "seed_backpack"
        assert backpack["shell_torso_sha256"]  # its own body is built and saved

        # A guest's photo of a backpack: the same species, no design call, not a first discovery.
        guest = await guest_scan(client, measure.drawn_photo(3), "ply_0123456789abcdef")
        assert guest["growth_branch"] == "CORE_SPECIES_MATCH"
        assert guest["blueprint"]["species_id"] == "species_strumhollow"
        assert guest["first_discovery"] is False
        assert guest["pioneer_player_id"] == "seed_backpack"
        # The photo reading was shown the seeded kinds, the phone with its other names.
        shown = dict(vision.shown[0])
        assert "backpack" in shown and "rucksack" in shown["backpack"]
        assert {"mobile", "phone", "cell"} <= set(shown["smartphone"].split())

        # Another material of a seeded kind: a variant, still no design call.
        variant = await guest_scan(client, measure.drawn_photo(4), "ply_1123456789abcdef")
        assert variant["growth_branch"] == "MATERIAL_FORM_VARIANT"
        assert variant["first_discovery"] is False

        phone = await guest_scan(client, measure.drawn_photo(5), "ply_2123456789abcdef")
        assert phone["growth_branch"] == "CORE_SPECIES_MATCH"
        assert len(designs) == 2

        # Seeding the same list again sends nothing and costs nothing.
        again: list[str] = []
        rows, verdicts = await seed.seed_kinds(
            client, kinds, token=None, poll_s=0.01, say=again.append
        )
        assert rows == [] and all(verdicts.values()) and len(designs) == 2
        assert all("already known" in line and "skipped at no cost" in line for line in again)


@pytest.mark.asyncio
async def test_two_entries_of_one_kind_make_one_species_and_its_variant(tmp_path) -> None:
    designs: list[dict] = []
    app = seeding_app(tmp_path, KnownKindVision(), designs)
    steel = {**entry("water bottle")}
    plastic = {**steel, "label": "plastic water bottle", "material": "polymer_plastic"}
    assert seed.load_kinds  # the pair is built by hand: one key, two materials
    plastic["key"] = normalize_object_archetype(seed.kind_label(plastic))[0]
    assert plastic["key"] == steel["key"] == "water_bottle"
    said: list[str] = []
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url=BASE_URL
    ) as client:
        rows, verdicts = await seed.seed_kinds(
            client, [steel, plastic], token=None, at_once=3, poll_s=0.01, say=said.append
        )
    assert len(designs) == 1
    assert verdicts == {"water bottle": True, "plastic water bottle": True}
    assert [r["branch"] for r in rows] == ["FIRST_DISCOVERY_GENESIS", "MATERIAL_FORM_VARIANT"]
    assert said[1].startswith("plastic water bottle: already a known kind (water_bottle)")


def reading_form(kind: dict) -> dict:
    return {"seed_reading": json.dumps(seed.reading_for(kind))}


@pytest.mark.asyncio
async def test_a_server_that_is_not_seeding_takes_no_typed_reading(tmp_path) -> None:
    designs: list[dict] = []
    app = create_app(
        settings=make_settings(tmp_path),
        provider=KnownKindVision(),
        genesis_provider=OpusGenesisSynthesizer(
            api_key="sk-ant-test-key", transport=design_transport(designs)
        ),
        shell_synthesizer=make_mock_shell_synthesizer(tmp_path / "shells"),
    )
    pen = entry("pen")
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url=BASE_URL
    ) as client:
        health = (await client.get("/health")).json()
        assert health["seeding"] is False
        refused = await client.post(
            "/v1/scans",
            files={"file": ("picture.jpg", seed.kind_picture(pen), "image/jpeg")},
            data=reading_form(pen),
            headers={"X-Player-Id": "ply_0123456789abcdef", "X-Scan-Job": "true"},
        )
        assert refused.status_code == 403
        assert "SCANMON_SEEDING=on" in refused.json()["detail"]
        index = await seed.fetch_index(client, None)
    assert designs == []
    assert not any(s["object_archetype_key"] == "pen" for s in index.values())


@pytest.mark.asyncio
async def test_a_typed_reading_that_cannot_be_used_is_refused_at_once(tmp_path) -> None:
    designs: list[dict] = []
    app = seeding_app(tmp_path, KnownKindVision(), designs)
    pen = entry("pen")
    good = seed.reading_for(pen)
    bad_readings = [
        "not json",
        json.dumps([1, 2]),
        json.dumps({**good, "object_category_generic": ""}),
        json.dumps({**good, "material_family_dist": {"unobtainium": 1.0}}),
        json.dumps({**good, "topology_tags": ["pointy"]}),
        json.dumps({**good, "safety_verdict": "reject_pet"}),
        json.dumps({**good, "ip_risk_level": "protected_character"}),
        json.dumps({**good, "estimated_longest_axis_cm": "long"}),
    ]
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url=BASE_URL
    ) as client:
        assert (await client.get("/health")).json()["seeding"] is True
        for raw in bad_readings:
            resp = await client.post(
                "/v1/scans",
                files={"file": ("picture.jpg", seed.kind_picture(pen), "image/jpeg")},
                data={"seed_reading": raw},
                headers={"X-Player-Id": "seed_pen", "X-Scan-Job": "true"},
            )
            assert resp.status_code == 422, (raw, resp.text)
            assert resp.json()["detail"].startswith("Invalid seed reading")
    assert designs == []


@pytest.mark.asyncio
async def test_a_typed_reading_is_never_answered_from_a_photo_seen_before(tmp_path) -> None:
    designs: list[dict] = []
    vision = KnownKindVision([("wooden acoustic guitar", "organic_fibrous", None)])
    app = seeding_app(tmp_path, vision, designs)
    pen = entry("pen")
    picture = seed.kind_picture(pen)
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url=BASE_URL
    ) as client:
        # The very same picture was once scanned as a photo, by the seeding id itself, and read
        # as a guitar.
        photo = await guest_scan(client, picture, "seed_pen")
        assert photo["blueprint"]["species_id"] == "species_strumhollow"
        rows, verdicts = await seed.seed_kinds(client, [pen], token=None, poll_s=0.01, say=lambda _l: None)
        index = await seed.fetch_index(client, None)
    # Not "same photo again", not the guitar from the photo cache: the pen's own species.
    assert verdicts == {"pen": True}
    assert rows[0]["branch"] == "FIRST_DISCOVERY_GENESIS"
    assert any(s["object_archetype_key"] == "pen" for s in index.values())
    assert len(designs) == 2 and vision.calls == 1


@pytest.mark.asyncio
async def test_a_kind_filed_under_another_key_is_reported_as_not_done(tmp_path) -> None:
    designs: list[dict] = []
    app = seeding_app(tmp_path, KnownKindVision(), designs)
    pen = entry("pen")
    wrong = {**pen, "label": "quill", "key": "pen"}  # the server will file a quill under "quill"
    said: list[str] = []
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url=BASE_URL
    ) as client:
        _rows, verdicts = await seed.seed_kinds(
            client, [wrong], token=None, poll_s=0.01, say=said.append
        )
    assert verdicts == {"quill": False}
    assert said[0].startswith("quill: NOT under its own key: filed under quill, expected pen.")


# ---------------------------------------------------------------------------
# The tool, from its command line
# ---------------------------------------------------------------------------


def fake_server(monkeypatch, health: dict, index: dict | None = None) -> list[str]:
    """A server that answers health and the species list, and records anything else."""
    other: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/health":
            return httpx.Response(200, json=health)
        if request.url.path == "/v1/discovery/index" and request.method == "GET":
            species = [{"species_id": sid, **row} for sid, row in (index or KILNMUG).items()]
            return httpx.Response(200, json={"species": species})
        other.append(f"{request.method} {request.url.path}")
        return httpx.Response(500)

    real_client = httpx.AsyncClient

    def fake_client(**kwargs):
        return real_client(transport=httpx.MockTransport(handler), base_url=kwargs["base_url"])

    monkeypatch.setattr(measure.httpx, "AsyncClient", fake_client)
    return other


@pytest.mark.asyncio
async def test_the_dry_run_prints_the_plan_and_the_cost_and_sends_nothing(
    monkeypatch, capsys
) -> None:
    health = {**BILLED_HEALTH, "seeding": True, "daily_budget_usd": 12.0, "today_spend_usd": 0.0}
    sent = fake_server(monkeypatch, health)
    assert await seed.main_async(["--kinds", "--dry-run"]) == measure.EXIT_OK
    out = capsys.readouterr().out
    assert "Seeding plan for 45 kinds from seed_kinds.json:" in out
    assert "coffee cup (key coffee_mug, ceramic_mineral): already known: skipped, no cost" in out
    assert "Cost: about $5.12 (41 new kinds at about $0.125, one species design each" in out
    assert "at the very worst about $10.25" in out
    assert "Time: about 33 minutes" in out
    assert "Plan: 41 species designs (one per new kind), about $0.125 each, about $5.12 in all." in out
    assert "Server budget left today: $12.00." in out
    assert "Dry run: nothing was sent." in out

    # Without --paid nothing is sent either, and the tool says so.
    assert await seed.main_async(["--kinds"]) == measure.EXIT_NEEDS_PAID
    assert "run again with --paid" in capsys.readouterr().out
    assert sent == []


@pytest.mark.asyncio
async def test_only_some_kinds_of_the_list_can_be_seeded(monkeypatch, capsys) -> None:
    health = {**BILLED_HEALTH, "seeding": True, "daily_budget_usd": 12.0, "today_spend_usd": 0.0}
    sent = fake_server(monkeypatch, health)
    argv = ["--kinds", "--dry-run", "--only"]
    assert await seed.main_async([*argv, "Pen, marker ,coffee cup"]) == measure.EXIT_OK
    out = capsys.readouterr().out
    assert "Seeding plan for 3 kinds from seed_kinds.json:" in out
    assert "Cost: about $0.25 (2 new kinds at about $0.125" in out
    assert "backpack" not in out
    # A name that is not on the list is refused before anything is asked of the server.
    assert await seed.main_async([*argv, "pen,unicorn"]) == measure.EXIT_CANNOT_RUN
    assert "Not on the list in seed_kinds.json: unicorn" in capsys.readouterr().err
    assert sent == []


@pytest.mark.asyncio
async def test_the_tool_warns_of_a_small_budget_and_of_a_server_that_is_not_seeding(
    monkeypatch, capsys
) -> None:
    sent = fake_server(monkeypatch, {**BILLED_HEALTH, "today_spend_usd": 0.0})
    # The default budget of 2.50 is smaller than the plan, and this server takes no readings.
    assert await seed.main_async(["--kinds", "--dry-run"]) == measure.EXIT_OK
    out = capsys.readouterr().out
    assert "The budget left is smaller than this plan" in out
    assert "start it with SCANMON_SEEDING=on" in out
    assert await seed.main_async(["--kinds", "--paid"]) == measure.EXIT_CANNOT_RUN
    assert sent == []


@pytest.mark.asyncio
async def test_the_tool_refuses_a_bad_list_and_two_modes_at_once(tmp_path, capsys) -> None:
    bad = tmp_path / "kinds.json"
    bad.write_text(json.dumps({"kinds": [{"label": "baseball cap", "key": "cap"}]}))
    assert await seed.main_async(["--kinds", str(bad), "--dry-run"]) == measure.EXIT_CANNOT_RUN
    assert "the server files this under the key 'baseball'" in capsys.readouterr().err
    assert await seed.main_async(["--kinds", "--photos", str(tmp_path)]) == measure.EXIT_CANNOT_RUN
    assert await seed.main_async(["--dry-run"]) == measure.EXIT_CANNOT_RUN
    assert "--kinds" in capsys.readouterr().err
