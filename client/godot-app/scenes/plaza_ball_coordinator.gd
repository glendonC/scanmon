class_name PlazaBallCoordinator
extends RefCounted
## Plaza Ball coordinator: owns the ball, feeds it the local player's touches, keeps it in step with
## the shared room and shows the tally (court pillar, compass objective line, goal alert).
##
## Network model: every touch by a local body is a kick. The kicker applies it at once and sends it;
## the room gives it a sequence number and relays it to everyone. Each client simulates the ball from
## the newest kick. Only the last kicker reports a goal for their own shot, and the room keeps the score.
## Offline the same code runs with this client as the only authority.

const PlazaBallCls = preload("res://world/plaza_ball.gd")
const BattleCourtCls = preload("res://world/battle_court_controller.gd")

const NEAR_RANGE_M: float = 30.0
const WHISPER_RANGE_M: float = 16.0
const SFX_RANGE_M: float = 28.0
const GOAL_REST_S: float = 1.5
const FALLBACK_REPORT_S: float = 1.2
const GIVE_UP_S: float = 4.0
const ECHO_TIMEOUT_S: float = 2.0
const HUD_SYNC_S: float = 0.2
const OBSTACLE_SYNC_S: float = 1.0
const OBSTACLE_MIN_HEIGHT_M: float = 0.4
const OBSTACLE_SKIP_KINDS: Array[String] = ["conductive_puddle"]
const ONE_WAY_LATENCY_CAP_S: float = 0.25
const GOAL_BANNER_ID: String = "plaza_ball_goal"
const LOCAL_KICKER: String = "local"
## Cities whose Battle Court is open as a pitch. Other courts hold props the ball does not know about
## yet (Tokyo's bell and signal pole), so they stay closed until each one is checked.
const PITCH_CITIES: Array[String] = ["nyc_manhattan_lower"]

var mc: Node = null
var ball: PlazaBallCls = null

var total_goals: int = 0
var my_goals: int = 0
var top_scorers: Array = []
var last_scorer_name: String = ""

var _kicker_id: String = ""
var _unacked_kicks: int = 0
var _echo_wait_s: float = 0.0
var _remote_applied_since_local_kick: bool = false

var _goal_side: String = ""
var _goal_wait_s: float = 0.0
var _goal_reported: bool = false
var _fallback_sent: bool = false

var _hud_timer: float = 0.0
var _obstacle_timer: float = OBSTACLE_SYNC_S
var _objective_shown: bool = false
var _whispered: bool = false
var _court_lines_key: String = ""


func _init(controller: Node) -> void:
	mc = controller


func setup() -> void:
	if mc == null or ball != null:
		return
	ball = PlazaBallCls.new()
	ball.name = "PlazaBall"
	mc.add_child(ball)
	ball.ball_kicked.connect(_on_ball_kicked)
	ball.goal_entered.connect(_on_goal_entered)
	ball.wall_bounced.connect(_on_wall_bounced)
	if mc.room_client != null:
		mc.room_client.ball_state_received.connect(_on_room_ball_state)
		mc.room_client.ball_goal_received.connect(_on_room_ball_goal)
		mc.room_client.room_disconnected.connect(_on_room_disconnected)
	_sync_pitch_and_suspension()
	_refresh_court_lines()


func dispose() -> void:
	if mc != null and mc.room_client != null and is_instance_valid(mc.room_client):
		if mc.room_client.ball_state_received.is_connected(_on_room_ball_state):
			mc.room_client.ball_state_received.disconnect(_on_room_ball_state)
		if mc.room_client.ball_goal_received.is_connected(_on_room_ball_goal):
			mc.room_client.ball_goal_received.disconnect(_on_room_ball_goal)
		if mc.room_client.room_disconnected.is_connected(_on_room_disconnected):
			mc.room_client.room_disconnected.disconnect(_on_room_disconnected)
	if ball != null and is_instance_valid(ball):
		ball.queue_free()
	ball = null
	mc = null


func step(delta: float, can_touch: bool) -> void:
	## Called every physics tick. `can_touch` is false while a menu or dialogue owns the player.
	if mc == null or ball == null or not is_instance_valid(ball):
		return
	_sync_pitch_and_suspension()
	if not ball.is_suspended():
		if can_touch and mc.player != null:
			ball.try_body_contact(mc.player.global_position, mc.player.velocity, mc.player._dash_timer > 0.0)
		ball.step_ball(delta)
	_step_goal_wait(delta)
	if _unacked_kicks > 0:
		_echo_wait_s += delta
		if _echo_wait_s >= ECHO_TIMEOUT_S:
			_unacked_kicks = 0
	_hud_timer += delta
	if _hud_timer >= HUD_SYNC_S:
		_hud_timer = 0.0
		_sync_hud()
	_obstacle_timer += delta
	if _obstacle_timer >= OBSTACLE_SYNC_S:
		_obstacle_timer = 0.0
		_sync_obstacles()


func is_online() -> bool:
	return mc != null and mc.room_client != null and mc.room_client.is_connected_to_room()


func get_state() -> Dictionary:
	return {
		"total_goals": total_goals,
		"my_goals": my_goals,
		"last_scorer": last_scorer_name,
		"kicker_id": _kicker_id,
		"awaiting_goal": _goal_side,
		"suspended": ball.is_suspended() if ball != null else true,
		"objective_shown": _objective_shown,
	}


# =============================================================================
# Pitch
# =============================================================================

func _sync_pitch_and_suspension() -> void:
	var court: BattleCourtCls = mc.battle_court
	if court == null or not is_instance_valid(court):
		ball.set_suspended(true)
		return
	var raid_on: bool = (
		(mc.coop_boss != null and mc.coop_boss.is_boss_active())
		or (mc.community_event != null and mc.community_event.is_event_active())
	)
	var has_pitch: bool = PITCH_CITIES.has(court.active_city_id)
	var was_suspended: bool = ball.is_suspended()
	ball.set_suspended(court.match_active or raid_on or not has_pitch)
	if not court.match_active and has_pitch:
		# While a match runs the ring follows the fight; the pitch keeps its own centre.
		if court.court_center.distance_to(ball.pitch_center) > 0.01 or absf(court.court_radius_m - ball.pitch_radius_m) > 0.01:
			ball.configure_pitch(court.court_center, court.court_radius_m)
			_forget_shot()
			_obstacle_timer = OBSTACLE_SYNC_S
	if was_suspended != ball.is_suspended() or _court_lines_key.is_empty():
		_obstacle_timer = OBSTACLE_SYNC_S
		_refresh_court_lines()


func _sync_obstacles() -> void:
	## Street props standing on the pitch become bumpers for the ball. The list comes from the city's
	## own prop data, which is the same on every client.
	var found: Array = []
	if not ball.is_suspended() and mc.has_method("_get_active_world_props_dict"):
		var props: Dictionary = mc._get_active_world_props_dict()
		var reach: float = ball.pitch_radius_m + 1.5
		for pid in props.keys():
			var wp: Node3D = props[pid] as Node3D
			if wp == null or not is_instance_valid(wp) or not wp.is_inside_tree():
				continue
			if float(wp.get("height_m")) < OBSTACLE_MIN_HEIGHT_M or OBSTACLE_SKIP_KINDS.has(String(wp.get("prop_kind"))):
				continue
			var gp: Vector3 = wp.global_position
			if Vector2(gp.x - ball.pitch_center.x, gp.z - ball.pitch_center.z).length() > reach:
				continue
			found.append({"id": String(pid), "pos": gp, "radius_m": float(wp.get("radius_m")), "height_m": float(wp.get("height_m"))})
	ball.set_obstacles(found)


func _forget_shot() -> void:
	_kicker_id = ""
	_unacked_kicks = 0
	_clear_goal_wait()


# =============================================================================
# Local touches
# =============================================================================

func _on_ball_kicked(rel_pos: Vector3, vel: Vector3, strength_01: float) -> void:
	_clear_goal_wait()
	_remote_applied_since_local_kick = false
	if is_online():
		_kicker_id = mc.room_client.get_local_player_id()
		if mc.room_client.send_ball_kick(rel_pos, vel):
			_unacked_kicks += 1
			_echo_wait_s = 0.0
	else:
		_kicker_id = LOCAL_KICKER
		ball.seq += 1
	if mc.audio_engine != null:
		mc.audio_engine.play_material_hit("rubber", 0.45 + strength_01 * 1.3)


func _on_wall_bounced(world_pos: Vector3, speed_mps: float) -> void:
	if mc == null or mc.audio_engine == null or not _player_within(world_pos, SFX_RANGE_M):
		return
	mc.audio_engine.play_material_hit("rubber", clampf(speed_mps / 18.0, 0.25, 0.9))


func _on_goal_entered(side: String) -> void:
	_goal_side = side
	_goal_wait_s = 0.0
	_goal_reported = false
	_fallback_sent = false
	if is_online():
		return
	# Offline this client is the only authority: score it here.
	total_goals += 1
	my_goals += 1
	last_scorer_name = String(mc._local_player_name)
	top_scorers = [{"player_id": LOCAL_KICKER, "player_name": last_scorer_name, "goals": my_goals}]
	ball.schedule_centre_reset(ball.seq + 1, GOAL_REST_S)
	_forget_shot()
	_celebrate(side, last_scorer_name, my_goals, true)


func _step_goal_wait(delta: float) -> void:
	if _goal_side.is_empty():
		return
	if not is_online():
		# The room went away before its verdict: free the ball so the pitch is never stuck.
		ball.place_at_centre()
		_forget_shot()
		return
	_goal_wait_s += delta
	var mine: bool = _kicker_id == mc.room_client.get_local_player_id()
	if mine and not _goal_reported and _unacked_kicks == 0:
		# Our own shot scored: we are the one client that reports it.
		_goal_reported = mc.room_client.send_ball_goal(ball.seq, _goal_side)
	elif not mine and not _fallback_sent and _goal_wait_s >= FALLBACK_REPORT_S:
		# The kicker has not reported. The room accepts this only if the kicker has left.
		_fallback_sent = true
		mc.room_client.send_ball_goal(ball.seq, _goal_side)
	if _goal_wait_s >= GIVE_UP_S:
		# No verdict from the room: put the ball back so the pitch is never stuck.
		ball.place_at_centre()
		_forget_shot()


func _clear_goal_wait() -> void:
	_goal_side = ""
	_goal_wait_s = 0.0
	_goal_reported = false
	_fallback_sent = false


# =============================================================================
# Room messages
# =============================================================================

func _on_room_ball_state(b: Dictionary) -> void:
	if mc == null or ball == null:
		return
	_update_tally(b)
	var new_seq: int = int(b.get("seq", 0))
	var kicker: String = String(b.get("kicker_id", ""))
	var my_id: String = mc.room_client.get_local_player_id()
	if not my_id.is_empty() and kicker == my_id and _unacked_kicks > 0:
		_unacked_kicks -= 1
		if _unacked_kicks > 0:
			return  # A newer kick of ours is on its way and replaces this one.
		_kicker_id = kicker
		if not _remote_applied_since_local_kick:
			ball.seq = new_seq  # Our own prediction already runs on this kick.
			return
	if new_seq == ball.seq and ball.is_in_goal():
		return  # The room refused a goal report for this same shot: nothing new to show.
	_clear_goal_wait()
	_kicker_id = kicker
	_remote_applied_since_local_kick = true
	var age_s: float = float(b.get("age_ms", 0)) / 1000.0 + _one_way_latency_s()
	var vel: Vector3 = _vec3(b.get("vel", null), Vector3.ZERO)
	ball.apply_network_state(_vec3(b.get("pos", null), Vector3(0.0, PlazaBallCls.BALL_RADIUS_M, 0.0)), vel, new_seq, age_s)
	if kicker != my_id and not kicker.is_empty() and age_s < 0.6 and mc.audio_engine != null and _player_within(ball.get_world_pos(), SFX_RANGE_M):
		mc.audio_engine.play_material_hit("rubber", 0.35 + clampf(vel.length() / PlazaBallCls.MAX_SPEED, 0.0, 1.0))


func _on_room_ball_goal(msg: Dictionary) -> void:
	if mc == null or ball == null:
		return
	var b: Dictionary = msg.get("ball", {}) as Dictionary
	_update_tally(b)
	var side: String = String(msg.get("side", PlazaBallCls.SIDE_EAST))
	var scorer_goals: int = int(msg.get("scorer_goals", 1))
	var is_me: bool = String(msg.get("scorer_id", "")) == mc.room_client.get_local_player_id()
	last_scorer_name = String(msg.get("scorer_name", "Player"))
	if is_me:
		my_goals = scorer_goals
	ball.force_into_goal(side)
	ball.schedule_centre_reset(int(b.get("seq", ball.seq + 1)), GOAL_REST_S)
	_forget_shot()
	_celebrate(side, last_scorer_name, scorer_goals, is_me)


func _on_room_disconnected(_reason: String) -> void:
	if ball != null and not _goal_side.is_empty():
		ball.place_at_centre()
	_forget_shot()


func _update_tally(b: Dictionary) -> void:
	if not b.has("total_goals"):
		return
	total_goals = int(b.get("total_goals", total_goals))
	var tops: Variant = b.get("top_scorers", [])
	top_scorers = (tops as Array).duplicate(true) if typeof(tops) == TYPE_ARRAY else []
	var my_id: String = mc.room_client.get_local_player_id() if mc.room_client != null else ""
	for entry in top_scorers:
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("player_id", "")) == my_id:
			my_goals = int((entry as Dictionary).get("goals", my_goals))
	_refresh_court_lines()


# =============================================================================
# Feedback: goal moment, court pillar, compass objective line, Lumi hint
# =============================================================================

func _celebrate(side: String, scorer_name: String, scorer_goals: int, is_me: bool) -> void:
	_refresh_court_lines()
	if ball.is_suspended():
		return
	ball.play_goal_burst(side)
	if mc.battle_court != null:
		mc.battle_court.trigger_crowd_cheer("GOAL!")
	if not _player_within(ball.pitch_center, NEAR_RANGE_M * 1.5):
		return
	if mc.audio_engine != null:
		mc.audio_engine.play_quest_complete(-2.0)
	if mc.hud != null and mc.current_ui_screen == mc.SCREEN_PLAY:
		var detail: String = "Goal %d for %s. %d scored on this court." % [scorer_goals, scorer_name, total_goals]
		mc.hud.show_priority_banner(GOAL_BANNER_ID, "victory", "GOAL · %s" % scorer_name, detail, "", "", "", "", 3.2)
	if is_me:
		if mc.trainer_ctrl != null:
			mc.trainer_ctrl.trigger_cheer()
		if is_online():
			mc.room_client.send_emote("cheer")


func _refresh_court_lines() -> void:
	var court: BattleCourtCls = mc.battle_court if mc != null else null
	if court == null or not is_instance_valid(court) or ball == null:
		return
	var header: String = ""
	var line_a: String = ""
	var line_b: String = ""
	if PITCH_CITIES.has(court.active_city_id):
		header = "PLAZA BALL · OPEN PITCH" if total_goals <= 0 else "PLAZA BALL · %d %s" % [total_goals, "GOAL" if total_goals == 1 else "GOALS"]
		line_a = "KICK THE BALL INTO A GOAL"
		line_b = "DASH INTO IT FOR A BIG SHOT"
		if not top_scorers.is_empty() and typeof(top_scorers[0]) == TYPE_DICTIONARY:
			var top: Dictionary = top_scorers[0]
			line_a = "TOP · %s %d" % [String(top.get("player_name", "PLAYER")).to_upper().left(16), int(top.get("goals", 0))]
		if not last_scorer_name.is_empty():
			line_b = "LAST GOAL · %s" % last_scorer_name.to_upper().left(16)
	var key: String = "%s|%s|%s" % [header, line_a, line_b]
	if key == _court_lines_key:
		return
	_court_lines_key = key
	court.set_standby_lines(header, line_a, line_b)


func _sync_hud() -> void:
	if mc.hud == null or mc.player == null or mc.current_ui_screen != mc.SCREEN_PLAY:
		return
	var waypoint_on: bool = bool(mc._tracked_waypoint.get("active", false))
	var near: bool = not ball.is_suspended() and _player_within(ball.pitch_center, NEAR_RANGE_M)
	if near and not waypoint_on:
		var target: Vector3 = ball.get_world_pos()
		var dx: float = target.x - mc.player.global_position.x
		var dz: float = target.z - mc.player.global_position.z
		var title: String = "PLAZA BALL · KICK IT IN" if total_goals <= 0 else "PLAZA BALL · %d %s" % [total_goals, "GOAL" if total_goals == 1 else "GOALS"]
		mc.hud.set_tracked_objective(title, "court", fposmod(rad_to_deg(atan2(dx, -dz)), 360.0), Vector2(dx, dz).length(), true)
		_objective_shown = true
	elif _objective_shown:
		if not waypoint_on:
			mc.hud.set_tracked_objective("", "quest", 0.0, 0.0, false)
		_objective_shown = false
	if not _whispered and not ball.is_suspended() and _player_within(ball.pitch_center, WHISPER_RANGE_M):
		_whispered = true
		mc.hud.show_companion_whisper("Run into the ball to kick it. Dash to shoot.", "SHIFT", "curious", 7.0, "")


func _player_within(world_pos: Vector3, range_m: float) -> bool:
	if mc == null or mc.player == null:
		return false
	var p: Vector3 = mc.player.global_position
	return Vector2(p.x - world_pos.x, p.z - world_pos.z).length() <= range_m


func _one_way_latency_s() -> float:
	var rtt_ms: int = mc.room_client.get_latency_ms() if mc.room_client != null else -1
	return clampf(float(maxi(0, rtt_ms)) / 2000.0, 0.0, ONE_WAY_LATENCY_CAP_S)


static func _vec3(raw: Variant, fallback: Vector3) -> Vector3:
	if typeof(raw) == TYPE_ARRAY and (raw as Array).size() >= 3:
		var a := raw as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback
