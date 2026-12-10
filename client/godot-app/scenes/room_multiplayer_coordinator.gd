class_name RoomMultiplayerCoordinator
extends RefCounted
## Real-Time Shared Room, Peer Avatar Sync, Live Shell Streaming & Room PvP Coordinator ().
##
## Extracted from `MainController` so room networking, shell hot-swapping, and
## authoritative Battle Court PvP orchestration live in one focused module.

const RemotePeerCls = preload("res://net/remote_peer_avatar.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const PortraitRendererCls = preload("res://creatures/creature_portrait_renderer.gd")

var mc: Node = null


func _init(controller: Node) -> void:
	mc = controller


func dispose() -> void:
	mc = null


func wire_room_and_pvp_signals() -> void:
	if mc == null:
		return
	if mc.pvp_match != null:
		mc.pvp_match.pvp_callout.connect(func(msg: String, _accent: Color):
			if mc != null and mc.hud != null and mc.current_ui_screen == mc.SCREEN_PLAY:
				mc.hud.show_toast(msg, 3.6)
		)
		mc.pvp_match.pvp_challenge_prompt_changed.connect(func(ch: Dictionary):
			if mc == null or mc.hud == null:
				return
			if ch.is_empty():
				mc.hud.clear_priority_banner("pvp_invite")
			else:
				var cname := String(ch.get("challenger_name", "SCOUT")).to_upper()
				mc.hud.show_priority_banner(
					"pvp_invite",
					"pvp",
					"DUEL CHALLENGE · %s" % cname,
					"Battle Court 1 v 1",
					"Y",
					"ACCEPT",
					"X",
					"DECLINE",
					20.0,
					ch
				)
		)
		mc.pvp_match.pvp_match_activated.connect(on_pvp_match_activated)
		mc.pvp_match.pvp_match_updated.connect(on_pvp_match_updated)
		mc.pvp_match.pvp_match_finished.connect(on_pvp_match_finished)

	if mc.room_lobby_overlay != null:
		mc.room_lobby_overlay.join_room_requested.connect(on_join_room_requested)
		mc.room_lobby_overlay.leave_room_requested.connect(on_leave_room_requested)
		mc.room_lobby_overlay.challenge_pvp_requested.connect(on_challenge_pvp_peer)
		mc.room_lobby_overlay.summon_raid_requested.connect(on_summon_raid_with_peer)
		mc.room_lobby_overlay.warp_to_peer_requested.connect(on_warp_to_peer)
		mc.room_lobby_overlay.close_requested.connect(func():
			if mc == null:
				return
			if mc.room_lobby_overlay != null:
				mc.room_lobby_overlay.close_overlay()
			mc._sync_player_controls_for_modals()
		)

	if mc.room_client != null:
		mc.room_client.room_connected.connect(on_room_connected)
		mc.room_client.room_disconnected.connect(on_room_disconnected)
		mc.room_client.peer_joined.connect(on_room_peer_joined)
		mc.room_client.peer_state_updated.connect(on_room_peer_state_updated)
		mc.room_client.peer_blueprint_updated.connect(on_room_peer_blueprint_updated)
		mc.room_client.peer_hatched.connect(on_room_peer_hatched)
		mc.room_client.peer_ability_received.connect(on_room_peer_ability_received)
		mc.room_client.peer_world_reaction_received.connect(on_room_peer_world_reaction_received)
		mc.room_client.peer_emote_received.connect(on_room_peer_emote_received)
		mc.room_client.peer_left.connect(on_room_peer_left)
		mc.room_client.peer_trainer_updated.connect(on_room_peer_trainer_updated)
		mc.room_client.boss_weakpoint_broken_received.connect(func(ev: Dictionary):
			if mc != null and mc.coop_boss != null:
				mc.coop_boss.apply_network_weakpoint_broken(ev)
		)
		mc.room_client.species_shell_ready.connect(on_species_shell_ready)
		mc.room_client.shell_asset_downloaded.connect(on_shell_asset_downloaded)
		mc.room_client.splat_postcard_shared.connect(mc._on_splat_postcard_shared)
		mc.room_client.splat_postcard_downloaded.connect(mc._on_splat_postcard_downloaded)
		mc.room_client.world_quests_synced.connect(func(payload: Dictionary):
			if mc != null and mc.quest_store != null and mc.quest_store.load_catalog_from_gateway_json(payload):
				mc._sync_hud_quest_tracker()
		)
		mc.room_client.species_evolutions_synced.connect(func(sid: String, payload: Dictionary):
			if mc != null and mc.progression_store != null:
				var ref_bp: Dictionary = {}
				for bp_v in mc.golden_blueprints:
					if typeof(bp_v) == TYPE_DICTIONARY and String((bp_v as Dictionary).get("species_id", "")) == sid:
						ref_bp = bp_v as Dictionary
						break
				mc.progression_store.register_server_evolutions(sid, payload, ref_bp)
		)
		mc.room_client.latency_updated.connect(func(_rtt: int): refresh_room_lobby_peers())
		mc.room_client.auth_rejected.connect(func(reason: String):
			if mc == null:
				return
			for fp in _get_fireteam_panels():
				fp.show_auth_error(reason)
			if mc.hud != null:
				mc.hud.show_toast("ROOM AUTH FAILED: %s" % reason.to_upper(), 3.6)
		)


func _get_fireteam_panels() -> Array:
	var out: Array = []
	if mc == null:
		return out
	if mc.room_lobby_overlay != null:
		out.append(mc.room_lobby_overlay)
	if mc.director_overlay != null and mc.director_overlay.get_fireteam_panel() != null:
		out.append(mc.director_overlay.get_fireteam_panel())
	return out


func on_challenge_pvp_peer(peer_id: String, peer_name: String) -> void:
	if mc == null:
		return
	if mc.room_lobby_overlay != null and mc.room_lobby_overlay.visible:
		mc.room_lobby_overlay.close_overlay()
		mc._sync_player_controls_for_modals()
	if mc.pvp_match != null and mc.room_client != null and mc.room_client.is_connected_to_room():
		var court_c: Vector3 = mc.battle_court.global_position if (mc.battle_court != null and is_instance_valid(mc.battle_court)) else Vector3(0.0, 0.0, 12.0)
		mc.pvp_match.challenge_peer(peer_id, mc.active_city_id, court_c, 9.5)
	elif mc.hud != null:
		mc.hud.show_toast("CONNECT TO FIRETEAM TO CHALLENGE %s" % peer_name.to_upper(), 2.8)


func on_summon_raid_with_peer(_peer_id: String, peer_name: String) -> void:
	if mc == null:
		return
	if mc.room_lobby_overlay != null and mc.room_lobby_overlay.visible:
		mc.room_lobby_overlay.close_overlay()
		mc._sync_player_controls_for_modals()
	mc._toggle_or_spawn_coop_boss()
	if mc.hud != null:
		mc.hud.show_toast("SUMMONING %s TO CITY KAIJU RAID!" % peer_name.to_upper(), 3.0)


func on_warp_to_peer(peer_id: String, peer_name: String) -> void:
	if mc == null or mc.player == null:
		return
	if mc.room_lobby_overlay != null and mc.room_lobby_overlay.visible:
		mc.room_lobby_overlay.close_overlay()
		mc._sync_player_controls_for_modals()
	if mc.remote_peers.has(peer_id) and is_instance_valid(mc.remote_peers[peer_id]):
		var av := mc.remote_peers[peer_id] as RemotePeerCls
		var dest := av.global_position + Vector3(2.2, 0.0, 1.8)
		mc.player.global_position = dest
		mc._relocate_trainer_and_squad(dest, mc.player._facing_yaw)
		if mc.hud != null:
			mc.hud.show_toast("WARPED TO %s!" % peer_name.to_upper(), 2.4)
	elif mc.hud != null:
		mc.hud.show_toast("FRIEND %s NOT IN CURRENT SECTOR" % peer_name.to_upper(), 2.4)


func open_room_lobby() -> void:
	if mc.room_lobby_overlay == null:
		return
	mc._reset_time_scale()
	var default_host: String = String(mc.platform_bridge.gateway_url).replace("/v1/scans", "").replace("http://", "ws://").replace("https://", "wss://")
	var cur_code: String = String(mc.room_client.get_room_code()) if (mc.room_client != null and not String(mc.room_client.get_room_code()).is_empty()) else "NYC1"
	mc.room_lobby_overlay.open_overlay(default_host, cur_code, mc._local_player_name)
	refresh_room_lobby_peers()
	mc._sync_player_controls_for_modals()
	if mc.audio_engine != null:
		mc.audio_engine.play_ui_sfx("ui_tap")


func on_join_room_requested(server_url: String, room_code: String, player_name: String) -> void:
	mc._local_player_name = player_name if not player_name.strip_edges().is_empty() else "Glendon"
	if mc.room_client == null:
		return
	var ui_token: String = ""
	for fp in _get_fireteam_panels():
		var t: String = String(fp.get_lan_token())
		if not t.is_empty():
			ui_token = t
			break
	var effective_token: String = ui_token if not ui_token.is_empty() else String(mc.platform_bridge.bearer_token)
	mc.room_client.connect_to_room(
		server_url,
		room_code,
		mc.platform_bridge.player_id,
		mc._local_player_name,
		mc.player.active_blueprint if mc.player != null else {},
		effective_token
	)
	for fp in _get_fireteam_panels():
		fp.set_connection_state(false, "CONNECTING · %s" % room_code.to_upper(), room_code, server_url)


func on_leave_room_requested() -> void:
	if mc.room_client != null:
		mc.room_client.disconnect_from_room()
	clear_all_remote_peers()
	if mc.hud != null:
		mc.hud.set_room_peer_count(0, "")
	for fp in _get_fireteam_panels():
		fp.set_connection_state(false, "DISCONNECTED")
	refresh_room_lobby_peers()


func on_room_connected(room_code: String) -> void:
	if mc.hud != null:
		mc.hud.set_room_peer_count(mc.remote_peers.size() + 1, room_code)
		mc.hud.show_toast("FIRETEAM %s LIVE · PEER SYNC ACTIVE" % room_code, 3.0)
	for fp in _get_fireteam_panels():
		fp.set_connection_state(true, "LIVE · %s" % room_code, room_code)
	refresh_room_lobby_peers()
	if mc.audio_engine != null:
		mc.audio_engine.play_ui_sfx("first_discovery")
	broadcast_local_trainer_appearance()
	sync_gateway_world_content(mc.active_city_id)


func on_room_disconnected(reason: String) -> void:
	clear_all_remote_peers()
	if mc.hud != null:
		mc.hud.set_room_peer_count(0, "")
	for fp in _get_fireteam_panels():
		fp.set_connection_state(false, "OFFLINE (%s)" % reason.left(28).to_upper())
	refresh_room_lobby_peers()


func on_room_peer_joined(peer_id: String, peer_info: Dictionary) -> void:
	var av := mc.remote_peers.get(peer_id, null) as RemotePeerCls
	if av == null:
		av = RemotePeerCls.new()
		av.name = "RemotePeer_%s" % peer_id.left(12)
		mc.remote_peers_root.add_child(av)
		mc.remote_peers[peer_id] = av
	# A player who has not scanned yet has no creature: the server sends null, not a dictionary.
	var raw_bp: Variant = peer_info.get("blueprint", null)
	var bp: Dictionary = (raw_bp as Dictionary) if typeof(raw_bp) == TYPE_DICTIONARY else {}
	if bp.is_empty() and not mc.golden_blueprints.is_empty():
		bp = mc.golden_blueprints[0]
	var raw_pos: Variant = peer_info.get("pos", null)
	var pos_arr: Array = (raw_pos as Array) if typeof(raw_pos) == TYPE_ARRAY else [10.0, 0.0, -7.0]
	var start_pos := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2])) if pos_arr.size() >= 3 else Vector3(10.0, 0.0, -7.0)
	var rim_tint := Color(String(mc.theme_data.get("lighting", {}).get("rim_tint_hex", "#CFE6FF")))
	av.configure_peer(peer_id, String(peer_info.get("player_name", "Player")), bp, start_pos, rim_tint, bool(peer_info.get("pioneer_badge", false)))
	var t_app: Variant = peer_info.get("trainer_appearance", {})
	if typeof(t_app) == TYPE_DICTIONARY and not (t_app as Dictionary).is_empty():
		av.apply_trainer_appearance(t_app as Dictionary, String(peer_info.get("control_mode", "trainer")))
	if mc.hud != null:
		mc.hud.set_room_peer_count(mc.remote_peers.size() + 1, mc.room_client.get_room_code())
		mc.hud.show_toast("%s JOINED THE WORLD WITH %s!" % [
			String(peer_info.get("player_name", "FRIEND")).to_upper(),
			String(bp.get("display_name", "SCANMON")).to_upper(),
		], 2.8)
	refresh_room_lobby_peers()


func on_room_peer_state_updated(peer_id: String, state: Dictionary) -> void:
	var av := mc.remote_peers.get(peer_id, null) as RemotePeerCls
	if av != null and is_instance_valid(av):
		av.apply_network_state(state)


func on_room_peer_blueprint_updated(peer_id: String, bp: Dictionary) -> void:
	var av := mc.remote_peers.get(peer_id, null) as RemotePeerCls
	if av != null and is_instance_valid(av):
		av.swap_blueprint(bp, true)
	refresh_room_lobby_peers()


static func hatch_announcement(info: Dictionary) -> String:
	## What the room is told when someone's scan hatches: who, how rare, what, and whether it is
	## a species nobody had found.
	var bp: Dictionary = info.get("blueprint", {}) as Dictionary
	var tier: String = ProgressionStoreCls.get_blueprint_rarity_tier(bp)
	var who: String = String(info.get("player_name", "A player")).strip_edges()
	var what: String = String(info.get("species_name", bp.get("display_name", "a creature"))).strip_edges()
	var text: String = "%s HATCHED %s %s %s" % [who.to_upper(), "AN" if tier.left(1) in ["a", "e", "i", "o", "u"] else "A", tier.to_upper(), what.to_upper()]
	if bool(info.get("new_species", false)):
		text += " · NEW SPECIES"
	return text


func on_room_peer_hatched(_peer_id: String, info: Dictionary) -> void:
	if mc.hud != null:
		mc.hud.show_toast(hatch_announcement(info), 3.4)
	if mc.audio_engine != null:
		mc.audio_engine.play_ui_sfx("first_discovery" if bool(info.get("new_species", false)) else "ui_tab")


func on_room_peer_ability_received(peer_id: String, ev: Dictionary) -> void:
	var av := mc.remote_peers.get(peer_id, null) as RemotePeerCls
	var orig_a: Array = ev.get("origin", [0.0, 0.0, 0.0])
	var orig := Vector3(float(orig_a[0]), float(orig_a[1]), float(orig_a[2])) if orig_a.size() >= 3 else Vector3.ZERO
	var ch := String(ev.get("channel", "Kinetic"))
	if av != null and is_instance_valid(av):
		av.trigger_attack(ch, orig)
		mc.vfx_pool.spawn_channel_ability_vfx(ch, av.global_position, orig, float(ev.get("radius_m", 2.4)))


func on_room_peer_world_reaction_received(_peer_id: String, ev: Dictionary) -> void:
	var kind := String(ev.get("reaction_kind", ""))
	var pos_a: Array = ev.get("pos", [0.0, 0.0, 0.0])
	var p := Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2])) if pos_a.size() >= 3 else Vector3.ZERO
	if kind == "HYDRANT_RUPTURE":
		mc.vfx_pool.spawn_hydrant_geyser(p, 2.2)
	elif kind == "ELECTRIC_ARC_CHAIN":
		mc.vfx_pool.spawn_hit_burst(p + Vector3(0.0, 0.8, 0.0), Color(0.42, 0.94, 1.0))


func on_room_peer_emote_received(peer_id: String, emote: Dictionary) -> void:
	var av := mc.remote_peers.get(peer_id, null) as RemotePeerCls
	if av != null and is_instance_valid(av):
		av.trigger_emote(String(emote.get("kind", "cheer")))


func on_room_peer_left(peer_id: String) -> void:
	if mc.remote_peers.has(peer_id):
		var av := mc.remote_peers[peer_id] as RemotePeerCls
		mc.remote_peers.erase(peer_id)
		if av != null and is_instance_valid(av):
			av.queue_free()
	if mc.hud != null and mc.room_client != null:
		mc.hud.set_room_peer_count(mc.remote_peers.size() + (1 if mc.room_client.is_connected_to_room() else 0), mc.room_client.get_room_code())
	refresh_room_lobby_peers()


func clear_all_remote_peers() -> void:
	for pid in mc.remote_peers.keys():
		var av := mc.remote_peers[pid] as RemotePeerCls
		if av != null and is_instance_valid(av):
			av.queue_free()
	mc.remote_peers.clear()


func refresh_room_lobby_peers() -> void:
	var panels := _get_fireteam_panels()
	if panels.is_empty():
		return
	var rows: Array = []
	var my_bp: Dictionary = (mc.player.active_blueprint as Dictionary) if mc.player != null else {}
	rows.append({
		"player_id": mc.platform_bridge.player_id if mc.platform_bridge != null else "local",
		"player_name": mc._local_player_name,
		"species_id": String(my_bp.get("species_id", "species_kilnmug")),
		"species_name": String(my_bp.get("display_name", "Kilnmug")),
		"dominant_material": String(my_bp.get("taxonomy", {}).get("dominant_material", "ceramic_mineral")),
		"is_first_discovery": bool(my_bp.get("is_first_discovery", my_bp.get("taxonomy", {}).get("is_first_discovery", false))),
		"is_self": true,
		"ping_ms": mc.room_client.get_latency_ms() if mc.room_client != null else 0,
		"status": "HOST" if (mc.room_client != null and mc.room_client.is_connected_to_room()) else "LOCAL",
		"blueprint": my_bp,
	})
	if mc.room_client != null:
		for p in mc.room_client.get_connected_peers_summary():
			var pid := String(p.get("player_id", p.get("peer_id", "")))
			var peer_bp: Dictionary = {}
			if mc.remote_peers.has(pid) and is_instance_valid(mc.remote_peers[pid]):
				peer_bp = (mc.remote_peers[pid] as RemotePeerCls).blueprint
			rows.append({
				"player_id": pid,
				"player_name": String(p.get("player_name", "Friend")),
				"species_id": String(peer_bp.get("species_id", p.get("species_id", "species_voltcoil"))),
				"species_name": String(p.get("species_name", "Scanmon")),
				"dominant_material": String(p.get("dominant_material", "metal_alloy")),
				"is_first_discovery": bool(p.get("pioneer_badge", false)),
				"is_self": false,
				"ping_ms": maxi(8, mc.room_client.get_latency_ms()),
				"status": "LIVE",
				"blueprint": peer_bp,
			})
	for fp in panels:
		fp.set_room_peers(rows)


func build_peer_map_beacons() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid in mc.remote_peers.keys():
		var av := mc.remote_peers[pid] as RemotePeerCls
		if av == null or not is_instance_valid(av):
			continue
		out.append({
			"id": pid,
			"label": "%s · %s" % [av.player_name.to_upper(), String(av.blueprint.get("display_name", av.species_name)).to_upper()],
			"pos": av.global_position,
			"color": Color("#3CE0A0"),
			"kind": "peer",
		})
	return out


func push_live_map_beacons() -> void:
	if mc.map_intro_screen == null:
		return
	var t_beacons: Array[Dictionary] = mc.npc_trainers.get_trainer_map_beacons() if mc.npc_trainers != null else []
	mc.map_intro_screen.set_live_beacons(t_beacons, build_peer_map_beacons())


func broadcast_local_trainer_appearance() -> void:
	if mc.room_client == null or not mc.room_client.is_connected_to_room():
		return
	var prof: Dictionary = mc.trainer_ctrl.get_trainer_profile() if mc.trainer_ctrl != null else (mc.progression_store.get_trainer_profile() if mc.progression_store != null else {})
	var sq_species: Array[String] = []
	for i in range(mini(3, mc.golden_blueprints.size())):
		var sp_id := String((mc.golden_blueprints[i] as Dictionary).get("species_id", ""))
		if not sp_id.is_empty():
			sq_species.append(sp_id)
	mc.room_client.send_trainer_appearance(prof, sq_species, mc.control_mode)


func on_room_peer_trainer_updated(peer_id: String, trainer_appearance: Dictionary, peer_mode: String) -> void:
	var av := mc.remote_peers.get(peer_id, null) as RemotePeerCls
	if av != null and is_instance_valid(av):
		av.apply_trainer_appearance(trainer_appearance, peer_mode)


func get_nearest_remote_peer(from_pos: Vector3, max_dist_m: float = 9.0) -> RemotePeerCls:
	var best: RemotePeerCls = null
	var best_d: float = max_dist_m
	for pid in mc.remote_peers.keys():
		var av: Variant = mc.remote_peers[pid]
		if av != null and is_instance_valid(av):
			var peer_av := av as RemotePeerCls
			var d := Vector2(peer_av.global_position.x - from_pos.x, peer_av.global_position.z - from_pos.z).length()
			if d < best_d:
				best_d = d
				best = peer_av
	return best


func on_species_shell_ready(ev: Dictionary) -> void:
	var sp_id: String = String(ev.get("species_id", ""))
	if sp_id.is_empty():
		return
	var shells_v: Variant = ev.get("shells", null)
	if typeof(shells_v) != TYPE_DICTIONARY:
		return
	var sdict := shells_v as Dictionary
	var torso_d: Dictionary = sdict.get("torso", {}) if typeof(sdict.get("torso", null)) == TYPE_DICTIONARY else {}
	var crest_d: Dictionary = sdict.get("crest", {}) if typeof(sdict.get("crest", null)) == TYPE_DICTIONARY else {}
	var torso_spec := String(torso_d.get("shell_id", ""))
	var crest_spec := String(crest_d.get("shell_id", ""))
	var torso_sha := String(torso_d.get("sha256", ""))
	var crest_sha := String(crest_d.get("sha256", ""))
	try_hot_swap_species_everywhere(sp_id, torso_spec, crest_spec, torso_sha, crest_sha)


func sync_gateway_world_content(city_id: String = "", species_id: String = "") -> void:
	if mc.room_client == null or not mc.room_client.is_inside_tree():
		return
	var target_city: String = city_id if not city_id.is_empty() else String(mc.active_city_id)
	mc.room_client.fetch_world_quests_async(target_city)
	var target_sp := species_id
	if target_sp.is_empty() and mc.player != null and not mc.player.active_blueprint.is_empty():
		target_sp = String(mc.player.active_blueprint.get("species_id", ""))
	if not target_sp.is_empty():
		mc.room_client.fetch_species_evolutions_async(target_sp)


func on_shell_asset_downloaded(slug: String, sha256: String, _local_path: String, species_id: String) -> void:
	if species_id.is_empty() or slug.is_empty():
		return
	var torso_spec := ("shell:%s" % slug) if (slug.ends_with("_torso") or slug.ends_with("_torso_shell")) else ""
	var crest_spec := ("shell:%s" % slug) if (slug.ends_with("_crest") or slug.ends_with("_crest_shell")) else ""
	var torso_sha := sha256 if not torso_spec.is_empty() else ""
	var crest_sha := sha256 if not crest_spec.is_empty() else ""
	PortraitRendererCls.invalidate_species_portrait(species_id)
	try_hot_swap_species_everywhere(species_id, torso_spec, crest_spec, torso_sha, crest_sha)


func try_hot_swap_species_everywhere(
	species_id: String,
	torso_spec: String,
	crest_spec: String,
	torso_sha: String,
	crest_sha: String
) -> int:
	var swapped_count: int = 0
	var first_swapped_rig: Node3D = null
	var first_swapped_pos: Vector3 = Vector3.ZERO
	if mc.player != null and mc.player.hot_swap_active_shells(species_id, torso_spec, crest_spec, torso_sha, crest_sha):
		swapped_count += 1
		first_swapped_rig = mc.player.rig_driver
		first_swapped_pos = mc.player.global_position
	if mc.squad_ai != null:
		var sq_swapped: int = int(mc.squad_ai.hot_swap_species_shells(species_id, torso_spec, crest_spec, torso_sha, crest_sha))
		swapped_count += sq_swapped
		if sq_swapped > 0 and first_swapped_rig == null:
			var sq_pos: Vector3 = mc.squad_ai.get_species_world_position(species_id)
			if sq_pos != Vector3.INF:
				first_swapped_pos = sq_pos
				first_swapped_rig = mc.squad_ai
	for pid in mc.remote_peers.keys():
		var av: Variant = mc.remote_peers[pid]
		if av != null and is_instance_valid(av) and av.has_method("get_rig_driver"):
			var rdrv: CreatureRigDriver = av.get_rig_driver() as CreatureRigDriver
			if rdrv != null and String(rdrv._locked_blueprint.get("species_id", "")) == species_id:
				if Assembler.hot_swap_creature_shells(rdrv, torso_spec, crest_spec, torso_sha, crest_sha):
					swapped_count += 1
					if first_swapped_rig == null:
						first_swapped_rig = rdrv
						first_swapped_pos = (av as Node3D).global_position
	for i in range(mc.golden_blueprints.size()):
		var gbp: Dictionary = mc.golden_blueprints[i]
		if String(gbp.get("species_id", "")) == species_id:
			var morph: Dictionary = gbp.get("morphology", {})
			var mparts: Dictionary = morph.get("modular_parts", {})
			if not torso_spec.is_empty():
				mparts["back_shell"] = torso_spec
			if not crest_spec.is_empty():
				mparts["head_crest"] = crest_spec
			morph["modular_parts"] = mparts
			if not torso_sha.is_empty() or not crest_sha.is_empty():
				var sh: Dictionary = morph.get("shell_hashes", {}) if typeof(morph.get("shell_hashes", null)) == TYPE_DICTIONARY else {}
				var merged_sh := sh.duplicate(true)
				if not torso_sha.is_empty():
					merged_sh["torso_sha256"] = torso_sha
				if not crest_sha.is_empty():
					merged_sh["crest_sha256"] = crest_sha
				morph["shell_hashes"] = merged_sh
			gbp["morphology"] = morph
			mc.golden_blueprints[i] = gbp
	if swapped_count > 0:
		if mc.vfx_pool != null:
			mc.vfx_pool.spawn_coherence_break_burst(first_swapped_pos + Vector3(0.0, 0.85, 0.0), Color("#5CD8FF"))
		if mc.audio_engine != null:
			mc.audio_engine.play_reaction_sfx("first_discovery")
		if mc.hud != null:
			mc.hud.show_toast("3D SHELL CRYSTALLIZED LIVE: %s!" % species_id.replace("species_", "").to_upper(), 3.0)
	return swapped_count


func on_pvp_match_activated(match_data: Dictionary, local_fighting: bool) -> void:
	mc._combat_activity_timer = 10.0
	if mc.spatial_sim != null:
		mc.spatial_sim.clear_all_spatial_effects()
	if mc.rival != null and is_instance_valid(mc.rival):
		mc.rival.set_peaceful_habitat_mode(true)
	var center: Vector3 = mc.pvp_match.get_court_center()
	var radius: float = mc.pvp_match.get_court_radius()
	var fa: Dictionary = match_data.get("fighter_a", {}) as Dictionary
	var fb: Dictionary = match_data.get("fighter_b", {}) as Dictionary
	var a_name := String(fa.get("player_name", "FIGHTER A"))
	var b_name := String(fb.get("player_name", "FIGHTER B"))
	var a_id := String(fa.get("player_id", ""))
	var b_id := String(fb.get("player_id", ""))

	if mc.battle_court != null:
		mc.battle_court.begin_court_match(center, radius, a_name, b_name, true)
		if mc.battle_court.has_method("update_scoreboard"):
			mc.battle_court.update_scoreboard(
				a_name, String(fa.get("species_name", "Scanmon")), float(fa.get("hp", 120)), float(fa.get("hp_max", 120)), int(fa.get("evolution_stage", 1)), String(fa.get("rarity_tier", "common")),
				b_name, String(fb.get("species_name", "Scanmon")), float(fb.get("hp", 120)), float(fb.get("hp_max", 120)), int(fb.get("evolution_stage", 1)), String(fb.get("rarity_tier", "common"))
			)
	if mc.pedestrian_crowd != null:
		mc.pedestrian_crowd.set_active_court_ring(true, center, radius)

	for pid in mc.remote_peers.keys():
		var av := mc.remote_peers[pid] as RemotePeerCls
		if av != null and is_instance_valid(av):
			if pid == a_id:
				av.set_pvp_highlight(true, Color(0.24, 0.90, 0.62))
			elif pid == b_id:
				av.set_pvp_highlight(true, Color(1.0, 0.36, 0.24))
			else:
				av.set_pvp_highlight(false)

	if local_fighting and mc.player != null:
		var corner: Vector3 = mc.pvp_match.get_local_corner_pos()
		mc.player.global_position = corner
		mc.player.set_battle_court_bounds(true, center, radius)
		mc._relocate_trainer_and_squad(corner, mc.player._facing_yaw)
		var opp_pid: String = mc.pvp_match.get_opponent_peer_id()
		if mc.remote_peers.has(opp_pid) and is_instance_valid(mc.remote_peers[opp_pid]):
			mc.player.set_lock_on_target(mc.remote_peers[opp_pid] as Node3D)
		var opp_st: Dictionary = mc.pvp_match.get_opponent_state()
		if mc.hud != null and not opp_st.is_empty():
			mc.hud.set_rival_panel_visible(true)
			mc.hud.update_rival_stats(
				"%s · %s" % [String(opp_st.get("player_name", "RIVAL")).to_upper(), String(opp_st.get("species_name", "Scanmon")).to_upper()],
				float(opp_st.get("hp", 120)),
				float(opp_st.get("hp_max", 120)),
				float(opp_st.get("poise", 80)),
				float(opp_st.get("poise_max", 80)),
				bool(opp_st.get("staggered", false))
			)
	if mc.audio_engine != null:
		mc.audio_engine.play_ui_sfx("map_pulse")


func on_pvp_match_updated(match_data: Dictionary, last_event: Dictionary) -> void:
	mc._combat_activity_timer = maxf(mc._combat_activity_timer, 8.0)
	var def_id := String(last_event.get("defender_id", ""))
	var atk_id := String(last_event.get("attacker_id", ""))
	var ch := String(last_event.get("channel", "Kinetic"))
	var eff_dmg := int(last_event.get("effective_damage", 0))
	var react_id := String(last_event.get("reaction_id", ""))
	var stag_now := bool(last_event.get("stagger_triggered", false))
	var local_id: String = String(mc.room_client.get_local_player_id()) if mc.room_client != null else ""

	var fa: Dictionary = match_data.get("fighter_a", {}) as Dictionary
	var fb: Dictionary = match_data.get("fighter_b", {}) as Dictionary
	if mc.battle_court != null and mc.battle_court.has_method("update_scoreboard"):
		mc.battle_court.update_scoreboard(
			String(fa.get("player_name", "A")), String(fa.get("species_name", "Scanmon")), float(fa.get("hp", 120)), float(fa.get("hp_max", 120)), int(fa.get("evolution_stage", 1)), String(fa.get("rarity_tier", "common")),
			String(fb.get("player_name", "B")), String(fb.get("species_name", "Scanmon")), float(fb.get("hp", 120)), float(fb.get("hp_max", 120)), int(fb.get("evolution_stage", 1)), String(fb.get("rarity_tier", "common"))
		)
		if stag_now and mc.battle_court.has_method("trigger_crowd_cheer"):
			mc.battle_court.trigger_crowd_cheer("POISE BREAK!")

	if mc.remote_peers.has(atk_id) and is_instance_valid(mc.remote_peers[atk_id]):
		(mc.remote_peers[atk_id] as RemotePeerCls).trigger_attack(ch)

	if not def_id.is_empty() and def_id == local_id and mc.player != null:
		mc.player.add_camera_trauma(0.32 if stag_now else 0.16)
		if mc.vfx_pool != null:
			mc.vfx_pool.spawn_hit_burst(mc.player.global_position + Vector3(0.0, 0.8, 0.0), mc._channel_color(ch))
		var loc_st: Dictionary = mc.pvp_match.get_local_fighter_state()
		if mc.hud != null and not loc_st.is_empty():
			mc.hud.update_player_stats(
				float(loc_st.get("hp", mc.player.coherence)),
				float(loc_st.get("hp_max", mc.player.coherence_max)),
				float(loc_st.get("poise", mc.player.poise)),
				float(loc_st.get("poise_max", mc.player.poise_max))
			)
	elif mc.remote_peers.has(def_id) and is_instance_valid(mc.remote_peers[def_id]):
		var def_av := mc.remote_peers[def_id] as RemotePeerCls
		def_av.trigger_hit_react(ch)
		if mc.vfx_pool != null:
			mc.vfx_pool.spawn_hit_burst(def_av.global_position + Vector3(0.0, 0.85, 0.0), mc._channel_color(ch))
		if mc.combat_overlay != null and eff_dmg > 0:
			var tag_lbl := "POISE BREAK!" if stag_now else (react_id.replace("_", " ") if not react_id.is_empty() else "")
			var pop_k := "break" if stag_now else ("counter" if not react_id.is_empty() else "normal")
			mc.combat_overlay.spawn_damage_popup(def_av.global_position + Vector3(0.0, 1.3, 0.0), eff_dmg, pop_k, tag_lbl)

	if mc.pvp_match.is_local_combatant():
		var opp_st: Dictionary = mc.pvp_match.get_opponent_state()
		if mc.hud != null and not opp_st.is_empty():
			mc.hud.set_rival_panel_visible(true)
			mc.hud.update_rival_stats(
				"%s · %s" % [String(opp_st.get("player_name", "RIVAL")).to_upper(), String(opp_st.get("species_name", "Scanmon")).to_upper()],
				float(opp_st.get("hp", 120)),
				float(opp_st.get("hp_max", 120)),
				float(opp_st.get("poise", 80)),
				float(opp_st.get("poise_max", 80)),
				bool(opp_st.get("staggered", false))
			)
	elif mc.hud != null:
		if not fb.is_empty():
			mc.hud.set_rival_panel_visible(true)
			mc.hud.update_rival_stats(
				"LIVE · %s VS %s" % [String(fa.get("player_name", "A")).to_upper(), String(fb.get("player_name", "B")).to_upper()],
				float(fb.get("hp", 120)),
				float(fb.get("hp_max", 120)),
				float(fb.get("poise", 80)),
				float(fb.get("poise_max", 80)),
				bool(fb.get("staggered", false))
			)


func on_pvp_match_finished(summary: Dictionary) -> void:
	if mc.battle_court != null:
		if mc.battle_court.has_method("trigger_crowd_cheer"):
			mc.battle_court.trigger_crowd_cheer("K.O.!")
		mc.battle_court.end_court_match()
	if mc.pedestrian_crowd != null:
		mc.pedestrian_crowd.set_active_court_ring(false)
	if mc.spatial_sim != null:
		mc.spatial_sim.clear_all_spatial_effects()
	if mc.rival != null and is_instance_valid(mc.rival):
		mc.rival.set_peaceful_habitat_mode(true)
	for pid in mc.remote_peers.keys():
		var av := mc.remote_peers[pid] as RemotePeerCls
		if av != null and is_instance_valid(av):
			av.set_pvp_highlight(false)
	if mc.player != null:
		mc.player.set_battle_court_bounds(false)
		mc.player.set_lock_on_target(null)
		if mc.hud != null:
			mc.hud.update_player_stats(mc.player.coherence, mc.player.coherence_max, mc.player.poise, mc.player.poise_max)
			mc.hud.set_rival_panel_visible(false)
	if mc.combat_overlay != null:
		var w_name := String(summary.get("winner_name", "SCOUT")).to_upper()
		var w_sp := String(summary.get("winner_species", "Scanmon")).to_upper()
		var l_name := String(summary.get("loser_name", "RIVAL")).to_upper()
		mc.combat_overlay.trigger_victory_banner("BATTLE COURT WINNER", "%s (%s) DEFEATED %s" % [w_name, w_sp, l_name], "S")
	if mc.audio_engine != null:
		mc.audio_engine.play_duel_victory_fanfare()
