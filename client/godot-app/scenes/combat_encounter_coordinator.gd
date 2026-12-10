class_name CombatEncounterCoordinator
extends RefCounted
## Tier A Action Combat, Spatial Primitives, Reaction Chains, Duels, Boss Raids & Squad Coordinator ().
##
## Extracted from `MainController` so ability DAG dispatch, environmental reaction
## chains, Trainer Duels, Kaiju Raids, and spatial combat routing stay clean and modular.

const RG = preload("res://sim_core/reaction_graph.gd")
const DAGExec = preload("res://sim_core/ability_dag_executor.gd")
const WorldPropCls = preload("res://combat/world_prop.gd")
const NPCTrainersCls = preload("res://world/nyc_npc_trainers.gd")
const CitySwitcherCls = preload("res://world/world_city_switcher.gd")
const CityRegistryCls = preload("res://world/global_city_registry.gd")
const CommunityEventCls = preload("res://combat/community_event_controller.gd")
const RemotePeerCls = preload("res://net/remote_peer_avatar.gd")
const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")

var mc: Node = null


func _init(controller: Node) -> void:
	mc = controller


func dispose() -> void:
	mc = null


func _rally_detail() -> String:
	## Detail line of the rally alert: the countdown the community event publishes.
	var st: Dictionary = mc.community_event.get_rally_hud_state() if (mc != null and mc.community_event != null) else {}
	return "Kaiju inbound · rally in %d s" % int(st.get("seconds_left", 0))


func wire_combat_signals() -> void:
	if mc == null:
		return
	# 1. Autonomous Living NYC NPC Trainers Signals
	if mc.npc_trainers != null:
		wire_city_trainers_raid_signals(mc.npc_trainers)
		mc.npc_trainers.npc_ability_vfx_requested.connect(func(orig: Vector3, tgt: Vector3, ch: String, _lbl: String):
			if mc == null or mc.active_city_id != CitySwitcherCls.CITY_NYC:
				return
			mc.vfx_pool.spawn_channel_ability_vfx(ch, orig, tgt, 2.2)
			if ch == "Optical":
				mc.vfx_pool.spawn_shutter_flash(orig + Vector3(0.0, 0.7, 0.0), (tgt - orig).normalized())
			if mc.audio_engine != null and mc.player != null and mc.player.global_position.distance_to(orig) < 28.0:
				mc.audio_engine.play_reaction_sfx("hit_light", -6.0)
		)
		mc.npc_trainers.npc_toast_requested.connect(func(msg: String):
			if mc != null and mc.current_ui_screen == mc.SCREEN_PLAY and mc.active_city_id == CitySwitcherCls.CITY_NYC:
				mc.hud.show_toast(msg, 3.0)
		)
		mc.npc_trainers.npc_spar_started.connect(func(tn: String, sn: String):
			if mc == null:
				return
			if mc.audio_engine != null:
				mc.audio_engine.play_ui_sfx("map_pulse")
			if mc.combat_overlay != null and mc.player != null:
				mc.combat_overlay.register_style_bonus(40.0, "SPAR: %s & %s" % [tn.to_upper(), sn.to_upper()])
		)

	# 2. Full Interactive 1v1 / Squad Trainer Duel Signals + Battle Court Scoreboard
	if mc.trainer_duel != null:
		mc.trainer_duel.duel_started.connect(func(_tid: String, display_title: String, coh: int, coh_max: int, poi: int, poi_max: int):
			if mc == null:
				return
			mc._combat_activity_timer = 8.0
			if mc.spatial_sim != null:
				mc.spatial_sim.clear_all_spatial_effects()
			var opp: Node3D = mc.trainer_duel.get_opponent_node()
			if mc.battle_court != null and mc.player != null:
				var court_mid: Vector3 = (((mc.player.global_position as Vector3) + opp.global_position) * 0.5) if opp != null else (mc.battle_court.court_center as Vector3)
				court_mid.y = 0.04
				mc.battle_court.begin_court_match(court_mid, 9.5, mc._local_player_name, display_title, false)
				if mc.battle_court.has_method("update_scoreboard"):
					var pbp: Dictionary = mc.player.active_blueprint
					var p_stage: int = int(pbp.get("taxonomy", {}).get("evolution_stage", 1))
					var p_rar: String = String(pbp.get("taxonomy", {}).get("rarity_tier", "common"))
					mc.battle_court.update_scoreboard(
						mc._local_player_name, String(pbp.get("display_name", "Scanmon")), mc.player.coherence, mc.player.coherence_max, p_stage, p_rar,
						display_title, display_title, float(coh), float(coh_max), 1, "uncommon"
					)
				mc.player.set_battle_court_bounds(true, mc.battle_court.court_center, mc.battle_court.court_radius_m)
				if mc.pedestrian_crowd != null:
					mc.pedestrian_crowd.set_active_court_ring(true, mc.battle_court.court_center, mc.battle_court.court_radius_m)
			if mc.hud != null:
				mc.hud.set_rival_panel_visible(true)
				mc.hud.update_rival_stats(display_title, float(coh), float(coh_max), float(poi), float(poi_max), false)
				mc.hud.update_rival_status_tags([])
				mc.hud.hide_interact_prompt()
				mc.hud.show_toast("BATTLE COURT DUEL · %s" % display_title.to_upper(), 2.8)
			if mc.player != null and opp != null:
				mc.player.set_lock_on_target(opp)
			if mc.audio_engine != null:
				mc.audio_engine.play_ui_sfx("map_pulse")
		)
		mc.trainer_duel.duel_stats_updated.connect(func(display_title: String, coh: int, coh_max: int, poi: int, poi_max: int, staggered: bool, tags: Array):
			if mc == null:
				return
			if mc.hud != null:
				mc.hud.update_rival_stats(display_title, float(coh), float(coh_max), float(poi), float(poi_max), staggered)
				mc.hud.update_rival_status_tags(tags)
			if mc.battle_court != null and mc.battle_court.has_method("update_scoreboard") and mc.player != null:
				var pbp: Dictionary = mc.player.active_blueprint
				mc.battle_court.update_scoreboard(
					mc._local_player_name, String(pbp.get("display_name", "Scanmon")), mc.player.coherence, mc.player.coherence_max, int(pbp.get("taxonomy", {}).get("evolution_stage", 1)), String(pbp.get("taxonomy", {}).get("rarity_tier", "common")),
					display_title, display_title, float(coh), float(coh_max), 1, "uncommon"
				)
		)
		mc.trainer_duel.duel_attack_telegraph.connect(func(origin: Vector3, _dir: Vector3, _pattern: String, _channel: String, radius_m: float):
			if mc == null:
				return
			mc._combat_activity_timer = 7.0
			mc._combat_focus_pos = origin
			if mc.player != null:
				mc.player.notify_rival_attack_incoming(origin, radius_m, 0.55)
			if mc.audio_engine != null:
				mc.audio_engine.play_reaction_sfx("ability_windup", -3.0)
		)
		mc.trainer_duel.duel_attack_execute.connect(func(origin: Vector3, target_pos: Vector3, channel: String, damage_bp: int, radius_m: float, _move_name: String):
			if mc == null:
				return
			mc.vfx_pool.spawn_channel_ability_vfx(channel, origin, target_pos, radius_m)
			if channel == "Optical":
				mc.vfx_pool.spawn_shutter_flash(target_pos + Vector3(0.0, 0.9, 0.0), (target_pos - origin).normalized(), mc._channel_color(channel))
			if mc.player != null and Vector2(mc.player.global_position.x - target_pos.x, mc.player.global_position.z - target_pos.z).length() <= radius_m + 1.1:
				var dmg_f: float = maxf(6.0, float(damage_bp) / 1000.0)
				var kb: Vector3 = (mc.player.global_position as Vector3) - origin
				kb.y = 0.0
				kb = kb.normalized() * 4.2 if kb.length_squared() > 0.01 else Vector3.ZERO
				mc._on_rival_attacked_player(dmg_f, dmg_f * 1.1, kb)
		)
		mc.trainer_duel.duel_coherence_break.connect(func(_tid: String, world_pos: Vector3):
			if mc == null:
				return
			mc._hitstop_timer = mc._hitstop_heavy_s
			mc.player.add_camera_trauma(0.55)
			mc.vfx_pool.spawn_coherence_break_burst(world_pos, Color(1.0, 0.86, 0.30))
			if mc.battle_court != null and mc.battle_court.has_method("trigger_crowd_cheer"):
				mc.battle_court.trigger_crowd_cheer("BREAK!")
			if mc.combat_overlay != null:
				mc.combat_overlay.spawn_damage_popup(world_pos + Vector3(0.0, 1.4, 0.0), 0, "break", "COHERENCE BREAK!!")
				mc.combat_overlay.register_style_bonus(160.0, "COHERENCE BREAK!")
			if mc.audio_engine != null:
				mc.audio_engine.play_reaction_sfx("stagger_break")
		)
		mc.trainer_duel.duel_victory.connect(func(tid: String, t_name: String, sp_name: String, dur_s: float, max_rank: String):
			if mc == null:
				return
			mc._hitstop_timer = mc._hitstop_counter_s
			var opp: Node3D = mc.trainer_duel.get_opponent_node()
			if opp != null:
				mc.vfx_pool.spawn_coherence_break_burst(opp.global_position, Color(0.45, 0.96, 1.0))
			if mc.battle_court != null and mc.battle_court.has_method("trigger_crowd_cheer"):
				mc.battle_court.trigger_crowd_cheer("VICTORY!")
			if mc.combat_overlay != null:
				mc.combat_overlay.trigger_victory_banner("DUEL VICTORY", "%s & %s DEFEATED · %.1fS" % [t_name.to_upper(), sp_name.to_upper(), dur_s], max_rank)
			if mc.audio_engine != null:
				mc.audio_engine.play_duel_victory_fanfare()
			if mc.trainer_ctrl != null:
				mc.trainer_ctrl.trigger_cheer()
			if mc.quest_store != null:
				mc.quest_store.record_world_event("duel_win", {"city_id": mc.active_city_id, "trainer_id": tid})
			mc.platform_bridge.trigger_haptic("heavy")
			if mc.progression_store != null:
				var xp_r: Dictionary = mc.progression_store.record_trainer_victory(tid, max_rank)
				if mc.player != null and not mc.player.active_blueprint.is_empty():
					var active_sid := String(mc.player.active_blueprint.get("species_id", ""))
					if not active_sid.is_empty() and mc.progression_store.has_method("add_species_xp"):
						mc.progression_store.add_species_xp(active_sid, int(xp_r.get("xp_gained", 80)))
				if mc.title_screen != null:
					mc.title_screen.set_stats_subtitle(mc.golden_blueprints.size() + UIKit.load_discovered_species().size(), CityRegistryCls.ALL_CITY_SPECS.size(), mc.progression_store.defeated_trainers.size())
				if mc.hud != null:
					mc.hud.show_toast("VICTORY · +%d XP (%s) · %s & %s" % [
						int(xp_r.get("xp_gained", 80)),
						String(xp_r.get("rank_title", "SCOUT")),
						t_name.to_upper(),
						sp_name.to_upper(),
					], 4.2)
			elif mc.hud != null:
				mc.hud.show_toast("VICTORY · %s & %s · %.1f S" % [t_name.to_upper(), sp_name.to_upper(), dur_s], 4.0)
		)
		mc.trainer_duel.duel_ended.connect(func(_tid: String, _won: bool):
			if mc == null:
				return
			if mc.battle_court != null:
				mc.battle_court.end_court_match()
			if mc.pedestrian_crowd != null:
				mc.pedestrian_crowd.set_active_court_ring(false)
			if mc.spatial_sim != null:
				mc.spatial_sim.clear_all_spatial_effects()
			if mc.player != null:
				mc.player.set_battle_court_bounds(false)
				mc.player.set_lock_on_target(null)
				if mc.rival != null:
					mc.player.set_combat_target(mc.rival)
			if mc.hud != null and mc.rival != null:
				mc.hud.update_rival_stats(mc.rival.display_name, mc.rival.coherence, mc.rival.coherence_max, mc.rival.poise, mc.rival.poise_max, mc.rival.is_staggered)
				mc.hud.update_rival_status_tags(mc.rival.get_active_status_tags())
				mc.hud.set_rival_panel_visible(mc.rival.is_actively_hostile())
		)

	# 3. Spatial Combat Sim & Springer Slam Signals
	if mc.player != null and mc.player.has_signal("dash_slam_landed"):
		mc.player.dash_slam_landed.connect(on_player_dash_slam_landed)
	if mc.spatial_sim != null:
		mc.spatial_sim.projectile_hit_target.connect(on_spatial_projectile_hit)
		mc.spatial_sim.field_zone_tick.connect(on_spatial_zone_tick)
		mc.spatial_sim.projectile_blocked.connect(on_spatial_barrier_event)
		mc.spatial_sim.tether_pull_applied.connect(on_spatial_tether_pull)

	# 4. Squad Combo Chain Signals
	if mc.squad_ai != null and mc.squad_ai.has_signal("squad_combo_chain_triggered"):
		mc.squad_ai.squad_combo_chain_triggered.connect(func(chain_kind: String, primer_sp: String, det_sp: String, cpos: Vector3):
			if mc == null:
				return
			if mc.vfx_pool != null:
				if chain_kind == "WET_TO_ELECTRIC":
					mc.vfx_pool.spawn_reaction_burst("SUPERCONDUCT", cpos)
					mc.vfx_pool.spawn_electric_arc(cpos + Vector3(-1.4, 0.9, 0.0), cpos + Vector3(1.4, 0.9, 0.0), 0.45)
				else:
					mc.vfx_pool.spawn_reaction_burst("STEAM_QUENCH", cpos)
			if mc.combat_overlay != null:
				var banner_txt := "SQUAD ARC CHAIN!" if chain_kind == "WET_TO_ELECTRIC" else "SQUAD STEAM QUENCH!"
				mc.combat_overlay.spawn_damage_popup(cpos + Vector3(0.0, 1.8, 0.0), 0, "counter", banner_txt)
				mc.combat_overlay.register_style_bonus(95.0, "%s → %s" % [primer_sp.to_upper(), det_sp.to_upper()])
			if mc.audio_engine != null:
				mc.audio_engine.play_reaction_sfx("electric_arc" if chain_kind == "WET_TO_ELECTRIC" else "steam_quench")
		)

	# 5. Co-Op World Boss Raid Signals
	if mc.coop_boss != null:
		mc.coop_boss.boss_spawned.connect(func(st: Dictionary):
			if mc == null:
				return
			mc._combat_activity_timer = 10.0
			if mc.mobile_touch_controls != null:
				mc.mobile_touch_controls.set_raid_active(true)
			if mc.audio_engine != null:
				mc.audio_engine.play_boss_alarm_horn()
			if mc.hud != null:
				mc.hud.set_rival_panel_visible(false)
				var b_disp := String(st.get("display_name", "ANOMALY BOSS")).to_upper()
				var b_wpos: Vector3 = mc.coop_boss.get_boss_world_position() if mc.coop_boss != null else Vector3(0.0, 0.0, -4.0)
				mc.hud.show_priority_banner(
					"kaiju_raid",
					"raid",
					"KAIJU RAID · %s" % b_disp,
					"In the main plaza. Shatter its weakpoints.",
					"G",
					"TRACK",
					"",
					"",
					14.0,
					{"id": "raid_boss", "title": b_disp, "mode_kind": "raid", "world_pos": b_wpos, "active": true}
				)
		)
		mc.coop_boss.boss_telegraph_started.connect(func(origin: Vector3, radius_m: float, windup_s: float, channel: String):
			if mc == null:
				return
			mc._combat_activity_timer = 8.0
			mc._combat_focus_pos = origin
			if mc.player != null:
				mc.player.notify_rival_attack_incoming(origin, radius_m, windup_s)
			if mc.audio_engine != null:
				mc.audio_engine.play_reaction_sfx("ability_windup", -2.0)
			# The dodge call sits in the feedback slot over the dock, with its key, for the windup.
			if mc.combat_overlay != null and mc.current_ui_screen == mc.SCREEN_PLAY:
				mc.combat_overlay.show_action_prompt("%s SHOCKWAVE · DODGE" % channel.to_upper(), "SPACE", maxf(windup_s, 1.0))
		)
		mc.coop_boss.boss_shockwave_executed.connect(func(origin: Vector3, radius_m: float, dmg_c: float, dmg_p: float, channel: String):
			if mc == null:
				return
			mc.vfx_pool.spawn_shockwave_ring(origin, mc._channel_color(channel), radius_m, 0.55)
			if mc.player != null and Vector2(mc.player.global_position.x - origin.x, mc.player.global_position.z - origin.z).length() <= radius_m:
				var kb: Vector3 = (mc.player.global_position as Vector3) - origin
				kb.y = 0.0
				kb = kb.normalized() * 5.2 if kb.length_squared() > 0.01 else Vector3.ZERO
				mc._on_rival_attacked_player(dmg_c, dmg_p, kb)
		)
		mc.coop_boss.boss_staggered.connect(func(st: Dictionary):
			if mc == null:
				return
			mc._hitstop_timer = mc._hitstop_heavy_s
			if mc.player != null:
				mc.player.add_camera_trauma(0.62)
			var bpos: Vector3 = mc.coop_boss.get_boss_world_position()
			mc.vfx_pool.spawn_coherence_break_burst(bpos, Color(1.0, 0.86, 0.30))
			if mc.combat_overlay != null:
				mc.combat_overlay.spawn_damage_popup(bpos + Vector3(0.0, 2.2, 0.0), 0, "break", "RAID BREAK 2X!!")
				mc.combat_overlay.register_style_bonus(180.0, "CO-OP BOSS BREAK!")
			if mc.audio_engine != null:
				mc.audio_engine.play_reaction_sfx("stagger_break")
			# The boss header already reads BREAK 2X with the time left; one callout marks the moment.
			if mc.combat_overlay != null:
				mc.combat_overlay.push_callout("BOSS STAGGERED", "2X", DS.Tone.BREAK)
		)
		mc.coop_boss.boss_defeated.connect(func(summary: Dictionary):
			if mc == null:
				return
			mc._hitstop_timer = mc._hitstop_counter_s
			if mc.mobile_touch_controls != null:
				mc.mobile_touch_controls.set_raid_active(false)
			var bpos: Vector3 = mc.coop_boss.get_boss_world_position()
			mc.vfx_pool.spawn_coherence_break_burst(bpos, Color(0.45, 0.96, 1.0))
			if mc.audio_engine != null:
				mc.audio_engine.play_boss_raid_victory()
			if mc.trainer_ctrl != null:
				mc.trainer_ctrl.trigger_cheer()
			if mc.platform_bridge != null:
				mc.platform_bridge.trigger_haptic("heavy")
			var reward_xp: int = int(summary.get("reward_xp", 150))
			var bname: String = String(summary.get("display_name", "ANOMALY BOSS"))
			var wps_broken: int = int(summary.get("community_milestone", {}).get("weakpoints_broken", 0))
			if mc.quest_store != null:
				mc.quest_store.record_world_event("raid_victory", {"city_id": mc.active_city_id, "boss_name": bname})
			if mc.progression_store != null:
				var xp_r: Dictionary = mc.progression_store.record_kaiju_raid_victory(maxi(1, wps_broken), reward_xp)
				if mc.player != null and not mc.player.active_blueprint.is_empty():
					var active_sid := String(mc.player.active_blueprint.get("species_id", ""))
					if not active_sid.is_empty() and mc.progression_store.has_method("add_species_xp"):
						mc.progression_store.add_species_xp(active_sid, int(xp_r.get("xp_gained", reward_xp)))
				if mc.hud != null:
					mc.hud.show_toast("RAID CLEARED · +%d XP (%s) · %s" % [
						int(xp_r.get("xp_gained", reward_xp)),
						String(xp_r.get("rank_title", "SCOUT")),
						bname.to_upper(),
					], 4.5)
			elif mc.hud != null:
				mc.hud.show_toast("RAID CLEARED · %s · +%d XP" % [bname.to_upper(), reward_xp], 4.2)
		)
		mc.coop_boss.boss_weakpoint_broken.connect(func(wp_info: Dictionary, _bst: Dictionary):
			if mc == null:
				return
			mc._hitstop_timer = mc._hitstop_counter_s
			if mc.player != null:
				mc.player.trigger_camera_zoom_punch(-8.5, 0.34, 0.78)
			var wp_pos: Vector3 = wp_info.get("world_pos", mc.coop_boss.get_boss_world_position() + Vector3(0.0, 6.0, 0.0))
			if mc.vfx_pool != null:
				mc.vfx_pool.spawn_kaiju_armor_shatter(wp_pos, Color(0.96, 0.74, 0.30))
			if mc.combat_overlay != null:
				mc.combat_overlay.spawn_damage_popup(wp_pos + Vector3(0.0, 0.8, 0.0), 0, "break", "WEAKPOINT SHATTERED · 2X!")
				mc.combat_overlay.register_style_bonus(220.0, "WEAKPOINT SHATTER!")
			if mc.audio_engine != null:
				mc.audio_engine.play_boss_part_break()
				mc.audio_engine.set_raid_music_phase(3)
			if mc.quest_store != null:
				mc.quest_store.record_world_event("weakpoint_break", {"city_id": mc.active_city_id, "weakpoint_id": String(wp_info.get("id", ""))})
			if mc.combat_overlay != null:
				mc.combat_overlay.push_callout("%s SHATTERED" % String(wp_info.get("label", "ARMOR")).to_upper(), "2X", DS.Tone.BREAK)
		)
		mc.coop_boss.raid_group_photo_requested.connect(mc._enter_raid_group_photo_mode)

	# 6. 3-Phase Community Event Signals
	if mc.community_event != null:
		mc.community_event.rally_allies_requested.connect(func(bpos: Vector3, _cid: String):
			if mc == null:
				return
			var active_t: NPCTrainersCls = mc._get_active_city_trainers()
			if active_t != null:
				var rec_ids: Array = mc.progression_store.get_recruited_raid_allies() if mc.progression_store != null else []
				var ally_cnt: int = active_t.start_raid_ally_rally(bpos, rec_ids)
				var total_allies: int = ally_cnt + (mc.squad_ai.get_deployed_count() if mc.squad_ai != null else 1) + mc.remote_peers.size()
				if mc.coop_boss != null:
					mc.coop_boss.set_allies_on_field_count(total_allies)
		)
		mc.community_event.event_phase_changed.connect(func(phase_name: String, _cid: String, bname: String):
			if mc == null:
				return
			if phase_name == "IDLE":
				var active_t: NPCTrainersCls = mc._get_active_city_trainers()
				if active_t != null:
					active_t.end_raid_ally_rally()
				if mc.audio_engine != null:
					mc.audio_engine.set_raid_music_phase(0)
				if mc.hud != null:
					mc.hud.clear_priority_banner("kaiju_raid")
				mc._update_camera_framing_for_state()
			elif phase_name == "RALLY":
				if mc.hud != null:
					var b_pos_r: Vector3 = mc.coop_boss.get_boss_world_position() if mc.coop_boss != null else Vector3(0.0, 0.0, -4.0)
					mc.hud.show_priority_banner(
						"kaiju_raid",
						"raid",
						bname.to_upper(),
						_rally_detail(),
						"G",
						"TRACK",
						"X",
						"ENGAGE",
						maxf(12.0, float(mc.community_event.get_rally_hud_state().get("seconds_left", 12)) + 1.0),
						{"id": "raid_rally", "title": bname.to_upper(), "mode_kind": "raid", "world_pos": b_pos_r, "active": true}
					)
				mc._update_camera_framing_for_state()
			elif phase_name == "ACTIVE_RAID":
				mc._update_camera_framing_for_state()
		)
		mc.community_event.rally_hud_changed.connect(func():
			# The event publishes its countdown; the HUD alert draws it. No panel of its own.
			if mc != null and mc.hud != null and bool(mc.community_event.get_rally_hud_state().get("active", false)):
				mc.hud.set_priority_banner_detail("kaiju_raid", _rally_detail())
		)
		mc.community_event.group_photo_mode_requested.connect(func(_center: Vector3):
			if mc != null:
				mc._enter_raid_group_photo_mode()
		)


func toggle_or_spawn_coop_boss() -> void:
	if mc.coop_boss == null:
		return
	if mc.community_event != null and mc.community_event.get_phase() == CommunityEventCls.EventPhase.RALLY:
		mc.community_event.trigger_raid_now(true)
		return
	if mc.coop_boss.is_boss_active() or (mc.community_event != null and mc.community_event.is_event_active()):
		if mc.community_event != null:
			mc.community_event.cancel_event()
		if mc.coop_boss.is_boss_active():
			mc.coop_boss.despawn_boss()
		var active_t: NPCTrainersCls = mc._get_active_city_trainers()
		if active_t != null:
			active_t.end_raid_ally_rally()
		if mc.mobile_touch_controls != null:
			mc.mobile_touch_controls.set_raid_active(false)
		mc._update_camera_framing_for_state()
		if mc.hud != null:
			mc.hud.show_toast("KAIJU COMMUNITY EVENT DISMISSED", 2.0)
	else:
		if mc.community_event != null:
			mc.community_event.start_community_event(mc.active_city_id, true, true)
		else:
			mc.coop_boss.spawn_boss_for_city(mc.active_city_id, true)
		mc._update_camera_framing_for_state()


func trigger_nearby_npc_interaction() -> void:
	if mc.player == null:
		return
	if (mc.trainer_duel != null and mc.trainer_duel.is_duel_active()) or (mc.pvp_match != null and mc.pvp_match.is_match_active()):
		return
	# Interactive Regional Curiosity Props take priority when standing right next to one!
	if mc.has_method("try_interact_nearest_curiosity_prop"):
		var cur_res: Dictionary = mc.call("try_interact_nearest_curiosity_prop", mc.player.global_position, "")
		if bool(cur_res.get("triggered", false)):
			return
	# Live Room PvP: challenge a nearby connected human peer with [F]!
	var near_peer: RemotePeerCls = mc._get_nearest_remote_peer(mc.player.global_position, 9.0)
	if near_peer != null and mc.pvp_match != null and mc.room_client != null and mc.room_client.is_connected_to_room():
		var c_center: Vector3 = mc.battle_court.court_center if mc.battle_court != null else Vector3(0.0, 0.0, 12.0)
		var c_rad: float = mc.battle_court.court_radius_m if mc.battle_court != null else 9.5
		mc.pvp_match.challenge_peer(near_peer.peer_id, mc.active_city_id, c_center, c_rad)
		if mc.audio_engine != null:
			mc.audio_engine.play_ui_sfx("map_pulse")
		return
	var active_t: NPCTrainersCls = mc._get_active_city_trainers()
	if active_t == null:
		return
	var near_t := active_t.get_nearest_interactable_trainer(mc.player.global_position, 9.0)
	if near_t.is_empty():
		return
	var tid := String(near_t.get("trainer_id", ""))
	if mc.npc_dialogue_overlay != null and not tid.is_empty():
		var info: Dictionary = active_t.get_trainer_dialogue_info(tid)
		var qinfo: Dictionary = mc.quest_store.get_quest_for_npc(tid) if mc.quest_store != null else {}
		var is_rec: bool = mc.progression_store.is_raid_ally_recruited(tid) if mc.progression_store != null else false
		var raid_on: bool = (mc.coop_boss != null and mc.coop_boss.is_boss_active()) or (mc.community_event != null and mc.community_event.is_event_active())
		if mc.combat_overlay != null and mc.combat_overlay.has_method("clear_interact_focus_target"):
			mc.combat_overlay.clear_interact_focus_target()
		# v7 3D Over-the-Shoulder Interaction Focus Pull + real Metal 4.0 DOF Bokeh on the NPC!
		var npc_pos: Vector3 = near_t.get("pos", mc.player.global_position + Vector3(0.0, 0.0, -2.5)) as Vector3
		if active_t.has_method("set_trainer_dialogue_focus"):
			var frozen_p: Vector3 = active_t.set_trainer_dialogue_focus(tid, true, mc.player.global_position)
			if frozen_p != Vector3.ZERO:
				npc_pos = frozen_p
		if mc.player != null and mc.player.has_method("enter_interaction_focus"):
			mc.player.enter_interaction_focus(npc_pos, float(near_t.get("height_m", 1.72)), 38.5)
		if mc.optical_companion_3d != null:
			mc.optical_companion_3d.set_mood("listening")
			mc.optical_companion_3d.set_look_target(npc_pos + Vector3(0.0, 1.42, 0.0), true)
		mc.npc_dialogue_overlay.open_for_npc(info, qinfo, is_rec, raid_on)
		mc._apply_play_hud_visibility()
		mc._sync_player_controls_for_modals()
		if mc.audio_engine != null:
			mc.audio_engine.play_dialogue_sfx("open")
		return
	trigger_nearby_trainer_duel()


func trigger_nearby_trainer_duel() -> void:
	var active_t: NPCTrainersCls = mc._get_active_city_trainers()
	if mc.trainer_duel == null or active_t == null or mc.player == null or mc.trainer_duel.is_duel_active():
		return
	mc.trainer_duel.bind_npc_trainers(active_t)
	var duel_res: Dictionary = mc.trainer_duel.start_duel_with_nearest(mc.player.global_position, active_t, 9.0)
	if not bool(duel_res.get("accepted", false)):
		var res := active_t.start_spar_with_nearest(mc.player.global_position)
		if not res.is_empty() and mc.hud != null:
			mc.hud.show_toast("FRIENDLY SPAR WITH %s & %s!" % [
				String(res.get("trainer_name", "TRAINER")).to_upper(),
				String(res.get("species_name", "SCANMON")).to_upper(),
			], 2.8)


func compute_live_combat_context_flags(caster_pos: Vector3, _fwd: Vector3, _slot: String) -> int:
	var surface_flags: int = 0
	var props_dict: Dictionary = mc._get_active_world_props_dict()
	for pid in props_dict.keys():
		var wp: WorldPropCls = props_dict[pid]
		if wp.sim_node == null or wp.sim_node.material_mask == 0:
			continue
		var d_sq: float = Vector2(wp.global_position.x - caster_pos.x, wp.global_position.z - caster_pos.z).length_squared()
		var reach: float = wp.radius_m + 5.5
		if d_sq <= reach * reach:
			if (wp.sim_node.material_mask & RG.MAT_CONDUCTIVE_WET) != 0:
				surface_flags |= DAGExec.FLAG_SURFACE_WET
			if (wp.sim_node.material_mask & RG.MAT_FERROUS) != 0:
				surface_flags |= DAGExec.FLAG_SURFACE_METALLIC
	if mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		return mc.trainer_duel.get_ability_context_flags(surface_flags)
	if mc.rival != null:
		return mc.rival.get_ability_context_flags(surface_flags)
	return surface_flags


func on_player_combo_hit_landed(combo_step: int, is_counter: bool, world_pos: Vector3) -> void:
	var fwd := Vector3(sin(mc.player._facing_yaw), 0.0, cos(mc.player._facing_yaw)) if mc.player != null else Vector3.FORWARD
	var col := Color(0.45, 0.96, 1.0) if is_counter else Color(1.0, 0.84, 0.46)
	mc.vfx_pool.spawn_slash_arc(world_pos, fwd, col, combo_step)
	if is_counter:
		mc.vfx_pool.spawn_coherence_break_burst(world_pos, Color(0.45, 0.96, 1.0))
	if mc.audio_engine != null:
		if is_counter:
			mc.audio_engine.play_reaction_sfx("counter_strike")
		else:
			mc.audio_engine.play_combo_hit(combo_step, combo_step >= 3)


func on_perfect_dodge_slowmo_requested(duration_s: float, time_scale: float) -> void:
	Engine.time_scale = clampf(time_scale, 0.20, 1.0)
	mc._slowmo_end_usec = Time.get_ticks_usec() + int(duration_s * 1_000_000.0)
	if mc.combat_overlay != null:
		mc.combat_overlay.trigger_perfect_dodge_flash(2.2)


func on_player_ability_dag_executed(exec_dict: Dictionary) -> void:
	var origin: Vector3 = exec_dict.get("origin", mc.player.global_position)
	var caster_pos: Vector3 = exec_dict.get("caster_position", mc.player.global_position)
	var forward: Vector3 = exec_dict.get("forward", Vector3.FORWARD)
	var primary_channel: String = String(exec_dict.get("primary_channel", "Kinetic"))
	var range_m: float = float(exec_dict.get("range_m", 4.0))
	var radius_m: float = float(exec_dict.get("radius_m", 2.4))
	var label: String = String(exec_dict.get("combo_label", exec_dict.get("display_name", "Ability")))
	var coh_dmg_milli: int = int(exec_dict.get("coherence_damage_milli", 10000))
	var poi_dmg_milli: int = int(exec_dict.get("poise_damage_milli", 15000))
	var kb_mm: int = int(exec_dict.get("knockback_mm", 2000))
	var combo_step: int = int(exec_dict.get("combo_step", 0))
	var is_counter: bool = bool(exec_dict.get("is_counter_strike", false))
	var hitstop_kind: String = String(exec_dict.get("hitstop_kind", "light"))
	var surface_tags: Array = exec_dict.get("applied_surface_tags", [])
	var emitted_stimuli: Array = exec_dict.get("emitted_stimuli", [])

	mc._combat_activity_timer = 6.5
	mc._combat_focus_pos = origin
	mc.platform_bridge.trigger_haptic("heavy" if (is_counter or combo_step >= 3) else "light")

	if mc.room_client != null and mc.room_client.is_connected_to_room():
		mc.room_client.send_ability_event(origin, forward, primary_channel, label, radius_m, int(exec_dict.get("max_magnitude_milli", 2800)))

	# Elemental hits can also trigger nearby city Curiosity Props!
	if mc.has_method("try_interact_nearest_curiosity_prop"):
		mc.call("try_interact_nearest_curiosity_prop", origin, primary_channel, radius_m + 2.8)

	# 1. Sculpted-Mesh Channel / Data-Driven VFX Recipe & Studio Audio
	var ability_vfx_recipe: Dictionary = {}
	var exec_slot := String(exec_dict.get("slot", ""))
	if mc.player != null and not mc.player.active_blueprint.is_empty():
		var ab_list: Variant = mc.player.active_blueprint.get("abilities", [])
		if typeof(ab_list) == TYPE_ARRAY:
			for ab_v in (ab_list as Array):
				if typeof(ab_v) == TYPE_DICTIONARY and String((ab_v as Dictionary).get("slot", "")) == exec_slot:
					var rec_v: Variant = (ab_v as Dictionary).get("vfx_recipe", null)
					if typeof(rec_v) == TYPE_DICTIONARY:
						ability_vfx_recipe = rec_v as Dictionary
					break

	if not ability_vfx_recipe.is_empty():
		var recipe_res: Dictionary = mc.vfx_pool.spawn_from_vfx_recipe(caster_pos, forward, origin, ability_vfx_recipe, primary_channel)
		var r_hs_ms: int = int(recipe_res.get("hit_stop_ms", 0))
		if r_hs_ms > 0:
			mc._hitstop_timer = maxf(mc._hitstop_timer, float(r_hs_ms) / 1000.0)
	elif emitted_stimuli.is_empty():
		mc.vfx_pool.spawn_channel_ability_vfx(primary_channel, caster_pos, origin, radius_m)
	else:
		for st_d in emitted_stimuli:
			var ch: String = String(st_d.get("channel", primary_channel))
			mc.vfx_pool.spawn_channel_ability_vfx(ch, caster_pos, origin, radius_m)
	if mc.player != null:
		mc.player.trigger_directional_hit_nudge(forward, 0.14 if is_counter else 0.07)
	if mc.squad_ai != null:
		mc.squad_ai.register_external_elemental_prime(primary_channel, String(mc.player.active_blueprint.get("display_name", "Lead")) if mc.player != null else "Lead")
	if mc.audio_engine != null and combo_step == 0:
		mc.audio_engine.play_studio_move_sfx(primary_channel, String(exec_dict.get("slot", "core_1")), mc.player.active_blueprint)

	# 1B. Execute real physical 3D Ability Primitives
	var spatial_dispatch: Dictionary = {}
	if mc.spatial_sim != null:
		var sp_targets: Array[Node3D] = []
		for item in collect_spatial_combatants():
			if String(item.get("team_id", "")) != "player":
				var n: Node3D = item.get("node", null) as Node3D
				if n != null and is_instance_valid(n):
					sp_targets.append(n)
		spatial_dispatch = mc.spatial_sim.dispatch_ability_primitives(
			"player",
			"player",
			caster_pos,
			forward,
			exec_dict,
			sp_targets
		)
		var abs_mult: float = float(spatial_dispatch.get("absorb_bonus_mult", 1.0))
		if abs_mult > 1.01:
			coh_dmg_milli = int(round(float(coh_dmg_milli) * abs_mult))

	# 2. Direct Tier A Integer Damage
	var active_mat_fam: String = String(mc.player.active_blueprint.get("taxonomy", {}).get("dominant_material", "ceramic_mineral")) if mc.player != null else "ceramic_mineral"
	var deferred_to_projectile: bool = int(spatial_dispatch.get("projectiles_spawned", 0)) > 0
	if not deferred_to_projectile and mc.pvp_match != null and mc.pvp_match.is_local_combatant():
		var opp_pid: String = mc.pvp_match.get_opponent_peer_id()
		if mc.remote_peers.has(opp_pid) and is_instance_valid(mc.remote_peers[opp_pid]):
			var opp_av := mc.remote_peers[opp_pid] as RemotePeerCls
			var dist_pvp: float = Vector2(opp_av.global_position.x - origin.x, opp_av.global_position.z - origin.z).length()
			if dist_pvp <= radius_m + 2.4:
				var p_dmg: int = clampi(int(round(float(coh_dmg_milli) / 620.0)), 10, 36)
				var p_poi: int = clampi(int(round(float(poi_dmg_milli) / 680.0)), 10, 32)
				mc.pvp_match.report_local_hit(p_dmg, p_poi, primary_channel, label, "Impulse", caster_pos, opp_av.global_position)
				mc.vfx_pool.spawn_hit_burst(opp_av.global_position + Vector3(0.0, 0.85, 0.0), mc._channel_color(primary_channel))
				if mc.audio_engine != null:
					mc.audio_engine.play_material_hit(active_mat_fam, 0.80)
				mc._hitstop_timer = mc._hitstop_counter_s if is_counter else mc._hitstop_light_s
	if not deferred_to_projectile and mc.coop_boss != null and mc.coop_boss.is_boss_active():
		var bpos: Vector3 = mc.coop_boss.get_boss_world_position()
		var dist_boss: float = Vector2(bpos.x - origin.x, bpos.z - origin.z).length()
		if dist_boss <= radius_m + 3.4:
			var b_dmg: int = clampi(int(round(float(coh_dmg_milli) / 450.0)), 12, 140)
			var b_poise: int = clampi(int(round(float(poi_dmg_milli) / 500.0)), 8, 80)
			var b_res: Dictionary = mc.coop_boss.apply_local_hit(b_dmg, b_poise, primary_channel, mc._local_player_name)
			mc.vfx_pool.spawn_hit_burst(bpos + Vector3(0.0, 1.35, 0.0), mc._channel_color(primary_channel))
			if mc.audio_engine != null:
				mc.audio_engine.play_material_hit(active_mat_fam, 0.85)
			if mc.combat_overlay != null and bool(b_res.get("accepted", false)):
				var eff_d: int = maxi(1, int(b_res.get("effective_damage", b_dmg)))
				var pop_k := "counter" if bool(b_res.get("coop_chain", false)) or is_counter else ("crit" if combo_step >= 3 else "normal")
				var pop_l := "CO-OP CHAIN +25%!" if bool(b_res.get("coop_chain", false)) else ("COUNTER SHATTER!" if is_counter else label.to_upper())
				mc.combat_overlay.spawn_damage_popup(bpos + Vector3(0.0, 2.0, 0.0), eff_d, pop_k, pop_l)
				mc.combat_overlay.register_combo_hit(float(eff_d), 45.0 if bool(b_res.get("coop_chain", false)) else 20.0, pop_l)
			mc._hitstop_timer = mc._hitstop_counter_s if is_counter else mc._hitstop_medium_s
	if not deferred_to_projectile and mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		var opp: Node3D = mc.trainer_duel.get_opponent_node()
		if opp != null:
			var dist_opp: float = Vector2(opp.global_position.x - origin.x, opp.global_position.z - origin.z).length()
			if dist_opp <= radius_m + 1.8:
				var kb_dir_t: Vector3 = (opp.global_position - mc.player.global_position)
				kb_dir_t.y = 0.0
				var kb_mag_t: float = clampf(float(kb_mm) / 500.0, 2.5, 7.2)
				var kb_t := (kb_dir_t.normalized() * kb_mag_t) if kb_dir_t.length_squared() > 0.01 else (forward * kb_mag_t)
				var hit_res: Dictionary = mc.trainer_duel.apply_player_hit(coh_dmg_milli, poi_dmg_milli, kb_t, primary_channel, surface_tags, mc._channel_color(primary_channel))
				mc.vfx_pool.spawn_hit_burst(opp.global_position + Vector3(0.0, 0.72, 0.0), mc._channel_color(primary_channel))
				if mc.audio_engine != null:
					mc.audio_engine.play_material_hit(active_mat_fam, 0.72)
				if mc.combat_overlay != null:
					var dmg_t: int = maxi(1, int(hit_res.get("coherence_dmg", int(round(float(coh_dmg_milli) / 1000.0)))))
					var pop_k := "counter" if is_counter else ("crit" if combo_step >= 3 else "normal")
					var pop_l := "COUNTER SHATTER!" if is_counter else (label.to_upper() if combo_step >= 3 else "")
					mc.combat_overlay.spawn_damage_popup(opp.global_position + Vector3(0.0, 1.15, 0.0), dmg_t, pop_k, pop_l)
					mc.combat_overlay.register_combo_hit(float(dmg_t), 35.0 if is_counter else 0.0, pop_l)
				mc._hitstop_timer = mc._hitstop_counter_s if hitstop_kind == "counter" else (mc._hitstop_heavy_s if hitstop_kind == "heavy" else mc._hitstop_light_s)
	elif not deferred_to_projectile and mc.rival != null:
		var dist_rival: float = Vector2(mc.rival.global_position.x - origin.x, mc.rival.global_position.z - origin.z).length()
		if dist_rival <= radius_m + 1.6:
			var kb_dir: Vector3 = (mc.rival.global_position - mc.player.global_position)
			kb_dir.y = 0.0
			var kb_mag: float = clampf(float(kb_mm) / 500.0, 2.5, 7.2)
			var kb := (kb_dir.normalized() * kb_mag) if kb_dir.length_squared() > 0.01 else (forward * kb_mag)
			mc.rival.apply_dag_hit(coh_dmg_milli, poi_dmg_milli, kb, primary_channel, surface_tags, mc._channel_color(primary_channel))
			mc.vfx_pool.spawn_hit_burst(mc.rival.global_position + Vector3(0.0, 0.72, 0.0), mc._channel_color(primary_channel))
			if mc.audio_engine != null:
				mc.audio_engine.play_material_hit(active_mat_fam, 0.70)
			if mc.combat_overlay != null:
				var dmg_disp: int = maxi(1, int(round(float(coh_dmg_milli) / 1000.0)))
				var pop_kind := "counter" if is_counter else ("crit" if combo_step >= 3 else "normal")
				var pop_lbl := "COUNTER SHATTER!" if is_counter else (label.to_upper() if combo_step >= 3 else "")
				mc.combat_overlay.spawn_damage_popup(mc.rival.global_position + Vector3(0.0, 1.15, 0.0), dmg_disp, pop_kind, pop_lbl)
				mc.combat_overlay.register_combo_hit(float(dmg_disp), 35.0 if is_counter else 0.0, pop_lbl)
			match hitstop_kind:
				"counter":
					mc._hitstop_timer = mc._hitstop_counter_s
				"heavy":
					mc._hitstop_timer = mc._hitstop_heavy_s
				"medium":
					mc._hitstop_timer = mc._hitstop_medium_s
				_:
					mc._hitstop_timer = mc._hitstop_light_s

	# 3. Dispatch ALL DAG-emitted physical channel stimuli into Tier A Reaction Graph
	if mc.has_method("try_interact_nearest_curiosity_prop"):
		mc.call("try_interact_nearest_curiosity_prop", origin, primary_channel, maxf(3.2, radius_m + 1.8))
	var stimuli: Array[RG.ReactionStimulus] = []
	var all_props: Array[RG.PropNode] = mc._get_active_sim_props()
	var origin_x_mm: int = int(round(origin.x * 1000.0))
	var origin_z_mm: int = int(round(origin.z * 1000.0))
	var reach_mm: int = int(round((radius_m + range_m * 0.35) * 1000.0))

	for p in all_props:
		var dx: int = p.pos_x_mm - origin_x_mm
		var dz: int = p.pos_z_mm - origin_z_mm
		var eff_r: int = reach_mm + p.radius_mm
		if dx * dx + dz * dz <= eff_r * eff_r:
			if emitted_stimuli.is_empty():
				stimuli.append(RG.ReactionStimulus.new(p.id, primary_channel, int(exec_dict.get("max_magnitude_milli", 2800)), 0))
			else:
				for st_d in emitted_stimuli:
					stimuli.append(RG.ReactionStimulus.new(
						p.id,
						String(st_d.get("channel", primary_channel)),
						int(st_d.get("magnitude_milli", 2400)),
						0
					))

	if stimuli.is_empty():
		return

	var tick_result := RG.resolve_reaction_tick(all_props, stimuli, mc.sim_tick)
	var props_dict: Dictionary = mc._get_active_world_props_dict()
	for sp in tick_result.spawned_props:
		mc._spawn_active_puddle(sp)
	for pa in tick_result.props_after:
		if props_dict.has(pa.id):
			(props_dict[pa.id] as WorldPropCls).sync_from_sim(pa)
	if not tick_result.events.is_empty():
		process_reaction_events(tick_result)


func on_player_ability_dispatched(
	origin: Vector3,
	forward: Vector3,
	channel: String,
	magnitude_milli: int,
	range_m: float,
	radius_m: float,
	label: String
) -> void:
	on_player_ability_dag_executed({
		"ability_id": "direct_dispatch",
		"slot": "basic",
		"display_name": label,
		"origin": origin,
		"caster_position": mc.player.global_position if mc.player != null else origin,
		"forward": forward,
		"primary_channel": channel,
		"max_magnitude_milli": magnitude_milli,
		"range_m": range_m,
		"radius_m": radius_m,
		"coherence_damage_milli": 11000,
		"poise_damage_milli": 18000,
		"knockback_mm": 2200,
		"applied_surface_tags": [],
		"emitted_stimuli": [{"channel": channel, "magnitude_milli": magnitude_milli, "primitive": "Impulse", "node_id": "n1"}],
	})


func process_reaction_events(tick_result: RG.ReactionTickResult) -> void:
	var prev_pos: Vector3 = ((mc.player.global_position as Vector3) if mc.player != null else Vector3.ZERO) + Vector3(0.0, 0.72, 0.0)
	var headlines: PackedStringArray = []
	var props_dict: Dictionary = mc._get_active_world_props_dict()

	for ev in tick_result.events:
		var prop_pos: Vector3 = mc._get_prop_world_pos(ev.prop_id)
		if props_dict.has(ev.prop_id):
			(props_dict[ev.prop_id] as WorldPropCls).trigger_reaction_jolt()

		if mc.audio_engine != null:
			mc.audio_engine.play_reaction_sfx(ev.reaction_kind)
		if mc.quest_store != null:
			mc.quest_store.record_world_event("reaction", {"reaction_kind": ev.reaction_kind, "city_id": mc.active_city_id})

		if mc.room_client != null and mc.room_client.is_connected_to_room():
			mc.room_client.send_world_reaction_event(ev.prop_id, ev.reaction_kind, prop_pos, "ACTIVE", 600)

		match ev.reaction_kind:
			"HYDRANT_RUPTURE":
				mc.vfx_pool.spawn_hydrant_geyser(prop_pos, 2.4)
				mc.vfx_pool.spawn_water_spray(prop_pos, 12)
				mc.vfx_pool.spawn_shockwave_ring(prop_pos, Color(0.32, 0.80, 1.0), 4.2, 0.50)
				mc.platform_bridge.trigger_haptic("hydrant_rupture")
				mc.player.add_camera_trauma(0.55)
				mc._hitstop_timer = mc._hitstop_heavy_s
				headlines.append("HYDRANT RUPTURE -> WET PUDDLE!")
				if mc.combat_overlay != null:
					mc.combat_overlay.spawn_damage_popup(prop_pos + Vector3(0.0, 1.4, 0.0), 0, "reaction", "HYDRANT RUPTURE!")
					mc.combat_overlay.register_style_bonus(80.0, "HYDRANT RUPTURE!")
			"ELECTRIC_ARC_CHAIN":
				mc.vfx_pool.spawn_electric_arc(prev_pos, prop_pos + Vector3(0.0, 0.85, 0.0), 0.48)
				mc.vfx_pool.spawn_hit_burst(prop_pos + Vector3(0.0, 0.85, 0.0), Color(0.42, 0.94, 1.0))
				mc.vfx_pool.spawn_burst(prop_pos + Vector3(0.0, 0.6, 0.0), Color(0.42, 0.92, 1.0), 5, 3.8)
				mc.platform_bridge.trigger_haptic("electric_chain")
				if headlines.size() < 2 and not headlines.has("ELECTRIC ARC"):
					headlines.append("ELECTRIC ARC")
				if mc.combat_overlay != null:
					mc.combat_overlay.spawn_damage_popup(prop_pos + Vector3(0.0, 1.3, 0.0), 0, "reaction", "ARC CHAIN x%d!" % maxi(1, ev.hop))
					mc.combat_overlay.register_style_bonus(65.0, "ARC CHAIN!")
			"STEAM_QUENCH":
				mc.vfx_pool.spawn_steam_plume(prop_pos, 5)
				mc.vfx_pool.spawn_thermal_wave(prop_pos, 3.2, 0.45)
				headlines.append("STEAM QUENCH!")
				if mc.combat_overlay != null:
					mc.combat_overlay.spawn_damage_popup(prop_pos + Vector3(0.0, 1.2, 0.0), 0, "reaction", "STEAM QUENCH!")
			"BRITTLE_SHATTER", "THERMAL_SHOCK_SHATTER", "ACOUSTIC_SHATTER":
				mc.vfx_pool.spawn_burst(prop_pos, Color("#CFC6B8"), 10, 5.2)
				mc.vfx_pool.spawn_hit_burst(prop_pos + Vector3(0.0, 0.5, 0.0), Color(1.0, 0.72, 0.35))
				if ev.reaction_kind == "THERMAL_SHOCK_SHATTER":
					mc.vfx_pool.spawn_thermal_wave(prop_pos, 3.6, 0.50)
				mc._hitstop_timer = mc._hitstop_heavy_s
				headlines.append(ev.reaction_kind.replace("_", " ") + "!")
				if mc.combat_overlay != null:
					mc.combat_overlay.spawn_damage_popup(prop_pos + Vector3(0.0, 1.2, 0.0), 0, "reaction", "SHATTER!")
			"THERMAL_IGNITE":
				mc.vfx_pool.spawn_thermal_wave(prop_pos, 3.6, 0.52)
				headlines.append("THERMAL IGNITE!")
			"RESONANT_STRIKE", "ACOUSTIC_RESONATE":
				mc.vfx_pool.spawn_acoustic_rings(prop_pos, 5.8)
				headlines.append("BRONZE RESONANCE!")
				if mc.combat_overlay != null:
					mc.combat_overlay.spawn_damage_popup(prop_pos + Vector3(0.0, 1.4, 0.0), 0, "reaction", "BRONZE RESONANCE!")
			"OPTICAL_REFLECT":
				mc.vfx_pool.spawn_optical_beam(prev_pos, prop_pos + Vector3(0.0, 0.85, 0.0), 0.50)
				headlines.append("OPTICAL REFRACTION!")
			_:
				mc.vfx_pool.spawn_burst(prop_pos, mc._channel_color(ev.channel), 4, 3.2)

		prev_pos = prop_pos + Vector3(0.0, 0.85, 0.0)

		if mc.rival != null and ev.damage_bonus_milli > 0:
			var d_rival: float = Vector2(mc.rival.global_position.x - prop_pos.x, mc.rival.global_position.z - prop_pos.z).length()
			if d_rival <= 6.5:
				var bonus_hp_milli: int = ev.damage_bonus_milli * 10
				var bonus_poise_milli: int = ev.damage_bonus_milli * 21
				if ev.channel == "Electric":
					mc.vfx_pool.spawn_electric_arc(prop_pos + Vector3(0.0, 0.85, 0.0), mc.rival.global_position + Vector3(0.0, 0.65, 0.0), 0.52)
				mc.rival.apply_dag_hit(bonus_hp_milli, bonus_poise_milli, Vector3.ZERO, ev.channel, [], mc._channel_color(ev.channel))
				if mc.combat_overlay != null:
					var b_disp := maxi(1, int(round(float(bonus_hp_milli) / 1000.0)))
					mc.combat_overlay.spawn_damage_popup(mc.rival.global_position + Vector3(0.25, 1.35, 0.0), b_disp, "reaction", ev.channel.to_upper() + "!")
					mc.combat_overlay.register_combo_hit(float(b_disp), 45.0, "")

	if not headlines.is_empty():
		mc.hud.show_toast(" · ".join(headlines), 2.8)


func collect_live_combat_targets() -> Array:
	var targets: Array = []
	if mc.coop_boss != null and mc.coop_boss.is_boss_active():
		var opp_b: Node3D = mc.coop_boss.get_opponent_node()
		if opp_b != null:
			targets.append(opp_b)
	if mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		for n in mc.trainer_duel.get_alive_opponent_nodes():
			if n != null and is_instance_valid(n):
				targets.append(n)
	elif mc.rival != null and is_instance_valid(mc.rival) and mc.player != null:
		if mc.rival.is_actively_hostile() and mc.player.global_position.distance_to(mc.rival.global_position) <= 22.0:
			targets.append(mc.rival)
	return targets


func resolve_focus_target_node() -> Node3D:
	if mc.coop_boss != null and mc.coop_boss.is_boss_active():
		return mc.coop_boss.get_opponent_node()
	if mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		return mc.trainer_duel.get_opponent_node()
	if mc.player != null and mc.player.is_locked_on():
		return mc.player.get_lock_on_target()
	return mc.rival


func resolve_focus_target_pos() -> Vector3:
	var n := resolve_focus_target_node()
	if n != null and is_instance_valid(n):
		return n.global_position
	if mc.player != null:
		return mc.player.global_position + Vector3(sin(mc.player._facing_yaw), 0.0, cos(mc.player._facing_yaw)) * 5.0
	return Vector3.ZERO


func on_squad_ability_fired(
	_slot_idx: int,
	species_name: String,
	origin: Vector3,
	forward: Vector3,
	channel: String,
	damage_milli: int,
	poise_milli: int,
	range_m: float,
	radius_m: float,
	ability_name: String,
	target_node: Node3D
) -> void:
	mc._combat_activity_timer = maxf(mc._combat_activity_timer, 5.5)
	mc._combat_focus_pos = origin
	var aim_pos: Vector3 = target_node.global_position if (target_node != null and is_instance_valid(target_node)) else (origin + forward * minf(range_m, 4.0))
	if mc.vfx_pool != null:
		mc.vfx_pool.mark_next_spawn_as_ally()
		var sq_recipe: Dictionary = mc.squad_ai.get_unit_vfx_recipe(_slot_idx, ability_name) if mc.squad_ai != null else {}
		mc.vfx_pool.spawn_channel_ability_vfx(channel, origin, aim_pos, radius_m, sq_recipe)

	if mc.coop_boss != null and mc.coop_boss.is_boss_active():
		var bpos: Vector3 = mc.coop_boss.get_boss_world_position()
		if Vector2(bpos.x - aim_pos.x, bpos.z - aim_pos.z).length() <= radius_m + 6.5:
			var b_dmg: int = clampi(int(round(float(damage_milli) / 520.0)), 14, 110)
			var b_poise: int = clampi(int(round(float(poise_milli) / 550.0)), 10, 65)
			var wp_id: String = mc.coop_boss.get_active_weakpoint_id()
			var b_res: Dictionary = mc.coop_boss.apply_local_hit(b_dmg, b_poise, channel, "%s (%s)" % [mc._local_player_name, species_name], wp_id)
			var hit_pt: Vector3 = mc.coop_boss.get_active_weakpoint_world_pos() if not wp_id.is_empty() else (bpos + Vector3(0.0, 5.5, 0.0))
			if mc.vfx_pool != null:
				mc.vfx_pool.spawn_hit_burst(hit_pt, mc._channel_color(channel))
			if mc.combat_overlay != null and bool(b_res.get("applied", false)):
				var eff_d: int = maxi(1, int(b_res.get("effective_damage", b_dmg)))
				mc.combat_overlay.spawn_damage_popup(hit_pt + Vector3(0.0, 0.6, 0.0), eff_d, "counter" if bool(b_res.get("coop_chain_triggered", false)) else "normal", "CO-OP CHAIN!" if bool(b_res.get("coop_chain_triggered", false)) else "")
				mc.combat_overlay.register_combo_hit(float(eff_d), 18.0, "")
	elif mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		var hit_res: Dictionary = mc.trainer_duel.apply_player_hit(damage_milli, poise_milli, forward * 3.0, channel, [], mc._channel_color(channel), aim_pos)
		if mc.vfx_pool != null:
			mc.vfx_pool.spawn_hit_burst(aim_pos + Vector3(0.0, 0.75, 0.0), mc._channel_color(channel))
		if mc.combat_overlay != null and bool(hit_res.get("hit", true)):
			var d_disp := maxi(1, int(hit_res.get("coherence_dmg", int(round(float(damage_milli) / 1000.0)))))
			mc.combat_overlay.spawn_damage_popup(aim_pos + Vector3(0.0, 1.15, 0.0), d_disp, "normal", "")
			mc.combat_overlay.register_combo_hit(float(d_disp), 12.0, "")
	elif mc.rival != null and is_instance_valid(mc.rival) and mc.rival.is_actively_hostile():
		if Vector2(mc.rival.global_position.x - aim_pos.x, mc.rival.global_position.z - aim_pos.z).length() <= radius_m + 3.2:
			mc.rival.apply_dag_hit(damage_milli, poise_milli, forward * 2.5, channel, [], mc._channel_color(channel))
			if mc.vfx_pool != null:
				mc.vfx_pool.spawn_hit_burst(mc.rival.global_position + Vector3(0.0, 0.72, 0.0), mc._channel_color(channel))
			if mc.combat_overlay != null:
				var d_r := maxi(1, int(round(float(damage_milli) / 1000.0)))
				mc.combat_overlay.spawn_damage_popup(mc.rival.global_position + Vector3(0.0, 1.15, 0.0), d_r, "normal", "")
				mc.combat_overlay.register_combo_hit(float(d_r), 10.0, "")

	var stimuli: Array[RG.ReactionStimulus] = []
	var all_props: Array[RG.PropNode] = mc._get_active_sim_props()
	var ox_mm: int = int(round(aim_pos.x * 1000.0))
	var oz_mm: int = int(round(aim_pos.z * 1000.0))
	var r_mm: int = int(round((radius_m + 1.8) * 1000.0))
	for p in all_props:
		var dx: int = p.pos_x_mm - ox_mm
		var dz: int = p.pos_z_mm - oz_mm
		var er: int = r_mm + p.radius_mm
		if dx * dx + dz * dz <= er * er:
			stimuli.append(RG.ReactionStimulus.new(p.id, channel, 2800, 0))
	if not stimuli.is_empty():
		var tick_res := RG.resolve_reaction_tick(all_props, stimuli, mc.sim_tick)
		var props_dict: Dictionary = mc._get_active_world_props_dict()
		for sp in tick_res.spawned_props:
			mc._spawn_active_puddle(sp)
		for pa in tick_res.props_after:
			if props_dict.has(pa.id):
				(props_dict[pa.id] as WorldPropCls).sync_from_sim(pa)
		if not tick_res.events.is_empty():
			process_reaction_events(tick_res)


func wire_city_trainers_raid_signals(trainers_mgr: NPCTrainersCls) -> void:
	if trainers_mgr == null:
		return
	var iid: int = trainers_mgr.get_instance_id()
	if mc._wired_city_trainers.has(iid):
		return
	mc._wired_city_trainers[iid] = true
	trainers_mgr.npc_raid_ally_attack.connect(func(ally_name: String, _sp_name: String, orig: Vector3, tgt: Vector3, ch: String, dmg: int, poise_d: int):
		if mc == null:
			return
		if mc.vfx_pool != null:
			mc.vfx_pool.spawn_channel_ability_vfx(ch, orig, tgt, 2.4)
		if mc.coop_boss != null and mc.coop_boss.is_boss_active():
			var wp_id: String = mc.coop_boss.get_active_weakpoint_id()
			mc.coop_boss.apply_local_hit(clampi(dmg, 12, 65), clampi(poise_d, 8, 35), ch, ally_name, wp_id)
			var hit_pt: Vector3 = mc.coop_boss.get_active_weakpoint_world_pos() if not wp_id.is_empty() else (mc.coop_boss.get_boss_world_position() + Vector3(0.0, 5.2, 0.0))
			if mc.vfx_pool != null:
				mc.vfx_pool.spawn_hit_burst(hit_pt, mc._channel_color(ch))
	)


func on_dialogue_duel_requested(trainer_id: String, squad_size: int) -> void:
	var active_t: NPCTrainersCls = mc._get_active_city_trainers()
	if mc.trainer_duel == null or active_t == null or mc.player == null:
		return
	if mc.npc_dialogue_overlay != null:
		mc.npc_dialogue_overlay.close_dialogue()
	mc._sync_player_controls_for_modals()
	mc.trainer_duel.bind_npc_trainers(active_t)
	var desired_sq: int = clampi(squad_size, 1, 3)
	if mc.squad_ai != null and mc.squad_ai.get_deployed_count() < desired_sq:
		mc.squad_ai.set_deployed_count(mini(desired_sq, mc.golden_blueprints.size()), mc.player.global_position, mc.player._facing_yaw)
	if desired_sq >= 2:
		mc.trainer_duel.start_squad_duel(trainer_id, active_t, desired_sq, mc.golden_blueprints, mc.player.global_position)
	else:
		mc.trainer_duel.start_duel(trainer_id, active_t, mc.player.global_position)
	if mc.audio_engine != null:
		mc.audio_engine.play_dialogue_sfx("select")


func on_dialogue_quest_action(_trainer_id: String, quest_id: String, action: String) -> void:
	if mc.audio_engine != null:
		mc.audio_engine.play_dialogue_sfx("select")
	if action == "open_scanner":
		if mc.npc_dialogue_overlay != null:
			mc.npc_dialogue_overlay.close_dialogue()
		mc.set_ui_screen(mc.SCREEN_SCAN, true)
		return
	if mc.quest_store != null and not quest_id.is_empty():
		mc.quest_store.accept_quest(quest_id)


func on_dialogue_recruit_ally(trainer_id: String) -> void:
	var active_t: NPCTrainersCls = mc._get_active_city_trainers()
	if active_t != null:
		active_t.set_trainer_recruited(trainer_id, true)
	if mc.progression_store != null:
		mc.progression_store.recruit_raid_ally(trainer_id)
	if mc.audio_engine != null:
		mc.audio_engine.play_quest_complete()
	if mc.hud != null:
		mc.hud.show_toast("RAID ALLY RECRUITED · JOINS THE NEXT KAIJU EVENT", 3.2)


func on_field_quest_completed(quest: Dictionary) -> void:
	var xp: int = int(quest.get("reward_xp", 100))
	var cos_id: String = String(quest.get("reward_cosmetic", ""))
	var pat_id: String = String(quest.get("reward_patina", ""))
	if mc.progression_store != null:
		mc.progression_store.add_resonance_xp(xp, "quest:%s" % String(quest.get("quest_id", "")))
		if mc.player != null and not mc.player.active_blueprint.is_empty():
			var active_sid := String(mc.player.active_blueprint.get("species_id", ""))
			if not active_sid.is_empty() and mc.progression_store.has_method("add_species_xp"):
				mc.progression_store.add_species_xp(active_sid, xp)
		if not cos_id.is_empty():
			mc.progression_store.unlock_cosmetic(cos_id)
		if not pat_id.is_empty():
			mc.progression_store.unlock_patina(pat_id)
		if mc.quest_store != null:
			mc.progression_store.save_quest_states(mc.quest_store.to_dict())
	mc._sync_hud_quest_tracker()
	if mc.audio_engine != null:
		mc.audio_engine.play_quest_complete()
	if mc.trainer_ctrl != null:
		mc.trainer_ctrl.trigger_cheer()
	if mc.hud != null:
		mc.hud.show_toast("QUEST COMPLETE · +%d XP · %s" % [xp, String(quest.get("title", "")).to_upper()], 4.2)


func collect_spatial_combatants() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if mc.player != null:
		out.append({
			"id": "player",
			"team_id": "player",
			"pos": mc.player.global_position,
			"radius": 0.95,
			"node": mc.player,
		})
	if mc.coop_boss != null and mc.coop_boss.is_boss_active():
		var boss_node: Node3D = mc.coop_boss.get_opponent_node()
		if boss_node != null and is_instance_valid(boss_node):
			out.append({
				"id": "coop_boss",
				"team_id": "enemy",
				"pos": mc.coop_boss.get_boss_world_position(),
				"radius": 3.4,
				"node": boss_node,
			})
	if mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		var opp: Node3D = mc.trainer_duel.get_opponent_node()
		if opp != null and is_instance_valid(opp):
			out.append({
				"id": "trainer_duel_opp",
				"team_id": "enemy",
				"pos": opp.global_position,
				"radius": 1.35,
				"node": opp,
			})
	if mc.pvp_match != null and mc.pvp_match.is_local_combatant():
		var opp_pid: String = mc.pvp_match.get_opponent_peer_id()
		if mc.remote_peers.has(opp_pid) and is_instance_valid(mc.remote_peers[opp_pid]):
			var opp_av := mc.remote_peers[opp_pid] as RemotePeerCls
			out.append({
				"id": "pvp:%s" % opp_pid,
				"team_id": "enemy",
				"pos": opp_av.global_position,
				"radius": 1.35,
				"node": opp_av,
			})
	if mc.rival != null and is_instance_valid(mc.rival):
		out.append({
			"id": "rival",
			"team_id": "enemy",
			"pos": mc.rival.global_position,
			"radius": 1.25,
			"node": mc.rival,
		})
	return out


func on_player_dash_slam_landed(world_pos: Vector3, radius_m: float, dash_kind_or_poise: Variant = "spring_vault") -> void:
	var poise_damage: int = 18
	if typeof(dash_kind_or_poise) == TYPE_INT or typeof(dash_kind_or_poise) == TYPE_FLOAT:
		poise_damage = maxi(1, int(dash_kind_or_poise))
	else:
		var dk: String = String(dash_kind_or_poise).to_lower()
		poise_damage = 24 if dk.contains("slam") or dk.contains("fortress") else 18
	if mc.vfx_pool != null:
		mc.vfx_pool.spawn_channel_ability_vfx("Kinetic", world_pos, world_pos, radius_m)
	if mc.audio_engine != null:
		mc.audio_engine.play_reaction_sfx("hit_heavy", -3.0)
	if mc.player != null:
		mc.player.add_camera_trauma(0.28)
	var poise_milli: int = poise_damage * 1000
	if mc.pvp_match != null and mc.pvp_match.is_local_combatant():
		var opp_pid: String = mc.pvp_match.get_opponent_peer_id()
		if mc.remote_peers.has(opp_pid) and is_instance_valid(mc.remote_peers[opp_pid]):
			var opp_av := mc.remote_peers[opp_pid] as RemotePeerCls
			if Vector2(opp_av.global_position.x - world_pos.x, opp_av.global_position.z - world_pos.z).length() <= radius_m + 1.2:
				mc.pvp_match.report_local_hit(14, poise_damage, "Kinetic", "Spring Vault Slam", "Impulse", world_pos, opp_av.global_position)
	elif mc.trainer_duel != null and mc.trainer_duel.is_duel_active():
		var opp: Node3D = mc.trainer_duel.get_opponent_node()
		if opp != null and Vector2(opp.global_position.x - world_pos.x, opp.global_position.z - world_pos.z).length() <= radius_m + 1.2:
			var kb := (opp.global_position - world_pos)
			kb.y = 0.0
			kb = kb.normalized() * 4.5 if kb.length_squared() > 0.01 else Vector3.FORWARD * 4.5
			mc.trainer_duel.apply_player_hit(11000, poise_milli, kb, "Kinetic", [], mc._channel_color("Kinetic"))
	elif mc.rival != null and is_instance_valid(mc.rival) and Vector2(mc.rival.global_position.x - world_pos.x, mc.rival.global_position.z - world_pos.z).length() <= radius_m + 1.2:
		var kb_r: Vector3 = (mc.rival.global_position as Vector3) - world_pos
		kb_r.y = 0.0
		kb_r = kb_r.normalized() * 4.5 if kb_r.length_squared() > 0.01 else Vector3.FORWARD * 4.5
		mc.rival.apply_dag_hit(11000, poise_milli, kb_r, "Kinetic", [], mc._channel_color("Kinetic"))


func route_spatial_damage_to_node(
	target_node: Node3D,
	coh_dmg_milli: int,
	poi_dmg_milli: int,
	channel: String,
	world_pos: Vector3,
	kb_vec: Vector3,
	source_kind: String
) -> void:
	if target_node == null or not is_instance_valid(target_node):
		return
	if mc.vfx_pool != null:
		mc.vfx_pool.spawn_hit_burst(world_pos + Vector3(0.0, 0.65, 0.0), mc._channel_color(channel))
	var active_mat_fam: String = String(mc.player.active_blueprint.get("taxonomy", {}).get("dominant_material", "ceramic_mineral")) if mc.player != null else "ceramic_mineral"
	if mc.coop_boss != null and mc.coop_boss.is_boss_active() and target_node == mc.coop_boss.get_opponent_node():
		var b_dmg: int = clampi(int(round(float(coh_dmg_milli) / 480.0)), 8, 120)
		var b_poi: int = clampi(int(round(float(poi_dmg_milli) / 520.0)), 6, 70)
		var b_res: Dictionary = mc.coop_boss.apply_local_hit(b_dmg, b_poi, channel, mc._local_player_name)
		if mc.combat_overlay != null and bool(b_res.get("accepted", false)):
			mc.combat_overlay.spawn_damage_popup(world_pos + Vector3(0.0, 1.6, 0.0), maxi(1, int(b_res.get("effective_damage", b_dmg))), "normal", "")
	elif mc.trainer_duel != null and mc.trainer_duel.is_duel_active() and target_node == mc.trainer_duel.get_opponent_node():
		var h_res: Dictionary = mc.trainer_duel.apply_player_hit(coh_dmg_milli, poi_dmg_milli, kb_vec, channel, [], mc._channel_color(channel))
		if mc.audio_engine != null:
			mc.audio_engine.play_material_hit(active_mat_fam, 0.68)
		if mc.combat_overlay != null:
			var d_t := maxi(1, int(h_res.get("coherence_dmg", int(round(float(coh_dmg_milli) / 1000.0)))))
			mc.combat_overlay.spawn_damage_popup(world_pos + Vector3(0.0, 1.1, 0.0), d_t, "crit" if source_kind == "projectile" else "normal", "")
	elif mc.pvp_match != null and mc.pvp_match.is_local_combatant() and target_node is RemotePeerCls:
		var peer_av := target_node as RemotePeerCls
		if peer_av.peer_id == mc.pvp_match.get_opponent_peer_id():
			var p_dmg: int = clampi(int(round(float(coh_dmg_milli) / 620.0)), 6, 36)
			var p_poi: int = clampi(int(round(float(poi_dmg_milli) / 680.0)), 6, 32)
			mc.pvp_match.report_local_hit(p_dmg, p_poi, channel, source_kind.capitalize(), source_kind, mc.player.global_position if mc.player != null else world_pos, world_pos)
	elif target_node == mc.rival and mc.rival != null and is_instance_valid(mc.rival):
		mc.rival.apply_dag_hit(coh_dmg_milli, poi_dmg_milli, kb_vec, channel, [], mc._channel_color(channel))
		if mc.audio_engine != null:
			mc.audio_engine.play_material_hit(active_mat_fam, 0.65)
		if mc.combat_overlay != null:
			mc.combat_overlay.spawn_damage_popup(world_pos + Vector3(0.0, 1.1, 0.0), maxi(1, int(round(float(coh_dmg_milli) / 1000.0))), "normal", "")


func on_spatial_projectile_hit(
	_owner_id: String,
	target_node: Node3D,
	damage_milli: int,
	poise_milli: int,
	channel: String,
	hit_pos: Vector3,
	was_reflected: bool
) -> void:
	var kb: Vector3 = (target_node.global_position - (mc.player.global_position as Vector3)) if (mc.player != null and target_node != null and is_instance_valid(target_node)) else Vector3.FORWARD
	kb.y = 0.0
	kb = kb.normalized() * (4.6 if was_reflected else 2.8) if kb.length_squared() > 0.01 else Vector3.FORWARD * 2.8
	route_spatial_damage_to_node(target_node, damage_milli, poise_milli, channel, hit_pos, kb, "projectile")


func on_spatial_zone_tick(
	_owner_id: String,
	target_node: Node3D,
	channel: String,
	_zone_kind: String,
	damage_milli: int,
	poise_milli: int,
	_slow_mult: float,
	zone_pos: Vector3
) -> void:
	route_spatial_damage_to_node(target_node, damage_milli, poise_milli, channel, zone_pos, Vector3.ZERO, "field_zone")


func on_spatial_tether_pull(_owner_id: String, target_node: Node3D, impulse: Vector3, channel: String) -> void:
	if target_node == null or not is_instance_valid(target_node):
		return
	if target_node == mc.rival and mc.rival != null:
		mc.rival.apply_dag_hit(4500, 9000, impulse, channel, [], mc._channel_color(channel))
	elif mc.trainer_duel != null and mc.trainer_duel.is_duel_active() and target_node == mc.trainer_duel.get_opponent_node():
		mc.trainer_duel.apply_player_hit(4500, 9000, impulse, channel, [], mc._channel_color(channel))


func on_spatial_barrier_event(_barrier_owner_id: String, _projectile_owner_id: String, channel: String, world_pos: Vector3, reflected: bool) -> void:
	if mc.vfx_pool != null:
		mc.vfx_pool.spawn_hit_burst(world_pos, mc._channel_color(channel))
	if mc.audio_engine != null:
		mc.audio_engine.play_reaction_sfx("hit_light", -2.0)
	if mc.combat_overlay != null and reflected:
		mc.combat_overlay.spawn_damage_popup(world_pos + Vector3(0.0, 0.6, 0.0), 0, "counter", "REFLECT!")


static func build_prism_specimen_blueprint(specimen_seq: int) -> Dictionary:
	return {
		"schema_version": "scanmon.blueprint.v1",
		"specimen_id": "spc_scanned_prismlens_%04d" % specimen_seq,
		"species_id": "species_prismlens",
		"display_name": "Prismlens",
		"taxonomy": {
			"rig_archetype": "floating_construct",
			"chassis_form": "PRISM",
			"taxonomic_order": "order_prismatic_facets",
			"dominant_material": "glass_crystalline",
			"match_zone": "core_match",
			"discovery_rarity_tier": "artisanal",
			"rarity_tier": "epic",
			"rarity_score": 79,
			"rarity_breakdown": {
				"real_world_scarcity": 76,
				"craftsmanship_complexity": 82,
				"material_preciousness": 84,
				"specimen_uniqueness": 74,
				"rationale": "Hand-cut borosilicate optical desk prism with crisp spectral dispersion.",
			},
			"is_first_discovery": false,
			"evolution_stage": 1,
		},
		"morphology": {
			"height_m": 0.96,
			"body_mode": "object_chassis",
			"face_archetype": "aperture_lens_iris",
			"limb_kit": "floating_orbit_parts",
			"blendshapes": {
				"torso_roundness": 0.34,
				"torso_elongation": 0.72,
				"limb_length_ratio": 0.64,
				"head_scale_ratio": 0.68,
				"crest_prominence": 0.86,
				"tail_volume": 0.42,
			},
			"modular_parts": {
				"head_crest": "shell:lumenfacet_crest",
				"back_shell": "shell:lumenfacet_torso",
				"tail_tip": "tail_crystal_spike",
				"eye_style": "eyes_amber_visor",
			},
		},
		"shader_uniforms": {
			"shader_variant": "glass_resonant",
			"albedo_primary_rgb": [0.43, 0.50, 0.95],
			"albedo_secondary_rgb": [0.85, 0.88, 1.0],
			"accent_rgb": [0.56, 0.83, 0.91],
			"roughness": 0.14,
			"metallic": 0.12,
			"rim_strength": 0.44,
			"sheen_weight": 0.12,
			"iridescence_weight": 0.88,
			"sss_weight": 0.34,
			"patina_wear": 0.08,
			"pattern_kind": "faceted",
			"pattern_scale": 5.4,
		},
		"personal_identity": {
			"temperament": "serene",
			"voice_timbre": "glass_harmonic",
			"voice_pitch_semitones": 2.40,
			"origin_quirk": "Splits morning plaza sunlight into twin periwinkle halos",
		},
		"combat_budget": {
			"total_pts": 1288,
			"stats_pts": 500,
			"passive_pts": 300,
			"abilities_pts": 488,
			"stats": {
				"coherence_max": 92,
				"poise_max": 88,
				"speed_rating": 116,
				"recovery_rating": 104,
				"capacity_rating": 100,
			},
			"passive_id": "passive_refractive_dispersion_halo",
			"rarity_tier": "epic",
			"rarity_passive_id": "trait_prismatic_synergy",
			"rarity_passive_label": "Prismatic Synergy",
			"rarity_passive_desc": "Optical hits prime Acoustic resonance, boosting dual-channel follow-ups by +14%.",
			"xp_curve_mult": 1.50,
			"evolution_stage": 1,
		},
		"abilities": [
			{
				"schema_version": "scanmon.ability.v1",
				"ability_id": "abl_prismlens_facet_tap",
				"slot": "basic",
				"display_name": "Facet Tap",
				"channel_tags": ["Kinetic", "Optical"],
				"envelope": {
					"targeting": {"mode": "melee_arc", "range_mm": 2600, "radius_mm": 1200, "arc_deg": 120},
					"timing_ticks": {"windup": 10, "active": 6, "recovery": 12, "cooldown": 45},
					"telegraph": {"visual_cue": "facet_flash", "audio_cue": "crystal_tink", "min_telegraph_ticks": 8},
					"stamina_cost": 12,
					"bypass_channels": [],
				},
				"dag": {"root_nodes": ["n1"], "nodes": [{"id": "n1", "parent_id": null, "primitive": "Impulse", "channel": "Kinetic", "magnitude_milli": 3000, "displacement_mm": 800, "duration_ticks": 6}]},
				"budget_audit": {"computed_cost_pts": 106, "validator_version": "scanmon.ability_validator.v1", "status": "APPROVED", "violations": []},
			},
			{
				"schema_version": "scanmon.ability.v1",
				"ability_id": "abl_prismlens_prism_ray",
				"slot": "core_1",
				"display_name": "Prism Ray",
				"channel_tags": ["Optical", "Acoustic"],
				"envelope": {
					"targeting": {"mode": "line_projectile", "range_mm": 8500, "radius_mm": 1000, "arc_deg": 30},
					"timing_ticks": {"windup": 14, "active": 10, "recovery": 14, "cooldown": 145},
					"telegraph": {"visual_cue": "prism_align", "audio_cue": "glass_hum", "min_telegraph_ticks": 12},
					"stamina_cost": 22,
					"bypass_channels": [],
				},
				"dag": {"root_nodes": ["n1"], "nodes": [{"id": "n1", "parent_id": null, "primitive": "Projectile", "channel": "Optical", "magnitude_milli": 3400, "displacement_mm": 1000, "duration_ticks": 16}]},
				"budget_audit": {"computed_cost_pts": 122, "validator_version": "scanmon.ability_validator.v1", "status": "APPROVED", "violations": []},
			},
			{
				"schema_version": "scanmon.ability.v1",
				"ability_id": "abl_prismlens_refract_step",
				"slot": "core_2",
				"display_name": "Refract Step",
				"channel_tags": ["Optical"],
				"envelope": {
					"targeting": {"mode": "dash_vector", "range_mm": 5200, "radius_mm": 1300, "arc_deg": 60},
					"timing_ticks": {"windup": 10, "active": 10, "recovery": 14, "cooldown": 150},
					"telegraph": {"visual_cue": "mirror_blur", "audio_cue": "prism_shimmer", "min_telegraph_ticks": 8},
					"stamina_cost": 18,
					"bypass_channels": ["Acoustic"],
				},
				"dag": {"root_nodes": ["n1"], "nodes": [{"id": "n1", "parent_id": null, "primitive": "DashMod", "channel": "Optical", "magnitude_milli": 2100, "displacement_mm": 3600, "duration_ticks": 10}]},
				"budget_audit": {"computed_cost_pts": 116, "validator_version": "scanmon.ability_validator.v1", "status": "APPROVED", "violations": []},
			},
			{
				"schema_version": "scanmon.ability.v1",
				"ability_id": "abl_prismlens_harmonic_flare",
				"slot": "signature",
				"display_name": "Harmonic Flare",
				"channel_tags": ["Optical", "Acoustic"],
				"envelope": {
					"targeting": {"mode": "point_aoe", "range_mm": 6200, "radius_mm": 3400, "arc_deg": 360},
					"timing_ticks": {"windup": 22, "active": 14, "recovery": 18, "cooldown": 265},
					"telegraph": {"visual_cue": "triple_prism_align", "audio_cue": "crystal_crescendo", "min_telegraph_ticks": 18},
					"stamina_cost": 34,
					"bypass_channels": [],
				},
				"dag": {"root_nodes": ["n1"], "nodes": [{"id": "n1", "parent_id": null, "primitive": "FieldZone", "channel": "Acoustic", "magnitude_milli": 4500, "displacement_mm": 1500, "duration_ticks": 90}]},
				"budget_audit": {"computed_cost_pts": 144, "validator_version": "scanmon.ability_validator.v1", "status": "APPROVED", "violations": []},
			},
		],
		"origin_swatch_card": {
			"generic_origin_label": "chamfered borosilicate desk prism",
			"material_tags": ["glass_crystalline"],
			"swatch_hex_colors": ["#6D7FF2", "#D9E0FF", "#8FD3E8"],
			"contour_kind": "faceted_prism_silhouette",
		},
	}
