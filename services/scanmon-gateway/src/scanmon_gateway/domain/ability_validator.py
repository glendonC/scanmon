"""Deterministic scanmon.ability.v1 DAG Validator, Cost Calculator & 4 Hard Counterplay Laws.

Tier A Integer-Deterministic: pure integer 60 Hz tick math and closed typed-enum predicates
(zero string expression parser).
"""

from __future__ import annotations

from collections import deque

from scanmon_gateway.domain.models import (
    AbilityBudgetAudit,
    AbilityDAG,
    AbilityPrimitive,
    TriggerCondition,
)

VALIDATOR_VERSION = "scanmon.ability_validator.v1"

# / Hard Constants (60 Hz integer ticks)
MAX_DAG_NODES = 6
HEAVY_MAGNITUDE_MILLI = 4000
HEAVY_TOTAL_MAGNITUDE_MILLI = 5500
HEAVY_DISPLACEMENT_MM = 4000
MIN_HEAVY_WINDUP_TICKS = 20
MIN_HEAVY_TELEGRAPH_TICKS = 18
MIN_PUNISH_RECOVERY_TICKS = 12
MIN_IMMUNITY_DOWNTIME_GAP_TICKS = 30
MAX_SINGLE_CC_TICKS = 90
POST_CC_IMMUNITY_TICKS = 90

VALID_TRIGGER_CONDITIONS: frozenset[str | None] = frozenset(
    {
        None,
        "ALWAYS",
        "TARGET_BRITTLE",
        "TARGET_CONDUCTIVE",
        "TARGET_WET",
        "TARGET_HEATED",
        "TARGET_PRIMED",
        "SURFACE_WET",
        "SURFACE_METALLIC",
        "THERMAL_SHOCK_DELTA",
    }
)

DEFENSIVE_NEGATION_PRIMITIVES: frozenset[AbilityPrimitive] = frozenset(
    {"Barrier", "Absorb", "Redirect"}
)
PUNISH_WINDOW_PRIMITIVES: frozenset[AbilityPrimitive] = frozenset(
    {"DashMod", "Barrier", "Absorb", "Redirect"}
)

PRIMITIVE_BASE_COST_PTS: dict[AbilityPrimitive, int] = {
    "Impulse": 18,
    "Projectile": 22,
    "FieldZone": 24,
    "SurfaceAlter": 20,
    "DashMod": 22,
    "Redirect": 26,
    "Absorb": 24,
    "Transfer": 22,
    "ObjectManipulate": 24,
    "StateShift": 24,
    "Barrier": 28,
    "TriggerReaction": 18,
}


def can_apply_hard_cc(current_tick: int, target_cc_immune_until_tick: int) -> bool:
    """Runtime Tier A Anti-Stunlock gate (90-tick post-CC immunity window @ 60 Hz)."""
    return current_tick >= target_cc_immune_until_tick


def compute_next_cc_immune_until(current_tick: int, cc_duration_ticks: int) -> int:
    """Return the tick index until which a target is immune to subsequent hard CC."""
    return current_tick + cc_duration_ticks + POST_CC_IMMUNITY_TICKS


def compute_ability_cost_pts(ability: AbilityDAG) -> int:
    """Pure integer deterministic cost function (1..300 pts) for Tier A parity."""
    total = 0
    has_defensive = False

    for node in ability.dag.nodes:
        if node.primitive in DEFENSIVE_NEGATION_PRIMITIVES:
            has_defensive = True
        node_cost = PRIMITIVE_BASE_COST_PTS[node.primitive]
        node_cost += node.magnitude_milli // 100
        node_cost += node.displacement_mm // 300
        node_cost += node.duration_ticks // 20
        if node.applies_hard_cc:
            node_cost += 24
        if node.surface_tag is not None:
            node_cost += 8
        if node.trigger_condition not in (None, "ALWAYS"):
            node_cost -= 8
        total += max(8, node_cost)

    tgt = ability.envelope.targeting
    total += tgt.range_mm // 1000
    total += tgt.radius_mm // 500
    total += tgt.arc_deg // 45

    timing = ability.envelope.timing_ticks
    if timing.windup < 20:
        total += (20 - timing.windup) * 2
    elif timing.windup > 24:
        total -= (timing.windup - 24) // 2

    if timing.recovery > 14:
        total -= (timing.recovery - 14) // 2

    cooldown_discount = min(25, max(0, (timing.cooldown - 30) // 18))
    total -= cooldown_discount
    total -= ability.envelope.stamina_cost // 8

    if has_defensive and ability.envelope.bypass_channels:
        total -= min(16, 4 * len(ability.envelope.bypass_channels))

    return max(1, min(300, total))


def _check_dag_structure(ability: AbilityDAG) -> list[str]:
    violations: list[str] = []
    nodes = ability.dag.nodes

    if len(nodes) == 0 or len(nodes) > MAX_DAG_NODES:
        violations.append(f"DAG_NODE_COUNT: expected 1..{MAX_DAG_NODES}, got {len(nodes)}")
        return violations

    node_by_id = {}
    for node in nodes:
        if node.id in node_by_id:
            violations.append(f"DAG_DUPLICATE_NODE_ID: duplicate node id {node.id!r}")
        node_by_id[node.id] = node

        # Explicit runtime check for closed typed-enum trigger_condition (no expression strings)
        if node.trigger_condition not in VALID_TRIGGER_CONDITIONS:
            violations.append(
                f"INVALID_TRIGGER_CONDITION: node {node.id} has non-enum predicate {node.trigger_condition!r}"
            )

    root_set = set(ability.dag.root_nodes)
    if len(root_set) != len(ability.dag.root_nodes):
        violations.append("DAG_DUPLICATE_ROOT: root_nodes contains duplicates")

    for rid in ability.dag.root_nodes:
        if rid not in node_by_id:
            violations.append(f"DAG_MISSING_ROOT: root_node {rid!r} not in nodes")
        elif node_by_id[rid].parent_id is not None:
            violations.append(
                f"DAG_ROOT_HAS_PARENT: root_node {rid!r} must have parent_id=None"
            )

    # Build adjacency & in-degrees for Kahn topological sort (cycle detection)
    children: dict[str, list[str]] = {nid: [] for nid in node_by_id}
    in_degree: dict[str, int] = {nid: 0 for nid in node_by_id}

    for node in nodes:
        if node.parent_id is None:
            if node.id not in root_set:
                violations.append(
                    f"DAG_UNDECLARED_ROOT: node {node.id!r} has parent_id=None but is not in root_nodes"
                )
        else:
            if node.parent_id == node.id:
                violations.append(f"DAG_SELF_CYCLE: node {node.id!r} references itself as parent")
            elif node.parent_id not in node_by_id:
                violations.append(
                    f"DAG_MISSING_PARENT: node {node.id!r} references unknown parent {node.parent_id!r}"
                )
            else:
                children[node.parent_id].append(node.id)
                in_degree[node.id] += 1

    # Topological traversal
    queue = deque(nid for nid, deg in in_degree.items() if deg == 0)
    visited = 0
    while queue:
        curr = queue.popleft()
        visited += 1
        for nxt in children[curr]:
            in_degree[nxt] -= 1
            if in_degree[nxt] == 0:
                queue.append(nxt)

    if visited != len(node_by_id):
        violations.append("DAG_CYCLE_DETECTED: ability graph contains a cycle")

    return violations


def validate_ability_dag(ability: AbilityDAG) -> AbilityBudgetAudit:
    """Validate an AbilityDAG against structural invariants & all 4 Hard Counterplay Laws."""
    violations: list[str] = []

    # 1. DAG structural & closed-enum checks
    violations.extend(_check_dag_structure(ability))

    timing = ability.envelope.timing_ticks
    telegraph = ability.envelope.telegraph
    bypass = ability.envelope.bypass_channels
    nodes = ability.dag.nodes

    # Sanity: telegraph cannot exceed windup
    if telegraph.min_telegraph_ticks > timing.windup:
        violations.append(
            f"TELEGRAPH_EXCEEDS_WINDUP: min_telegraph_ticks ({telegraph.min_telegraph_ticks}) > windup ({timing.windup})"
        )

    # 2. Counterplay Law 1 - Reactability
    # Heavy damage, hard CC, or displacement > 4000mm requires windup >= 20 and min_telegraph_ticks >= 18
    total_magnitude = sum(n.magnitude_milli for n in nodes)
    is_heavy = (
        total_magnitude >= HEAVY_TOTAL_MAGNITUDE_MILLI
        or any(n.magnitude_milli >= HEAVY_MAGNITUDE_MILLI for n in nodes)
        or any(n.applies_hard_cc for n in nodes)
        or any(n.displacement_mm > HEAVY_DISPLACEMENT_MM for n in nodes)
    )
    if is_heavy:
        if timing.windup < MIN_HEAVY_WINDUP_TICKS:
            violations.append(
                f"LAW1_REACTABILITY_WINDUP: heavy/CC/high-displacement ability requires windup >= {MIN_HEAVY_WINDUP_TICKS}, got {timing.windup}"
            )
        if telegraph.min_telegraph_ticks < MIN_HEAVY_TELEGRAPH_TICKS:
            violations.append(
                f"LAW1_REACTABILITY_TELEGRAPH: heavy/CC/high-displacement ability requires min_telegraph_ticks >= {MIN_HEAVY_TELEGRAPH_TICKS}, got {telegraph.min_telegraph_ticks}"
            )

    # 3. Counterplay Law 2 - Punish Window
    # DashMod / Barrier / Absorb / Redirect requires recovery >= 12 OR non-empty bypass_channels
    has_punish_primitive = any(n.primitive in PUNISH_WINDOW_PRIMITIVES for n in nodes)
    if has_punish_primitive:
        if timing.recovery < MIN_PUNISH_RECOVERY_TICKS and len(bypass) == 0:
            violations.append(
                f"LAW2_PUNISH_WINDOW: DashMod/Barrier/Absorb requires recovery >= {MIN_PUNISH_RECOVERY_TICKS} or non-empty bypass_channels"
            )

    # 4. Counterplay Law 3 - No Unconditional Immunity
    # Defensive negation primitives (Barrier/Absorb/Redirect) MUST expose >=1 bypass_channel
    # AND cannot achieve 100% uptime (must leave >=30t vulnerability gap before cooldown completes).
    for node in nodes:
        if node.primitive in DEFENSIVE_NEGATION_PRIMITIVES:
            if len(bypass) == 0:
                violations.append(
                    f"LAW3_NO_UNCONDITIONAL_IMMUNITY: {node.primitive} node {node.id} must declare >=1 bypass_channels"
                )
            if node.duration_ticks > timing.cooldown - MIN_IMMUNITY_DOWNTIME_GAP_TICKS:
                violations.append(
                    f"LAW3_NO_UNCONDITIONAL_IMMUNITY_UPTIME: {node.primitive} duration ({node.duration_ticks}t) leaves <{MIN_IMMUNITY_DOWNTIME_GAP_TICKS}t gap in cooldown ({timing.cooldown}t)"
                )
        if node.primitive == "DashMod":
            if timing.active >= timing.cooldown or node.duration_ticks >= timing.cooldown:
                violations.append(
                    "LAW3_NO_UNCONDITIONAL_IMMUNITY_DASH_LOOP: DashMod active/duration cannot equal or exceed cooldown"
                )

    # 5. Counterplay Law 4 - Anti-Stunlock
    cc_nodes = [n for n in nodes if n.applies_hard_cc]
    if len(cc_nodes) > 1:
        violations.append(
            f"LAW4_ANTI_STUNLOCK_MULTI_CC: single ability may apply at most 1 hard CC node, got {len(cc_nodes)}"
        )
    for cc in cc_nodes:
        if cc.duration_ticks > MAX_SINGLE_CC_TICKS:
            violations.append(
                f"LAW4_ANTI_STUNLOCK_DURATION: hard CC node {cc.id} duration ({cc.duration_ticks}t) exceeds max {MAX_SINGLE_CC_TICKS}t"
            )
        if timing.cooldown < cc.duration_ticks + POST_CC_IMMUNITY_TICKS:
            violations.append(
                f"LAW4_ANTI_STUNLOCK_COOLDOWN: cooldown ({timing.cooldown}t) must be >= cc_duration ({cc.duration_ticks}t) + {POST_CC_IMMUNITY_TICKS}t immunity"
            )

    cost = compute_ability_cost_pts(ability)
    status = "APPROVED" if not violations else "REJECTED"
    return AbilityBudgetAudit(
        computed_cost_pts=cost,
        validator_version=VALIDATOR_VERSION,
        status=status,
        violations=violations,
    )


def audit_and_attach(ability: AbilityDAG) -> AbilityDAG:
    """Return a copy of the AbilityDAG with freshly computed budget_audit attached."""
    audit = validate_ability_dag(ability)
    return ability.model_copy(update={"budget_audit": audit})
