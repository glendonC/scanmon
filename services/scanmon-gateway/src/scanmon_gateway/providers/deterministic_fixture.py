"""Explicitly labeled EXPLICITLY_MOCKED_OFFLINE_FIXTURE Vision->IR provider.

Computes real deterministic image features (256-bit perceptual hash, aspect ratio, dominant
RGB->CIELAB palette, luma/contrast/specular/edge cues) from any supplied real image bytes
via Pillow and compiles a strictly valid `scanmon.ir.v1` offline at $0 for automated CI & local dev.

A delay switch (off by default) makes a read take as long as a real model call, so a load test
has many scans in flight at once without spending anything. See `FixtureDelay`.
"""

from __future__ import annotations

import asyncio
import hashlib
import math
import os
import time
from collections.abc import Awaitable, Callable, Mapping
from dataclasses import dataclass

from scanmon_gateway.domain.models import (
    AxisEstimate,
    InferredProperties,
    IntegrityAttestation,
    MaterialFamilyDist,
    ObservedCues,
    PatinaWearCue,
    PatternKind,
    PhysicalAxes,
    PhysicalIR,
    PipelineVersions,
    ProceduralMotif,
    RarityAssessment,
    ScaleCues,
    SilhouetteCues,
    SurfaceAppearance,
    TopologyObservation,
    TranslucencyClass,
)
from scanmon_gateway.providers.base import (
    ImagePrecheckResult,
    ProviderMeta,
    VisionToIRResult,
)

PROVIDER_LABEL = "EXPLICITLY_MOCKED_OFFLINE_FIXTURE"


def photo_fraction(photo_hash_hex: str) -> float:
    """A fixed number in [0, 1) for a photo, spread evenly whatever its hash looks like."""
    digest = hashlib.sha256(photo_hash_hex.encode("ascii")).hexdigest()
    return int(digest[:12], 16) / float(16**12)


def _env_number(env: Mapping[str, str], name: str, default: float, low: float, high: float) -> float:
    try:
        value = float(env.get(name, "").strip() or default)
    except ValueError:
        return default
    return max(low, min(high, value))


@dataclass(frozen=True, slots=True)
class FixtureDelay:
    """How long a fixture read waits. All zero by default: the fixture answers at once.

    Set by the environment, for load tests only:
      SCANMON_FIXTURE_DELAY_MS       every read waits this long (a real vision call is about 4000)
      SCANMON_FIXTURE_SLOW_SHARE     this share of photos (0 to 1) waits the slow time instead
      SCANMON_FIXTURE_SLOW_DELAY_MS  the slow time (a real new species takes about 45000)
      SCANMON_FIXTURE_DELAY_SPREAD   each wait varies by up to this share (0 to 1) either way
    Which photos are slow, and by how much a wait varies, depends only on the photo's hash, so the
    same photo always behaves the same and a load tool can tell beforehand.
    """

    delay_ms: int = 0
    slow_delay_ms: int = 45_000
    slow_share: float = 0.0
    spread: float = 0.0

    @classmethod
    def from_env(cls, env: Mapping[str, str] | None = None) -> "FixtureDelay":
        source = os.environ if env is None else env
        return cls(
            delay_ms=int(_env_number(source, "SCANMON_FIXTURE_DELAY_MS", 0, 0, 600_000)),
            slow_delay_ms=int(
                _env_number(source, "SCANMON_FIXTURE_SLOW_DELAY_MS", 45_000, 0, 600_000)
            ),
            slow_share=_env_number(source, "SCANMON_FIXTURE_SLOW_SHARE", 0.0, 0.0, 1.0),
            spread=_env_number(source, "SCANMON_FIXTURE_DELAY_SPREAD", 0.0, 0.0, 1.0),
        )

    def takes_slow_path(self, photo_hash_hex: str) -> bool:
        return self.slow_share > 0.0 and photo_fraction(photo_hash_hex) < self.slow_share

    def delay_ms_for(self, photo_hash_hex: str) -> int:
        base = self.slow_delay_ms if self.takes_slow_path(photo_hash_hex) else self.delay_ms
        if base <= 0 or self.spread <= 0.0:
            return max(0, base)
        # A second, independent number for the same photo, mapped to -1..1.
        swing = 2.0 * photo_fraction(photo_hash_hex + ":spread") - 1.0
        return int(round(base * (1.0 + self.spread * swing)))


def _mk_axis(value: float, confidence: float, basis: str, cues: list[str]) -> AxisEstimate:
    v = round(max(0.0, min(1.0, value)), 4)
    c = round(max(0.0, min(1.0, confidence)), 4)
    half_width = max(0.03, (1.0 - c) * 0.35)
    lo = round(max(0.0, v - half_width), 4)
    hi = round(min(1.0, v + half_width), 4)
    return AxisEstimate(
        value=v,
        ci=(lo, hi),
        confidence=c,
        evidence_basis=basis,  # type: ignore[arg-type]
        cues=cues[:6],
    )


class DeterministicFixtureVisionProvider:
    """Offline VisionToIRProvider computing real Pillow image features -> valid scanmon.ir.v1.

    Explicitly marked `EXPLICITLY_MOCKED_OFFLINE_FIXTURE` with `is_mock = True` so CI and dev logs
    never conflate offline fixture inference with live Anthropic Claude Haiku 5.5 inference.
    """

    provider_name: str = PROVIDER_LABEL
    model_id: str = f"{PROVIDER_LABEL}:v1"
    is_mock: bool = True

    def __init__(
        self,
        *,
        delay: FixtureDelay | None = None,
        sleep_fn: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ) -> None:
        self._delay = delay if delay is not None else FixtureDelay.from_env()
        self._sleep_fn = sleep_fn

    async def extract_ir(
        self,
        image_bytes: bytes,
        scan_id: str,
        precheck: ImagePrecheckResult,
        *,
        scale_cm_hint: float | None = None,
        sensor_depth_available: bool = False,
        origin_h3_cell: str | None = None,
    ) -> VisionToIRResult:
        t0 = time.perf_counter()

        L, a, b = precheck.dominant_lab
        chroma = math.hypot(a, b)
        warmth = a + 0.7 * b  # positive = warm terracotta/brass, negative = cool steel/cyan
        spec = precheck.specular_highlight_ratio
        edge = precheck.edge_energy
        std = precheck.contrast_std
        aspect = precheck.aspect_ratio

        # Deterministic material & topology classification strictly from real Pillow features
        # 1. Glass / crystalline prism: very bright + high specular or high cool chroma + crisp edges
        if (L >= 76.0 and spec >= 0.08) or (L >= 70.0 and warmth < -12.0 and edge >= 0.22):
            category = "faceted glass prism"
            mat_dist = MaterialFamilyDist(
                ceramic_mineral=0.05,
                metal_alloy=0.05,
                glass_crystalline=0.80,
                polymer_plastic=0.04,
                elastomer_rubber=0.01,
                organic_fibrous=0.01,
                composite_hybrid=0.04,
            )
            topologies = [
                TopologyObservation(tag="faceted_polyhedron", confidence=0.86),
                TopologyObservation(tag="sharp_bevel", confidence=0.72),
            ]
            translucency: TranslucencyClass = "transparent"
            patinas: list[PatinaWearCue] = ["caustic_prism"]
            pattern: PatternKind = "faceted"
            axes = PhysicalAxes(
                rigidity=_mk_axis(0.80, 0.86, "observed_visual", ["crisp_specular_facets"]),
                elasticity=_mk_axis(0.08, 0.78, "inferred_from_object_class", ["crystalline_solid"]),
                inertia_mass=_mk_axis(0.42, 0.60, "inferred_from_object_class", ["medium_density_glass"]),
                conductivity=_mk_axis(0.10, 0.72, "inferred_from_object_class", ["dielectric_glass"]),
                thermal_responsiveness=_mk_axis(0.50, 0.65, "inferred_from_object_class", ["thermal_shock_prone"]),
                optical_reflectivity=_mk_axis(0.94, 0.92, "observed_visual", ["high_luminance_specular"]),
                acoustic_resonance=_mk_axis(0.40, 0.55, "inferred_from_object_class", ["solid_prism_no_cavity"]),
            )
            rarity_assessment = RarityAssessment(
                real_world_scarcity=76,
                craftsmanship_complexity=80,
                material_preciousness=82,
                specimen_uniqueness=78,
                suggested_tier="epic",
                rationale="Hand-cut optical borosilicate prism with crisp refractive facets.",
            )
        # 2. Brass / metallic bell resonator: warm golden/yellow (b > 22) + metallic contrast
        elif b >= 22.0 and a >= 2.0 and (std >= 0.12 or edge >= 0.18) and L >= 45.0:
            category = "cast brass chime bell"
            mat_dist = MaterialFamilyDist(
                ceramic_mineral=0.04,
                metal_alloy=0.82,
                glass_crystalline=0.03,
                polymer_plastic=0.02,
                elastomer_rubber=0.01,
                organic_fibrous=0.02,
                composite_hybrid=0.06,
            )
            topologies = [
                TopologyObservation(tag="hollow_bell_dome", confidence=0.88),
                TopologyObservation(tag="looped_handle", confidence=0.55),
            ]
            translucency = "opaque"
            patinas = ["verdigris_oxidation", "brushed_grain"]
            pattern = "banded"
            axes = PhysicalAxes(
                rigidity=_mk_axis(0.86, 0.88, "observed_visual", ["cast_metal_dome"]),
                elasticity=_mk_axis(0.24, 0.72, "inferred_from_object_class", ["rigid_brass_shell"]),
                inertia_mass=_mk_axis(0.58, 0.70, "inferred_from_object_class", ["dense_alloy_bell"]),
                conductivity=_mk_axis(0.82, 0.85, "observed_visual", ["metallic_brass_sheen"]),
                thermal_responsiveness=_mk_axis(0.52, 0.70, "inferred_from_object_class", ["metallic_thermal_transfer"]),
                optical_reflectivity=_mk_axis(0.76, 0.84, "observed_visual", ["warm_metallic_specular"]),
                acoustic_resonance=_mk_axis(0.94, 0.90, "observed_visual", ["hollow_bell_dome_cavity"]),
            )
            rarity_assessment = RarityAssessment(
                real_world_scarcity=64,
                craftsmanship_complexity=68,
                material_preciousness=68,
                specimen_uniqueness=66,
                suggested_tier="rare",
                rationale="Cast resonant brass bell with verdigris patina and acoustic dome.",
            )
        # 3. Coiled metal spring / conductive hardware: cool/blue/steel hue or high edge energy + contrast
        elif (b <= -6.0 and edge >= 0.10) or (chroma < 14.0 and std >= 0.16 and edge >= 0.18):
            category = "coiled steel tension spring"
            mat_dist = MaterialFamilyDist(
                ceramic_mineral=0.03,
                metal_alloy=0.84,
                glass_crystalline=0.02,
                polymer_plastic=0.04,
                elastomer_rubber=0.03,
                organic_fibrous=0.01,
                composite_hybrid=0.03,
            )
            topologies = [
                TopologyObservation(tag="helical_coiled", confidence=0.90),
                TopologyObservation(tag="elongated_filament", confidence=0.72),
            ]
            translucency = "opaque"
            patinas = ["brushed_grain", "surface_scratches"]
            pattern = "ribbed"
            axes = PhysicalAxes(
                rigidity=_mk_axis(0.66, 0.85, "observed_visual", ["wound_alloy_coil"]),
                elasticity=_mk_axis(0.86, 0.88, "observed_visual", ["helical_spring_geometry"]),
                inertia_mass=_mk_axis(0.48, 0.72, "inferred_from_object_class", ["steel_wire_mass"]),
                conductivity=_mk_axis(0.92, 0.90, "observed_visual", ["bare_metallic_coil"]),
                thermal_responsiveness=_mk_axis(0.56, 0.70, "inferred_from_object_class", ["conductive_alloy"]),
                optical_reflectivity=_mk_axis(0.70, 0.82, "observed_visual", ["metallic_highlight_bands"]),
                acoustic_resonance=_mk_axis(0.35, 0.55, "inferred_from_object_class", ["open_coil_twang"]),
            )
            rarity_assessment = RarityAssessment(
                real_world_scarcity=44,
                craftsmanship_complexity=52,
                material_preciousness=46,
                specimen_uniqueness=46,
                suggested_tier="uncommon",
                rationale="Tempered coiled steel induction spring with engineered mechanical tension.",
            )
        # 4. Soft fabric cushion / plushie: low edge sharpness, matte low specular, pastel or organic hues
        elif spec < 0.04 and edge < 0.15 and (L >= 52.0 or (a > 12.0 and b < 18.0)):
            category = "woven fabric cushion plush"
            mat_dist = MaterialFamilyDist(
                ceramic_mineral=0.02,
                metal_alloy=0.01,
                glass_crystalline=0.01,
                polymer_plastic=0.06,
                elastomer_rubber=0.08,
                organic_fibrous=0.78,
                composite_hybrid=0.04,
            )
            topologies = [
                TopologyObservation(tag="soft_cushioned", confidence=0.90),
                TopologyObservation(tag="porous_mesh", confidence=0.68),
            ]
            translucency = "opaque"
            patinas = ["knitted_pile"]
            pattern = "woven"
            axes = PhysicalAxes(
                rigidity=_mk_axis(0.12, 0.88, "observed_visual", ["soft_rounded_matte_contour"]),
                elasticity=_mk_axis(0.78, 0.84, "observed_visual", ["compressible_plush_volume"]),
                inertia_mass=_mk_axis(0.24, 0.74, "inferred_from_object_class", ["lightweight_fiber_fill"]),
                conductivity=_mk_axis(0.05, 0.86, "inferred_from_object_class", ["insulating_textile"]),
                thermal_responsiveness=_mk_axis(0.22, 0.72, "inferred_from_object_class", ["thermal_insulator"]),
                optical_reflectivity=_mk_axis(0.10, 0.88, "observed_visual", ["matte_diffuse_pile"]),
                acoustic_resonance=_mk_axis(0.08, 0.85, "observed_visual", ["sound_absorbing_fabric"]),
            )
            rarity_assessment = RarityAssessment(
                real_world_scarcity=18,
                craftsmanship_complexity=24,
                material_preciousness=22,
                specimen_uniqueness=20,
                suggested_tier="common",
                rationale="Everyday woven cushion bolster with cozy rapid-growth utility.",
            )
        # 5. Dense monolithic stone / masonry block: dark neutral low chroma + high solidity
        elif chroma < 16.0 and L < 52.0:
            category = "carved granite curb block"
            mat_dist = MaterialFamilyDist(
                ceramic_mineral=0.84,
                metal_alloy=0.03,
                glass_crystalline=0.02,
                polymer_plastic=0.02,
                elastomer_rubber=0.01,
                organic_fibrous=0.02,
                composite_hybrid=0.06,
            )
            topologies = [
                TopologyObservation(tag="monolithic_block", confidence=0.90),
            ]
            translucency = "opaque"
            patinas = ["weathered_moss", "surface_scratches"]
            pattern = "speckled"
            axes = PhysicalAxes(
                rigidity=_mk_axis(0.95, 0.90, "observed_visual", ["dense_mineral_block"]),
                elasticity=_mk_axis(0.05, 0.88, "inferred_from_object_class", ["inelastic_stone"]),
                inertia_mass=_mk_axis(0.94, 0.86, "inferred_from_object_class", ["high_density_granite"]),
                conductivity=_mk_axis(0.14, 0.78, "inferred_from_object_class", ["silicate_mineral"]),
                thermal_responsiveness=_mk_axis(0.38, 0.70, "inferred_from_object_class", ["high_thermal_inertia"]),
                optical_reflectivity=_mk_axis(0.18, 0.84, "observed_visual", ["matte_stone_grain"]),
                acoustic_resonance=_mk_axis(0.22, 0.76, "observed_visual", ["solid_damped_stone"]),
            )
            rarity_assessment = RarityAssessment(
                real_world_scarcity=20,
                craftsmanship_complexity=22,
                material_preciousness=28,
                specimen_uniqueness=24,
                suggested_tier="common",
                rationale="Utilitarian granite street block with sturdy everyday mineral mass.",
            )
        # 6. Ceramic stoneware vessel / mug (warm glazed ceramic default)
        else:
            category = "glazed stoneware ceramic mug"
            mat_dist = MaterialFamilyDist(
                ceramic_mineral=0.82,
                metal_alloy=0.03,
                glass_crystalline=0.06,
                polymer_plastic=0.04,
                elastomer_rubber=0.01,
                organic_fibrous=0.01,
                composite_hybrid=0.03,
            )
            topologies = [
                TopologyObservation(tag="hollow_vessel", confidence=0.90),
                TopologyObservation(tag="looped_handle", confidence=0.78),
            ]
            translucency = "opaque"
            patinas = ["kiln_speckle", "rim_chip"]
            pattern = "speckled"
            axes = PhysicalAxes(
                rigidity=_mk_axis(0.84, 0.88, "observed_visual", ["vitrified_ceramic_body"]),
                elasticity=_mk_axis(0.10, 0.82, "inferred_from_object_class", ["brittle_stoneware"]),
                inertia_mass=_mk_axis(0.62, 0.74, "inferred_from_object_class", ["thick_walled_vessel"]),
                conductivity=_mk_axis(0.09, 0.84, "inferred_from_object_class", ["ceramic_insulator"]),
                thermal_responsiveness=_mk_axis(0.74, 0.78, "inferred_from_object_class", ["kiln_fired_thermal_holder"]),
                optical_reflectivity=_mk_axis(0.46, 0.82, "observed_visual", ["semi_gloss_glaze"]),
                acoustic_resonance=_mk_axis(0.60, 0.80, "observed_visual", ["hollow_ceramic_cavity"]),
            )

            rarity_assessment = RarityAssessment(
                real_world_scarcity=16,
                craftsmanship_complexity=26,
                material_preciousness=24,
                specimen_uniqueness=22,
                suggested_tier="common",
                rationale="Everyday glazed stoneware coffee mug with fast 0.75x evolution curve.",
            )

        scale_cm = float(scale_cm_hint) if scale_cm_hint is not None else round(max(6.0, min(60.0, 12.0 * (0.7 + 0.6 * aspect))), 1)
        scale_basis = "depth_sensor_fused" if sensor_depth_available and scale_cm_hint is not None else "monocular_prior"
        scale_conf = 0.90 if scale_basis == "depth_sensor_fused" else 0.48

        roughness_proxy = round(max(0.08, min(0.95, 0.85 - 1.8 * spec - 0.3 * std)), 4)
        specular_proxy = round(max(0.05, min(0.95, 0.20 + 2.2 * spec + 0.35 * std)), 4)

        ir = PhysicalIR(
            schema_version="scanmon.ir.v1",
            scan_id=scan_id,
            pipeline_versions=PipelineVersions(
                vision_extractor=self.model_id,
                prompt_version="offline_fixture_v1",
                calibrator="pillow_deterministic_v1",
            ),
            integrity_attestation=IntegrityAttestation(
                on_device_privacy_passed=True,
                safety_verdict="safe",
                ip_risk_level="none",
                screen_recapture_risk=0.05,
                sensor_depth_available=sensor_depth_available,
                pdq_hash_hex=precheck.pdq_hash_hex,
                origin_h3_cell=origin_h3_cell,
            ),
            observed=ObservedCues(
                object_category_generic=category,
                silhouette=SilhouetteCues(
                    aspect_ratio=precheck.aspect_ratio,
                    solidity=precheck.solidity,
                    symmetry_score=precheck.symmetry_score,
                ),
                structural_topology=topologies,
                surface_appearance=SurfaceAppearance(
                    specular_proxy=specular_proxy,
                    micro_roughness_proxy=roughness_proxy,
                    translucency_class=translucency,
                    patina_wear_cues=patinas,
                ),
                palette_cielab=precheck.palette_cielab,
                procedural_motif=ProceduralMotif(
                    pattern_kind=pattern,
                    stripe_freq=round(min(1.0, edge * 1.4), 4),
                    speckle_density=round(min(1.0, std * 2.2), 4),
                    weave_scale=round(min(1.0, 0.55 if pattern == "woven" else 0.15), 4),
                    wear_intensity=round(min(1.0, 0.18 + std * 0.7), 4),
                ),
                scale_cues=ScaleCues(
                    estimated_longest_axis_cm=max(1.0, min(500.0, scale_cm)),
                    scale_confidence=scale_conf,
                    reference_basis=scale_basis,  # type: ignore[arg-type]
                ),
            ),
            inferred=InferredProperties(
                material_family_dist=mat_dist,
                physical_axes=axes,
                rarity_assessment=rarity_assessment,
            ),
            unknown_flags=["OFFLINE_FIXTURE_INFERENCE"],
        )

        # Load test switch: wait as long as a real model call would (zero unless switched on).
        took_slow_path = self._delay.takes_slow_path(precheck.pdq_hash_hex)
        wait_ms = self._delay.delay_ms_for(precheck.pdq_hash_hex)
        if wait_ms > 0:
            await self._sleep_fn(wait_ms / 1000.0)

        latency_ms = int(round((time.perf_counter() - t0) * 1000))
        meta = ProviderMeta(
            provider_name=self.provider_name,
            model_id=self.model_id,
            is_mock=True,
            input_tokens=0,
            output_tokens=0,
            cache_read_tokens=0,
            cache_creation_tokens=0,
            cost_micro_usd=0,
            latency_ms=latency_ms,
            request_id=f"fixture_slow_{scan_id}" if took_slow_path else f"fixture_{scan_id}",
        )
        return VisionToIRResult(ir=ir, meta=meta)
