"""Gateway Verification Suite: Object-Chassis Genesis, /v1/splats & WS Postcard Sync."""

from __future__ import annotations

import hashlib
import json
import struct
from pathlib import Path

from fastapi.testclient import TestClient

from scanmon_gateway.api.app import create_app
from scanmon_gateway.config import GatewaySettings
from scanmon_gateway.providers.opus_genesis import infer_object_chassis_defaults

REPO_ROOT = Path(__file__).resolve().parents[3]


def _make_valid_scsplat(count: int = 32) -> bytes:
    out = bytearray()
    out.extend(b"SCSPLAT1")
    out.extend(struct.pack("<Iffffff", count, -2.0, 0.0, -2.0, 4.0, 4.0, 4.0))
    for i in range(count):
        out.extend(
            struct.pack(
                "<HHHBBBBBBBBBBBB",
                (i * 1973) % 65535,
                (i * 3571) % 65535,
                (i * 5113) % 65535,
                96,
                96,
                96,
                128,
                128,
                220,
                140,
                60,
                235,
                80,
                90,
                120,
            )
        )
    return bytes(out)


def _make_settings(tmp_path: Path) -> GatewaySettings:
    return GatewaySettings(
        vision_provider="fixture",
        anthropic_api_key=None,
        db_path=tmp_path / "scanmon_test.db",
        blob_dir=tmp_path / "blobs",
        shells_dir=tmp_path / "shells",
        host="127.0.0.1",
        port=8787,
        allow_lan=False,
        lan_bearer_token=None,
    )


def test_lane1_object_chassis_schemas_and_face_inference():
    bp_schema = json.loads((REPO_ROOT / "schemas" / "creature_blueprint.v1.json").read_text())
    sp_schema = json.loads((REPO_ROOT / "schemas" / "species_template.v1.json").read_text())
    bp_body_props = bp_schema["properties"]["morphology"]["properties"]
    assert "body_mode" in bp_body_props
    assert "face_archetype" in bp_body_props
    assert "limb_kit" in bp_body_props
    assert len([x for x in bp_body_props["face_archetype"]["enum"] if x is not None]) == 8
    assert len([x for x in bp_body_props["limb_kit"]["enum"] if x is not None]) == 5
    assert "body_mode" in sp_schema["properties"]["parametric_shell_spec"]["properties"]

    cases = [
        ("vintage 35mm camera", "aperture_lens_iris", "stubby_mechanical_feet"),
        ("handheld retro gamepad", "led_pixel_visor", "braided_cord_limbs"),
        ("chrome kitchen toaster", "glowing_slot_eyes", "stubby_mechanical_feet"),
        ("wooden resonant violin", "acoustic_fhole_eyes", "floating_orbit_parts"),
        ("ceramic bonsai pot", "carved_ceramic_eyes", "ceramic_pot_feet"),
        ("brass pocket watch", "watch_dial_eyes", "floating_orbit_parts"),
        ("running sneaker", "button_stitch_eyes", "stubby_mechanical_feet"),
        ("maple skateboard", "sticker_decal_eyes", "wheel_truck_legs"),
    ]
    seen_faces = set()
    seen_limbs = set()
    for label, exp_face, exp_limb in cases:
        face, limb, mount = infer_object_chassis_defaults(label, "compact_biped")
        assert face == exp_face
        assert limb == exp_limb
        assert isinstance(mount.get("offset"), list) and len(mount["offset"]) == 3
        seen_faces.add(face)
        seen_limbs.add(limb)
    assert len(seen_faces) == 8
    assert len(seen_limbs) == 5


def test_lane6_splat_postcard_upload_get_and_security_guards(tmp_path: Path):
    app = create_app(settings=_make_settings(tmp_path))
    client = TestClient(app)

    # 1. Valid .scsplat upload & SHA-256 content-addressed immutable GET
    valid_bytes = _make_valid_scsplat(64)
    expected_sha = hashlib.sha256(valid_bytes).hexdigest()
    up = client.post(
        "/v1/splats",
        content=valid_bytes,
        headers={
            "Content-Type": "application/octet-stream",
            "X-Scanmon-Splat-Sha256": expected_sha,
        },
    )
    assert up.status_code == 200
    body = up.json()
    assert body["sha256"] == expected_sha
    assert body["splat_count"] == 64
    assert body["byte_size"] == len(valid_bytes)
    assert body["url"] == f"/v1/splats/{expected_sha}.scsplat"

    get_r = client.get(body["url"])
    assert get_r.status_code == 200
    assert get_r.content == valid_bytes
    assert get_r.headers["etag"] == f'"{expected_sha}"'
    assert "immutable" in get_r.headers["cache-control"]
    assert get_r.headers["x-scanmon-splat-sha256"] == expected_sha

    # 304 Not Modified on ETag match
    r304 = client.get(body["url"], headers={"If-None-Match": f'"{expected_sha}"'})
    assert r304.status_code == 304

    # 2. Reject raw EXIF JPEG / PNG / WebP / HEIC camera photos (0 raw EXIF photos!)
    for raw_img in [
        b"\xff\xd8\xff\xe1\x00\x16Exif\x00\x00MM\x00*" + b"\x00" * 64,
        b"\x89PNG\r\n\x1a\n" + b"\x00" * 64,
        b"RIFF\x20\x00\x00\x00WEBP" + b"\x00" * 64,
        b"\x00\x00\x00\x18ftypheic" + b"\x00" * 64,
    ]:
        rej = client.post("/v1/splats", content=raw_img)
        assert rej.status_code == 415

    # 3. Enforce <= 1.5 MB hard cap
    oversized = b"SCSPLAT1" + b"\x00" * (1_572_864 + 64)
    r_big = client.post("/v1/splats", content=oversized)
    assert r_big.status_code == 413

    # 4. Reject invalid magic, bad length, >24576 splats, non-finite bbox, or SHA-256 mismatch
    assert client.post("/v1/splats", content=b"NOTSPLAT" + b"\x00" * 64).status_code == 400
    assert client.post("/v1/splats", content=valid_bytes[:-5]).status_code == 400
    too_many = _make_valid_scsplat(24577)
    assert client.post("/v1/splats", content=too_many).status_code == 400
    nan_hdr = bytearray(valid_bytes)
    nan_hdr[12:16] = struct.pack("<f", float("nan"))
    assert client.post("/v1/splats", content=bytes(nan_hdr)).status_code == 400
    assert (
        client.post(
            "/v1/splats",
            content=valid_bytes,
            headers={"X-Scanmon-Splat-Sha256": "0" * 64},
        ).status_code
        == 400
    )

    # 4B. Realistic 18,000-splat (324 KB > 256 KB scan cap, <= 1.5 MB splat cap) postcard uploads cleanly!
    large_valid = _make_valid_scsplat(18000)
    assert len(large_valid) > 262_144 and len(large_valid) < 1_572_864
    up_large = client.post("/v1/splats", content=large_valid)
    assert up_large.status_code == 200
    assert up_large.json()["splat_count"] == 18000

    # 5. Reject malformed / missing GET digests
    assert client.get("/v1/splats/not-a-sha.scsplat").status_code == 400
    assert client.get("/v1/splats/" + "a" * 64 + ".ply").status_code == 400
    assert client.get("/v1/splats/" + "b" * 64 + ".scsplat").status_code == 404


def test_lane6_room_ws_splat_postcard_share_broadcast(tmp_path: Path):
    app = create_app(settings=_make_settings(tmp_path))
    client = TestClient(app)

    valid_bytes = _make_valid_scsplat(48)
    up = client.post("/v1/splats", content=valid_bytes)
    assert up.status_code == 200
    sha = up.json()["sha256"]

    room_r = client.post("/v1/rooms", json={})
    assert room_r.status_code in (200, 201)
    code = room_r.json()["room_code"]

    with client.websocket_connect(f"/v1/rooms/{code}/ws?player_name=ScoutA") as ws_a:
        _welcome_a = ws_a.receive_json()
        with client.websocket_connect(f"/v1/rooms/{code}/ws?player_name=ScoutB") as ws_b:
            _welcome_b = ws_b.receive_json()
            _join_a = ws_a.receive_json()

            # Invalid non-64-hex digest rejected cleanly
            ws_a.send_json({"type": "splat_postcard_share", "sha256": "bad", "city_id": "singapore_marina"})
            err = ws_a.receive_json()
            assert err["type"] == "error"
            assert err["code"] == "invalid_splat_sha256"

            # Valid 3D Splat Portal Postcard share broadcasts across room peers!
            ws_a.send_json(
                {
                    "type": "splat_postcard_share",
                    "sha256": sha,
                    "city_id": "singapore_marina",
                    "title": "Marina Supertrees",
                    "splat_count": 48,
                }
            )
            ev_a = ws_a.receive_json()
            ev_b = ws_b.receive_json()
            for ev in (ev_a, ev_b):
                assert ev["type"] == "splat_postcard_shared"
                assert ev["sha256"] == sha
                assert ev["city_id"] == "singapore_marina"
                assert ev["title"] == "Marina Supertrees"
                assert ev["url"] == f"/v1/splats/{sha}.scsplat"
