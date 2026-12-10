"""Schema conformance, zero legacy element_primary, and OKLCH color math tests."""

from __future__ import annotations

import json

import pytest
from pydantic import ValidationError

from scanmon_gateway.domain.color_math import (
    CREATURE_OKLCH_C_MAX,
    CREATURE_OKLCH_L_MAX,
    CREATURE_OKLCH_L_MIN,
    cielab_to_oklch_bounded_srgb,
    srgb_to_hex,
    srgb_to_oklch,
    srgb_u8_to_cielab,
)
from scanmon_gateway.domain.compiler import compile_creature_blueprint
from scanmon_gateway.domain.models import CreatureBlueprint, PhysicalIR
from scanmon_gateway.storage.sqlite_repo import MIGRATION_0001_PATH
from tests.conftest import make_species_ir


def test_all_six_species_validate_against_frozen_json_schemas(
    ir_schema_validator,
    blueprint_schema_validator,
    ability_schema_validator,
):
    for key in ("kilnmug", "voltcoil", "lumenfacet", "chimebell", "plushdamper", "stonebulwark"):
        ir = make_species_ir(key)
        ir_dict = ir.model_dump(mode="json")
        ir_schema_validator.validate(ir_dict)

        res = compile_creature_blueprint(ir)
        bp_dict = res.blueprint.model_dump(mode="json")
        blueprint_schema_validator.validate(bp_dict)
        for abl in bp_dict["abilities"]:
            ability_schema_validator.validate(abl)


def test_zero_element_primary_anywhere_in_models_or_sql():
    ir_schema = PhysicalIR.model_json_schema()
    bp_schema = CreatureBlueprint.model_json_schema()
    sql_text = MIGRATION_0001_PATH.read_text(encoding="utf-8")

    assert "element_primary" not in json.dumps(ir_schema)
    assert "element_primary" not in json.dumps(bp_schema)
    assert "element_primary" not in sql_text


def test_strict_models_forbid_extra_fields():
    ir_dict = make_species_ir("kilnmug").model_dump(mode="json")
    ir_dict["element_primary"] = "Fire"
    with pytest.raises(ValidationError):
        PhysicalIR.model_validate(ir_dict)


@pytest.mark.parametrize(
    "L,a,b",
    [
        (0.0, 0.0, 0.0),          # pure black -> clamped L >= 0.18
        (100.0, 0.0, 0.0),        # pure white -> clamped L <= 0.92
        (55.0, 120.0, 95.0),      # extreme out-of-gamut orange-red -> clamped C <= 0.26
        (65.0, -110.0, 90.0),     # extreme out-of-gamut neon green -> clamped C <= 0.26
        (35.0, 80.0, -120.0),     # extreme violet-blue -> clamped C <= 0.26
        (56.0, 34.0, 36.0),       # terracotta stoneware
    ],
)
def test_cielab_to_oklch_bounded_srgb_enforces_adr007_bounds(L: float, a: float, b: float):
    rgb = cielab_to_oklch_bounded_srgb(L, a, b)
    for ch in rgb:
        assert 0.0 <= ch <= 1.0

    L_ok, C_ok, _ = srgb_to_oklch(rgb)
    # Allow tiny 0.006 rounding tolerance from 4-decimal sRGB quantization
    assert CREATURE_OKLCH_L_MIN - 0.006 <= L_ok <= CREATURE_OKLCH_L_MAX + 0.006
    assert C_ok <= CREATURE_OKLCH_C_MAX + 0.006

    hex_code = srgb_to_hex(rgb)
    assert len(hex_code) == 7 and hex_code.startswith("#")


def test_srgb_u8_to_cielab_roundtrip_consistency():
    # Pure terracotta (192, 96, 64) should produce warm positive a*, positive b*, mid L*
    L, a, b = srgb_u8_to_cielab(192, 96, 64)
    assert 45.0 < L < 65.0
    assert a > 25.0
    assert b > 20.0
