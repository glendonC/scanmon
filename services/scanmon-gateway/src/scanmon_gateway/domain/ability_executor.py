"""Tier A Integer-Deterministic Ability DAG Executor (scanmon.ability.v1).

Pure integer 60 Hz tick state machine & milli-unit DAG evaluator with zero float
combat math. Designed for 100% bit-for-bit parity with Godot's
`client/godot-app/sim_core/ability_dag_executor.gd`.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from typing import Any, Literal

# ---------------------------------------------------------------------------
# Canonical Integer Constants & Closed Typed-Enum Context Flags
# ---------------------------------------------------------------------------

ABILITY_SLOTS: tuple[str, ...] = ("basic", "core_1", "core_2", "signature")

CastPhase = Literal["IDLE", "WINDUP", "ACTIVE", "RECOVERY"]

# Closed typed-enum trigger_condition context bitmask flags (zero string DSL)
FLAG_TARGET_BRITTLE: int = 1 << 0        # 1
FLAG_TARGET_CONDUCTIVE: int = 1 << 1     # 2
FLAG_TARGET_WET: int = 1 << 2            # 4
FLAG_TARGET_HEATED: int = 1 << 3         # 8
FLAG_TARGET_PRIMED: int = 1 << 4         # 16
FLAG_SURFACE_WET: int = 1 << 5           # 32
FLAG_SURFACE_METALLIC: int = 1 << 6      # 64
FLAG_THERMAL_SHOCK_DELTA: int = 1 << 7   # 128

CONTEXT_FLAG_BITS: dict[str, int] = {
    "TARGET_BRITTLE": FLAG_TARGET_BRITTLE,
    "TARGET_CONDUCTIVE": FLAG_TARGET_CONDUCTIVE,
    "TARGET_WET": FLAG_TARGET_WET,
    "TARGET_HEATED": FLAG_TARGET_HEATED,
    "TARGET_PRIMED": FLAG_TARGET_PRIMED,
    "SURFACE_WET": FLAG_SURFACE_WET,
    "SURFACE_METALLIC": FLAG_SURFACE_METALLIC,
    "THERMAL_SHOCK_DELTA": FLAG_THERMAL_SHOCK_DELTA,
}

# Pure integer per-mille weights by AbilityPrimitive (zero channel bias => exact sidegrade parity)
PRIMITIVE_COHERENCE_WEIGHT: dict[str, int] = {
    "Impulse": 3500,
    "Projectile": 3400,
    "FieldZone": 3200,
    "SurfaceAlter": 1800,
    "DashMod": 1200,
    "Redirect": 2400,
    "Absorb": 1000,
    "Transfer": 2200,
    "ObjectManipulate": 2600,
    "StateShift": 1500,
    "Barrier": 800,
    "TriggerReaction": 2800,
}

PRIMITIVE_POISE_WEIGHT: dict[str, int] = {
    "Impulse": 5000,
    "Projectile": 4200,
    "FieldZone": 4500,
    "SurfaceAlter": 2400,
    "DashMod": 2000,
    "Redirect": 4000,
    "Absorb": 1500,
    "Transfer": 3000,
    "ObjectManipulate": 4400,
    "StateShift": 2000,
    "Barrier": 1800,
    "TriggerReaction": 4800,
}

HARD_CC_POISE_BONUS_MILLI: int = 8000


def _as_dict(obj: Any) -> dict[str, Any]:
    if hasattr(obj, "model_dump"):
        return obj.model_dump()
    if isinstance(obj, dict):
        return obj
    raise TypeError(f"Expected AbilityDAG or dict, got {type(obj)!r}")


def make_context_flags(
    *,
    target_brittle: bool = False,
    target_conductive: bool = False,
    target_wet: bool = False,
    target_heated: bool = False,
    target_primed: bool = False,
    surface_wet: bool = False,
    surface_metallic: bool = False,
    thermal_shock_delta: bool = False,
) -> int:
    """Build an integer context bitmask from explicit boolean target/surface flags."""
    mask = 0
    if target_brittle:
        mask |= FLAG_TARGET_BRITTLE
    if target_conductive:
        mask |= FLAG_TARGET_CONDUCTIVE
    if target_wet:
        mask |= FLAG_TARGET_WET
    if target_heated:
        mask |= FLAG_TARGET_HEATED
    if target_primed:
        mask |= FLAG_TARGET_PRIMED
    if surface_wet:
        mask |= FLAG_SURFACE_WET
    if surface_metallic:
        mask |= FLAG_SURFACE_METALLIC
    if thermal_shock_delta:
        mask |= FLAG_THERMAL_SHOCK_DELTA
    return mask


def evaluate_trigger_condition(trigger_condition: str | None, context_flags: int) -> bool:
    """Closed typed-enum predicate check against integer target/surface flags."""
    if trigger_condition is None or trigger_condition == "" or trigger_condition == "ALWAYS":
        return True
    if trigger_condition == "TARGET_BRITTLE":
        return (context_flags & FLAG_TARGET_BRITTLE) != 0
    if trigger_condition == "TARGET_CONDUCTIVE":
        return (context_flags & FLAG_TARGET_CONDUCTIVE) != 0
    if trigger_condition == "TARGET_WET":
        return (context_flags & FLAG_TARGET_WET) != 0
    if trigger_condition == "TARGET_HEATED":
        return (context_flags & FLAG_TARGET_HEATED) != 0
    if trigger_condition == "TARGET_PRIMED":
        return (context_flags & FLAG_TARGET_PRIMED) != 0
    if trigger_condition == "SURFACE_WET":
        return (context_flags & FLAG_SURFACE_WET) != 0
    if trigger_condition == "SURFACE_METALLIC":
        return (context_flags & FLAG_SURFACE_METALLIC) != 0
    if trigger_condition == "THERMAL_SHOCK_DELTA":
        if (context_flags & FLAG_THERMAL_SHOCK_DELTA) != 0:
            return True
        return (
            (context_flags & FLAG_TARGET_HEATED) != 0
            and (context_flags & (FLAG_TARGET_WET | FLAG_SURFACE_WET)) != 0
        )
    return False


@dataclass(frozen=True, slots=True)
class EmittedStimulus:
    """Physical channel stimulus emitted by a fired DAG node."""

    node_id: str
    primitive: str
    channel: str
    magnitude_milli: int
    surface_tag: str | None = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "channel": self.channel,
            "magnitude_milli": self.magnitude_milli,
            "surface_tag": self.surface_tag,
            "primitive": self.primitive,
            "node_id": self.node_id,
        }


@dataclass(frozen=True, slots=True)
class AbilityExecutionResult:
    """Complete deterministic integer output of evaluating an Ability DAG."""

    ability_id: str
    slot: str
    display_name: str
    targeting_mode: str
    range_mm: int
    radius_mm: int
    arc_deg: int
    stamina_cost: int
    bypass_channels: list[str]
    context_flags: int
    coherence_damage_milli: int
    poise_damage_milli: int
    knockback_mm: int
    dash_displacement_mm: int
    emitted_stimuli: list[EmittedStimulus] = field(default_factory=list)
    applied_surface_tags: list[str] = field(default_factory=list)
    fired_node_ids: list[str] = field(default_factory=list)
    total_windup_ticks: int = 10
    total_active_ticks: int = 6
    total_recovery_ticks: int = 12
    cooldown_ticks: int = 45
    applies_hard_cc: bool = False
    hard_cc_duration_ticks: int = 0
    primary_channel: str = "Kinetic"
    max_magnitude_milli: int = 0

    def to_dict(self) -> dict[str, Any]:
        return {
            "ability_id": self.ability_id,
            "slot": self.slot,
            "display_name": self.display_name,
            "targeting_mode": self.targeting_mode,
            "range_mm": self.range_mm,
            "radius_mm": self.radius_mm,
            "arc_deg": self.arc_deg,
            "stamina_cost": self.stamina_cost,
            "bypass_channels": list(self.bypass_channels),
            "context_flags": self.context_flags,
            "coherence_damage_milli": self.coherence_damage_milli,
            "poise_damage_milli": self.poise_damage_milli,
            "knockback_mm": self.knockback_mm,
            "dash_displacement_mm": self.dash_displacement_mm,
            "emitted_stimuli": [s.to_dict() for s in self.emitted_stimuli],
            "applied_surface_tags": list(self.applied_surface_tags),
            "fired_node_ids": list(self.fired_node_ids),
            "total_windup_ticks": self.total_windup_ticks,
            "total_active_ticks": self.total_active_ticks,
            "total_recovery_ticks": self.total_recovery_ticks,
            "cooldown_ticks": self.cooldown_ticks,
            "applies_hard_cc": self.applies_hard_cc,
            "hard_cc_duration_ticks": self.hard_cc_duration_ticks,
            "primary_channel": self.primary_channel,
            "max_magnitude_milli": self.max_magnitude_milli,
        }


def evaluate_ability_dag(
    ability: Any,
    context_flags: int = 0,
) -> AbilityExecutionResult:
    """Evaluate an `ability_dag.v1` JSON dict or Pydantic model in topological parent->child order.

    Pure integer & milli-unit arithmetic; zero floats.
    """
    ab = _as_dict(ability)
    envelope = ab.get("envelope", {})
    targeting = envelope.get("targeting", {})
    timing = envelope.get("timing_ticks", {})
    dag = ab.get("dag", {})

    ability_id = str(ab.get("ability_id", ""))
    slot = str(ab.get("slot", "basic"))
    display_name = str(ab.get("display_name", "Ability"))
    channel_tags = [str(c) for c in ab.get("channel_tags", ["Kinetic"])]
    targeting_mode = str(targeting.get("mode", "melee_arc"))
    range_mm = int(targeting.get("range_mm", 2500))
    radius_mm = int(targeting.get("radius_mm", 1200))
    arc_deg = int(targeting.get("arc_deg", 120))
    stamina_cost = int(envelope.get("stamina_cost", 0))
    bypass_channels = [str(c) for c in envelope.get("bypass_channels", [])]

    total_windup_ticks = int(timing.get("windup", 10))
    total_active_ticks = int(timing.get("active", 6))
    total_recovery_ticks = int(timing.get("recovery", 12))
    cooldown_ticks = int(timing.get("cooldown", 45))

    raw_nodes: list[dict[str, Any]] = list(dag.get("nodes", []))
    node_by_id: dict[str, dict[str, Any]] = {}
    children_by_parent: dict[str, list[str]] = {}

    for node in raw_nodes:
        nid = str(node.get("id", ""))
        if not nid:
            continue
        node_by_id[nid] = node
        children_by_parent.setdefault(nid, [])

    for node in raw_nodes:
        nid = str(node.get("id", ""))
        parent_id = node.get("parent_id", None)
        if parent_id is not None:
            pid = str(parent_id)
            if pid in children_by_parent and nid not in children_by_parent[pid]:
                children_by_parent[pid].append(nid)

    for pid in children_by_parent:
        children_by_parent[pid].sort()

    queue: deque[str] = deque()
    queued_roots: set[str] = set()
    for rid_raw in dag.get("root_nodes", []):
        rid = str(rid_raw)
        if rid in node_by_id and rid not in queued_roots:
            queue.append(rid)
            queued_roots.add(rid)

    visited: set[str] = set()
    fired_set: set[str] = set()
    fired_node_ids: list[str] = []
    emitted_stimuli: list[EmittedStimulus] = []
    applied_surface_tags: list[str] = []

    coherence_damage_milli = 0
    poise_damage_milli = 0
    knockback_mm = 0
    dash_displacement_mm = 0
    applies_hard_cc = False
    hard_cc_duration_ticks = 0
    max_magnitude_milli = 0

    while queue:
        nid = queue.popleft()
        if nid in visited:
            continue
        visited.add(nid)

        node = node_by_id[nid]
        parent_id = node.get("parent_id", None)
        if parent_id is not None and str(parent_id) not in fired_set:
            continue

        trig = node.get("trigger_condition", None)
        if not evaluate_trigger_condition(str(trig) if trig is not None else None, context_flags):
            continue

        fired_set.add(nid)
        fired_node_ids.append(nid)

        primitive = str(node.get("primitive", "Impulse"))
        channel = str(node.get("channel", "Kinetic"))
        mag = max(0, int(node.get("magnitude_milli", 0)))
        disp = max(0, int(node.get("displacement_mm", 0)))
        dur = max(0, int(node.get("duration_ticks", 0)))
        node_hard_cc = bool(node.get("applies_hard_cc", False))
        raw_stag = node.get("surface_tag", None)
        surface_tag = str(raw_stag) if raw_stag is not None and str(raw_stag) != "" else None

        coh_w = PRIMITIVE_COHERENCE_WEIGHT.get(primitive, 2000)
        poise_w = PRIMITIVE_POISE_WEIGHT.get(primitive, 3000)

        coherence_damage_milli += (mag * coh_w) // 1000
        poise_damage_milli += (mag * poise_w) // 1000

        if node_hard_cc:
            applies_hard_cc = True
            poise_damage_milli += HARD_CC_POISE_BONUS_MILLI
            if dur > hard_cc_duration_ticks:
                hard_cc_duration_ticks = dur

        if primitive == "DashMod":
            dash_displacement_mm += disp
        else:
            knockback_mm += disp

        if mag > max_magnitude_milli:
            max_magnitude_milli = mag

        if surface_tag is not None and surface_tag not in applied_surface_tags:
            applied_surface_tags.append(surface_tag)

        emitted_stimuli.append(
            EmittedStimulus(
                node_id=nid,
                primitive=primitive,
                channel=channel,
                magnitude_milli=mag,
                surface_tag=surface_tag,
            )
        )

        for cid in children_by_parent.get(nid, []):
            if cid not in visited:
                queue.append(cid)

    primary_channel = (
        emitted_stimuli[0].channel
        if emitted_stimuli
        else (channel_tags[0] if channel_tags else "Kinetic")
    )

    return AbilityExecutionResult(
        ability_id=ability_id,
        slot=slot,
        display_name=display_name,
        targeting_mode=targeting_mode,
        range_mm=range_mm,
        radius_mm=radius_mm,
        arc_deg=arc_deg,
        stamina_cost=stamina_cost,
        bypass_channels=bypass_channels,
        context_flags=context_flags,
        coherence_damage_milli=coherence_damage_milli,
        poise_damage_milli=poise_damage_milli,
        knockback_mm=knockback_mm,
        dash_displacement_mm=dash_displacement_mm,
        emitted_stimuli=emitted_stimuli,
        applied_surface_tags=applied_surface_tags,
        fired_node_ids=fired_node_ids,
        total_windup_ticks=total_windup_ticks,
        total_active_ticks=total_active_ticks,
        total_recovery_ticks=total_recovery_ticks,
        cooldown_ticks=cooldown_ticks,
        applies_hard_cc=applies_hard_cc,
        hard_cc_duration_ticks=hard_cc_duration_ticks,
        primary_channel=primary_channel,
        max_magnitude_milli=max_magnitude_milli,
    )


class AbilityDAGExecutor:
    """Stateful Tier A 60 Hz Integer Ability Cast State Machine & Cooldown Tracker.

    Tracks per-slot integer cooldown ticks (`basic`, `core_1`, `core_2`, `signature`)
    and cast phases (`IDLE` -> `WINDUP` -> `ACTIVE` -> `RECOVERY` -> `IDLE`).
    """

    def __init__(self) -> None:
        self.equipped_abilities: dict[str, dict[str, Any]] = {}
        self.cooldown_remaining_ticks: dict[str, int] = {s: 0 for s in ABILITY_SLOTS}
        self.cooldown_max_ticks: dict[str, int] = {s: 45 for s in ABILITY_SLOTS}
        self.cast_state: CastPhase = "IDLE"
        self.active_slot: str = ""
        self.active_ability_id: str = ""
        self.phase_ticks_remaining: int = 0
        self.pending_windup_ticks: int = 0
        self.pending_active_ticks: int = 0
        self.pending_recovery_ticks: int = 0
        self.pending_context_flags: int = 0
        self.active_has_fired: bool = False
        self.current_tick: int = 0
        self.last_execution: AbilityExecutionResult | None = None

    def load_from_blueprint(self, blueprint: Any) -> int:
        """Equip all abilities from a CreatureBlueprint (dict or Pydantic model) and reset state."""
        bp = _as_dict(blueprint)
        self.equipped_abilities.clear()
        self.reset_state()
        loaded = 0
        for ab in bp.get("abilities", []):
            ab_d = _as_dict(ab)
            slot = str(ab_d.get("slot", ""))
            if slot in ABILITY_SLOTS:
                self.equipped_abilities[slot] = ab_d
                timing = ab_d.get("envelope", {}).get("timing_ticks", {})
                self.cooldown_max_ticks[slot] = max(1, int(timing.get("cooldown", 45)))
                loaded += 1
        return loaded

    def reset_state(self) -> None:
        """Reset cast state machine and all slot cooldowns to IDLE / 0."""
        for s in ABILITY_SLOTS:
            self.cooldown_remaining_ticks[s] = 0
        self.cast_state = "IDLE"
        self.active_slot = ""
        self.active_ability_id = ""
        self.phase_ticks_remaining = 0
        self.pending_windup_ticks = 0
        self.pending_active_ticks = 0
        self.pending_recovery_ticks = 0
        self.pending_context_flags = 0
        self.active_has_fired = False
        self.last_execution = None

    def equip_ability(self, slot: str, ability: Any) -> bool:
        """Equip an ability dict/model into a specific slot (rejects unapproved audits)."""
        if slot not in ABILITY_SLOTS:
            return False
        ab_d = _as_dict(ability)
        ab_slot = str(ab_d.get("slot", slot))
        if ab_slot != slot:
            return False
        audit = ab_d.get("budget_audit", {})
        if isinstance(audit, dict) and str(audit.get("status", "APPROVED")) == "REJECTED":
            return False
        timing = ab_d.get("envelope", {}).get("timing_ticks", {})
        new_cd = max(1, int(timing.get("cooldown", 45)))
        self.equipped_abilities[slot] = ab_d
        self.cooldown_max_ticks[slot] = new_cd
        self.cooldown_remaining_ticks[slot] = min(self.cooldown_remaining_ticks[slot], new_cd)
        return True

    def swap_core_2_ability(self, new_ability: Any) -> bool:
        """Swap horizontal sidegrade into the `core_2` slot while preserving cooldown safety."""
        return self.equip_ability("core_2", new_ability)

    def get_ability(self, slot: str) -> dict[str, Any] | None:
        return self.equipped_abilities.get(slot)

    def get_cooldown_remaining_ticks(self, slot: str) -> int:
        return self.cooldown_remaining_ticks.get(slot, 0)

    def get_cooldown_max_ticks(self, slot: str) -> int:
        return self.cooldown_max_ticks.get(slot, 45)

    def is_slot_ready(self, slot: str) -> bool:
        return (
            slot in self.equipped_abilities
            and self.cooldown_remaining_ticks.get(slot, 0) == 0
        )

    def can_cast(self, slot: str) -> bool:
        return self.cast_state == "IDLE" and self.is_slot_ready(slot)

    def start_cast(self, slot: str, context_flags: int = 0) -> dict[str, Any]:
        """Begin casting the equipped ability in `slot`, entering `WINDUP` phase."""
        if slot not in self.equipped_abilities:
            return {"accepted": False, "reason": "MISSING_SLOT", "slot": slot}
        if self.cast_state != "IDLE":
            return {
                "accepted": False,
                "reason": "BUSY",
                "slot": slot,
                "cast_state": self.cast_state,
                "active_slot": self.active_slot,
            }
        if self.cooldown_remaining_ticks[slot] > 0:
            return {
                "accepted": False,
                "reason": "COOLDOWN",
                "slot": slot,
                "cooldown_remaining_ticks": self.cooldown_remaining_ticks[slot],
            }

        ab = self.equipped_abilities[slot]
        timing = ab.get("envelope", {}).get("timing_ticks", {})
        windup = max(1, int(timing.get("windup", 10)))
        active = max(1, int(timing.get("active", 6)))
        recovery = max(1, int(timing.get("recovery", 12)))
        cooldown = max(1, int(timing.get("cooldown", 45)))

        self.cooldown_remaining_ticks[slot] = cooldown
        self.cooldown_max_ticks[slot] = cooldown
        self.cast_state = "WINDUP"
        self.active_slot = slot
        self.active_ability_id = str(ab.get("ability_id", ""))
        self.phase_ticks_remaining = windup
        self.pending_windup_ticks = windup
        self.pending_active_ticks = active
        self.pending_recovery_ticks = recovery
        self.pending_context_flags = context_flags
        self.active_has_fired = False

        return {
            "accepted": True,
            "reason": "OK",
            "slot": slot,
            "ability_id": self.active_ability_id,
            "display_name": str(ab.get("display_name", "Ability")),
            "cast_state": self.cast_state,
            "windup_ticks": windup,
            "active_ticks": active,
            "recovery_ticks": recovery,
            "cooldown_ticks": cooldown,
        }

    def step_ticks(
        self,
        delta_ticks: int = 1,
        live_context_flags: int = -1,
    ) -> list[AbilityExecutionResult]:
        """Advance cooldowns and cast state machine by `delta_ticks` 60 Hz integer ticks.

        If `live_context_flags >= 0`, it overrides `pending_context_flags` at the exact
        tick `WINDUP` transitions into `ACTIVE` so target/surface state is evaluated fresh.
        Returns all `AbilityExecutionResult` instances fired during the stepped ticks.
        """
        executions: list[AbilityExecutionResult] = []
        steps = max(0, int(delta_ticks))
        for _ in range(steps):
            self.current_tick += 1
            for s in ABILITY_SLOTS:
                rem = self.cooldown_remaining_ticks[s]
                if rem > 0:
                    self.cooldown_remaining_ticks[s] = rem - 1

            if self.cast_state == "IDLE":
                continue

            if self.phase_ticks_remaining > 0:
                self.phase_ticks_remaining -= 1

            if self.phase_ticks_remaining == 0:
                if self.cast_state == "WINDUP":
                    self.cast_state = "ACTIVE"
                    self.phase_ticks_remaining = self.pending_active_ticks
                    ab = self.equipped_abilities.get(self.active_slot)
                    if ab is not None and not self.active_has_fired:
                        flags = (
                            live_context_flags
                            if live_context_flags >= 0
                            else self.pending_context_flags
                        )
                        res = evaluate_ability_dag(ab, flags)
                        self.active_has_fired = True
                        self.last_execution = res
                        executions.append(res)
                elif self.cast_state == "ACTIVE":
                    self.cast_state = "RECOVERY"
                    self.phase_ticks_remaining = self.pending_recovery_ticks
                elif self.cast_state == "RECOVERY":
                    self.cast_state = "IDLE"
                    self.active_slot = ""
                    self.active_ability_id = ""
                    self.phase_ticks_remaining = 0
                    self.active_has_fired = False

        return executions

    def get_state_snapshot(self) -> dict[str, Any]:
        """Serializable integer state snapshot for parity verification."""
        return {
            "current_tick": self.current_tick,
            "cast_state": self.cast_state,
            "active_slot": self.active_slot,
            "active_ability_id": self.active_ability_id,
            "phase_ticks_remaining": self.phase_ticks_remaining,
            "cooldown_remaining_ticks": dict(self.cooldown_remaining_ticks),
        }
