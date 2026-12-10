"""Tier A Integer-Deterministic 6-Channel x 9-Material-Tag Reaction Engine.

All coordinates are integer millimeters (pos_mm, radius_mm), distances are integer mm^2,
magnitudes are integer milli-units, and timing uses 60 Hz integer ticks.
Designed for 1:1 bit-for-bit parity with Godot's `sim_core/reaction_graph.gd`.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from typing import Literal

from scanmon_gateway.domain.models import PhysicalChannel

# Canonical 9-Bit Semantic Material Tag Mask (matches schemas/world_chunk.v1.json)
MAT_FERROUS: int = 1
MAT_CONDUCTIVE_WET: int = 2
MAT_BRITTLE: int = 4
MAT_ELASTIC_TENSION: int = 8
MAT_RESONANT: int = 16
MAT_THERMAL_IGNITABLE: int = 32
MAT_MOVABLE_PROP: int = 64
MAT_CLIMBABLE_LAUNCH: int = 128
MAT_PRESSURIZED_WATER: int = 256

# Hard propagation invariants
MAX_CHAIN_HOPS: int = 3
MAX_PROP_EVALS_PER_TICK: int = 8
PROP_REENTRY_COOLDOWN_TICKS: int = 30  # 0.5 s @ 60 Hz

PropState = Literal["NORMAL", "CHARGED", "HEATED", "CRACKED", "SHATTERED"]

MATERIAL_TAG_BITS: dict[str, int] = {
    "MAT_FERROUS": MAT_FERROUS,
    "MAT_CONDUCTIVE_WET": MAT_CONDUCTIVE_WET,
    "MAT_BRITTLE": MAT_BRITTLE,
    "MAT_ELASTIC_TENSION": MAT_ELASTIC_TENSION,
    "MAT_RESONANT": MAT_RESONANT,
    "MAT_THERMAL_IGNITABLE": MAT_THERMAL_IGNITABLE,
    "MAT_MOVABLE_PROP": MAT_MOVABLE_PROP,
    "MAT_CLIMBABLE_LAUNCH": MAT_CLIMBABLE_LAUNCH,
    "MAT_PRESSURIZED_WATER": MAT_PRESSURIZED_WATER,
}


@dataclass(slots=True)
class PropNode:
    """Dynamic interactive environmental prop in integer millimeter space."""

    id: str
    pos_mm: tuple[int, int]
    radius_mm: int
    material_mask: int
    state: PropState = "NORMAL"
    last_reacted_tick: int = -1000
    state_ttl_ticks: int = 0

    def clone(self) -> "PropNode":
        return PropNode(
            id=self.id,
            pos_mm=(self.pos_mm[0], self.pos_mm[1]),
            radius_mm=self.radius_mm,
            material_mask=self.material_mask,
            state=self.state,
            last_reacted_tick=self.last_reacted_tick,
            state_ttl_ticks=self.state_ttl_ticks,
        )

    def to_dict(self) -> dict:
        return {
            "id": self.id,
            "pos_mm": [self.pos_mm[0], self.pos_mm[1]],
            "radius_mm": self.radius_mm,
            "material_mask": self.material_mask,
            "state": self.state,
            "last_reacted_tick": self.last_reacted_tick,
            "state_ttl_ticks": self.state_ttl_ticks,
        }


@dataclass(frozen=True, slots=True)
class ReactionStimulus:
    """Incoming physical channel stimulus targeting a prop at a specific hop depth."""

    target_prop_id: str
    channel: PhysicalChannel
    magnitude_milli: int
    hop: int = 0

    def to_dict(self) -> dict:
        return {
            "target_prop_id": self.target_prop_id,
            "channel": self.channel,
            "magnitude_milli": self.magnitude_milli,
            "hop": self.hop,
        }


@dataclass(frozen=True, slots=True)
class ReactionEvent:
    """Deterministic outcome record for one prop reaction evaluation."""

    tick: int
    hop: int
    prop_id: str
    channel: PhysicalChannel
    reaction_kind: str
    old_state: PropState
    new_state: PropState
    old_mask: int
    new_mask: int
    damage_bonus_milli: int = 0
    knockback_milli: int = 0
    spawned_prop_id: str | None = None

    def to_dict(self) -> dict:
        return {
            "tick": self.tick,
            "hop": self.hop,
            "prop_id": self.prop_id,
            "channel": self.channel,
            "reaction_kind": self.reaction_kind,
            "old_state": self.old_state,
            "new_state": self.new_state,
            "old_mask": self.old_mask,
            "new_mask": self.new_mask,
            "damage_bonus_milli": self.damage_bonus_milli,
            "knockback_milli": self.knockback_milli,
            "spawned_prop_id": self.spawned_prop_id,
        }


@dataclass(slots=True)
class ReactionTickResult:
    """Complete deterministic output of resolving one or more stimuli on a tick."""

    tick: int
    evaluations_used: int
    max_hop_reached: int
    events: list[ReactionEvent] = field(default_factory=list)
    spawned_props: list[PropNode] = field(default_factory=list)
    props_after: list[PropNode] = field(default_factory=list)
    skipped_cooldown_count: int = 0
    skipped_hop_cap_count: int = 0
    skipped_eval_cap_count: int = 0

    def to_dict(self) -> dict:
        return {
            "tick": self.tick,
            "evaluations_used": self.evaluations_used,
            "max_hop_reached": self.max_hop_reached,
            "events": [e.to_dict() for e in self.events],
            "spawned_props": [p.to_dict() for p in self.spawned_props],
            "props_after": [p.to_dict() for p in self.props_after],
            "skipped_cooldown_count": self.skipped_cooldown_count,
            "skipped_hop_cap_count": self.skipped_hop_cap_count,
            "skipped_eval_cap_count": self.skipped_eval_cap_count,
        }


def _dist_sq_mm(a: tuple[int, int], b: tuple[int, int]) -> int:
    dx = a[0] - b[0]
    dz = a[1] - b[1]
    return dx * dx + dz * dz


def _find_neighbors(
    source: PropNode,
    props_by_id: dict[str, PropNode],
    chain_radius_mm: int,
    required_any_mask: int,
    exclude_ids: set[str],
) -> list[PropNode]:
    """Deterministic neighbor lookup ordered strictly by (dist_sq_mm, prop.id)."""
    candidates: list[tuple[int, str, PropNode]] = []
    for pid, other in props_by_id.items():
        if pid in exclude_ids:
            continue
        if (other.material_mask & required_any_mask) == 0:
            continue
        # Edge-to-edge reach includes source + target radii
        effective_radius = chain_radius_mm + source.radius_mm + other.radius_mm
        d_sq = _dist_sq_mm(source.pos_mm, other.pos_mm)
        if d_sq <= effective_radius * effective_radius:
            candidates.append((d_sq, pid, other))

    candidates.sort(key=lambda item: (item[0], item[1]))
    return [item[2] for item in candidates]


def step_prop_ttls(props: list[PropNode], delta_ticks: int) -> list[PropNode]:
    """Advance state TTL timers by delta_ticks; auto-heal expired states and evaporate pure wet puddles."""
    out: list[PropNode] = []
    step = max(0, delta_ticks)
    for prop in props:
        p = prop.clone()
        if p.state_ttl_ticks > 0:
            p.state_ttl_ticks = max(0, p.state_ttl_ticks - step)
            if p.state_ttl_ticks == 0:
                if p.state != "NORMAL":
                    p.state = "NORMAL"
                if p.material_mask == MAT_CONDUCTIVE_WET:
                    p.material_mask = 0
        out.append(p)
    return out


def resolve_reaction_tick(
    props: list[PropNode],
    stimuli: list[ReactionStimulus],
    current_tick: int,
) -> ReactionTickResult:
    """Resolve physical channel stimuli deterministically across props in a single 60 Hz tick.

    Enforces:
      - Hard max 3 chain hops (hop 0..3; hop > 3 dropped)
      - Hard max 8 prop evaluations per tick
      - 30-tick (0.5 s @ 60 Hz) per-prop re-entry cooldown
      - Pure integer millimeter & milli-unit arithmetic
    """
    props_by_id: dict[str, PropNode] = {p.id: p.clone() for p in props}
    queue: deque[ReactionStimulus] = deque(stimuli)

    events: list[ReactionEvent] = []
    spawned_props: list[PropNode] = []
    evaluations_used = 0
    max_hop_reached = 0
    skipped_cooldown = 0
    skipped_hop_cap = 0
    skipped_eval_cap = 0

    while queue:
        stim = queue.popleft()

        if stim.hop > MAX_CHAIN_HOPS:
            skipped_hop_cap += 1
            continue

        prop = props_by_id.get(stim.target_prop_id)
        if prop is None:
            continue

        # 0.5 s (30 ticks) per-prop re-entry cooldown check
        if (
            prop.last_reacted_tick >= 0
            and (current_tick - prop.last_reacted_tick) < PROP_REENTRY_COOLDOWN_TICKS
        ):
            skipped_cooldown += 1
            continue

        if evaluations_used >= MAX_PROP_EVALS_PER_TICK:
            skipped_eval_cap += 1
            continue

        evaluations_used += 1
        if stim.hop > max_hop_reached:
            max_hop_reached = stim.hop

        old_state = prop.state
        old_mask = prop.material_mask
        reaction_kind: str | None = None
        damage_bonus_milli = 0
        knockback_milli = 0
        spawned_prop_id: str | None = None
        propagate_channel: PhysicalChannel | None = None
        propagate_radius_mm = 0
        propagate_magnitude = 0
        propagate_mask = 0
        exclude_ids: set[str] = {prop.id}

        ch = stim.channel
        mag = stim.magnitude_milli
        mask = prop.material_mask

        # -------------------------------------------------------------------
        # 6-Channel x 9-Material-Tag Deterministic State Transition Table
        # -------------------------------------------------------------------
        if ch == "Kinetic":
            if (mask & MAT_PRESSURIZED_WATER) != 0 and prop.state != "SHATTERED" and mag >= 1500:
                prop.state = "SHATTERED"
                prop.state_ttl_ticks = 900
                prop.material_mask = mask & ~MAT_PRESSURIZED_WATER
                puddle_id = f"{prop.id}_puddle"
                puddle = PropNode(
                    id=puddle_id,
                    pos_mm=(prop.pos_mm[0], prop.pos_mm[1]),
                    radius_mm=3500,
                    material_mask=MAT_CONDUCTIVE_WET,
                    state="NORMAL",
                    last_reacted_tick=-1000,
                    state_ttl_ticks=600,
                )
                props_by_id[puddle_id] = puddle
                spawned_props.append(puddle)
                spawned_prop_id = puddle_id
                exclude_ids.add(puddle_id)
                reaction_kind = "HYDRANT_RUPTURE"
                damage_bonus_milli = 1000
                knockback_milli = 2000
                propagate_channel = "Fluid"
                propagate_radius_mm = 3500
                propagate_magnitude = 2000
                propagate_mask = (
                    MAT_FERROUS | MAT_BRITTLE | MAT_THERMAL_IGNITABLE | MAT_MOVABLE_PROP | MAT_RESONANT
                )
            elif (mask & MAT_BRITTLE) != 0 and prop.state != "SHATTERED":
                if prop.state == "CRACKED" or mag >= 3500:
                    prop.state = "SHATTERED"
                    prop.state_ttl_ticks = 600
                    reaction_kind = "BRITTLE_SHATTER"
                    damage_bonus_milli = 1800
                elif mag >= 1200:
                    prop.state = "CRACKED"
                    prop.state_ttl_ticks = 360
                    reaction_kind = "BRITTLE_CRACK"
                    damage_bonus_milli = 800
            elif (mask & MAT_RESONANT) != 0:
                reaction_kind = "RESONANT_STRIKE"
                damage_bonus_milli = 900
                propagate_channel = "Acoustic"
                propagate_radius_mm = 5000
                propagate_magnitude = (mag * 850) // 1000
                propagate_mask = MAT_BRITTLE | MAT_RESONANT | MAT_PRESSURIZED_WATER
            elif (mask & MAT_ELASTIC_TENSION) != 0:
                reaction_kind = "ELASTIC_REBOUND"
                knockback_milli = (mag * 1250) // 1000
            elif (mask & MAT_CLIMBABLE_LAUNCH) != 0:
                reaction_kind = "LAUNCH_IMPULSE"
                knockback_milli = 1500
            elif (mask & MAT_MOVABLE_PROP) != 0:
                reaction_kind = "PROP_DISPLACED"
                knockback_milli = mag

        elif ch == "Electric":
            if (mask & (MAT_FERROUS | MAT_CONDUCTIVE_WET)) != 0 and prop.state != "SHATTERED":
                prop.state = "CHARGED"
                prop.state_ttl_ticks = 180
                reaction_kind = "ELECTRIC_ARC_CHAIN"
                damage_bonus_milli = 1500 if (mask & MAT_CONDUCTIVE_WET) != 0 else 1000
                propagate_channel = "Electric"
                propagate_radius_mm = 4500
                propagate_magnitude = (mag * 800) // 1000
                propagate_mask = MAT_FERROUS | MAT_CONDUCTIVE_WET
            elif (mask & MAT_THERMAL_IGNITABLE) != 0 and mag >= 2500:
                prop.state = "HEATED"
                prop.state_ttl_ticks = 240
                reaction_kind = "SPARK_IGNITE"
                damage_bonus_milli = 1100

        elif ch == "Thermal":
            if (mask & (MAT_CONDUCTIVE_WET | MAT_PRESSURIZED_WATER)) != 0:
                prop.state = "NORMAL"
                prop.state_ttl_ticks = 0
                if mask == MAT_CONDUCTIVE_WET:
                    # Pure puddle evaporates on steam quench
                    prop.material_mask = 0
                else:
                    prop.material_mask = mask & ~MAT_CONDUCTIVE_WET
                reaction_kind = "STEAM_QUENCH"
                damage_bonus_milli = 1200
            elif (mask & MAT_THERMAL_IGNITABLE) != 0:
                prop.state = "HEATED"
                prop.state_ttl_ticks = 300
                reaction_kind = "THERMAL_IGNITE"
                damage_bonus_milli = 1400
                propagate_channel = "Thermal"
                propagate_radius_mm = 3000
                propagate_magnitude = (mag * 750) // 1000
                propagate_mask = MAT_THERMAL_IGNITABLE | MAT_FERROUS | MAT_CONDUCTIVE_WET
            elif (mask & MAT_BRITTLE) != 0 and prop.state != "SHATTERED":
                if prop.state in ("CRACKED", "HEATED"):
                    prop.state = "SHATTERED"
                    prop.state_ttl_ticks = 600
                    reaction_kind = "THERMAL_SHOCK_SHATTER"
                    damage_bonus_milli = 2200
                else:
                    prop.state = "CRACKED"
                    prop.state_ttl_ticks = 360
                    reaction_kind = "THERMAL_STRESS_CRACK"
                    damage_bonus_milli = 900
            elif (mask & MAT_FERROUS) != 0:
                prop.state = "HEATED"
                prop.state_ttl_ticks = 240
                reaction_kind = "THERMAL_CONDUCT"
                damage_bonus_milli = 800

        elif ch == "Fluid":
            if prop.state == "HEATED":
                prop.material_mask = mask | MAT_CONDUCTIVE_WET
                if (mask & MAT_BRITTLE) != 0:
                    prop.state = "SHATTERED"
                    prop.state_ttl_ticks = 600
                    reaction_kind = "THERMAL_SHOCK_SHATTER"
                    damage_bonus_milli = 2200
                else:
                    prop.state = "NORMAL"
                    prop.state_ttl_ticks = 0
                    reaction_kind = "STEAM_QUENCH"
                    damage_bonus_milli = 1200
            elif prop.state == "CHARGED":
                prop.material_mask = mask | MAT_CONDUCTIVE_WET
                reaction_kind = "WET_SHORT_CIRCUIT"
                damage_bonus_milli = 1600
                propagate_channel = "Electric"
                propagate_radius_mm = 4000
                propagate_magnitude = 1800
                propagate_mask = MAT_FERROUS | MAT_CONDUCTIVE_WET
            elif prop.state != "SHATTERED":
                prop.material_mask = mask | MAT_CONDUCTIVE_WET
                reaction_kind = "SURFACE_WETTED"

        elif ch == "Acoustic":
            if (mask & MAT_PRESSURIZED_WATER) != 0 and prop.state != "SHATTERED" and mag >= 2000:
                prop.state = "SHATTERED"
                prop.state_ttl_ticks = 900
                prop.material_mask = mask & ~MAT_PRESSURIZED_WATER
                puddle_id = f"{prop.id}_puddle"
                puddle = PropNode(
                    id=puddle_id,
                    pos_mm=(prop.pos_mm[0], prop.pos_mm[1]),
                    radius_mm=3500,
                    material_mask=MAT_CONDUCTIVE_WET,
                    state="NORMAL",
                    last_reacted_tick=-1000,
                    state_ttl_ticks=600,
                )
                props_by_id[puddle_id] = puddle
                spawned_props.append(puddle)
                spawned_prop_id = puddle_id
                exclude_ids.add(puddle_id)
                reaction_kind = "HYDRANT_RUPTURE"
                damage_bonus_milli = 1000
            elif (mask & MAT_ELASTIC_TENSION) != 0:
                reaction_kind = "ACOUSTIC_DAMPENED"
                damage_bonus_milli = -500
            elif (mask & MAT_RESONANT) != 0:
                reaction_kind = "ACOUSTIC_RESONATE"
                damage_bonus_milli = 1400
                propagate_channel = "Acoustic"
                propagate_radius_mm = 5500
                propagate_magnitude = min(5000, (mag * 1100) // 1000)
                propagate_mask = MAT_RESONANT | MAT_BRITTLE
            elif (mask & MAT_BRITTLE) != 0 and prop.state != "SHATTERED":
                if prop.state == "CRACKED" or mag >= 2500:
                    prop.state = "SHATTERED"
                    prop.state_ttl_ticks = 600
                    reaction_kind = "ACOUSTIC_SHATTER"
                    damage_bonus_milli = 2000
                else:
                    prop.state = "CRACKED"
                    prop.state_ttl_ticks = 360
                    reaction_kind = "ACOUSTIC_CRACK"
                    damage_bonus_milli = 900

        elif ch == "Optical":
            if (mask & (MAT_BRITTLE | MAT_RESONANT)) != 0 and prop.state != "SHATTERED":
                reaction_kind = "OPTICAL_REFLECT"
                damage_bonus_milli = 800
                propagate_channel = "Optical"
                propagate_radius_mm = 6000
                propagate_magnitude = (mag * 900) // 1000
                propagate_mask = MAT_BRITTLE | MAT_RESONANT | MAT_THERMAL_IGNITABLE | MAT_FERROUS
            elif (mask & MAT_THERMAL_IGNITABLE) != 0:
                prop.state = "HEATED"
                prop.state_ttl_ticks = 240
                reaction_kind = "OPTICAL_HEAT_IGNITE"
                damage_bonus_milli = 1300
            elif (mask & MAT_FERROUS) != 0:
                prop.state = "HEATED"
                prop.state_ttl_ticks = 180
                reaction_kind = "OPTICAL_HEAT_METAL"
                damage_bonus_milli = 700
            elif (mask & MAT_CONDUCTIVE_WET) != 0:
                reaction_kind = "OPTICAL_GLARE"
                damage_bonus_milli = 600

        if reaction_kind is not None:
            prop.last_reacted_tick = current_tick
            events.append(
                ReactionEvent(
                    tick=current_tick,
                    hop=stim.hop,
                    prop_id=prop.id,
                    channel=ch,
                    reaction_kind=reaction_kind,
                    old_state=old_state,
                    new_state=prop.state,
                    old_mask=old_mask,
                    new_mask=prop.material_mask,
                    damage_bonus_milli=damage_bonus_milli,
                    knockback_milli=knockback_milli,
                    spawned_prop_id=spawned_prop_id,
                )
            )

            if propagate_channel is not None and propagate_magnitude > 0:
                next_hop = stim.hop + 1
                neighbors = _find_neighbors(
                    prop,
                    props_by_id,
                    propagate_radius_mm,
                    propagate_mask,
                    exclude_ids,
                )
                for nb in neighbors:
                    queue.append(
                        ReactionStimulus(
                            target_prop_id=nb.id,
                            channel=propagate_channel,
                            magnitude_milli=propagate_magnitude,
                            hop=next_hop,
                        )
                    )

    props_sorted = sorted(props_by_id.values(), key=lambda p: p.id)
    return ReactionTickResult(
        tick=current_tick,
        evaluations_used=evaluations_used,
        max_hop_reached=max_hop_reached,
        events=events,
        spawned_props=spawned_props,
        props_after=props_sorted,
        skipped_cooldown_count=skipped_cooldown,
        skipped_hop_cap_count=skipped_hop_cap,
        skipped_eval_cap_count=skipped_eval_cap,
    )
