"""Shared pytest fixtures, frozen JSON Schema validators, and real Pillow test image builders."""

from __future__ import annotations

import io
import json
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator
from PIL import Image, ImageDraw
from referencing import Registry, Resource

from scanmon_gateway.config import SCHEMAS_DIR
from scanmon_gateway.domain.models import (
    AxisEstimate,
    InferredProperties,
    IntegrityAttestation,
    LabColorEntry,
    MaterialFamilyDist,
    ObservedCues,
    PhysicalAxes,
    PhysicalIR,
    PipelineVersions,
    ProceduralMotif,
    ScaleCues,
    SilhouetteCues,
    SurfaceAppearance,
    TopologyObservation,
)


@pytest.fixture(scope="session")
def schema_registry() -> Registry:
    resources = []
    for schema_file in sorted(SCHEMAS_DIR.glob("*.json")):
        doc = json.loads(schema_file.read_text(encoding="utf-8"))
        res = Resource.from_contents(doc)
        if "$id" in doc:
            resources.append((doc["$id"], res))
        resources.append((schema_file.name, res))
    return Registry().with_resources(resources)


@pytest.fixture(scope="session")
def ir_schema_validator(schema_registry: Registry) -> Draft202012Validator:
    doc = json.loads((SCHEMAS_DIR / "physical_ir.v1.json").read_text(encoding="utf-8"))
    return Draft202012Validator(doc, registry=schema_registry)


@pytest.fixture(scope="session")
def blueprint_schema_validator(schema_registry: Registry) -> Draft202012Validator:
    doc = json.loads((SCHEMAS_DIR / "creature_blueprint.v1.json").read_text(encoding="utf-8"))
    return Draft202012Validator(doc, registry=schema_registry)


@pytest.fixture(scope="session")
def ability_schema_validator(schema_registry: Registry) -> Draft202012Validator:
    doc = json.loads((SCHEMAS_DIR / "ability_dag.v1.json").read_text(encoding="utf-8"))
    return Draft202012Validator(doc, registry=schema_registry)


def make_test_webp(
    *,
    bg_rgb: tuple[int, int, int] = (128, 128, 128),
    fg_rgb: tuple[int, int, int] = (185, 92, 62),
    accent_rgb: tuple[int, int, int] | None = None,
    size: tuple[int, int] = (784, 784),
    bbox: tuple[int, int, int, int] = (180, 160, 600, 620),
    stripes: int = 0,
    specular_dot: bool = False,
    seed_offset: int = 0,
    fmt: str = "WEBP",
) -> bytes:
    """Synthesize a real Pillow 784x784 foreground-matted image for testing."""
    img = Image.new("RGB", size, bg_rgb)
    draw = ImageDraw.Draw(img)
    x0, y0, x1, y1 = bbox
    draw.rounded_rectangle([x0, y0, x1, y1], radius=48, fill=fg_rgb)
    if accent_rgb is not None:
        draw.rectangle(
            [x0 + 30 + seed_offset, y0 + 50, x1 - 30, y0 + 130],
            fill=accent_rgb,
        )
    if stripes > 0:
        step = max(8, (y1 - y0) // (stripes * 2))
        stripe_col = accent_rgb or (235, 240, 250)
        for idx in range(stripes):
            sy = y0 + 20 + idx * step * 2
            if sy + step < y1:
                draw.rectangle([x0 + 16, sy, x1 - 16, sy + step], fill=stripe_col)
    if specular_dot:
        draw.ellipse([x0 + 60, y0 + 60, x0 + 220, y0 + 220], fill=(252, 252, 255))
    buf = io.BytesIO()
    if fmt == "WEBP":
        img.save(buf, format="WEBP", quality=85)
    elif fmt == "JPEG":
        exif = img.getexif()
        exif[271] = "FakeCameraMake_PII"
        exif[272] = "GPS_Secret_Model"
        img.save(buf, format="JPEG", quality=85, exif=exif.tobytes())
    else:
        img.save(buf, format=fmt)
    return buf.getvalue()


def make_decompression_bomb_png() -> bytes:
    """Create a real valid PNG that compresses to <50 KB but decompresses to >1,000,000 pixels (1200x1200)."""
    old_limit = Image.MAX_IMAGE_PIXELS
    try:
        Image.MAX_IMAGE_PIXELS = None
        img = Image.new("RGB", (1200, 1200), (128, 128, 128))
        buf = io.BytesIO()
        img.save(buf, format="PNG", compress_level=9)
        raw = buf.getvalue()
    finally:
        Image.MAX_IMAGE_PIXELS = old_limit
    assert len(raw) < 262_144
    return raw


def mk_axis(val: float, conf: float = 0.88, basis: str = "observed_visual") -> AxisEstimate:
    half = max(0.03, (1.0 - conf) * 0.3)
    return AxisEstimate(
        value=val,
        ci=(round(max(0.0, val - half), 4), round(min(1.0, val + half), 4)),
        confidence=conf,
        evidence_basis=basis,  # type: ignore[arg-type]
        cues=["test_cue"],
    )


def make_species_ir(
    species_key: str,
    *,
    scan_id: str | None = None,
    pdq_hex: str | None = None,
    patina_cues: list[str] | None = None,
    symmetry: float = 0.88,
    safety_verdict: str = "safe",
    ip_risk_level: str = "none",
) -> PhysicalIR:
    """Create a canonical PhysicalIR targeting each of the 6 launch species."""
    presets = {
        "kilnmug": (
            "glazed ceramic mug",
            [("hollow_vessel", 0.94), ("looped_handle", 0.86)],
            {"ceramic_mineral": 0.88, "glass_crystalline": 0.06, "metal_alloy": 0.02, "polymer_plastic": 0.01, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.01},
            (0.84, 0.11, 0.62, 0.10, 0.74, 0.44, 0.60),
            "opaque",
            "speckled",
            [LabColorEntry(L=55.0, a=32.0, b=34.0, area_weight=0.6), LabColorEntry(L=82.0, a=5.0, b=14.0, area_weight=0.4)],
            "1111111111111111111111111111111111111111111111111111111111111111",
        ),
        "voltcoil": (
            "coiled metal spring",
            [("helical_coiled", 0.95), ("elongated_filament", 0.80)],
            {"ceramic_mineral": 0.02, "glass_crystalline": 0.01, "metal_alloy": 0.89, "polymer_plastic": 0.02, "elastomer_rubber": 0.02, "organic_fibrous": 0.01, "composite_hybrid": 0.03},
            (0.66, 0.87, 0.48, 0.93, 0.56, 0.70, 0.38),
            "opaque",
            "ribbed",
            [LabColorEntry(L=64.0, a=22.0, b=36.0, area_weight=0.6), LabColorEntry(L=70.0, a=-8.0, b=-20.0, area_weight=0.4)],
            "2222222222222222222222222222222222222222222222222222222222222222",
        ),
        "lumenfacet": (
            "faceted glass prism",
            [("faceted_polyhedron", 0.95), ("sharp_bevel", 0.85)],
            {"ceramic_mineral": 0.04, "glass_crystalline": 0.88, "metal_alloy": 0.02, "polymer_plastic": 0.02, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.02},
            (0.79, 0.08, 0.42, 0.11, 0.48, 0.95, 0.42),
            "transparent",
            "faceted",
            [LabColorEntry(L=88.0, a=-12.0, b=-24.0, area_weight=0.6), LabColorEntry(L=76.0, a=22.0, b=-18.0, area_weight=0.4)],
            "3333333333333333333333333333333333333333333333333333333333333333",
        ),
        "chimebell": (
            "brass chime bell",
            [("hollow_bell_dome", 0.95), ("stringed", 0.40)],
            {"ceramic_mineral": 0.03, "glass_crystalline": 0.02, "metal_alloy": 0.88, "polymer_plastic": 0.02, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.03},
            (0.85, 0.25, 0.56, 0.82, 0.50, 0.75, 0.95),
            "opaque",
            "banded",
            [LabColorEntry(L=72.0, a=10.0, b=46.0, area_weight=0.65), LabColorEntry(L=52.0, a=-18.0, b=8.0, area_weight=0.35)],
            "4444444444444444444444444444444444444444444444444444444444444444",
        ),
        "plushdamper": (
            "fabric cushion plush",
            [("soft_cushioned", 0.95), ("porous_mesh", 0.80)],
            {"ceramic_mineral": 0.01, "glass_crystalline": 0.01, "metal_alloy": 0.01, "polymer_plastic": 0.04, "elastomer_rubber": 0.06, "organic_fibrous": 0.85, "composite_hybrid": 0.02},
            (0.11, 0.78, 0.24, 0.05, 0.21, 0.09, 0.08),
            "opaque",
            "woven",
            [LabColorEntry(L=68.0, a=-20.0, b=16.0, area_weight=0.6), LabColorEntry(L=86.0, a=6.0, b=18.0, area_weight=0.4)],
            "5555555555555555555555555555555555555555555555555555555555555555",
        ),
        "stonebulwark": (
            "dense granite block",
            [("monolithic_block", 0.96)],
            {"ceramic_mineral": 0.88, "glass_crystalline": 0.02, "metal_alloy": 0.02, "polymer_plastic": 0.02, "elastomer_rubber": 0.01, "organic_fibrous": 0.01, "composite_hybrid": 0.04},
            (0.95, 0.05, 0.94, 0.14, 0.38, 0.19, 0.22),
            "opaque",
            "speckled",
            [LabColorEntry(L=42.0, a=2.0, b=5.0, area_weight=0.7), LabColorEntry(L=52.0, a=-12.0, b=18.0, area_weight=0.3)],
            "6666666666666666666666666666666666666666666666666666666666666666",
        ),
    }

    cat, topos, mat_d, ax, transl, pat, pal, default_pdq = presets[species_key]
    return PhysicalIR(
        schema_version="scanmon.ir.v1",
        scan_id=scan_id or f"scn_test_{species_key}_0001",
        pipeline_versions=PipelineVersions(
            vision_extractor="test_fixture:v1",
            prompt_version="ir_haiku_v1.0",
            calibrator="calibrator_v1",
        ),
        integrity_attestation=IntegrityAttestation(
            on_device_privacy_passed=True,
            safety_verdict=safety_verdict,  # type: ignore[arg-type]
            ip_risk_level=ip_risk_level,  # type: ignore[arg-type]
            screen_recapture_risk=0.04,
            sensor_depth_available=True,
            pdq_hash_hex=pdq_hex or default_pdq,
            origin_h3_cell=None,
        ),
        observed=ObservedCues(
            object_category_generic=cat,
            silhouette=SilhouetteCues(aspect_ratio=1.1, solidity=0.82, symmetry_score=symmetry),
            structural_topology=[
                TopologyObservation(tag=t, confidence=c)  # type: ignore[arg-type]
                for t, c in topos
            ],
            surface_appearance=SurfaceAppearance(
                specular_proxy=0.55,
                micro_roughness_proxy=0.45,
                translucency_class=transl,  # type: ignore[arg-type]
                patina_wear_cues=patina_cues if patina_cues is not None else ["clean_factory"],  # type: ignore[arg-type]
            ),
            palette_cielab=pal,
            procedural_motif=ProceduralMotif(
                pattern_kind=pat,  # type: ignore[arg-type]
                stripe_freq=0.35,
                speckle_density=0.40,
                weave_scale=0.30,
                wear_intensity=0.22,
            ),
            scale_cues=ScaleCues(
                estimated_longest_axis_cm=15.0,
                scale_confidence=0.85,
                reference_basis="depth_sensor_fused",
            ),
        ),
        inferred=InferredProperties(
            material_family_dist=MaterialFamilyDist(**mat_d),
            physical_axes=PhysicalAxes(
                rigidity=mk_axis(ax[0]),
                elasticity=mk_axis(ax[1]),
                inertia_mass=mk_axis(ax[2]),
                conductivity=mk_axis(ax[3]),
                thermal_responsiveness=mk_axis(ax[4]),
                optical_reflectivity=mk_axis(ax[5]),
                acoustic_resonance=mk_axis(ax[6]),
            ),
        ),
        unknown_flags=[],
    )
