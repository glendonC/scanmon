"""Room-Authoritative 1v1 Battle Court PvP Engine (Authentic Power + Normalized Tournament Toggle)."""

from __future__ import annotations

import secrets
import time
from typing import Any

from fastapi import WebSocket

from scanmon_gateway.api.rooms_models import (
    PVP_CHALLENGE_TTL_S,
    PVP_DAMAGE_MAX,
    PVP_DAMAGE_MIN,
    PVP_DEFAULT_COURT_CENTER,
    PVP_DEFAULT_COURT_RADIUS_M,
    PVP_DEFAULT_HP,
    PVP_DEFAULT_POISE,
    PVP_HP_MAX,
    PVP_HP_MAX_AUTHENTIC,
    PVP_HP_MIN,
    PVP_MAX_LEADERBOARD_ENTRIES,
    PVP_MAX_PENDING_CHALLENGES,
    PVP_POISE_DAMAGE_MAX,
    PVP_POISE_MAX,
    PVP_POISE_MAX_AUTHENTIC,
    PVP_POISE_MIN,
    PVP_PRIME_DURATION_S,
    PVP_STAGGER_DURATION_S,
    VALID_ABILITY_CHANNELS,
    PvPChallenge,
    PvPFighterState,
    PvPLeaderboardEntry,
    PvPMatchState,
    RoomPeer,
    SharedRoom,
    _PVP_CHANNEL_TO_PRIME,
    _PVP_REACTION_TABLE,
    _finite_float,
    _parse_clamped_int,
    _sanitize_short_str,
    _sanitize_vec3,
    _server_time_ms,
)

_RARITY_ATTACK_MULT: dict[str, float] = {
    "common": 0.94,
    "uncommon": 1.00,
    "rare": 1.06,
    "epic": 1.12,
    "mythic": 1.18,
}
_EVO_STAGE_STAT_MULT: dict[int, float] = {1: 1.00, 2: 1.12, 3: 1.24}
_EVO_STAGE_ATK_MULT: dict[int, float] = {1: 1.00, 2: 1.08, 3: 1.16}


def _extract_pvp_fighter_stats(
    peer: RoomPeer,
    corner_pos: list[float],
    *,
    normalized_bracket: bool = False,
) -> PvPFighterState:
    """Derive server-authoritative PvP fighter stats from the peer's blueprint.

    Defaults to full authentic Rarity Tier + 3-Stage Evolution power.
    When `normalized_bracket=True`, normalizes all combatants cleanly onto a flat 350-pt
    tournament baseline (`PVP_HP_MIN..PVP_HP_MAX`, `attack_power_mult=1.0`).
    """
    hp_max = PVP_DEFAULT_HP
    poise_max = PVP_DEFAULT_POISE
    rarity_tier = "uncommon"
    evolution_stage = 1
    explicit_rarity = False

    if isinstance(peer.blueprint, dict):
        tax = peer.blueprint.get("taxonomy")
        cb = peer.blueprint.get("combat_budget")
        if isinstance(tax, dict):
            raw_r = str(tax.get("rarity_tier", "")).strip().lower()
            if raw_r in _RARITY_ATTACK_MULT:
                rarity_tier = raw_r
                explicit_rarity = True
            if "evolution_stage" in tax:
                evolution_stage = _parse_clamped_int(tax.get("evolution_stage"), 1, 1, 3)
        if isinstance(cb, dict):
            raw_cb_r = str(cb.get("rarity_tier", "")).strip().lower()
            if raw_cb_r in _RARITY_ATTACK_MULT:
                rarity_tier = raw_cb_r
                explicit_rarity = True
            if "evolution_stage" in cb:
                evolution_stage = _parse_clamped_int(cb.get("evolution_stage"), evolution_stage, 1, 3)
            stats = cb.get("stats")
            if isinstance(stats, dict):
                raw_coh = _parse_clamped_int(stats.get("coherence_max"), 75, 35, 220)
                raw_poi = _parse_clamped_int(stats.get("poise_max"), 74, 35, 220)
                if normalized_bracket:
                    # Re-normalize any rarity/evolution stat total back to a flat 350-pt tournament ceiling
                    s_sum = sum(
                        _parse_clamped_int(stats.get(k), 70, 35, 220)
                        for k in ("coherence_max", "poise_max", "speed_rating", "recovery_rating", "capacity_rating")
                        if k in stats
                    )
                    if len([k for k in ("coherence_max", "poise_max", "speed_rating", "recovery_rating", "capacity_rating") if k in stats]) == 5 and s_sum > 0:
                        norm_scale = 350.0 / float(s_sum)
                        coh_norm = raw_coh * norm_scale
                        poi_norm = raw_poi * norm_scale
                    else:
                        coh_norm = min(110.0, float(raw_coh))
                        poi_norm = min(110.0, float(raw_poi))
                    hp_max = max(PVP_HP_MIN, min(PVP_HP_MAX, int(round(coh_norm * 1.55))))
                    poise_max = max(PVP_POISE_MIN, min(PVP_POISE_MAX, int(round(poi_norm * 1.05))))
                else:
                    # Authentic Rarity + Evolution Stage scaling!
                    already_scaled = bool(cb.get("evolution_applied", False))
                    evo_mult = 1.0 if already_scaled else _EVO_STAGE_STAT_MULT.get(evolution_stage, 1.0)
                    hp_max = max(PVP_HP_MIN, min(PVP_HP_MAX_AUTHENTIC, int(round(raw_coh * 1.55 * evo_mult))))
                    poise_max = max(PVP_POISE_MIN, min(PVP_POISE_MAX_AUTHENTIC, int(round(raw_poi * 1.05 * evo_mult))))

    if normalized_bracket:
        atk_mult = 1.0
    else:
        r_mult = _RARITY_ATTACK_MULT.get(rarity_tier, 1.0) if explicit_rarity else 1.0
        e_mult = _EVO_STAGE_ATK_MULT.get(evolution_stage, 1.0)
        atk_mult = round(r_mult * e_mult, 4)

    return PvPFighterState(
        player_id=peer.player_id,
        player_name=peer.player_name,
        species_id=peer.species_id or "species_default",
        species_name=peer.species_name or "Scanmon",
        hp=hp_max,
        hp_max=hp_max,
        poise=poise_max,
        poise_max=poise_max,
        corner_pos=list(corner_pos),
        rarity_tier=rarity_tier,
        evolution_stage=evolution_stage,
        attack_power_mult=atk_mult,
    )


class RoomPvPMixin:
    """Server-authoritative 1v1 Battle Court PvP handlers mixed into RoomManager."""

    _lock: Any
    _rooms: dict[str, SharedRoom]

    def _record_pvp_result(
        self,
        room: SharedRoom,
        winner: PvPFighterState,
        loser: PvPFighterState,
    ) -> None:
        if (
            winner.player_id not in room.pvp_leaderboard
            and len(room.pvp_leaderboard) >= PVP_MAX_LEADERBOARD_ENTRIES
        ):
            lowest_pid = min(
                room.pvp_leaderboard.items(),
                key=lambda kv: (kv[1].wins, -kv[1].losses),
            )[0]
            room.pvp_leaderboard.pop(lowest_pid, None)
        w_entry = room.pvp_leaderboard.get(winner.player_id)
        if w_entry is None:
            w_entry = PvPLeaderboardEntry(
                player_id=winner.player_id,
                player_name=winner.player_name,
                species_name=winner.species_name,
            )
            room.pvp_leaderboard[winner.player_id] = w_entry
        w_entry.player_name = winner.player_name
        w_entry.species_name = winner.species_name
        w_entry.wins += 1
        w_entry.ko_streak += 1
        w_entry.best_streak = max(w_entry.best_streak, w_entry.ko_streak)

        if (
            loser.player_id not in room.pvp_leaderboard
            and len(room.pvp_leaderboard) >= PVP_MAX_LEADERBOARD_ENTRIES
        ):
            lowest_pid = min(
                room.pvp_leaderboard.items(),
                key=lambda kv: (kv[1].wins, -kv[1].losses),
            )[0]
            room.pvp_leaderboard.pop(lowest_pid, None)
        l_entry = room.pvp_leaderboard.get(loser.player_id)
        if l_entry is None:
            l_entry = PvPLeaderboardEntry(
                player_id=loser.player_id,
                player_name=loser.player_name,
                species_name=loser.species_name,
            )
            room.pvp_leaderboard[loser.player_id] = l_entry
        l_entry.player_name = loser.player_name
        l_entry.species_name = loser.species_name
        l_entry.losses += 1
        l_entry.ko_streak = 0

    def _finish_pvp_match(
        self,
        room: SharedRoom,
        match: PvPMatchState,
        winner: PvPFighterState,
        loser: PvPFighterState,
        *,
        reason: str,
        now_mono: float,
    ) -> dict[str, Any]:
        self._record_pvp_result(room, winner, loser)
        room.active_pvp_match = None
        room.shared_event_count += 1
        duration_s = round(max(0.1, now_mono - match.started_mono), 2)
        return {
            "type": "pvp_match_ended",
            "room_code": room.room_code,
            "match_id": match.match_id,
            "city_id": match.city_id,
            "reason": reason,
            "winner_id": winner.player_id,
            "winner_name": winner.player_name,
            "winner_species": winner.species_name,
            "winner_hp_left": winner.hp,
            "loser_id": loser.player_id,
            "loser_name": loser.player_name,
            "loser_species": loser.species_name,
            "duration_s": duration_s,
            "fighter_a": match.fighter_a.to_dict(now_mono),
            "fighter_b": match.fighter_b.to_dict(now_mono),
            "leaderboard": room.pvp_leaderboard_list(12),
            "server_time_ms": _server_time_ms(),
        }

    def create_pvp_challenge(
        self,
        room: SharedRoom,
        challenger: RoomPeer,
        *,
        target_player_id: str,
        city_id: str | None = None,
        court_center: list[float] | None = None,
        court_radius_m: float = PVP_DEFAULT_COURT_RADIUS_M,
        normalized_bracket: bool = False,
        now_mono: float | None = None,
    ) -> tuple[dict[str, Any] | None, str]:
        now = time.monotonic() if now_mono is None else now_mono
        with self._lock:
            room.prune_expired_pvp_challenges(now)
            if not target_player_id or target_player_id == challenger.player_id:
                return None, "Cannot challenge yourself to a Battle Court duel"
            target = room.peers.get(target_player_id)
            if target is None:
                return None, f"Target scout {target_player_id!r} is not connected to room {room.room_code}"
            if room.active_pvp_match is not None:
                return None, "A Battle Court duel is already live in this room — spectate until it finishes!"

            # Replace any prior outgoing challenge from the same challenger
            for cid in [
                k for k, ch in room.pending_pvp_challenges.items()
                if ch.challenger_id == challenger.player_id
            ]:
                room.pending_pvp_challenges.pop(cid, None)

            if len(room.pending_pvp_challenges) >= PVP_MAX_PENDING_CHALLENGES:
                oldest_cid = min(
                    room.pending_pvp_challenges.items(),
                    key=lambda kv: kv[1].expires_at_mono,
                )[0]
                room.pending_pvp_challenges.pop(oldest_cid, None)

            clean_city = _sanitize_short_str(city_id, challenger.district or room.district, max_len=48)
            clean_center = _sanitize_vec3(court_center, PVP_DEFAULT_COURT_CENTER)
            clean_radius = round(_finite_float(court_radius_m, PVP_DEFAULT_COURT_RADIUS_M, 5.5, 18.0), 2)
            challenge_id = f"duel_{secrets.token_hex(5)}"
            now_ms = _server_time_ms()
            challenge = PvPChallenge(
                challenge_id=challenge_id,
                challenger_id=challenger.player_id,
                challenger_name=challenger.player_name,
                challenger_species=challenger.species_name or "Scanmon",
                target_id=target.player_id,
                target_name=target.player_name,
                city_id=clean_city,
                court_center=clean_center,
                court_radius_m=clean_radius,
                created_ms=now_ms,
                expires_at_mono=now + PVP_CHALLENGE_TTL_S,
                normalized_bracket=bool(normalized_bracket),
            )
            room.pending_pvp_challenges[challenge_id] = challenge
            room.shared_event_count += 1
            return {
                "type": "pvp_challenge_received",
                "room_code": room.room_code,
                **challenge.to_dict(now),
                "server_time_ms": now_ms,
            }, ""

    def respond_pvp_challenge(
        self,
        room: SharedRoom,
        responder: RoomPeer,
        *,
        challenge_id: str,
        accept: bool,
        now_mono: float | None = None,
    ) -> tuple[str, dict[str, Any] | None, str]:
        now = time.monotonic() if now_mono is None else now_mono
        with self._lock:
            room.prune_expired_pvp_challenges(now)
            challenge = room.pending_pvp_challenges.get(challenge_id)
            if challenge is None:
                return "error", None, "Duel challenge expired or no longer exists"
            if challenge.target_id != responder.player_id:
                return "error", None, "Only the challenged scout can respond to this duel"

            room.pending_pvp_challenges.pop(challenge_id, None)
            now_ms = _server_time_ms()
            if not accept:
                room.shared_event_count += 1
                return (
                    "declined",
                    {
                        "type": "pvp_challenge_declined",
                        "room_code": room.room_code,
                        "challenge_id": challenge_id,
                        "challenger_id": challenge.challenger_id,
                        "target_id": responder.player_id,
                        "target_name": responder.player_name,
                        "server_time_ms": now_ms,
                    },
                    "",
                )

            if room.active_pvp_match is not None:
                return "error", None, "Another Battle Court duel started first"
            challenger = room.peers.get(challenge.challenger_id)
            if challenger is None:
                return "error", None, "Challenger disconnected before duel could begin"

            cx, cy, cz = challenge.court_center
            sep = max(3.2, min(5.5, challenge.court_radius_m * 0.48))
            corner_a = [round(cx - sep, 3), round(cy + 0.05, 3), round(cz, 3)]
            corner_b = [round(cx + sep, 3), round(cy + 0.05, 3), round(cz, 3)]

            match = PvPMatchState(
                match_id=f"pvp_{secrets.token_hex(5)}",
                city_id=challenge.city_id,
                court_center=list(challenge.court_center),
                court_radius_m=challenge.court_radius_m,
                started_ms=now_ms,
                started_mono=now,
                fighter_a=_extract_pvp_fighter_stats(challenger, corner_a, normalized_bracket=challenge.normalized_bracket),
                fighter_b=_extract_pvp_fighter_stats(responder, corner_b, normalized_bracket=challenge.normalized_bracket),
                normalized_bracket=challenge.normalized_bracket,
            )
            room.active_pvp_match = match
            room.pending_pvp_challenges.clear()
            room.shared_event_count += 1
            return (
                "started",
                {
                    "type": "pvp_match_started",
                    "room_code": room.room_code,
                    "match": match.to_dict(now),
                    "leaderboard": room.pvp_leaderboard_list(12),
                    "server_time_ms": now_ms,
                },
                "",
            )

    def apply_pvp_attack(
        self,
        room: SharedRoom,
        attacker_peer: RoomPeer,
        *,
        match_id: str,
        raw_damage: Any,
        raw_poise_damage: Any,
        raw_channel: Any,
        raw_ability_name: Any,
        raw_primitive: Any = "Impulse",
        raw_origin: Any = None,
        raw_target_pos: Any = None,
        now_mono: float | None = None,
    ) -> tuple[dict[str, Any] | None, dict[str, Any] | None, str]:
        now = time.monotonic() if now_mono is None else now_mono
        with self._lock:
            match = room.active_pvp_match
            if match is None:
                return None, None, "No active Battle Court PvP match in room"
            if match_id and match.match_id != match_id:
                return None, None, "Mismatched PvP match_id"
            pair = match.get_pair_for_attacker(attacker_peer.player_id)
            if pair is None:
                return None, None, "Spectators cannot deal damage during a Battle Court duel"

            attacker, defender = pair
            # Refresh stagger recovery cleanly on both fighters
            for fighter in (attacker, defender):
                if fighter.staggered_until_mono > 0.0 and now >= fighter.staggered_until_mono:
                    fighter.staggered_until_mono = 0.0
                    fighter.poise = fighter.poise_max

            channel_s = _sanitize_short_str(raw_channel, "Kinetic", max_len=24)
            channel = channel_s if channel_s in VALID_ABILITY_CHANNELS else "Kinetic"
            ability_name = _sanitize_short_str(raw_ability_name, "Strike", max_len=48)
            primitive = _sanitize_short_str(raw_primitive, "Impulse", max_len=32)

            base_dmg = _parse_clamped_int(raw_damage, 16, PVP_DAMAGE_MIN, PVP_DAMAGE_MAX)
            poise_dmg = _parse_clamped_int(raw_poise_damage, 18, 0, PVP_POISE_DAMAGE_MAX)

            # Check elemental reaction combo against defender's active primed status
            reaction_id = ""
            mult = 1.0
            existing_prime = defender.active_primed_tag(now)
            if existing_prime and (existing_prime, channel) in _PVP_REACTION_TABLE:
                reaction_id, react_mult = _PVP_REACTION_TABLE[(existing_prime, channel)]
                mult *= react_mult
                defender.primed_tag = ""
                defender.primed_until_mono = 0.0
            else:
                defender.primed_tag = _PVP_CHANNEL_TO_PRIME.get(channel, "Shaken")
                defender.primed_until_mono = now + PVP_PRIME_DURATION_S

            was_staggered = defender.is_staggered(now)
            if was_staggered:
                mult *= 1.50

            power_mult = 1.0 if match.normalized_bracket else attacker.attack_power_mult
            effective_dmg = max(1, int(round(base_dmg * mult * power_mult)))
            defender.hp = max(0, defender.hp - effective_dmg)

            stagger_triggered = False
            if not was_staggered and poise_dmg > 0 and defender.hp > 0:
                defender.poise = max(0, defender.poise - poise_dmg)
                if defender.poise <= 0:
                    defender.staggered_until_mono = now + PVP_STAGGER_DURATION_S
                    stagger_triggered = True

            attacker.hits_landed += 1
            attacker.damage_dealt += effective_dmg
            attacker.last_move = ability_name
            match.turn_seq += 1
            room.shared_event_count += 1

            event_info: dict[str, Any] = {
                "seq": match.turn_seq,
                "attacker_id": attacker.player_id,
                "attacker_name": attacker.player_name,
                "defender_id": defender.player_id,
                "defender_name": defender.player_name,
                "ability_name": ability_name,
                "primitive": primitive,
                "channel": channel,
                "base_damage": base_dmg,
                "effective_damage": effective_dmg,
                "poise_damage": poise_dmg,
                "reaction_id": reaction_id,
                "was_staggered": was_staggered,
                "stagger_triggered": stagger_triggered,
                "origin": _sanitize_vec3(raw_origin, tuple(attacker.corner_pos)),  # type: ignore[arg-type]
                "target_pos": _sanitize_vec3(raw_target_pos, tuple(defender.corner_pos)),  # type: ignore[arg-type]
            }
            match.last_event = event_info
            now_ms = _server_time_ms()

            state_payload: dict[str, Any] = {
                "type": "pvp_match_state",
                "room_code": room.room_code,
                "match": match.to_dict(now),
                "event": event_info,
                "server_time_ms": now_ms,
            }

            ended_payload: dict[str, Any] | None = None
            if defender.hp <= 0:
                ended_payload = self._finish_pvp_match(
                    room,
                    match,
                    winner=attacker,
                    loser=defender,
                    reason="ko",
                    now_mono=now,
                )

            return state_payload, ended_payload, ""

    def forfeit_pvp_match(
        self,
        room: SharedRoom,
        peer: RoomPeer,
        *,
        match_id: str | None = None,
        reason: str = "forfeit",
        now_mono: float | None = None,
    ) -> tuple[dict[str, Any] | None, str]:
        now = time.monotonic() if now_mono is None else now_mono
        with self._lock:
            match = room.active_pvp_match
            if match is None:
                return None, "No active Battle Court PvP match to forfeit"
            if match_id and match.match_id != match_id:
                return None, "Mismatched PvP match_id"
            pair = match.get_pair_for_attacker(peer.player_id)
            if pair is None:
                return None, "You are not an active combatant in this PvP match"
            loser, winner = pair
            ended_payload = self._finish_pvp_match(
                room,
                match,
                winner=winner,
                loser=loser,
                reason=reason,
                now_mono=now,
            )
            return ended_payload, ""

    def handle_peer_disconnect_pvp(
        self,
        room_code: str,
        player_id: str,
    ) -> tuple[list[WebSocket], dict[str, Any] | None]:
        """Auto-forfeit active PvP match and purge stale challenges when a fighter disconnects."""
        now = time.monotonic()
        with self._lock:
            room = self._rooms.get(room_code)
            if room is None:
                return [], None
            for cid in [
                k for k, ch in room.pending_pvp_challenges.items()
                if ch.challenger_id == player_id or ch.target_id == player_id
            ]:
                room.pending_pvp_challenges.pop(cid, None)

            match = room.active_pvp_match
            if match is None or not match.involves_player(player_id):
                return [], None
            pair = match.get_pair_for_attacker(player_id)
            if pair is None:
                return [], None
            loser, winner = pair
            ended_payload = self._finish_pvp_match(
                room,
                match,
                winner=winner,
                loser=loser,
                reason="disconnect",
                now_mono=now,
            )
            targets = [p.websocket for pid, p in room.peers.items() if pid != player_id]
            return targets, ended_payload
