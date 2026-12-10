"""Room-Authoritative Co-Op Kaiju Raid Boss Mixin for Scanmon Shared Rooms."""

from __future__ import annotations

import secrets
import time
from typing import Any

from scanmon_gateway.api.rooms_models import (
    BOSS_COOP_CHAIN_WINDOW_S,
    BOSS_DAMAGE_MAX,
    BOSS_DAMAGE_MIN,
    BOSS_MAX_CONTRIBUTORS,
    BOSS_MAX_POISE,
    BOSS_POISE_DAMAGE_MAX,
    BOSS_REWARD_XP,
    BOSS_STAGGER_DURATION_S,
    BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT,
    VALID_ABILITY_CHANNELS,
    RoomPeer,
    SharedRoom,
    _parse_clamped_int,
    _sanitize_short_str,
    _server_time_ms,
    compute_boss_max_hp,
    resolve_boss_preset,
)


class RoomBossMixin:
    """Server-authoritative 12-13 m Kaiju Co-Op Boss Raid handlers mixed into RoomManager."""

    _lock: Any

    def spawn_boss_for_room(
        self,
        room: SharedRoom,
        city_id: str | None,
        *,
        now_mono: float | None = None,
    ) -> tuple[dict[str, Any], bool]:
        """Activate a towering 12-13 m city-matched Kaiju Boss with 2 breakable weakpoints."""
        now = time.monotonic() if now_mono is None else now_mono
        with self._lock:
            boss = room.boss
            live_peers = len(room.peers)
            if boss.active and boss.hp > 0:
                # Refresh stagger expiration if needed without resetting an active encounter
                if boss.staggered_until > 0.0 and now >= boss.staggered_until:
                    boss.staggered_until = 0.0
                    boss.poise = boss.max_poise
                return boss.to_summary_dict(now, live_peer_count=live_peers), False

            preset = resolve_boss_preset(city_id or room.district)
            peer_count = max(1, live_peers)
            max_hp = compute_boss_max_hp(peer_count)

            boss.active = True
            boss.boss_id = f"boss_{preset['city_id']}_{secrets.token_hex(4)}"
            boss.city_id = str(preset["city_id"])
            boss.species_id = str(preset["species_id"])
            boss.display_name = str(preset["display_name"])
            boss.material_family = str(preset["material_family"])
            boss.height_m = float(preset.get("height_m", 12.5))
            boss.position = list(preset["position"])
            boss.max_hp = max_hp
            boss.hp = max_hp
            boss.max_poise = BOSS_MAX_POISE
            boss.poise = BOSS_MAX_POISE
            boss.staggered_until = 0.0
            boss.weakpoints = []
            for wp_spec in preset.get("weakpoints", []):
                wp_max_hp = max(120, int(round(max_hp * float(wp_spec.get("max_hp_ratio", 0.30)))))
                boss.weakpoints.append(
                    {
                        "id": str(wp_spec["id"]),
                        "label": str(wp_spec["label"]),
                        "hp": wp_max_hp,
                        "max_hp": wp_max_hp,
                        "broken": False,
                    }
                )
            boss.contributors = {}
            boss.last_hit_ts = 0.0
            boss.last_attacker_id = ""
            boss.coop_chain_count = 0
            boss.reward_xp = BOSS_REWARD_XP
            room.shared_event_count += 1
            return boss.to_summary_dict(now, live_peer_count=live_peers), True

    def apply_boss_strike(
        self,
        room: SharedRoom,
        peer: RoomPeer,
        *,
        raw_damage: Any,
        raw_poise_damage: Any,
        raw_channel: Any,
        raw_weakpoint_id: Any = None,
        now_mono: float | None = None,
    ) -> tuple[
        dict[str, Any] | None,
        dict[str, Any] | None,
        dict[str, Any] | None,
        dict[str, Any] | None,
    ]:
        """Apply a validated peer strike (with optional weakpoint target) to the active Kaiju Boss.

        Returns `(boss_state_summary, last_hit_info, weakpoint_broken_payload, defeated_payload)`.
        Returns `(None, None, None, None)` if no boss is currently active.
        """
        now = time.monotonic() if now_mono is None else now_mono
        base_damage = _parse_clamped_int(raw_damage, 25, BOSS_DAMAGE_MIN, BOSS_DAMAGE_MAX)
        poise_damage = _parse_clamped_int(raw_poise_damage, 0, 0, BOSS_POISE_DAMAGE_MAX)
        channel_raw = _sanitize_short_str(raw_channel, "Kinetic", max_len=24)
        channel = channel_raw if channel_raw in VALID_ABILITY_CHANNELS else "Kinetic"
        req_wp_id = _sanitize_short_str(raw_weakpoint_id, "", max_len=48).lower()

        with self._lock:
            boss = room.boss
            if not boss.active or boss.hp <= 0:
                return None, None, None, None

            # Recover cleanly if previous stagger window has elapsed
            if boss.staggered_until > 0.0 and now >= boss.staggered_until:
                boss.staggered_until = 0.0
                boss.poise = boss.max_poise

            was_staggered = boss.staggered_until > now

            # Co-Op Chain Synergy: +25% damage when a DIFFERENT peer strikes within 3.0s!
            coop_chain_triggered = False
            if boss.last_hit_ts > 0.0 and (now - boss.last_hit_ts) <= BOSS_COOP_CHAIN_WINDOW_S:
                if boss.last_attacker_id and boss.last_attacker_id != peer.player_id:
                    coop_chain_triggered = True
                    boss.coop_chain_count += 1
            else:
                boss.coop_chain_count = 0

            effective_damage = base_damage
            if coop_chain_triggered:
                effective_damage = max(base_damage + 1, int(round(effective_damage * 1.25)))
            if was_staggered:
                effective_damage *= 2

            boss.hp = max(0, boss.hp - effective_damage)
            boss.milestone_total_damage += effective_damage
            boss.milestone_raider_ids.add(peer.player_id)

            # Optional breakable weakpoint targeting: damages BOTH boss HP & weakpoint HP;
            # shattering an intact weakpoint triggers immediate 2x Break Stagger + bonus milestone credit!
            targeted_wp: dict[str, Any] | None = None
            weakpoint_broken_now = False
            if req_wp_id:
                for wp in boss.weakpoints:
                    if wp.get("id") == req_wp_id and not bool(wp.get("broken", False)):
                        targeted_wp = wp
                        break

            stagger_triggered = False
            if targeted_wp is not None:
                targeted_wp["hp"] = max(0, int(targeted_wp["hp"]) - effective_damage)
                if targeted_wp["hp"] <= 0:
                    targeted_wp["broken"] = True
                    weakpoint_broken_now = True
                    boss.milestone_weakpoints_broken += 1
                    boss.milestone_total_damage += BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT
                    if boss.hp > 0:
                        boss.poise = 0
                        boss.staggered_until = max(boss.staggered_until, now + BOSS_STAGGER_DURATION_S)
                        stagger_triggered = True

            if not stagger_triggered and not was_staggered and poise_damage > 0:
                boss.poise = max(0, boss.poise - poise_damage)
                if boss.poise <= 0 and boss.hp > 0:
                    stagger_triggered = True
                    boss.staggered_until = now + BOSS_STAGGER_DURATION_S

            # Update contributors leaderboard (callsign -> damage dealt, capped at 32 entries)
            callsign = peer.player_name
            if callsign in boss.contributors:
                boss.contributors[callsign] += effective_damage
            elif len(boss.contributors) < BOSS_MAX_CONTRIBUTORS:
                boss.contributors[callsign] = effective_damage
            else:
                min_k, min_v = min(boss.contributors.items(), key=lambda kv: kv[1])
                if effective_damage > min_v:
                    boss.contributors.pop(min_k, None)
                    boss.contributors[callsign] = effective_damage

            boss.last_hit_ts = now
            boss.last_attacker_id = peer.player_id
            room.shared_event_count += 1

            live_peers = len(room.peers)
            now_ms = _server_time_ms()

            weakpoint_broken_payload: dict[str, Any] | None = None
            if weakpoint_broken_now and targeted_wp is not None:
                weakpoint_broken_payload = {
                    "type": "boss_weakpoint_broken_event",
                    "room_code": room.room_code,
                    "boss_id": boss.boss_id,
                    "city_id": boss.city_id,
                    "species_id": boss.species_id,
                    "display_name": boss.display_name,
                    "weakpoint_id": str(targeted_wp["id"]),
                    "weakpoint_label": str(targeted_wp["label"]),
                    "broken_by": peer.player_id,
                    "broken_by_name": peer.player_name,
                    "stagger_triggered": stagger_triggered,
                    "stagger_duration_s": BOSS_STAGGER_DURATION_S if stagger_triggered else 0.0,
                    "bonus_milestone_credit": BOSS_WEAKPOINT_SHATTER_BONUS_CREDIT,
                    "weakpoints": [dict(wp) for wp in boss.weakpoints],
                    "community_milestone": boss.community_milestone_dict(live_peers),
                    "server_time_ms": now_ms,
                }

            defeated_payload: dict[str, Any] | None = None
            if boss.hp <= 0:
                boss.active = False
                boss.staggered_until = 0.0
                boss.defeated_count += 1
                defeated_payload = {
                    "type": "boss_defeated_event",
                    "room_code": room.room_code,
                    "boss_id": boss.boss_id,
                    "city_id": boss.city_id,
                    "species_id": boss.species_id,
                    "display_name": boss.display_name,
                    "material_family": boss.material_family,
                    "defeated_by": peer.player_id,
                    "defeated_by_name": peer.player_name,
                    "defeated_count": boss.defeated_count,
                    "reward_xp": boss.reward_xp,
                    "coop_chain_count": boss.coop_chain_count,
                    "weakpoints": [dict(wp) for wp in boss.weakpoints],
                    "community_milestone": boss.community_milestone_dict(live_peers),
                    "contributors": dict(boss.contributors),
                    "top_contributors": boss.top_contributors(8),
                    "server_time_ms": now_ms,
                }

            last_hit_info: dict[str, Any] = {
                "attacker_id": peer.player_id,
                "attacker_name": peer.player_name,
                "base_damage": base_damage,
                "effective_damage": effective_damage,
                "poise_damage": poise_damage,
                "channel": channel,
                "weakpoint_id": str(targeted_wp["id"]) if targeted_wp is not None else None,
                "weakpoint_label": str(targeted_wp["label"]) if targeted_wp is not None else None,
                "weakpoint_broken": weakpoint_broken_now,
                "coop_chain_triggered": coop_chain_triggered,
                "coop_chain_count": boss.coop_chain_count,
                "was_staggered": was_staggered,
                "stagger_triggered": stagger_triggered,
            }
            return (
                boss.to_summary_dict(now, live_peer_count=live_peers),
                last_hit_info,
                weakpoint_broken_payload,
                defeated_payload,
            )

    def apply_boss_damage(
        self,
        room: SharedRoom,
        peer: RoomPeer,
        *,
        raw_damage: Any,
        raw_poise_damage: Any,
        raw_channel: Any,
        raw_weakpoint_id: Any = None,
        now_mono: float | None = None,
    ) -> tuple[dict[str, Any] | None, dict[str, Any] | None, dict[str, Any] | None]:
        """Backwards-compatible 3-tuple wrapper around `apply_boss_strike`."""
        boss_summary, last_hit, _wp_broken, defeated_payload = self.apply_boss_strike(
            room,
            peer,
            raw_damage=raw_damage,
            raw_poise_damage=raw_poise_damage,
            raw_channel=raw_channel,
            raw_weakpoint_id=raw_weakpoint_id,
            now_mono=now_mono,
        )
        return boss_summary, last_hit, defeated_payload
