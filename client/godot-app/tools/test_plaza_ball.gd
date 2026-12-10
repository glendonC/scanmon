extends SceneTree
## Plaza Ball verification (headless).
##   1. Ball node: pure ArrayMesh, rest state, body touches, dash shots, wall bounce, goals, crossbar.
##   2. Determinism: stepping frame by frame equals replaying the same time from a network state.
##   3. Coordinator offline: this client scores, the court pillar shows the tally, a duel suspends the pitch.
##   4. Coordinator in a room (stub client): kick echo, remote kicks, goal report rules, fallback report.
##   5. RoomSyncClient parses `ball_state`, `ball_goal` and the snapshot's ball.
##   6. MainController: the ball exists on the NYC court and the player kicks it by running into it.
##
## Run: /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_plaza_ball.gd

const PlazaBallCls = preload("res://world/plaza_ball.gd")
const BallCoordCls = preload("res://scenes/plaza_ball_coordinator.gd")
const BattleCourtCls = preload("res://world/battle_court_controller.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const MainCtrlCls = preload("res://scenes/main_controller.gd")

const STEP: float = 1.0 / 60.0


class StubPlayer extends Node3D:
	var velocity: Vector3 = Vector3.ZERO
	var _dash_timer: float = 0.0


class StubRoomClient extends Node:
	signal ball_state_received(ball: Dictionary)
	signal ball_goal_received(payload: Dictionary)
	signal room_disconnected(reason: String)
	var online: bool = true
	var local_id: String = "ply_me"
	var kicks: Array = []
	var goals: Array = []
	var emotes: Array = []

	func is_connected_to_room() -> bool:
		return online

	func get_local_player_id() -> String:
		return local_id

	func get_latency_ms() -> int:
		return 0

	func send_ball_kick(rel_pos: Vector3, vel: Vector3) -> bool:
		kicks.append({"pos": rel_pos, "vel": vel})
		return online

	func send_ball_goal(kick_seq: int, side: String) -> bool:
		goals.append({"seq": kick_seq, "side": side})
		return online

	func send_emote(kind: String, _target: String = "") -> void:
		emotes.append(kind)


class StubMain extends Node:
	const SCREEN_PLAY: String = "play"
	var current_ui_screen: String = "play"
	var battle_court: Node3D = null
	var coop_boss: Node = null
	var community_event: Node = null
	var room_client: Node = null
	var player: Node3D = null
	var hud: Node = null
	var audio_engine: Node = null
	var trainer_ctrl: Node = null
	var _tracked_waypoint: Dictionary = {}
	var _local_player_name: String = "Tester"


var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []
var _signals: Array = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== SCANMON PLAZA BALL SUITE ===")
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_test_ball_node()
	_test_determinism()
	_test_coordinator_offline()
	_test_coordinator_in_room()
	_test_room_client_parsing()
	await _test_main_integration()
	for _i in range(4):
		await process_frame
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans_after == orphans_before, "0 orphan nodes after the suite (delta=%d)" % (orphans_after - orphans_before))
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed" % [_passed, _total])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for fl in _failures:
			print("  - ", fl)
		quit(1)


func _new_ball() -> PlazaBallCls:
	var ball := PlazaBallCls.new()
	root.add_child(ball)
	ball.configure_pitch(Vector3(17.5, 0.05, 9.5), 9.5)
	_signals.clear()
	ball.ball_kicked.connect(func(p: Vector3, v: Vector3, s: float): _signals.append(["kick", p, v, s]))
	ball.goal_entered.connect(func(side: String): _signals.append(["goal", side]))
	ball.wall_bounced.connect(func(_p: Vector3, sp: float): _signals.append(["bounce", sp]))
	return ball


func _count(kind: String) -> int:
	var n: int = 0
	for s in _signals:
		if s[0] == kind:
			n += 1
	return n


func _run(ball: PlazaBallCls, seconds: float) -> void:
	for _i in range(int(round(seconds / STEP))):
		ball.step_ball(STEP)


func _free(node: Node) -> void:
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.free()


# =============================================================================
# 1. Ball node
# =============================================================================

func _test_ball_node() -> void:
	print("\n[1/6] Ball node: meshes, touches, bounce, goals...")
	var ball := _new_ball()
	var c: Vector3 = ball.pitch_center
	_assert(ball.count_raw_primitives() == 0, "ball, goals and burst use 0 raw Godot primitives")
	_assert(ball.get_node_or_null("PlazaBallMesh") != null, "ball mesh exists")
	_assert(ball.get_node_or_null("PlazaGoal_west") != null and ball.get_node_or_null("PlazaGoal_east") != null, "two goals exist")
	_assert(absf((ball.get_node("PlazaGoal_east") as Node3D).position.x - (c.x + 9.5)) < 0.001, "east goal stands on the ring")
	_assert(absf((ball.get_node("PlazaGoal_west") as Node3D).position.x - (c.x - 9.5)) < 0.001, "west goal stands on the ring")
	_assert(ball.get_rel_pos().is_equal_approx(Vector3(0.0, PlazaBallCls.BALL_RADIUS_M, 0.0)) and not ball.is_moving(), "ball rests on the centre spot")
	_run(ball, 0.5)
	_assert(ball.get_rel_pos().is_equal_approx(Vector3(0.0, PlazaBallCls.BALL_RADIUS_M, 0.0)), "a resting ball stays put")

	# A body far away does nothing; a body standing still beside the ball does nothing either.
	_assert(not ball.try_body_contact(c + Vector3(-5.0, 0.0, 0.0), Vector3(6.0, 0.0, 0.0), false), "no contact from 5 m away")
	_assert(not ball.try_body_contact(c + Vector3(-1.1, 0.0, 0.0), Vector3.ZERO, false), "standing beside the ball does not kick it")

	# Walking into the ball from the west sends it east and reports one kick with snapped numbers.
	var hit: bool = ball.try_body_contact(c + Vector3(-1.0, 0.0, 0.0), Vector3(6.2, 0.0, 0.0), false)
	_assert(hit and _count("kick") == 1, "walking into the ball kicks it once")
	var walk_v: Vector3 = ball.get_velocity()
	_assert(walk_v.x > 6.2 and absf(walk_v.z) < 0.01, "a walking touch rolls the ball ahead of the player (vx=%.2f)" % walk_v.x)
	var sent: Vector3 = _signals[0][2]
	_assert(sent == walk_v and is_equal_approx(sent.x, snappedf(sent.x, 0.001)), "the kick signal carries the exact snapped state")
	_assert(not ball.try_body_contact(c + Vector3(-1.0, 0.0, 0.0), Vector3(6.2, 0.0, 0.0), false), "kick cooldown blocks an immediate second touch")
	_run(ball, 6.0)
	var rolled: float = ball.get_rel_pos().x
	_assert(not ball.is_moving() and rolled > 4.0 and rolled < 8.9, "a walking touch rolls to a stop inside the pitch (%.2f m)" % rolled)
	_assert(_count("goal") == 0, "a walking touch from the centre does not score by itself")

	# A dash shot is faster and lifted.
	ball.place_at_centre()
	_signals.clear()
	ball.try_body_contact(c + Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, 16.0), true)
	var dash_v: Vector3 = ball.get_velocity()
	_assert(dash_v.z > walk_v.x * 1.6 and dash_v.y >= PlazaBallCls.DASH_LIFT - 0.01, "a dash shot is hard and lifted (v=%.1f, up=%.1f)" % [dash_v.z, dash_v.y])
	_assert(Vector2(dash_v.x, dash_v.z).length() <= PlazaBallCls.MAX_SPEED + 0.01, "shot speed is capped")
	# It flies north-south, where there is no goal: it must bounce off the ring and stay inside.
	var max_r: float = 0.0
	for _i in range(360):
		ball.step_ball(STEP)
		max_r = maxf(max_r, Vector2(ball.get_rel_pos().x, ball.get_rel_pos().z).length())
	_assert(_count("bounce") >= 1 and _count("goal") == 0, "the ring bounces the ball back where there is no goal")
	_assert(max_r <= 9.5 - PlazaBallCls.BALL_RADIUS_M + 0.001, "the ball never leaves the ring (max r=%.3f)" % max_r)

	# A shot along the east axis scores east; along the west axis scores west.
	for side in [PlazaBallCls.SIDE_EAST, PlazaBallCls.SIDE_WEST]:
		var sx: float = 1.0 if side == PlazaBallCls.SIDE_EAST else -1.0
		ball.place_at_centre()
		_signals.clear()
		ball.try_body_contact(c + Vector3(-sx, 0.0, 0.0), Vector3(sx * 16.0, 0.0, 0.0), true)
		_run(ball, 3.0)
		_assert(_count("goal") == 1 and _signals.back()[1] == side, "a straight %s shot scores in the %s goal once" % [side, side])
		_assert(ball.is_in_goal() and ball.get_in_goal_side() == side, "the ball is in the %s net" % side)
		var rp: Vector3 = ball.get_rel_pos()
		_assert(absf(rp.x) > 9.5 and absf(rp.x) <= 9.5 + PlazaBallCls.GOAL_DEPTH_M and absf(rp.z) <= PlazaBallCls.GOAL_HALF_WIDTH_M, "the ball settles inside the net volume")
		_assert(not ball.try_body_contact(ball.get_world_pos() + Vector3(-sx * 0.9, -0.6, 0.0), Vector3(sx * 6.0, 0.0, 0.0), false), "a ball in the net cannot be kicked")

	# Over the crossbar is not a goal.
	_signals.clear()
	ball.apply_network_state(Vector3(7.0, 6.0, 0.0), Vector3(14.0, 0.0, 0.0), 40, 0.0)
	_run(ball, 0.6)
	_assert(_count("goal") == 0 and _count("bounce") >= 1, "a ball above the crossbar bounces off, no goal")

	# A wide shot beside the post is not a goal.
	_signals.clear()
	ball.apply_network_state(Vector3(4.0, 0.6, 4.2), Vector3(14.0, 0.0, 0.0), 41, 0.0)
	_run(ball, 2.0)
	_assert(_count("goal") == 0, "a shot wide of the post does not score")

	# A street prop on the pitch is a bumper: a rolling ball bounces off it and never passes through.
	ball.set_obstacles([{"id": "lamp", "pos": c + Vector3(0.5, 0.0, 4.5), "radius_m": 0.35, "height_m": 4.2}])
	_assert(ball.get_obstacle_count() == 1, "one street prop registered as a bumper")
	_signals.clear()
	ball.apply_network_state(Vector3(0.5, 0.6, 0.0), Vector3(0.0, 0.0, 10.0), 42, 0.0)
	var min_gap: float = 99.0
	var turned_back: bool = false
	for _i in range(120):
		ball.step_ball(STEP)
		min_gap = minf(min_gap, Vector2(ball.get_rel_pos().x - 0.5, ball.get_rel_pos().z - 4.5).length())
		turned_back = turned_back or ball.get_velocity().z < -0.5
	_assert(min_gap >= 0.35 + PlazaBallCls.BALL_RADIUS_M - 0.001 and turned_back and _count("bounce") >= 1, "the ball bounces off the lamp post (closest %.3f m)" % min_gap)
	# A low planter is cleared by a lofted ball.
	ball.set_obstacles([{"id": "planter", "pos": c + Vector3(0.0, 0.0, 3.0), "radius_m": 1.1, "height_m": 0.9}])
	ball.apply_network_state(Vector3(0.0, 2.6, 0.0), Vector3(0.0, 2.0, 9.0), 43, 0.0)
	_run(ball, 0.6)
	_assert(ball.get_rel_pos().z > 4.4, "a lofted ball flies over a low planter (z=%.2f)" % ball.get_rel_pos().z)
	ball.set_obstacles([])

	# Network state, forced goal and the centre reset.
	ball.apply_network_state(Vector3(2.0, 0.6, 1.0), Vector3.ZERO, 50, 0.0)
	_assert(ball.seq == 50 and ball.get_rel_pos().is_equal_approx(Vector3(2.0, 0.6, 1.0)) and not ball.is_in_goal(), "a network state replaces the ball state and its sequence number")
	ball.force_into_goal(PlazaBallCls.SIDE_WEST)
	_assert(ball.get_in_goal_side() == PlazaBallCls.SIDE_WEST and ball.get_rel_pos().x < -9.5, "force_into_goal shows the ball in that net")
	ball.schedule_centre_reset(51, 0.5)
	_run(ball, 0.4)
	_assert(ball.is_in_goal(), "the ball rests in the net until the reset time")
	_run(ball, 0.2)
	_assert(not ball.is_in_goal() and ball.seq == 51 and ball.get_rel_pos().is_equal_approx(Vector3(0.0, 0.6, 0.0)), "then it returns to the centre spot with the new sequence number")

	ball.play_goal_burst(PlazaBallCls.SIDE_EAST)
	_assert(ball.is_goal_burst_active() and (ball.get_node("GoalBurst") as Node3D).visible, "goal burst plays")
	_run(ball, PlazaBallCls.BURST_DURATION_S + 0.1)
	_assert(not ball.is_goal_burst_active() and not (ball.get_node("GoalBurst") as Node3D).visible, "goal burst ends and hides itself")

	# Suspended: hidden, frozen, untouchable.
	ball.place_at_centre()
	ball.set_suspended(true)
	_assert(not (ball.get_node("PlazaBallMesh") as Node3D).visible and not (ball.get_node("PlazaGoal_east") as Node3D).visible, "a suspended pitch hides the ball and the goals")
	_assert(not ball.try_body_contact(c + Vector3(-1.0, 0.0, 0.0), Vector3(6.2, 0.0, 0.0), false), "a suspended ball cannot be kicked")
	ball.set_suspended(false)
	_assert((ball.get_node("PlazaBallMesh") as Node3D).visible, "the pitch comes back after the suspension")

	# Moving the pitch (city switch) puts the ball on the new centre spot.
	ball.apply_network_state(Vector3(3.0, 0.6, 3.0), Vector3(2.0, 0.0, 0.0), 60, 0.0)
	ball.configure_pitch(Vector3(11.5, 0.06, 9.0), 9.5)
	_assert(ball.get_world_pos().is_equal_approx(Vector3(11.5, 0.66, 9.0)) and not ball.is_moving(), "a moved pitch starts with the ball on its centre spot")
	_free(ball)


# =============================================================================
# 2. Determinism
# =============================================================================

func _test_determinism() -> void:
	print("\n[2/6] Determinism: frame stepping equals replay...")
	var a := _new_ball()
	var b := _new_ball()
	var start_pos := Vector3(-3.25, 0.6, 1.5)
	var start_vel := Vector3(11.375, 4.25, -7.125)
	a.apply_network_state(start_pos, start_vel, 7, 0.0)
	_run(a, 2.5)
	b.apply_network_state(start_pos, start_vel, 7, 2.5)
	_assert(a.get_rel_pos() == b.get_rel_pos() and a.get_velocity() == b.get_velocity(), "2.5 s stepped frame by frame equals 2.5 s replayed (bit for bit)")
	# Uneven frame times reach the same path, only shifted by the leftover fraction of a step.
	var c := _new_ball()
	c.apply_network_state(start_pos, start_vel, 7, 0.0)
	var t: float = 0.0
	var i: int = 0
	while t < 2.5 - 0.0001:
		var dt: float = [0.011, 0.021, 0.016, 0.033][i % 4]
		dt = minf(dt, 2.5 - t)
		c.step_ball(dt)
		t += dt
		i += 1
	_assert(c.get_rel_pos().distance_to(a.get_rel_pos()) < 0.35, "uneven frame times stay on the same path (off by %.3f m)" % c.get_rel_pos().distance_to(a.get_rel_pos()))
	_free(a)
	_free(b)
	_free(c)


# =============================================================================
# 3. Coordinator offline
# =============================================================================

func _make_stub_main(with_room: bool) -> StubMain:
	var main := StubMain.new()
	root.add_child(main)
	var court := BattleCourtCls.new()
	main.add_child(court)
	court.configure_for_city("nyc_manhattan_lower")
	main.battle_court = court
	var player := StubPlayer.new()
	main.add_child(player)
	player.global_position = Vector3(0.0, 0.05, 0.0)
	main.player = player
	if with_room:
		var rc := StubRoomClient.new()
		main.add_child(rc)
		main.room_client = rc
	return main


func _step_coord(coord: BallCoordCls, seconds: float) -> void:
	for _i in range(int(round(seconds / STEP))):
		coord.step(STEP, true)


func _test_coordinator_offline() -> void:
	print("\n[3/6] Coordinator offline: local score, court pillar, suspension...")
	var main := _make_stub_main(false)
	var court: BattleCourtCls = main.battle_court
	var coord := BallCoordCls.new(main)
	coord.setup()
	var ball: PlazaBallCls = coord.ball
	_assert(ball != null and ball.get_parent() == main, "coordinator adds the ball to the scene")
	_assert(ball.pitch_center.is_equal_approx(court.court_center) and is_equal_approx(ball.pitch_radius_m, court.court_radius_m), "the pitch is the city Battle Court")
	_assert(String(court.get_standby_lines().get("header", "")) == "PLAZA BALL · OPEN PITCH", "the court pillar announces the open pitch")

	# The player dashes into the ball toward the east goal.
	var c: Vector3 = ball.pitch_center
	main.player.global_position = c + Vector3(-1.0, 0.0, 0.0)
	main.player.velocity = Vector3(16.0, 0.0, 0.0)
	main.player._dash_timer = 0.2
	coord.step(STEP, true)
	_assert(ball.is_moving() and ball.seq == 1, "the player's dash kicks the ball (offline sequence 1)")
	main.player.velocity = Vector3.ZERO
	main.player._dash_timer = 0.0
	main.player.global_position = c + Vector3(-6.0, 0.0, 0.0)
	_step_coord(coord, 1.2)
	_assert(coord.total_goals == 1 and coord.my_goals == 1 and coord.last_scorer_name == "Tester", "offline the goal counts for the local player")
	_assert(ball.is_in_goal() and ball.is_goal_burst_active(), "the ball is in the net and the burst plays")
	var lines: Dictionary = court.get_standby_lines()
	_assert(String(lines.get("header", "")) == "PLAZA BALL · 1 GOAL" and String(lines.get("a", "")) == "TOP · TESTER 1" and String(lines.get("b", "")) == "LAST GOAL · TESTER", "the court pillar shows the tally, the top scorer and the last scorer")
	_step_coord(coord, BallCoordCls.GOAL_REST_S + 0.1)
	_assert(not ball.is_in_goal() and ball.get_rel_pos().is_equal_approx(Vector3(0.0, 0.6, 0.0)) and ball.seq == 2, "the ball returns to the centre spot")

	# can_touch false (a menu is open): the player cannot kick.
	main.player.global_position = c + Vector3(-1.0, 0.0, 0.0)
	main.player.velocity = Vector3(6.0, 0.0, 0.0)
	coord.step(STEP, false)
	_assert(not ball.is_moving(), "no kick while a menu owns the player")

	# A duel takes the court: the pitch is suspended and the pillar belongs to the match.
	court.begin_court_match(Vector3(30.0, 0.05, 20.0), 9.5, "YOU", "RIVAL", false)
	coord.step(STEP, true)
	_assert(ball.is_suspended() and not ball.is_moving(), "a court match suspends the pitch")
	_assert(ball.pitch_center.is_equal_approx(c), "the pitch keeps its own centre while the ring follows the fight")
	court.end_court_match()
	coord.step(STEP, false)
	_assert(not ball.is_suspended() and String(court.get_standby_lines().get("header", "")) == "PLAZA BALL · 1 GOAL", "the pitch and its tally return after the match")

	# Only cities on the pitch list are open. Elsewhere the court keeps its default pillar text.
	court.configure_for_city("tokyo_shibuya")
	coord.step(STEP, false)
	_assert(ball.is_suspended() and court.get_standby_lines().is_empty(), "a city that is not on the pitch list has no ball and the default pillar text")
	court.configure_for_city("nyc_manhattan_lower")
	coord.step(STEP, false)
	_assert(not ball.is_suspended() and String(court.get_standby_lines().get("header", "")) == "PLAZA BALL · 1 GOAL", "back in NYC the pitch and its tally are open again")

	coord.dispose()
	_free(main)


# =============================================================================
# 4. Coordinator in a room
# =============================================================================

func _ball_msg(seq: int, pos: Vector3, vel: Vector3, kicker: String, total: int = 0, tops: Array = [], age_ms: int = 0) -> Dictionary:
	return {
		"seq": seq, "pos": [pos.x, pos.y, pos.z], "vel": [vel.x, vel.y, vel.z],
		"kicker_id": kicker, "kicker_name": kicker.to_upper(), "age_ms": age_ms,
		"total_goals": total, "top_scorers": tops,
	}


func _test_coordinator_in_room() -> void:
	print("\n[4/6] Coordinator in a room: echo, remote kicks, goal report rules...")
	var main := _make_stub_main(true)
	var rc: StubRoomClient = main.room_client
	var coord := BallCoordCls.new(main)
	coord.setup()
	var ball: PlazaBallCls = coord.ball
	var c: Vector3 = ball.pitch_center
	var centre := Vector3(0.0, 0.6, 0.0)

	# Join: the snapshot's ball is adopted with its tally.
	rc.ball_state_received.emit(_ball_msg(4, centre, Vector3.ZERO, "", 3, [{"player_id": "ply_x", "player_name": "Xan", "goals": 3}]))
	_assert(ball.seq == 4 and coord.total_goals == 3, "joining adopts the room's ball and tally")
	_assert(String(main.battle_court.get_standby_lines().get("a", "")) == "TOP · XAN 3", "the pillar shows the room's top scorer")

	# Local kick: sent once, predicted at once. The echo only confirms the sequence number.
	main.player.global_position = c + Vector3(0.0, 0.0, -1.0)
	main.player.velocity = Vector3(0.0, 0.0, 6.2)
	coord.step(STEP, true)
	_assert(rc.kicks.size() == 1 and ball.is_moving(), "a local touch is sent to the room and applied at once")
	main.player.velocity = Vector3.ZERO
	main.player.global_position = c + Vector3(-8.0, 0.0, -8.0)
	_step_coord(coord, 0.1)
	var predicted: Vector3 = ball.get_rel_pos()
	var sent_kick: Dictionary = rc.kicks[0]
	rc.ball_state_received.emit(_ball_msg(5, sent_kick["pos"], sent_kick["vel"], "ply_me", 3))
	_assert(ball.seq == 5 and ball.get_rel_pos() == predicted, "our own echo keeps the predicted path and adopts sequence 5")

	# A remote kick replaces the path.
	rc.ball_state_received.emit(_ball_msg(6, Vector3(-2.0, 0.6, 3.0), Vector3(0.0, 0.0, -4.0), "ply_other", 3))
	_assert(ball.seq == 6 and ball.get_rel_pos().is_equal_approx(Vector3(-2.0, 0.6, 3.0)), "a remote kick replaces the ball state")
	_assert(String(coord.get_state().get("kicker_id", "")) == "ply_other", "the remote player owns the shot")

	# A remote shot goes in on our screen: we wait, then send one fallback report. A refusal (the same
	# shot again from the room) changes nothing, and after the give-up time the ball is back on the spot.
	rc.ball_state_received.emit(_ball_msg(7, Vector3(6.0, 0.6, 0.0), Vector3(16.0, 2.0, 0.0), "ply_other", 3))
	_step_coord(coord, 0.8)
	_assert(ball.is_in_goal() and rc.goals.is_empty(), "a remote shot in the net is not reported by us right away")
	_step_coord(coord, 0.8)
	_assert(rc.goals.size() == 1 and rc.goals[0] == {"seq": 7, "side": "east"}, "after the wait we send exactly one fallback report")
	rc.ball_state_received.emit(_ball_msg(7, Vector3(6.0, 0.6, 0.0), Vector3(16.0, 2.0, 0.0), "ply_other", 3, [], 1500))
	_assert(ball.is_in_goal(), "a refused report does not replay the shot")
	_step_coord(coord, 3.0)
	_assert(not ball.is_in_goal() and rc.goals.size() == 1 and ball.get_rel_pos().is_equal_approx(centre), "with no verdict the ball returns to the spot and nothing is re-sent")

	# The room's verdict for a remote shot: tally, net, celebration, reset.
	rc.ball_state_received.emit(_ball_msg(8, Vector3(-6.0, 0.6, 0.0), Vector3(-16.0, 2.0, 0.0), "ply_other", 3))
	_step_coord(coord, 0.2)
	rc.ball_goal_received.emit({
		"side": "west", "scorer_id": "ply_other", "scorer_name": "Other", "scorer_goals": 1,
		"ball": _ball_msg(9, centre, Vector3.ZERO, "", 4, [{"player_id": "ply_x", "player_name": "Xan", "goals": 3}]),
	})
	_assert(coord.total_goals == 4 and coord.last_scorer_name == "Other" and coord.my_goals == 0, "a remote goal updates the tally and the last scorer")
	_assert(ball.get_in_goal_side() == "west" and ball.is_goal_burst_active(), "the ball shows in the west net with the burst, even though our copy had not arrived yet")
	_assert(rc.emotes.is_empty(), "we do not cheer for someone else's goal by emote")
	_step_coord(coord, BallCoordCls.GOAL_REST_S + 0.1)
	_assert(ball.seq == 9 and ball.get_rel_pos().is_equal_approx(centre), "after the rest the ball is on the spot with the room's sequence")

	# Our own shot: we report once, only after the echo gave us the sequence number.
	rc.goals.clear()
	rc.kicks.clear()
	ball.apply_network_state(Vector3(7.0, 0.6, 0.0), Vector3.ZERO, 9, 0.0)
	main.player.global_position = c + Vector3(6.0, 0.0, 0.0)
	main.player.velocity = Vector3(16.0, 0.0, 0.0)
	main.player._dash_timer = 0.2
	coord.step(STEP, true)
	main.player.velocity = Vector3.ZERO
	main.player._dash_timer = 0.0
	main.player.global_position = c + Vector3(-8.0, 0.0, 8.0)
	_step_coord(coord, 0.5)
	_assert(rc.kicks.size() == 1 and ball.is_in_goal() and rc.goals.is_empty(), "our shot is in, but no report goes out before the room confirmed the kick")
	rc.ball_state_received.emit(_ball_msg(10, rc.kicks[0]["pos"], rc.kicks[0]["vel"], "ply_me", 4))
	coord.step(STEP, true)
	coord.step(STEP, true)
	_assert(rc.goals.size() == 1 and rc.goals[0] == {"seq": 10, "side": "east"}, "then we report our goal exactly once with the confirmed sequence")
	rc.ball_goal_received.emit({
		"side": "east", "scorer_id": "ply_me", "scorer_name": "Tester", "scorer_goals": 1,
		"ball": _ball_msg(11, centre, Vector3.ZERO, "", 5, [{"player_id": "ply_x", "player_name": "Xan", "goals": 3}, {"player_id": "ply_me", "player_name": "Tester", "goals": 1}]),
	})
	_assert(coord.my_goals == 1 and coord.total_goals == 5 and rc.emotes == ["cheer"], "our goal counts for us and our avatar cheers for the room")
	_assert(String(main.battle_court.get_standby_lines().get("header", "")) == "PLAZA BALL · 5 GOALS" and String(main.battle_court.get_standby_lines().get("b", "")) == "LAST GOAL · TESTER", "the pillar shows the new tally")

	# Two quick local kicks: the first echo is skipped, the second one confirms.
	_step_coord(coord, BallCoordCls.GOAL_REST_S + 0.1)
	rc.kicks.clear()
	main.player.global_position = c + Vector3(0.0, 0.0, -1.0)
	main.player.velocity = Vector3(0.0, 0.0, 6.2)
	coord.step(STEP, true)
	_step_coord(coord, PlazaBallCls.KICK_COOLDOWN_S + 0.02)
	main.player.global_position = ball.get_world_pos() + Vector3(0.9, -0.6, 0.0)
	main.player.velocity = Vector3(-6.2, 0.0, 0.0)
	coord.step(STEP, true)
	main.player.velocity = Vector3.ZERO
	main.player.global_position = c + Vector3(8.0, 0.0, 8.0)
	_assert(rc.kicks.size() == 2, "two touches send two kicks")
	var before_echo: Vector3 = ball.get_rel_pos()
	rc.ball_state_received.emit(_ball_msg(12, rc.kicks[0]["pos"], rc.kicks[0]["vel"], "ply_me", 5))
	_assert(ball.get_rel_pos() == before_echo and ball.seq == 11, "the echo of the older kick is skipped")
	rc.ball_state_received.emit(_ball_msg(13, rc.kicks[1]["pos"], rc.kicks[1]["vel"], "ply_me", 5))
	_assert(ball.get_rel_pos() == before_echo and ball.seq == 13, "the echo of the newest kick confirms the sequence")

	# Losing the room while a shot waits for its verdict frees the ball.
	rc.ball_state_received.emit(_ball_msg(14, Vector3(6.0, 0.6, 0.0), Vector3(16.0, 2.0, 0.0), "ply_other", 5))
	_step_coord(coord, 0.5)
	_assert(ball.is_in_goal(), "a remote shot sits in the net waiting for the room")
	rc.online = false
	rc.room_disconnected.emit("test")
	_assert(String(coord.get_state().get("kicker_id", "x")).is_empty(), "disconnecting forgets the shot owner")
	_assert(not ball.is_in_goal() and ball.get_rel_pos().is_equal_approx(centre), "and the ball is back on the spot, kickable offline")

	coord.dispose()
	_free(main)


# =============================================================================
# 5. RoomSyncClient
# =============================================================================

func _test_room_client_parsing() -> void:
	print("\n[5/6] RoomSyncClient: ball messages...")
	var rc := RoomClientCls.new()
	rc.auto_reconnect = false
	root.add_child(rc)
	var got: Array = []
	rc.ball_state_received.connect(func(b: Dictionary): got.append(["state", b]))
	rc.ball_goal_received.connect(func(m: Dictionary): got.append(["goal", m]))
	rc._handle_inbound_text(JSON.stringify({"type": "ball_state", "ball": _ball_msg(3, Vector3(1.5, 0.6, -2.0), Vector3(4.0, 0.0, 0.0), "ply_a", 2)}))
	_assert(got.size() == 1 and got[0][0] == "state" and int(got[0][1]["seq"]) == 3 and int(got[0][1]["total_goals"]) == 2, "ball_state is parsed and emitted")
	rc._handle_inbound_text(JSON.stringify({"type": "ball_goal", "side": "west", "scorer_name": "Ada", "scorer_id": "ply_a", "scorer_goals": 2, "ball": _ball_msg(4, Vector3(0.0, 0.6, 0.0), Vector3.ZERO, "", 3)}))
	_assert(got.size() == 2 and got[1][0] == "goal" and String(got[1][1]["side"]) == "west", "ball_goal is parsed and emitted")
	rc._handle_inbound_text(JSON.stringify({"type": "room_snapshot", "room_code": "TST1", "self_player_id": "ply_me", "peers": [], "ball": _ball_msg(9, Vector3(0.0, 0.6, 0.0), Vector3.ZERO, "", 7)}))
	_assert(got.size() == 3 and got[2][0] == "state" and int(got[2][1]["seq"]) == 9, "the room snapshot delivers the ball on join")
	_assert(not rc.send_ball_kick(Vector3.ZERO, Vector3.ZERO) and not rc.send_ball_goal(1, "east"), "nothing is sent without an open room socket")
	_free(rc)


# =============================================================================
# 6. MainController
# =============================================================================

func _test_main_integration() -> void:
	print("\n[6/6] MainController: ball on the NYC court, the player kicks it...")
	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	_assert(packed != null, "main.tscn loads cleanly")
	if packed == null:
		return
	var main := packed.instantiate() as MainCtrlCls
	root.add_child(main)
	if main.progression_store != null:
		main.progression_store.save_path = ""
		main.progression_store.reset_to_defaults(false)
	main.set_ui_screen(MainCtrlCls.SCREEN_PLAY, false)
	_assert(main.ball_coord != null and main.ball_coord.ball != null, "MainController owns the Plaza Ball coordinator")
	if main.ball_coord == null or main.ball_coord.ball == null:
		root.remove_child(main)
		main.free()
		return
	var ball: PlazaBallCls = main.ball_coord.ball
	_assert(ball.count_raw_primitives() == 0, "ball in the live scene uses 0 raw primitives")
	_assert(ball.pitch_center.is_equal_approx(main.battle_court.court_center) and not ball.is_suspended(), "the pitch sits on the NYC Battle Court and is open")
	_assert(String(main.battle_court.get_standby_lines().get("header", "")) == "PLAZA BALL · OPEN PITCH", "the live court pillar announces the pitch")
	for _i in range(70):
		await physics_frame
	_assert(ball.get_obstacle_count() >= 1, "street props on the NYC pitch are registered as bumpers (%d)" % ball.get_obstacle_count())

	# Put the player just west of the ball and let the real physics loop run it into the ball.
	main.player.global_position = ball.pitch_center + Vector3(-1.0, 0.0, 0.0)
	main.player.velocity = Vector3(6.0, 0.0, 0.0)
	for _i in range(3):
		main.player.velocity = Vector3(6.0, 0.0, 0.0)
		await physics_frame
	_assert(ball.is_moving() or ball.get_rel_pos().x > 0.5, "running into the ball in the live scene kicks it")
	for _i in range(20):
		await physics_frame
	_assert(bool(main.ball_coord.get_state().get("objective_shown", false)), "near the pitch the compass objective line shows the Plaza Ball")
	_assert(main.hud.get_top_center_occupant() in ["compass", "alert"], "the top-center slot still has exactly one occupant (%s)" % main.hud.get_top_center_occupant())

	root.remove_child(main)
	main.free()
