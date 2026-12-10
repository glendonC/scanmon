"""Tier A Integer-Deterministic Ability DAG Executor tests & cross-language parity vectors."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import pytest

from scanmon_gateway.domain.ability_executor import (
    ABILITY_SLOTS,
    FLAG_SURFACE_METALLIC,
    FLAG_SURFACE_WET,
    FLAG_TARGET_BRITTLE,
    FLAG_TARGET_CONDUCTIVE,
    FLAG_TARGET_HEATED,
    FLAG_TARGET_PRIMED,
    FLAG_TARGET_WET,
    FLAG_THERMAL_SHOCK_DELTA,
    HARD_CC_POISE_BONUS_MILLI,
    AbilityDAGExecutor,
    evaluate_ability_dag,
    evaluate_trigger_condition,
    make_context_flags,
)
from scanmon_gateway.domain.compiler import CANONICAL_SPECIES, compile_creature_blueprint
from tests.conftest import make_species_ir


def _assert_no_floats(obj: object, path: str = "root") -> None:
    assert not isinstance(obj, float), f"Float found in Tier A output at {path}: {obj!r}"
    if isinstance(obj, dict):
        for k, v in obj.items():
            _assert_no_floats(v, f"{path}.{k}")
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            _assert_no_floats(v, f"{path}[{i}]")


def _build_golden_cross_language_vectors() -> list[dict]:
    """Deterministic golden vectors covering Kilnmug, Voltcoil, Lumenfacet, and Plushdamper."""
    kilnmug = CANONICAL_SPECIES["species_kilnmug"]
    voltcoil = CANONICAL_SPECIES["species_voltcoil"]
    lumenfacet = CANONICAL_SPECIES["species_lumenfacet"]
    plushdamper = CANONICAL_SPECIES["species_plushdamper"]
    chimebell = CANONICAL_SPECIES["species_chimebell"]

    return [
        # 1. Kilnmug Rim Bash (dry normal vs TARGET_BRITTLE)
        {
            "vector_id": "dag_kilnmug_basic_normal",
            "ability": kilnmug.abilities_primary[0].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1"],
            "expected_coh": 11900,
            "expected_poise": 17000,
            "expected_kb": 1800,
            "expected_dash": 0,
            "expected_channels": ["Kinetic"],
            "expected_tags": [],
        },
        {
            "vector_id": "dag_kilnmug_basic_brittle",
            "ability": kilnmug.abilities_primary[0].model_dump(),
            "context_flags": FLAG_TARGET_BRITTLE,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 16800,
            "expected_poise": 24000,
            "expected_kb": 1800,
            "expected_dash": 0,
            "expected_channels": ["Kinetic", "Thermal"],
            "expected_tags": [],
        },
        # 2. Kilnmug Scald Pour (dry vs SURFACE_WET)
        {
            "vector_id": "dag_kilnmug_core1_dry",
            "ability": kilnmug.abilities_primary[1].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1"],
            "expected_coh": 3240,
            "expected_poise": 4320,
            "expected_kb": 500,
            "expected_dash": 0,
            "expected_channels": ["Fluid"],
            "expected_tags": ["Wet"],
        },
        {
            "vector_id": "dag_kilnmug_core1_surface_wet",
            "ability": kilnmug.abilities_primary[1].model_dump(),
            "context_flags": FLAG_SURFACE_WET,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 13480,
            "expected_poise": 18720,
            "expected_kb": 500,
            "expected_dash": 0,
            "expected_channels": ["Fluid", "Thermal"],
            "expected_tags": ["Wet"],
        },
        # 3. Kilnmug Kiln Surge (normal vs THERMAL_SHOCK_DELTA explicit & derived from HEATED+WET)
        {
            "vector_id": "dag_kilnmug_sig_normal",
            "ability": kilnmug.abilities_primary[3].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1"],
            "expected_coh": 15360,
            "expected_poise": 21600,
            "expected_kb": 2000,
            "expected_dash": 0,
            "expected_channels": ["Thermal"],
            "expected_tags": ["Superheated"],
        },
        {
            "vector_id": "dag_kilnmug_sig_thermal_shock",
            "ability": kilnmug.abilities_primary[3].model_dump(),
            "context_flags": FLAG_THERMAL_SHOCK_DELTA,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 26560,
            "expected_poise": 37600,
            "expected_kb": 4600,
            "expected_dash": 0,
            "expected_channels": ["Thermal", "Fluid"],
            "expected_tags": ["Superheated"],
        },
        {
            "vector_id": "dag_kilnmug_sig_heated_and_wet",
            "ability": kilnmug.abilities_primary[3].model_dump(),
            "context_flags": FLAG_TARGET_HEATED | FLAG_TARGET_WET,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 26560,
            "expected_poise": 37600,
            "expected_kb": 4600,
            "expected_dash": 0,
            "expected_channels": ["Thermal", "Fluid"],
            "expected_tags": ["Superheated"],
        },
        # 4. Voltcoil Spark Snap (normal vs TARGET_WET), Arc Lance (SURFACE_WET), Galvanic Discharge (TARGET_CONDUCTIVE)
        {
            "vector_id": "dag_voltcoil_basic_normal",
            "ability": voltcoil.abilities_primary[0].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1"],
            "expected_coh": 11550,
            "expected_poise": 16500,
            "expected_kb": 1500,
            "expected_dash": 0,
            "expected_channels": ["Electric"],
            "expected_tags": [],
        },
        {
            "vector_id": "dag_voltcoil_basic_target_wet",
            "ability": voltcoil.abilities_primary[0].model_dump(),
            "context_flags": FLAG_TARGET_WET,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 17150,
            "expected_poise": 24500,
            "expected_kb": 2000,
            "expected_dash": 0,
            "expected_channels": ["Electric", "Electric"],
            "expected_tags": [],
        },
        {
            "vector_id": "dag_voltcoil_core1_surface_wet",
            "ability": voltcoil.abilities_primary[1].model_dump(),
            "context_flags": FLAG_SURFACE_WET,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 14780,
            "expected_poise": 18540,
            "expected_kb": 1200,
            "expected_dash": 0,
            "expected_channels": ["Electric", "Electric"],
            "expected_tags": ["Electrified"],
        },
        {
            "vector_id": "dag_voltcoil_sig_conductive",
            "ability": voltcoil.abilities_primary[3].model_dump(),
            "context_flags": FLAG_TARGET_CONDUCTIVE,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 27260,
            "expected_poise": 38600,
            "expected_kb": 4600,
            "expected_dash": 0,
            "expected_channels": ["Electric", "Electric"],
            "expected_tags": ["Electrified"],
        },
        # 5. Lumenfacet Glint Beam (TARGET_PRIMED) & Caustic Patch & Solar Lens
        {
            "vector_id": "dag_lumenfacet_basic_primed",
            "ability": lumenfacet.abilities_primary[0].model_dump(),
            "context_flags": FLAG_TARGET_PRIMED,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 16130,
            "expected_poise": 20940,
            "expected_kb": 800,
            "expected_dash": 0,
            "expected_channels": ["Optical", "Thermal"],
            "expected_tags": [],
        },
        {
            "vector_id": "dag_lumenfacet_core1_caustic",
            "ability": lumenfacet.abilities_primary[1].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 10280,
            "expected_poise": 14220,
            "expected_kb": 0,
            "expected_dash": 0,
            "expected_channels": ["Optical", "Thermal"],
            "expected_tags": ["Reflective"],
        },
        # 6. Plushdamper Felt Boop (SURFACE_WET), Cushion Pad (Kinetic+Acoustic), Muffle Bounce (Kinetic+Fluid)
        {
            "vector_id": "dag_plushdamper_basic_wet",
            "ability": plushdamper.abilities_primary[0].model_dump(),
            "context_flags": FLAG_SURFACE_WET,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 14000,
            "expected_poise": 20000,
            "expected_kb": 3200,
            "expected_dash": 0,
            "expected_channels": ["Kinetic", "Fluid"],
            "expected_tags": [],
        },
        {
            "vector_id": "dag_plushdamper_core1_cushion",
            "ability": plushdamper.abilities_primary[1].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 9000,
            "expected_poise": 12420,
            "expected_kb": 1200,
            "expected_dash": 0,
            "expected_channels": ["Kinetic", "Acoustic"],
            "expected_tags": ["LowFriction"],
        },
        {
            "vector_id": "dag_plushdamper_sig_muffle",
            "ability": plushdamper.abilities_primary[3].model_dump(),
            "context_flags": 0,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 15860,
            "expected_poise": 22080,
            "expected_kb": 5400,
            "expected_dash": 0,
            "expected_channels": ["Kinetic", "Fluid"],
            "expected_tags": ["Wet"],
        },
        # 7. Chimebell Cathedral Toll (Hard CC poise bonus + SURFACE_METALLIC check on core_1)
        {
            "vector_id": "dag_chimebell_core1_metallic",
            "ability": chimebell.abilities_primary[1].model_dump(),
            "context_flags": FLAG_SURFACE_METALLIC,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 16220,
            "expected_poise": 22950,
            "expected_kb": 1800,
            "expected_dash": 0,
            "expected_channels": ["Acoustic", "Electric"],
            "expected_tags": [],
        },
        {
            "vector_id": "dag_chimebell_sig_hard_cc",
            "ability": chimebell.abilities_primary[3].model_dump(),
            "context_flags": FLAG_TARGET_BRITTLE,
            "expected_fired": ["n1", "n2"],
            "expected_coh": 22540,
            "expected_poise": 31900 + HARD_CC_POISE_BONUS_MILLI,
            "expected_kb": 5600,
            "expected_dash": 0,
            "expected_channels": ["Acoustic", "Acoustic"],
            "expected_tags": [],
        },
    ]


def test_golden_ability_dag_vectors_exact_integer_outputs():
    """Verify exact deterministic integer outputs and zero float math across all golden vectors."""
    vectors = _build_golden_cross_language_vectors()
    for vec in vectors:
        res = evaluate_ability_dag(vec["ability"], vec["context_flags"])
        d = res.to_dict()
        _assert_no_floats(d, vec["vector_id"])

        assert res.fired_node_ids == vec["expected_fired"], vec["vector_id"]
        assert res.coherence_damage_milli == vec["expected_coh"], vec["vector_id"]
        assert res.poise_damage_milli == vec["expected_poise"], vec["vector_id"]
        assert res.knockback_mm == vec["expected_kb"], vec["vector_id"]
        assert res.dash_displacement_mm == vec["expected_dash"], vec["vector_id"]
        assert [s.channel for s in res.emitted_stimuli] == vec["expected_channels"], vec["vector_id"]
        assert res.applied_surface_tags == vec["expected_tags"], vec["vector_id"]

        for stim in d["emitted_stimuli"]:
            assert set(stim.keys()) == {"channel", "magnitude_milli", "surface_tag", "primitive", "node_id"}


def test_trigger_condition_closed_enum_evaluator():
    assert evaluate_trigger_condition(None, 0) is True
    assert evaluate_trigger_condition("ALWAYS", 0) is True
    assert evaluate_trigger_condition("UNKNOWN_DSL_EXPR", 0xFF) is False

    all_flags = make_context_flags(
        target_brittle=True,
        target_conductive=True,
        target_wet=True,
        target_heated=True,
        target_primed=True,
        surface_wet=True,
        surface_metallic=True,
        thermal_shock_delta=True,
    )
    assert all_flags == 255
    for cond in (
        "TARGET_BRITTLE",
        "TARGET_CONDUCTIVE",
        "TARGET_WET",
        "TARGET_HEATED",
        "TARGET_PRIMED",
        "SURFACE_WET",
        "SURFACE_METALLIC",
        "THERMAL_SHOCK_DELTA",
    ):
        assert evaluate_trigger_condition(cond, 0) is False
        assert evaluate_trigger_condition(cond, all_flags) is True

    # THERMAL_SHOCK_DELTA also fires when target is heated and wet/on wet surface
    assert evaluate_trigger_condition("THERMAL_SHOCK_DELTA", FLAG_TARGET_HEATED) is False
    assert evaluate_trigger_condition("THERMAL_SHOCK_DELTA", FLAG_TARGET_WET) is False
    assert evaluate_trigger_condition("THERMAL_SHOCK_DELTA", FLAG_TARGET_HEATED | FLAG_SURFACE_WET) is True


def test_cast_lifecycle_windup_active_recovery_and_cooldown_enforcement():
    """Verify exact 60 Hz IDLE -> WINDUP -> ACTIVE -> RECOVERY -> IDLE state machine & cooldown lock."""
    bp = compile_creature_blueprint(make_species_ir("kilnmug")).blueprint
    ex = AbilityDAGExecutor()
    assert ex.load_from_blueprint(bp) == 4
    for s in ABILITY_SLOTS:
        assert ex.is_slot_ready(s)
        assert ex.can_cast(s)

    # Start Rim Bash (windup=10, active=6, recovery=12, cooldown=45)
    start = ex.start_cast("basic", context_flags=FLAG_TARGET_BRITTLE)
    assert start["accepted"] is True
    assert ex.cast_state == "WINDUP"
    assert ex.phase_ticks_remaining == 10
    assert ex.get_cooldown_remaining_ticks("basic") == 45

    # Cannot cast another ability while BUSY in WINDUP
    busy = ex.start_cast("core_1")
    assert busy["accepted"] is False
    assert busy["reason"] == "BUSY"

    # Step 9 ticks -> still in WINDUP, 1 tick left, no DAG fired yet
    fired_early = ex.step_ticks(9)
    assert fired_early == []
    assert ex.cast_state == "WINDUP"
    assert ex.phase_ticks_remaining == 1
    assert ex.get_cooldown_remaining_ticks("basic") == 36

    # Tick 10 -> WINDUP -> ACTIVE, DAG executes deterministically!
    fired_on_10 = ex.step_ticks(1)
    assert len(fired_on_10) == 1
    res = fired_on_10[0]
    assert res.ability_id == "abl_kilnmug_rim_bash"
    assert res.fired_node_ids == ["n1", "n2"]
    assert res.coherence_damage_milli == 16800
    assert ex.cast_state == "ACTIVE"
    assert ex.phase_ticks_remaining == 6

    # Step 6 ticks -> ACTIVE -> RECOVERY (no duplicate execution!)
    fired_active = ex.step_ticks(6)
    assert fired_active == []
    assert ex.cast_state == "RECOVERY"
    assert ex.phase_ticks_remaining == 12

    # Step 12 ticks -> RECOVERY -> IDLE (total elapsed = 28 ticks, cooldown remaining = 17)
    fired_rec = ex.step_ticks(12)
    assert fired_rec == []
    assert ex.cast_state == "IDLE"
    assert ex.get_cooldown_remaining_ticks("basic") == 17

    # Basic is still on cooldown, cannot recast yet; core_1 IS ready!
    cd_reject = ex.start_cast("basic")
    assert cd_reject["accepted"] is False
    assert cd_reject["reason"] == "COOLDOWN"
    assert cd_reject["cooldown_remaining_ticks"] == 17
    assert ex.can_cast("core_1") is True

    # Step remaining 17 ticks -> basic cooldown reaches 0 and becomes castable again
    ex.step_ticks(17)
    assert ex.get_cooldown_remaining_ticks("basic") == 0
    assert ex.can_cast("basic") is True


def test_sidegrade_swap_parity_zero_power_creep():
    """Horizontal core_2 sidegrades must have exact integer damage/poise/dash parity while varying channel/bypass."""
    for species_id in ("species_kilnmug", "species_voltcoil", "species_lumenfacet", "species_plushdamper"):
        spec = CANONICAL_SPECIES[species_id]
        primary_c2 = spec.abilities_primary[2]
        sidegrade_c2 = spec.core_2_sidegrade

        res_primary = evaluate_ability_dag(primary_c2, context_flags=0)
        res_sidegrade = evaluate_ability_dag(sidegrade_c2, context_flags=0)

        assert res_primary.coherence_damage_milli == res_sidegrade.coherence_damage_milli, species_id
        assert res_primary.poise_damage_milli == res_sidegrade.poise_damage_milli, species_id
        assert res_primary.knockback_mm == res_sidegrade.knockback_mm, species_id
        assert res_primary.dash_displacement_mm == res_sidegrade.dash_displacement_mm, species_id
        assert res_primary.dash_displacement_mm >= 3600, species_id
        assert res_primary.cooldown_ticks == res_sidegrade.cooldown_ticks, species_id
        assert res_primary.ability_id != res_sidegrade.ability_id

    # Verify live executor swap_core_2_ability replaces ability cleanly & fires new channel
    kilnmug_spec = CANONICAL_SPECIES["species_kilnmug"]
    bp = compile_creature_blueprint(make_species_ir("kilnmug")).blueprint
    ex = AbilityDAGExecutor()
    ex.load_from_blueprint(bp)
    assert ex.swap_core_2_ability(kilnmug_spec.core_2_sidegrade) is True
    assert ex.get_ability("core_2")["ability_id"] == "abl_kilnmug_steam_hop"
    # Reject wrong slot swap
    assert ex.swap_core_2_ability(kilnmug_spec.abilities_primary[0]) is False

    ex.start_cast("core_2")
    fired = ex.step_ticks(12)
    assert len(fired) == 1
    assert fired[0].ability_id == "abl_kilnmug_steam_hop"
    assert [s.channel for s in fired[0].emitted_stimuli] == ["Kinetic", "Thermal"]
    assert fired[0].dash_displacement_mm == 3800


def test_python_godot_bit_exact_ability_dag_and_puddle_ttl_parity(tmp_path: Path):
    """If Godot headless binary is present, verify 100% bit-exact parity across ALL golden vectors + P1-6 puddle TTL."""
    godot_bin = shutil.which("godot") or (
        "/opt/homebrew/bin/godot" if Path("/opt/homebrew/bin/godot").is_file() else None
    )
    repo_root = Path(__file__).resolve().parents[3]
    godot_project = repo_root / "client" / "godot-app"
    if not godot_bin or not (godot_project / "project.godot").is_file():
        pytest.skip("Godot binary or client/godot-app not present in environment")

    vectors = _build_golden_cross_language_vectors()
    payload = [
        {
            "vector_id": v["vector_id"],
            "ability": v["ability"],
            "context_flags": v["context_flags"],
            "expected": evaluate_ability_dag(v["ability"], v["context_flags"]).to_dict(),
        }
        for v in vectors
    ]
    # Also include a stateful multi-tick sequence (Kilnmug cast + cooldown + sidegrade swap)
    kilnmug_bp = compile_creature_blueprint(make_species_ir("kilnmug")).blueprint.model_dump()
    kilnmug_sidegrade = CANONICAL_SPECIES["species_kilnmug"].core_2_sidegrade.model_dump()
    py_ex = AbilityDAGExecutor()
    py_ex.load_from_blueprint(kilnmug_bp)
    py_ex.start_cast("basic", FLAG_TARGET_BRITTLE)
    py_seq_1 = [r.to_dict() for r in py_ex.step_ticks(10)]
    py_snap_active = py_ex.get_state_snapshot()
    py_ex.step_ticks(18)  # 6 active + 12 recovery -> IDLE
    py_snap_idle = py_ex.get_state_snapshot()
    py_ex.swap_core_2_ability(kilnmug_sidegrade)
    py_ex.start_cast("core_2", 0)
    py_seq_2 = [r.to_dict() for r in py_ex.step_ticks(12)]
    py_snap_c2 = py_ex.get_state_snapshot()

    in_file = tmp_path / "parity_in.json"
    out_file = tmp_path / "parity_out.json"
    gd_script = tmp_path / "run_parity.gd"

    in_file.write_text(
        json.dumps(
            {
                "vectors": payload,
                "kilnmug_bp": kilnmug_bp,
                "kilnmug_sidegrade": kilnmug_sidegrade,
            }
        ),
        encoding="utf-8",
    )

    gd_script.write_text(
        f"""extends SceneTree
const ExecCls = preload("res://sim_core/ability_dag_executor.gd")
const RG = preload("res://sim_core/reaction_graph.gd")

var _ran := false
func _process(_delta: float) -> bool:
\tif _ran:
\t\treturn true
\t_ran = true
\tvar raw := FileAccess.get_file_as_string("{in_file.as_posix()}")
\tvar doc: Dictionary = JSON.parse_string(raw)
\tvar out_vecs: Array = []
\tfor v in doc["vectors"]:
\t\tvar res := ExecCls.evaluate_ability_dag(v["ability"], int(v["context_flags"]))
\t\tout_vecs.append({{"vector_id": v["vector_id"], "actual": res.to_dict()}})
\tvar ex := ExecCls.new()
\tex.load_from_blueprint(doc["kilnmug_bp"])
\tex.start_cast("basic", ExecCls.FLAG_TARGET_BRITTLE)
\tvar s1 := ex.step_ticks(10)
\tvar s1_d: Array = []
\tfor r in s1:
\t\ts1_d.append(r.to_dict())
\tvar snap_active := ex.get_state_snapshot()
\tex.step_ticks(18)
\tvar snap_idle := ex.get_state_snapshot()
\tex.swap_core_2_ability(doc["kilnmug_sidegrade"])
\tex.start_cast("core_2", 0)
\tvar s2 := ex.step_ticks(12)
\tvar s2_d: Array = []
\tfor r in s2:
\t\ts2_d.append(r.to_dict())
\tvar snap_c2 := ex.get_state_snapshot()
\tvar puddle_test := RG.verify_puddle_ttl_evaporation()
\tvar f := FileAccess.open("{out_file.as_posix()}", FileAccess.WRITE)
\tf.store_string(JSON.stringify({{
\t\t"vectors": out_vecs,
\t\t"seq_1": s1_d,
\t\t"snap_active": snap_active,
\t\t"snap_idle": snap_idle,
\t\t"seq_2": s2_d,
\t\t"snap_c2": snap_c2,
\t\t"puddle_test": puddle_test,
\t}}))
\tf.close()
\tquit(0)
\treturn true
""",
        encoding="utf-8",
    )

    proc = subprocess.run(
        [godot_bin, "--headless", "--path", str(godot_project), "--script", str(gd_script)],
        capture_output=True,
        text=True,
        timeout=20,
        check=False,
    )
    assert proc.returncode == 0, f"Godot parity failed: {proc.stdout}\n{proc.stderr}"
    gd_out = json.loads(out_file.read_text(encoding="utf-8"))

    # 1. Bit-exact parity on all 18 Ability DAG vectors
    for exp_item, act_item in zip(payload, gd_out["vectors"], strict=True):
        assert act_item["vector_id"] == exp_item["vector_id"]
        assert act_item["actual"] == exp_item["expected"], f"Mismatch on {exp_item['vector_id']}"

    # 2. Bit-exact parity on stateful 60 Hz cast machine + cooldown + sidegrade swap
    assert gd_out["seq_1"] == py_seq_1
    assert gd_out["snap_active"] == py_snap_active
    assert gd_out["snap_idle"] == py_snap_idle
    assert gd_out["seq_2"] == py_seq_2
    assert gd_out["snap_c2"] == py_snap_c2

    # 3. Godot P1-6 puddle TTL evaporation unit test passed
    assert gd_out["puddle_test"]["passed"] is True
    assert gd_out["puddle_test"]["puddle_after_600"]["material_mask"] == 0
    assert gd_out["puddle_test"]["puddle_after_600"]["state_ttl_ticks"] == 0
