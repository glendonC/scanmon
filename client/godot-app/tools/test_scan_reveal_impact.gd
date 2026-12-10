extends SceneTree
## The reveal's impact: the tell, the rarity marks, the landing, the stamps and their sounds.
##
## Headless checks for what the reveal adds on top of its beats: a stage that is a pure function
## of the reveal's clock, a hit-stop that costs no time, cues that fire once and in order, and
## nothing left behind when the screen goes away. No renderer and no server are needed.
##
## Run:
##   /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_scan_reveal_impact.gd

const DS = preload("res://ui/design_system.gd")
const EmergeCls = preload("res://ui/emergence_screen.gd")
const StageCls = preload("res://ui/scan_reveal_stage.gd")
const PhotoFxCls = preload("res://ui/scan_reveal_photo_fx.gd")
const ScanCls = preload("res://ui/scan_screen.gd")
const AudioCls = preload("res://audio/scanmon_audio_engine.gd")
const StoreCls = preload("res://sim_core/progression_store.gd")
const RoomClientCls = preload("res://net/room_sync_client.gd")
const MainCls = preload("res://scenes/main_controller.gd")

const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
const TIERS: PackedStringArray = ["common", "uncommon", "rare", "epic", "mythic"]
## Reveal length by tier. These are fixed: nothing in the reveal may add waiting.
const DURATION_S: PackedFloat32Array = [5.5, 5.5, 7.0, 9.5, 9.5]
const NEW_SPECIES_S: float = 12.1

var _blueprints: Array = []
var _passed: int = 0
var _total: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	_total += 1
	if cond:
		_passed += 1
	else:
		_failures.append(msg)
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var t0: int = Time.get_ticks_usec()
	print("=================================================================")
	print("scan reveal impact: tell, marks, landing, stamps, sounds")
	print("=================================================================")
	_blueprints = preload("res://creatures/pipeline3b_assembler.gd").load_golden_blueprints()
	_test_shape()
	_test_impact_sound()
	for res in RESOLUTIONS:
		await _test_stage_lifetime(res)
	for res in RESOLUTIONS:
		await _test_impact(res)
	for res in RESOLUTIONS:
		await _test_cues_and_stamps(res)
	_test_photo_reading()
	for res in RESOLUTIONS:
		await _test_analysis_on_photo(res)
	for res in RESOLUTIONS:
		await _test_handoff(res)
	_test_discoverer_name()
	_test_landing_light()
	for res in RESOLUTIONS:
		await _test_tell_and_wide(res)
	_test_long_wait_rows()
	for res in RESOLUTIONS:
		await _test_long_wait(res)

	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("-----------------------------------------------------------------")
	print("Assertions: %d / %d passed (%.1f ms)" % [_passed, _total, ms])
	if _failures.is_empty():
		print("STATUS: PASS (0 failures)")
		quit(0)
	else:
		print("STATUS: FAIL (%d failures)" % _failures.size())
		for f in _failures:
			print("  - ", f)
		quit(1)


# =============================================================================
# Helpers
# =============================================================================
func _settle(frames: int = 3) -> void:
	for i in range(frames):
		await process_frame


func _orphans() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


func _make_viewport(res: Vector2) -> SubViewport:
	var sv := SubViewport.new()
	sv.size = Vector2i(res)
	sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(sv)
	return sv


func _make_host(sv: SubViewport, res: Vector2) -> Control:
	var host := Control.new()
	host.name = "Host"
	host.size = res
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(host)
	return host


func _free_host(sv: SubViewport, host: Control) -> void:
	sv.remove_child(host)
	host.free()
	root.remove_child(sv)
	sv.free()


func _find_named(n: Node, node_name: String) -> Node:
	for c in n.get_children():
		if c.name == node_name:
			return c
		var deep := _find_named(c, node_name)
		if deep != null:
			return deep
	return null


func _with_tier(bp: Dictionary, tier: String) -> Dictionary:
	var out: Dictionary = bp.duplicate(true)
	var tax: Dictionary = out.get("taxonomy", {})
	tax["rarity_tier"] = tier
	out["taxonomy"] = tax
	return out


func _tier_color(tier: String) -> Color:
	return Color.html(String(StoreCls.get_rarity_meta(tier)["color"]))


func _hold_at_time(em: Control, bp: Dictionary, t: float, meta: Dictionary = {}) -> void:
	## Holds the reveal at `t` seconds.
	em.set_preview_state(bp, 0.0, 1.65, meta)
	em.set_preview_state(bp, t / em.get_reveal_duration(), 1.65, meta)


func _hold_at(em: Control, bp: Dictionary, beat: int, extra_s: float, meta: Dictionary = {}) -> void:
	## Holds the reveal at `extra_s` seconds into a beat.
	em.set_preview_state(bp, 0.0, 1.65, meta)
	_hold_at_time(em, bp, em.get_beat_start(beat) + extra_s, meta)


func _play(em: Control) -> void:
	## Runs a started reveal to its end, a twentieth of a second at a time.
	var guard: int = 0
	while em.is_processing() and guard < 2000:
		em._process(0.05)
		guard += 1


func _f(stage: Node, material: String, param: String) -> float:
	return float(stage.get_param(material, param))


func _c(stage: Node, material: String, param: String) -> Color:
	var v: Variant = stage.get_param(material, param)
	return v if v is Color else Color(0.0, 0.0, 0.0, 0.0)


func _photo() -> Texture2D:
	var img := Image.create(64, 48, false, Image.FORMAT_RGB8)
	img.fill(Color(0.4, 0.5, 0.6))
	return ImageTexture.create_from_image(img)


# =============================================================================
# 1. The shape of the reveal, as plain functions of time
# =============================================================================
func _test_shape() -> void:
	print("\n[1] the shape of the impact")
	var last_hold: float = 0.0
	var last_motes: int = 0
	for rank in range(5):
		var hold: float = StageCls.hitstop_s(rank)
		_assert(hold > last_hold and hold >= 0.06 and hold <= 0.14 and hold < StageCls.CATCH_UP_S, "rank %d holds the picture longer than the rank below, and for at most 0.14 s (%.2f)" % [rank, hold])
		last_hold = hold
		# The hold costs no time: the picture's clock is the reveal's clock again after 0.35 s.
		var impact: float = 2.1
		var prev: float = -1.0
		var monotone: bool = true
		for i in range(0, 400):
			var t: float = float(i) * 0.01
			var tv: float = StageCls.visual_time(t, impact, hold)
			monotone = monotone and tv >= prev - 0.00001 and tv <= t + 0.00001
			prev = tv
		_assert(monotone, "rank %d: the picture's clock never runs backwards and never runs ahead" % rank)
		_assert(is_equal_approx(StageCls.visual_time(impact - 0.3, impact, hold), impact - 0.3) and is_equal_approx(StageCls.visual_time(impact + hold * 0.5, impact, hold), impact) and is_equal_approx(StageCls.visual_time(impact + StageCls.CATCH_UP_S, impact, hold), impact + StageCls.CATCH_UP_S) and is_equal_approx(StageCls.visual_time(impact + 2.0, impact, hold), impact + 2.0), "rank %d: the picture holds at the impact and has caught up %.2f s later" % [rank, StageCls.CATCH_UP_S])

		# Marks: one more per tier, none before the rarity beat, all lit before it ends.
		_assert(StageCls.mark_count(rank) == rank + 1, "rank %d has %d marks on the floor" % [rank, rank + 1])
		for len_s in [0.7, 1.0, 1.5]:
			var early: float = StageCls.marks_lit(0.99, 1.0, len_s, rank)
			var late: float = StageCls.marks_lit(1.0 + len_s - 0.01, 1.0, len_s, rank)
			var grows: bool = true
			var was: float = 0.0
			for i in range(0, 160):
				var lit: float = StageCls.marks_lit(1.0 + float(i) * 0.01, 1.0, len_s, rank)
				grows = grows and lit >= was - 0.00001
				was = lit
			_assert(is_zero_approx(early) and is_equal_approx(late, float(rank + 1)) and grows, "rank %d: every mark is lit before a %.1f s rarity beat ends (%.2f of %d)" % [rank, len_s, late, rank + 1])
		if rank > 0:
			# One at a time: when the first is fully lit the last has not started.
			var first_up: float = StageCls.marks_lit(1.0 + StageCls.MARK_RISE_S, 1.0, 1.5, rank)
			_assert(first_up >= 1.0 and first_up < float(rank + 1), "rank %d: the marks light one after another (%.2f lit when the first is up)" % [rank, first_up])

		# The landing: big, then settled, and bigger for a rarer creature.
		var pop0: float = StageCls.pop_scale(0.0, rank)
		_assert(is_equal_approx(StageCls.pop_scale(-0.1, rank), 1.0) and pop0 >= 1.10 and pop0 <= 1.21 and absf(StageCls.pop_scale(0.8, rank) - 1.0) < 0.01, "rank %d lands %.0f%% large and is its own size again in under a second" % [rank, (pop0 - 1.0) * 100.0])
		var kick0: float = StageCls.kick_gain(0.0, rank)
		_assert(is_equal_approx(StageCls.kick_gain(-0.1, rank), 1.0) and kick0 < 0.95 and kick0 >= 0.85 and absf(StageCls.kick_gain(1.0, rank) - 1.0) < 0.01, "rank %d: the camera kicks in to %.2f and is back within a second" % [rank, kick0])
		if rank > 0:
			_assert(pop0 > StageCls.pop_scale(0.0, rank - 1) and kick0 < StageCls.kick_gain(0.0, rank - 1), "rank %d lands bigger and kicks harder than the rank below" % rank)
		var motes: int = StageCls.mote_count(rank)
		_assert(motes > last_motes and motes <= StageCls.MOTE_MAX, "rank %d throws %d squares, more than the rank below and never above %d" % [rank, motes, StageCls.MOTE_MAX])
		last_motes = motes
	_assert(StageCls.hitstop_s(99) == StageCls.hitstop_s(4) and StageCls.mote_count(99) == StageCls.mote_count(4) and StageCls.mark_count(-3) == 1, "a rank outside the table is clamped to it")

	# The room's colour comes from the creature, and is never grey.
	var grey_first: Array[Color] = [Color.from_hsv(0.0, 0.02, 0.6), Color.from_hsv(0.33, 0.7, 0.5), Color.from_hsv(0.6, 0.8, 0.5)]
	var red_first: Array[Color] = [Color.from_hsv(0.0, 0.7, 0.5), Color.from_hsv(0.33, 0.7, 0.5)]
	var none: Array[Color] = []
	_assert(absf(StageCls.own_tint(red_first).h - 0.0) < 0.01 and StageCls.own_tint(red_first).s >= 0.22 and StageCls.own_tint(red_first).v > 0.9, "the room takes the creature's main colour, made bright")
	_assert(absf(StageCls.own_tint(grey_first).h - 0.33) < 0.01, "a grey main colour gives way to the creature's first real colour")
	_assert(StageCls.own_tint(none).is_equal_approx(DS.INK_2), "a creature with no palette gets a neutral room")


# =============================================================================
# 2. The impact cue
# =============================================================================
func _test_impact_sound() -> void:
	print("\n[2] the impact cue")
	var eng := AudioCls.new()
	root.add_child(eng)
	var wav: AudioStreamWAV = eng._get_or_build_stream("reveal_impact")
	var peak: int = 0
	if wav != null:
		for i in range(0, wav.data.size() - 1, 2):
			peak = maxi(peak, absi(wav.data.decode_s16(i)))
	_assert(wav != null and wav.stereo and peak > 6000 and peak < 32767, "the impact cue is audible and does not clip (peak %d)" % peak)
	_assert(wav != null and wav.get_length() >= 0.5 and wav.get_length() <= 0.9, "the impact cue is over in under a second (%.2f s)" % (wav.get_length() if wav != null else 0.0))
	_assert(AudioCls.REVEAL_SFX_KEYS.has("reveal_impact"), "the impact cue is built ahead with the other reveal cues")
	var common: Dictionary = AudioCls.reveal_cue_for_moment("impact", {"rank": 0})
	var mythic: Dictionary = AudioCls.reveal_cue_for_moment("impact", {"rank": 4})
	_assert(String(common.get("key", "")) == "reveal_impact" and is_equal_approx(float(common["pitch"]), 1.0) and float(mythic["pitch"]) < float(common["pitch"]) and float(mythic["pitch"]) >= 0.8, "a rarer creature lands deeper (%.2f against %.2f)" % [float(mythic["pitch"]), float(common["pitch"])])
	_assert(AudioCls.reveal_cue_for_moment("call").is_empty() and AudioCls.reveal_cue_for_moment("nonsense").is_empty(), "the call is the creature's own voice, not a cue")
	_assert(AudioCls.reveal_cue_for_beat("voice").is_empty(), "the voice beat itself stays silent: the impact and the call carry it")
	eng.play_reveal_sfx("reveal_impact", 0.9)
	_assert(String(eng.get("_last_played_key")) == "reveal_impact", "play_reveal_sfx plays the impact cue")
	root.remove_child(eng)
	eng.free()


# =============================================================================
# 3. The stage exists only while the screen is on, and leaves nothing behind
# =============================================================================
func _test_stage_lifetime(res: Vector2) -> void:
	var tag := "stage %dx%d" % [int(res.x), int(res.y)]
	print("\n[3] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var env: Environment = em.get("_stage_env") as Environment
	var key: DirectionalLight3D = em.get("_stage_key") as DirectionalLight3D
	var cam: Camera3D = em.get("_stage_cam") as Camera3D
	var glow_was: bool = env.glow_enabled if env != null else false
	_assert(em.get_stage_fx() == null and _find_named(em, "RevealStageFX") == null and _find_named(em, "RevealBackdrop") == null, "%s: no stage is built before a scan" % tag)

	# Built while the scan waits, so its shaders are ready before the first beat.
	em.begin_scan(_photo())
	await _settle(2)
	var stage: Node = em.get_stage_fx()
	_assert(stage != null and _find_named(em, "RevealBackdrop") != null and _find_named(em, "RevealGround") != null and _find_named(em, "RevealBeam") != null and _find_named(em, "RevealMotes") != null, "%s: the stage is built while the scan waits" % tag)
	_assert(stage != null and is_zero_approx(_f(stage, "beam", "u_gain")) and is_zero_approx(_f(stage, "room", "u_flash")) and is_zero_approx(_f(stage, "floor", "u_marks")) and _c(stage, "room", "u_tint").is_equal_approx(DS.INK_2), "%s: a waiting stage is neutral and quiet" % tag)
	_assert(stage != null and not stage.is_processing() and not stage.is_physics_processing(), "%s: the stage runs no per-frame script of its own" % tag)
	var motes := _find_named(em, "RevealMotes") as MultiMeshInstance3D
	_assert(motes != null and motes.multimesh.instance_count == StageCls.MOTE_MAX and motes.multimesh.visible_instance_count <= StageCls.MOTE_MAX, "%s: the squares are one bounded batch (%d)" % [tag, motes.multimesh.instance_count if motes != null else -1])

	# Hidden: freed, and what it borrowed is put back.
	em.visible = false
	await _settle(2)
	_assert(em.get_stage_fx() == null and _find_named(em, "RevealStageFX") == null and _find_named(em, "RevealBackdrop") == null, "%s: hiding the screen frees the stage" % tag)
	_assert(env != null and env.glow_enabled == glow_was and is_equal_approx(key.light_energy, StageCls.KEY_ENERGY) and is_zero_approx(cam.rotation.z), "%s: the glow, the light and the camera are as they were" % tag)
	em.visible = true
	await _settle(2)
	_assert(em.get_stage_fx() != null, "%s: showing the screen again builds it again" % tag)

	# A reveal, held at its loudest moment, then the screen goes away.
	var bp: Dictionary = _with_tier(_blueprints[0], "mythic")
	_hold_at(em, bp, EmergeCls.Beat.VOICE, 0.02, {"is_first_discovery": true, "first_discoverer_name": "Ada"})
	await _settle(2)
	_assert(em.get_stage_fx() != null and em.get_stage_fx().get_mote_count() == StageCls.mote_count(4), "%s: a mythic reveal shows its full count of squares (%d)" % [tag, em.get_stage_fx().get_mote_count() if em.get_stage_fx() != null else -1])
	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])


# =============================================================================
# 4. The tell, the rarity and the landing
# =============================================================================
func _test_impact(res: Vector2) -> void:
	var tag := "impact %dx%d" % [int(res.x), int(res.y)]
	print("\n[4] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var B := EmergeCls.Beat
	var skip := _find_named(em, "SkipRevealButton") as DS.DSButton
	var cam: Camera3D = em.get("_stage_cam") as Camera3D
	var last_flash: float = 0.0
	var last_hold: float = 0.0

	for rank in range(TIERS.size()):
		var tier: String = TIERS[rank]
		var bp: Dictionary = _with_tier(_blueprints[0], tier)
		var col: Color = _tier_color(tier)
		var who := "%s %s" % [tag, tier]

		# Timing is fixed.
		em.set_preview_state(bp, 0.0)
		_assert(is_equal_approx(em.get_reveal_duration(), DURATION_S[rank]), "%s: the reveal still takes %.1f s (%.2f)" % [who, DURATION_S[rank], em.get_reveal_duration()])
		_assert(is_equal_approx(em.get_impact_time(), em.get_creature_visible_at()) and is_equal_approx(em.get_impact_time(), em.get_beat_start(B.VOICE)), "%s: the creature lands the moment it stands solid (%.2f s)" % [who, em.get_impact_time()])
		var stage: Node = em.get_stage_fx()
		_assert(stage != null and stage.get_rank() == rank, "%s: the stage knows the rarity (%d)" % [who, stage.get_rank() if stage != null else -1])
		if stage == null:
			continue

		# The tell: the stage wakes, and says nothing about the creature yet.
		_hold_at(em, bp, B.SILHOUETTE, em.get_beat_start(B.RARITY) - 0.02)
		_assert(_c(stage, "room", "u_tint").is_equal_approx(DS.INK_2) and _c(stage, "beam", "u_color").is_equal_approx(DS.INK_2) and is_zero_approx(_f(stage, "floor", "u_marks")) and is_zero_approx(_f(stage, "motes", "u_tier_k")), "%s: before the rarity beat the stage is neutral, with no mark lit" % who)
		_assert(_f(stage, "beam", "u_gain") > 0.2 and _f(stage, "motes", "u_gather") > 0.5 and is_zero_approx(_f(stage, "room", "u_flash")), "%s: a column of light and gathering squares say something is coming" % who)
		_assert(skip.is_visible_in_tree(), "%s: the tell can be skipped" % who)

		# The rarity: colour arrives late, and the marks count the tier.
		_hold_at(em, bp, B.ENTRANCE, -0.01)
		_assert(_c(stage, "room", "u_tint").is_equal_approx(col) and _c(stage, "beam", "u_color").is_equal_approx(col) and _c(stage, "floor", "u_mark_color").is_equal_approx(col), "%s: the room, the column and the marks take the tier's colour" % who)
		_assert(is_equal_approx(stage.get_marks_lit(), float(rank + 1)) and is_equal_approx(_f(stage, "floor", "u_marks"), float(rank + 1)), "%s: %d marks are lit when the rarity beat ends (%.2f)" % [who, rank + 1, stage.get_marks_lit()])
		_assert((_f(stage, "room", "u_rays") > 0.3) == (rank >= 3), "%s: rays stand behind an epic or mythic creature only (%.2f)" % [who, _f(stage, "room", "u_rays")])
		_assert(is_equal_approx(em.get("_driver").scale.x, 1.0) and is_zero_approx(_f(stage, "room", "u_flash")) and _f(stage, "floor", "u_shock") < 0.0, "%s: nothing has landed yet" % who)

		# The landing: flash, wave, pop, kick, and the picture holds.
		var hold: float = em.get_hitstop_s()
		_hold_at(em, bp, B.VOICE, 0.0)
		var flash: float = _f(stage, "room", "u_flash")
		_assert(flash >= 0.45 and flash <= 0.8 and _f(stage, "floor", "u_shock") >= 0.0 and em.get("_driver").scale.x >= 1.09 and stage.get_camera_gain() <= 0.95, "%s: the creature lands with a flash, a wave, a pop and a kick (flash %.2f, size %.2f, camera %.2f)" % [who, flash, em.get("_driver").scale.x, stage.get_camera_gain()])
		_assert(flash > last_flash and hold > last_hold, "%s: it lands harder and holds longer than the tier below (%.2f, %.2f s)" % [who, flash, hold])
		last_flash = flash
		last_hold = hold
		_hold_at(em, bp, B.VOICE, hold * 0.6)
		_assert(is_equal_approx(stage.get_visual_time(), em.get_impact_time()) and em.get("_driver").scale.x >= 1.09, "%s: the picture holds for %.2f s at the impact" % [who, hold])
		_assert(skip.is_visible_in_tree() and not em.is_meet_enabled(), "%s: the hold can be skipped too" % who)
		_hold_at(em, bp, B.VOICE, StageCls.CATCH_UP_S)
		_assert(is_equal_approx(stage.get_visual_time(), em.get_reveal_time()), "%s: %.2f s later the picture has caught up with the clock" % [who, StageCls.CATCH_UP_S])

		# After: the room is the creature's own colour and the column is gone.
		_hold_at(em, bp, B.NAME, 0.3)
		_assert(_c(stage, "room", "u_tint").is_equal_approx(stage.get_own_color()) and _f(stage, "beam", "u_gain") < 0.01 and _f(stage, "room", "u_flash") < 0.05, "%s: after the landing the room is the creature's own colour" % who)
		_assert(is_equal_approx(_f(stage, "floor", "u_marks"), float(rank + 1)) and _f(stage, "motes", "u_impact_t") == em.get_impact_time(), "%s: its marks stay lit under it" % who)

		# At rest: the creature is its own size, the camera is level and at its resting distance.
		em.set_preview_state(bp, 1.0)
		_assert(absf(em.get("_driver").scale.x - 1.0) < 0.002 and absf(stage.get_camera_gain() - 1.0) < 0.002 and absf(cam.rotation.z) < 0.0005 and _f(stage, "floor", "u_shock") > 1.0, "%s: at the end everything has settled (size %.3f, camera %.3f)" % [who, em.get("_driver").scale.x, stage.get_camera_gain()])
		_assert(not skip.is_visible_in_tree() and em.is_meet_enabled(), "%s: the way into the world is open" % who)

		# A pure function of the clock: any moment looks the same however it was reached.
		_hold_at(em, bp, B.VOICE, 0.05)
		var a_flash: float = _f(stage, "room", "u_flash")
		var a_size: float = em.get("_driver").scale.x
		var a_cam: Vector3 = cam.position
		_hold_at(em, bp, B.STATS, 0.4)
		_hold_at(em, bp, B.VOICE, 0.05)
		_assert(is_equal_approx(_f(stage, "room", "u_flash"), a_flash) and is_equal_approx(em.get("_driver").scale.x, a_size) and cam.position.is_equal_approx(a_cam), "%s: a moment looks the same however the clock got there" % who)

	# Skipping is there at every beat of the long reveal.
	var long_bp: Dictionary = _with_tier(_blueprints[0], "epic")
	var meta: Dictionary = {"is_first_discovery": true, "first_discoverer_name": "Ada"}
	var always: bool = true
	for beat in [B.SILHOUETTE, B.RARITY, B.ENTRANCE, B.VOICE, B.NAME, B.DISCOVERY, B.STATS, B.MOVES]:
		_hold_at(em, long_bp, beat, 0.01, meta)
		always = always and skip.is_visible_in_tree()
	_assert(always, "%s: Skip is on screen at the start of every beat" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])


# =============================================================================
# 5. Cues in order, the name stamp, and the new species sequence
# =============================================================================
func _test_cues_and_stamps(res: Vector2) -> void:
	var tag := "cues %dx%d" % [int(res.x), int(res.y)]
	print("\n[5] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var B := EmergeCls.Beat
	var log: Array[String] = []
	var at: Array[float] = []
	var infos: Array[Dictionary] = []
	em.reveal_beat.connect(func(id: String, info: Dictionary):
		if id == "stat" or id == "move":
			return
		log.append(id)
		at.append(em.get_reveal_time())
		infos.append(info)
	)
	em.reveal_cue.connect(func(id: String, info: Dictionary):
		log.append("cue:" + id)
		at.append(em.get_reveal_time())
		infos.append(info)
	)
	var name_lbl := _find_named(em, "CreatureName") as Label
	var origin_lbl := _find_named(em, "CreatureOrigin") as Label
	var species_lbl := _find_named(em, "NewSpeciesTitle") as Label
	var disc_lbl := _find_named(em, "DiscoveryLine") as Label
	var disc_box := _find_named(em, "DiscoveryBox") as Control
	var flash := _find_named(em, "StampFlash") as ColorRect
	var plate := _find_named(em, "EmergenceInfoPlate") as Control

	# Every tier, played: one impact, then the call, then the name. No cue twice, no time added.
	for rank in range(TIERS.size()):
		var tier: String = TIERS[rank]
		var bp: Dictionary = _with_tier(_blueprints[0], tier)
		log.clear()
		at.clear()
		infos.clear()
		em.start_emergence(bp, true)
		_play(em)
		var want: Array[String] = ["silhouette", "rarity", "entrance", "voice", "cue:impact", "cue:call", "name", "stats", "moves", "done"]
		_assert(log == want, "%s %s: one cue at a time, in order (%s)" % [tag, tier, ", ".join(log)])
		if log != want:
			continue
		var i_impact: int = log.find("cue:impact")
		var i_call: int = log.find("cue:call")
		_assert(at[i_impact] - em.get_impact_time() < 0.051 and at[i_impact] >= em.get_impact_time() - 0.0001, "%s %s: the impact sounds as the creature lands (%.2f s)" % [tag, tier, at[i_impact]])
		_assert(at[i_call] >= em.get_impact_time() + em.get_hitstop_s() + EmergeCls.CALL_LEAD_S - 0.0001 and at[i_call] - em.get_impact_time() < 0.25 and at[i_call] < em.get_beat_start(B.NAME), "%s %s: the creature calls once the hold lets go, before its name (%.2f s after the impact)" % [tag, tier, at[i_call] - em.get_impact_time()])
		_assert(int(infos[i_impact].get("rank", -1)) == rank and String(infos[i_impact].get("tier", "")) == tier, "%s %s: the impact carries the rarity" % [tag, tier])
		_assert(is_equal_approx(at[at.size() - 1], DURATION_S[rank]) and is_equal_approx(em.get_reveal_time(), DURATION_S[rank]) and bool(infos[infos.size() - 1].get("voiced", false)), "%s %s: the reveal ends at %.1f s with the creature voiced (%.2f)" % [tag, tier, DURATION_S[rank], at[at.size() - 1]])

	# Skipped before the landing: no late impact, and the end says the creature was not voiced.
	var rare: Dictionary = _with_tier(_blueprints[0], "rare")
	log.clear()
	infos.clear()
	at.clear()
	em.start_emergence(rare, true)
	for i in range(10):
		em._process(0.05)
	em.skip_reveal()
	for i in range(10):
		em._process(0.05)
	_assert(not log.has("cue:impact") and not log.has("cue:call") and log[log.size() - 1] == "done" and bool(infos[infos.size() - 1].get("skipped", false)) and not bool(infos[infos.size() - 1].get("voiced", true)), "%s: a reveal skipped early plays no impact afterwards (%s)" % [tag, ", ".join(log)])
	# Skipped during the hold: the impact has sounded, the call has not, and the end says so.
	log.clear()
	infos.clear()
	at.clear()
	em.start_emergence(rare, true)
	var guard: int = 0
	while not log.has("cue:impact") and guard < 400:
		em._process(0.02)
		guard += 1
	em.skip_reveal()
	_assert(log.count("cue:impact") == 1 and not log.has("cue:call") and not bool(infos[infos.size() - 1].get("voiced", true)), "%s: skipped inside the hold, the creature still gets its voice at the end (%s)" % [tag, ", ".join(log)])
	_assert((em.get("_driver") as Node).is_processing() and absf(em.get("_driver").scale.x - 1.0) < 0.002, "%s: a skip lets the creature move again, at its own size" % tag)

	# The name lands like a stamp: large, then to size in a few frames, with one flash.
	_hold_at(em, rare, B.NAME, 0.0)
	await _settle(2)
	_assert(name_lbl.is_visible_in_tree() and is_equal_approx(em.get_name_stamp_scale(), 1.5) and name_lbl.modulate.a < 0.05, "%s: the name starts large and unseen (%.2f)" % [tag, em.get_name_stamp_scale()])
	_hold_at(em, rare, B.NAME, EmergeCls.NAME_STAMP_S * 0.5)
	await _settle(2)
	var mid: float = em.get_name_stamp_scale()
	_assert(mid > 1.0 and mid < 1.5 and name_lbl.modulate.a > 0.5, "%s: half way it is on its way down (%.2f)" % [tag, mid])
	_hold_at(em, rare, B.NAME, EmergeCls.NAME_STAMP_S + 0.005)
	await _settle(2)
	_assert(is_equal_approx(em.get_name_stamp_scale(), 1.0) and is_equal_approx(name_lbl.modulate.a, 1.0) and flash.visible and flash.color.a > 0.1 and flash.color.a <= 0.22, "%s: the name is at size after %.2f s and the plate flashes once (%.2f)" % [tag, EmergeCls.NAME_STAMP_S, flash.color.a])
	_assert(flash.get_global_rect().is_equal_approx(plate.get_global_rect()) and flash.mouse_filter == Control.MOUSE_FILTER_IGNORE, "%s: the flash covers the plate and takes no input" % tag)
	_assert(origin_lbl.modulate.a < 0.2, "%s: the line under the name waits for the stamp" % tag)
	_hold_at(em, rare, B.NAME, 0.8)
	await _settle(2)
	_assert(not flash.visible and is_equal_approx(origin_lbl.modulate.a, 1.0) and is_equal_approx(em.get_name_stamp_scale(), 1.0) and not disc_box.is_visible_in_tree(), "%s: then the plate is still, and a known species gets no new species line" % tag)

	# A new species: told from the first frame, then its own stamp and the discoverer's name.
	var meta: Dictionary = {"is_first_discovery": true, "first_discoverer_name": "Ada"}
	var mythic: Dictionary = _with_tier(_blueprints[1] if _blueprints.size() > 1 else _blueprints[0], "mythic")
	log.clear()
	at.clear()
	infos.clear()
	em.start_emergence(mythic, true, meta)
	_play(em)
	var want_new: Array[String] = ["silhouette", "rarity", "entrance", "voice", "cue:impact", "cue:call", "name", "discovery", "stats", "moves", "done"]
	_assert(log == want_new and is_equal_approx(em.get_reveal_time(), NEW_SPECIES_S), "%s: a new species plays its own beat after the name and still takes %.1f s (%s)" % [tag, NEW_SPECIES_S, ", ".join(log)])
	_assert(bool(infos[log.find("cue:impact")].get("first_discovery", false)), "%s: the impact says it is a first discovery" % tag)
	var stage: Node = em.get_stage_fx()
	_hold_at(em, mythic, B.SILHOUETTE, 0.5, meta)
	await _settle(2)
	var header: Variant = em.get("_header")
	_assert(header != null and String(header.title) == "Nobody has seen this before" and (header as Control).is_visible_in_tree() and not name_lbl.is_visible_in_tree(), "%s: a new species says so before anything else is shown (%s)" % [tag, String(header.title) if header != null else ""])
	_assert(_f(stage, "motes", "u_rain") > 0.2 and _c(stage, "room", "u_tint").is_equal_approx(DS.INK_2), "%s: squares fall from above while the room is still neutral" % tag)
	_hold_at(em, mythic, B.DISCOVERY, 0.0, meta)
	await _settle(2)
	_assert(disc_box.is_visible_in_tree() and species_lbl.text == "NEW SPECIES" and species_lbl.scale.x > 1.4 and disc_lbl.modulate.a < 0.05, "%s: NEW SPECIES starts large, before the discoverer's line (%.2f)" % [tag, species_lbl.scale.x])
	_assert(species_lbl.get_theme_font_size("font_size") > disc_lbl.get_theme_font_size("font_size"), "%s: NEW SPECIES is set larger than the line under it" % tag)
	_hold_at(em, mythic, B.DISCOVERY, EmergeCls.NAME_STAMP_S + 0.005, meta)
	await _settle(2)
	_assert(is_equal_approx(species_lbl.scale.x, 1.0) and is_equal_approx(species_lbl.modulate.a, 1.0) and flash.visible and _f(stage, "floor", "u_shock2") >= 0.0 and _f(stage, "room", "u_flash") > 0.15, "%s: it stamps to size with a second wave and a flash" % tag)
	_hold_at(em, mythic, B.DISCOVERY, 1.2, meta)
	await _settle(2)
	_assert(disc_lbl.text == "First found by Ada" and is_equal_approx(disc_lbl.modulate.a, 1.0) and _f(stage, "motes", "u_rain") > 0.9 and _f(stage, "room", "u_rays") > 0.8 and stage.get_camera_gain() < 0.93, "%s: then the discoverer is named, under falling squares, with the camera close (%.2f)" % [tag, stage.get_camera_gain()])
	_assert(is_equal_approx(em.get_name_stamp_scale(), 1.0) and is_equal_approx(name_lbl.modulate.a, 1.0), "%s: the creature's name stays put while the new species line lands" % tag)
	_hold_at(em, mythic, B.STATS, 0.5, meta)
	_assert(absf(stage.get_camera_gain() - 1.0) < 0.01 and is_zero_approx(stage.get_camera_pitch()) and _f(stage, "motes", "u_rain") < 0.01, "%s: the camera is back before the stats are dealt" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])


# =============================================================================
# 6. The analysis: what is read off the photo, as plain functions
# =============================================================================
func _banded_image(w: int, h: int) -> Image:
	## Left third red, middle third green, right third blue.
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var third: int = int(w / 3.0)
	img.fill_rect(Rect2i(0, 0, third, h), Color(1.0, 0.0, 0.0))
	img.fill_rect(Rect2i(third, 0, third, h), Color(0.0, 1.0, 0.0))
	img.fill_rect(Rect2i(third * 2, 0, w - third * 2, h), Color(0.0, 0.0, 1.0))
	return img


func _seen_fixture() -> Dictionary:
	return {
		"object_label": "glazed terracotta ceramic mug",
		"longest_axis_cm": 11.6,
		"materials": [{"family": "ceramic_mineral", "share": 0.82}, {"family": "glass_crystalline", "share": 0.11}],
		"palette": [{"hex": "#0000FF"}, {"hex": "#FF0000"}, {"hex": "#00FF00"}],
		"traits": [
			{"id": "rigidity", "value": 0.88}, {"id": "elasticity", "value": 0.07},
			{"id": "inertia_mass", "value": 0.42}, {"id": "conductivity", "value": 0.05},
			{"id": "thermal_responsiveness", "value": 0.71}, {"id": "optical_reflectivity", "value": 0.36},
			{"id": "acoustic_resonance", "value": 0.64},
		],
	}


func _test_photo_reading() -> void:
	print("\n[6] reading the photo")
	var img := _banded_image(300, 200)
	var want: Array[Color] = [Color(0.0, 0.0, 1.0), Color(1.0, 0.0, 0.0), Color(0.0, 1.0, 0.0)]
	var at: Array[Vector2] = PhotoFxCls.locate_colors(img, want)
	_assert(at.size() == 3 and at[0].x > 0.67 and at[1].x < 0.33 and at[2].x > 0.34 and at[2].x < 0.66, "each colour is found where it is in the photo (%s)" % str(at))
	var inside: bool = true
	for p in at:
		inside = inside and p.x > 0.04 and p.x < 0.96 and p.y > 0.04 and p.y < 0.96
	_assert(inside, "a colour is never marked on the photo's very edge")
	var twice: Array[Color] = [Color(1.0, 0.0, 0.0), Color(1.0, 0.0, 0.0)]
	var two: Array[Vector2] = PhotoFxCls.locate_colors(img, twice)
	_assert(two.size() == 2 and two[0].distance_to(two[1]) > 3.0 / float(PhotoFxCls.GRID) and two[1].x < 0.33, "two marks of one colour do not sit on top of each other (%s)" % str(two))
	_assert(img.get_width() == 300 and img.get_height() == 200, "the photo itself is left as it was")
	var none: Array[Color] = []
	_assert(PhotoFxCls.locate_colors(null, want).is_empty() and PhotoFxCls.locate_colors(Image.new(), want).is_empty() and PhotoFxCls.locate_colors(img, none).is_empty(), "no photo or no colour gives no mark")
	_assert(PhotoFxCls.lift_k(-1.0, 0) < 0.0 and is_zero_approx(PhotoFxCls.lift_k(0.0, 0)) and PhotoFxCls.lift_k(0.01, 1) < 0.0 and is_equal_approx(PhotoFxCls.lift_k(PhotoFxCls.LIFT_S, 0), 1.0) and is_equal_approx(PhotoFxCls.lift_k(PhotoFxCls.lift_total_s(3), 2), 1.0), "the colours leave one after another and have all landed after %.2f s" % PhotoFxCls.lift_total_s(3))
	_assert(PhotoFxCls.lift_total_s(4) <= 0.65 and is_zero_approx(PhotoFxCls.lift_total_s(0)), "four colours take at most 0.65 s to cross (%.2f)" % PhotoFxCls.lift_total_s(4))

	# The reading ends on the trait furthest from ordinary.
	var rows: Array[Dictionary] = EmergeCls.facts_from_seen(_seen_fixture())
	var found: Dictionary = EmergeCls.standout_fact(rows)
	_assert(String(found.get("id", "")) == "conductivity" and String(found.get("title", "")) == "Barely carries electricity" and String(found.get("value", "")) == "5 of 100" and String(rows[int(found["index"])]["label"]) == "Conducts electricity", "the standout fact is the trait furthest from the middle, said in words (%s)" % str(found))
	var high: Array[Dictionary] = EmergeCls.facts_from_seen({"traits": [{"id": "rigidity", "value": 0.93}, {"id": "elasticity", "value": 0.2}]})
	_assert(String(EmergeCls.standout_fact(high).get("title", "")) == "Very stiff" and String(EmergeCls.standout_fact(high).get("value", "")) == "93 of 100", "a high value is said in words too")
	var mild: Array[Dictionary] = EmergeCls.facts_from_seen({"traits": [{"id": "rigidity", "value": 0.5}, {"id": "inertia_mass", "value": 0.68}]})
	_assert(String(EmergeCls.standout_fact(mild).get("title", "")) == "Weight: 68 of 100" and String(EmergeCls.standout_fact(mild).get("value", "x")) == "", "a value nearer the middle is given as its plain number, not dressed up")
	var bare: Array[Dictionary] = EmergeCls.facts_from_seen({"object_label": "mug"})
	_assert(EmergeCls.standout_fact(bare).is_empty(), "a reading with no trait has no standout fact")
	for id in EmergeCls.TRAIT_WORDS.keys():
		_assert(EmergeCls.STANDOUT_WORDS.has(id) and (EmergeCls.STANDOUT_WORDS[id] as Array).size() == 2, "the trait %s has words for both ends" % String(id))
	_assert(EmergeCls.STANDOUT_LEAD_S < EmergeCls.ANALYSIS_HOLD_S and is_equal_approx(EmergeCls.ANALYSIS_HOLD_S, 0.35) and is_equal_approx(EmergeCls.FACT_INTERVAL_S, 0.16), "the standout lands inside the hold that was already there: nothing is added")
	_assert(EmergeCls.HANDOFF_S <= EmergeCls.BEAT_LEN_FAST_S[0], "the photo is gone before even the shortest first beat ends (%.2f of %.2f s)" % [EmergeCls.HANDOFF_S, EmergeCls.BEAT_LEN_FAST_S[0]])


# =============================================================================
# 7. The analysis on screen: the photo is tagged, its colours are lifted out, the standout lands
# =============================================================================
func _test_analysis_on_photo(res: Vector2) -> void:
	var tag := "analysis %dx%d" % [int(res.x), int(res.y)]
	print("\n[7] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var img := _banded_image(784, 784)
	var photo := ImageTexture.create_from_image(img)
	var standouts: Array[Dictionary] = []
	em.standout_revealed.connect(func(info: Dictionary): standouts.append(info))
	em.begin_scan(photo, img)
	await _settle(2)
	var overlay := _find_named(em, "PhotoOverlay") as ScanCls.StageOverlay
	var fx: Control = em.get_photo_fx()
	var list := _find_named(em, "ScanFactList") as EmergeCls.FactList
	var plate := _find_named(em, "ScanFactsPlate") as Control
	var box := _find_named(em, "StandoutBox") as Control
	var title := _find_named(em, "StandoutTitle") as Label
	var timer := em.get_node("StandoutTimer") as Timer
	_assert(fx != null and fx.band >= 0.0 and is_equal_approx(fx.band, overlay.scan_pass) and overlay.tag_text == "YOUR PHOTO", "%s: a band of light follows the scan line while the server looks" % tag)
	_assert(not fx.is_processing() and fx.mouse_filter == Control.MOUSE_FILTER_IGNORE and fx.colors.is_empty(), "%s: nothing is marked on the photo before the server has read it" % tag)

	em.apply_scan_seen(_seen_fixture())
	em._layout_tween.custom_step(1.0)
	await _settle(2)
	_assert(fx.band < 0.0 and list.swatches_landed == 0 and box.modulate.a < 0.01, "%s: the reading opens with no colour and no standout shown" % tag)
	em._on_fact_tick()
	_assert(overlay.tag_text == "GLAZED TERRACOTTA CERAMIC MUG" and list.land_row == 0 and list.land_k < 1.0, "%s: the first fact lands with a flash and names the photo (%s)" % [tag, overlay.tag_text])
	em._on_fact_tick()
	em._on_fact_tick()
	_assert(fx.colors.is_empty() and list.swatches_landed == 0, "%s: the colours wait for their own row" % tag)
	em._on_fact_tick()
	_assert(fx.colors.size() == 3 and fx.uvs.size() == 3 and fx.is_lifting() and fx.row == 3 and list.swatches_landed == 0, "%s: at the colours row the colours start to leave the photo" % tag)
	var crop := Rect2(overlay.get_global_position() + overlay.get_crop_rect().position, overlay.get_crop_rect().size)
	var on_photo: bool = true
	var in_plate: bool = true
	for i in range(3):
		on_photo = on_photo and crop.grow(-4.0).has_point(fx.get_global_position() + fx.get_mark_point(i))
		in_plate = in_plate and plate.get_global_rect().has_point(fx.get_global_position() + fx.get_target_point(i))
	_assert(on_photo and in_plate, "%s: each colour goes from inside the photo to inside the fact plate" % tag)
	_assert(fx.uvs[0].x > 0.67 and fx.uvs[1].x < 0.33 and fx.uvs[2].x > 0.34 and fx.uvs[2].x < 0.66, "%s: each mark is where that colour really is in the photo (%s)" % [tag, str(fx.uvs)])
	fx._set_lift(PhotoFxCls.LIFT_S + 0.01)
	_assert(fx.landed_count() == 1 and list.swatches_landed == 1, "%s: a chip appears in the row only when its colour has landed (%d)" % [tag, list.swatches_landed])
	fx.settle()
	_assert(fx.landed_count() == 3 and list.swatches_landed == 3 and not fx.is_lifting(), "%s: then all three are in the row" % tag)

	# A later, corrected reading keeps the photo in step without replaying anything.
	em.apply_scan_seen({"object_label": "terracotta mug", "palette": [{"hex": "#00FF00"}, {"hex": "#FF0000"}], "partial": true})
	_assert(overlay.tag_text == "TERRACOTTA MUG" and fx.colors.size() == 2 and fx.uvs[0].x > 0.34 and fx.uvs[0].x < 0.66 and not fx.is_lifting() and list.swatches_landed == 2, "%s: a corrected reading moves the tag and the marks at once" % tag)

	for i in range(7):
		em._on_fact_tick()
	_assert(em.get_facts_shown() == 11 and not timer.is_stopped() and timer.wait_time <= EmergeCls.STANDOUT_LEAD_S + 0.001 and em.get_standout().is_empty(), "%s: after the last fact the standout is %.2f s away" % [tag, EmergeCls.STANDOUT_LEAD_S])
	timer.stop()
	timer.timeout.emit()
	var found: Dictionary = em.get_standout()
	_assert(standouts.size() == 1 and String(found.get("title", "")) == "Barely carries electricity" and title.text == "Barely carries electricity" and list.marked == int(found["index"]) and String(list.rows[list.marked]["label"]) == "Conducts electricity", "%s: the reading ends on its most surprising fact, and marks its row (%s)" % [tag, title.text])
	if em.get("_standout_tween") != null:
		(em.get("_standout_tween") as Tween).custom_step(1.0)
	await _settle(2)
	_assert(is_equal_approx(box.modulate.a, 1.0) and box.is_visible_in_tree() and plate.get_global_rect().encloses(box.get_global_rect()) and Rect2(Vector2.ZERO, res).encloses(plate.get_global_rect()), "%s: the standout sits inside the fact plate, on screen (%s)" % [tag, str(plate.get_global_rect())])
	_assert(not plate.get_global_rect().intersects(crop) and not plate.get_global_rect().intersects((_find_named(em, "ScanWaitPanel") as Control).get_global_rect()), "%s: the taller plate still covers neither the photo nor the stage panel" % tag)
	timer.timeout.emit()
	_assert(standouts.size() == 1, "%s: the same standout is not announced twice" % tag)

	# A failure keeps what was read; a new scan starts clean.
	em.show_scan_failure("The server hit an error while making this creature. Try again.")
	_assert(timer.is_stopped() and title.text == "Barely carries electricity", "%s: a failure keeps the reading on screen" % tag)
	em.begin_scan(photo, img)
	_assert(fx.colors.is_empty() and box.modulate.a < 0.01 and title.text == "" and list.marked == -1 and overlay.tag_text == "YOUR PHOTO" and em.get_standout().is_empty(), "%s: a new scan starts with a clean photo" % tag)

	# A photo just taken with the camera: mirrored as the camera showed it, and its tag waits
	# until the camera stage has flown it over.
	em.begin_scan(photo, img, true)
	_assert(overlay.picture_mirrored and overlay.tag_text == "" and em.is_photo_landing(), "%s: a camera photo is shown mirrored and has no tag while it flies in" % tag)
	em.apply_scan_seen(_seen_fixture())
	em._on_fact_tick()
	_assert(overlay.tag_text == "", "%s: a fact that lands before the photo does not put a tag under the flying photo" % tag)
	em.photo_landed()
	_assert(overlay.tag_text == "GLAZED TERRACOTTA CERAMIC MUG" and not em.is_photo_landing(), "%s: once the photo has landed its tag appears, already named (%s)" % [tag, overlay.tag_text])
	for i in range(3):
		em._on_fact_tick()
	_assert(fx.uvs.size() == 3 and fx.uvs[0].x < 0.33 and fx.uvs[1].x > 0.67, "%s: on a mirrored photo each mark is on the mirrored side (%s)" % [tag, str(fx.uvs)])
	em.begin_scan(photo, img, true)
	em.photo_landed()
	em.photo_landed()
	_assert(overlay.tag_text == "YOUR PHOTO", "%s: a camera photo that lands before any fact is tagged as the player's photo" % tag)
	em.begin_scan(photo, img)
	_assert(not overlay.picture_mirrored and overlay.tag_text == "YOUR PHOTO" and not em.is_photo_landing(), "%s: a photo from a file is not mirrored and is tagged at once" % tag)

	# A photo given only as a texture is read back once, and still works.
	em.begin_scan(photo)
	em.apply_scan_seen(_seen_fixture())
	for i in range(4):
		em._on_fact_tick()
	_assert(fx.colors.size() == 3 or list.swatches_landed == 99, "%s: without the image the colours are still shown (%d marked, %d landed)" % [tag, fx.colors.size(), list.swatches_landed])

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])


# =============================================================================
# 8. The hand-off: the photo flows into the reveal, with no cut and no added time
# =============================================================================
func _test_handoff(res: Vector2) -> void:
	var tag := "hand-off %dx%d" % [int(res.x), int(res.y)]
	print("\n[8] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var img := _banded_image(784, 784)
	var photo := ImageTexture.create_from_image(img)
	var bp: Dictionary = _with_tier(_blueprints[0], "common")
	var beats: Array[String] = []
	var at: Array[float] = []
	em.reveal_beat.connect(func(id: String, _info: Dictionary):
		if id != "stat" and id != "move":
			beats.append(id)
			at.append(em.get_reveal_time())
	)
	em.begin_scan(photo, img)
	em.apply_scan_seen(_seen_fixture())
	em._layout_tween.custom_step(1.0)
	await _settle(2)
	for i in range(11):
		em._on_fact_tick()
	em.present_scan_result(bp, {})
	var overlay := _find_named(em, "PhotoOverlay") as ScanCls.StageOverlay
	var region := _find_named(em, "PhotoRegion") as Control
	var plate := _find_named(em, "ScanFactsPlate") as Control
	var panel := _find_named(em, "ScanWaitPanel") as Control
	var list := _find_named(em, "ScanFactList") as EmergeCls.FactList
	var skip := _find_named(em, "SkipRevealButton") as DS.DSButton
	var hold := em.get_node("AnalysisHoldTimer") as Timer
	_assert(not hold.is_stopped() and is_equal_approx(hold.wait_time, EmergeCls.ANALYSIS_HOLD_S), "%s: the hold before the reveal is still %.2f s" % [tag, EmergeCls.ANALYSIS_HOLD_S])
	var start_center: Vector2 = overlay.get_global_transform() * overlay.get_crop_rect().get_center()
	hold.stop()
	hold.timeout.emit()

	# The first frame of the reveal looks like the last frame of the analysis.
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL and em.is_handing_off() and is_zero_approx(em.get_reveal_time()), "%s: the reveal has started and the photo is still there" % tag)
	_assert(region.is_visible_in_tree() and plate.is_visible_in_tree() and panel.is_visible_in_tree() and overlay.scale.is_equal_approx(Vector2.ONE) and is_equal_approx(overlay.modulate.a, 1.0) and is_equal_approx(plate.modulate.a, 1.0) and list.rows.size() == 11 and list.shown == 11, "%s: nothing is cut away on the reveal's first frame" % tag)
	_assert(em.get_facts().is_empty() and not em.has_pending_reveal() and em.get("_driver") != null and skip.is_visible_in_tree(), "%s: the creature is already on the stage behind it, and Skip is offered" % tag)

	# Part of the way: the photo is smaller and nearer the creature, the plates are fading.
	em._process(EmergeCls.HANDOFF_S * 0.5)
	var goal: Vector2 = em.get_global_position() + em.get_subject_rect().get_center()
	var mid_center: Vector2 = overlay.get_global_transform() * overlay.get_crop_rect().get_center()
	_assert(em.is_handing_off() and overlay.scale.x < 0.9 and overlay.scale.x > EmergeCls.HANDOFF_SCALE and mid_center.distance_to(goal) < start_center.distance_to(goal) * 0.7 and plate.modulate.a < 0.1 and panel.modulate.a < 0.1, "%s: half way the photo is on its way to the creature (%.0f px of %.0f left)" % [tag, mid_center.distance_to(goal), start_center.distance_to(goal)])
	em._process(EmergeCls.HANDOFF_S * 0.45)
	var end_center: Vector2 = overlay.get_global_transform() * overlay.get_crop_rect().get_center()
	_assert(em.is_handing_off() and end_center.distance_to(goal) < maxf(8.0, start_center.distance_to(goal) * 0.05) and overlay.modulate.a < 0.1 and overlay.scale.x < EmergeCls.HANDOFF_SCALE + 0.05, "%s: it ends on the creature, small and faded out (%.0f px away)" % [tag, end_center.distance_to(goal)])

	# Over: everything is put back for the next scan, and the reveal's own timing is untouched.
	em._process(EmergeCls.HANDOFF_S * 0.1)
	_assert(not em.is_handing_off() and not region.is_visible_in_tree() and not panel.is_visible_in_tree() and not plate.visible and overlay.scale.is_equal_approx(Vector2.ONE) and is_equal_approx(overlay.modulate.a, 1.0) and is_zero_approx(overlay.offset_right) and is_equal_approx(panel.modulate.a, 1.0) and is_equal_approx(plate.modulate.a, 1.0) and list.rows.is_empty(), "%s: after %.2f s the photo is gone and everything is reset" % [tag, EmergeCls.HANDOFF_S])
	_play(em)
	_assert(beats == ["silhouette", "rarity", "entrance", "voice", "name", "stats", "moves", "done"] and at[1] >= 0.6 - 0.0001 and at[1] < 0.66, "%s: the beats still start when they did (rarity at %.2f s)" % [tag, at[1] if at.size() > 1 else -1.0])
	_assert(is_equal_approx(em.get_reveal_time(), 5.5) and is_equal_approx(em.get_creature_visible_at(), 2.1), "%s: a common creature is still solid at 2.1 s and revealed in 5.5 s" % tag)

	# Skipping during the hand-off ends it at once.
	em.begin_scan(photo, img)
	em.apply_scan_seen(_seen_fixture())
	em.present_scan_result(bp, {})
	em.skip_analysis()
	em._process(0.1)
	_assert(em.is_handing_off() and region.is_visible_in_tree(), "%s: Show my creature goes through the same hand-off" % tag)
	em.skip_reveal()
	_assert(not em.is_handing_off() and not region.is_visible_in_tree() and overlay.scale.is_equal_approx(Vector2.ONE) and em.is_meet_enabled(), "%s: skipping the reveal ends the hand-off at once" % tag)

	# A new scan during a hand-off starts from a clean photo.
	em.begin_scan(photo, img)
	em.present_scan_result(bp, {})
	em.skip_analysis()
	em._process(0.15)
	em.begin_scan(photo, img)
	_assert(em.get_phase() == EmergeCls.Phase.WAITING and not em.is_handing_off() and overlay.scale.is_equal_approx(Vector2.ONE) and is_equal_approx(overlay.modulate.a, 1.0) and region.is_visible_in_tree() and is_equal_approx(panel.modulate.a, 1.0), "%s: a new scan during a hand-off starts clean" % tag)

	# A reveal that does not come from a photo has no hand-off.
	em.start_emergence(bp, true)
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL and em.is_handing_off(), "%s: any reveal started from the photo hands off" % tag)
	em.set_preview_state(bp, 0.2 / em.get_reveal_duration())
	_assert(em.is_handing_off() and overlay.scale.x < 1.0, "%s: holding that reveal at another moment keeps the hand-off" % tag)
	em.set_preview_state(_with_tier(_blueprints[0], "epic"), 0.0)
	_assert(not em.is_handing_off() and not region.is_visible_in_tree() and overlay.scale.is_equal_approx(Vector2.ONE), "%s: another creature's reveal drops it" % tag)
	var plain := EmergeCls.new()
	host.add_child(plain)
	await _settle(2)
	plain.start_emergence(bp, true)
	_assert(not plain.is_handing_off() and not (_find_named(plain, "PhotoRegion") as Control).is_visible_in_tree(), "%s: a reveal with no photo before it has no hand-off" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])

# =============================================================================
# 9. The long wait: a new species, said up front, in the server's own chapters
# =============================================================================
func _job(ids: Array, timing: Variant = null, with_preview: bool = false, preview: Variant = null, elapsed: int = 4000, status: String = "running") -> Dictionary:
	## A scan job in the server's shape. `timing` and `species_preview` are left out unless given,
	## as on a server that does not send them yet.
	var at := {"received": 40, "looking": 60, "seen": 2900, "matching": 2950, "designing_species": 3100, "building_body": 44800, "saving": 46000, "done": 46200}
	var stages: Array = []
	for id in ids:
		stages.append({"id": id, "label": "Server says %s" % id, "at_ms": at[id]})
	var job := {"job_id": "j1", "status": status, "stage": ids[ids.size() - 1], "stages": stages, "elapsed_ms": elapsed}
	if timing != null:
		job["timing"] = timing
	if with_preview:
		job["species_preview"] = preview
	return job


func _log_rows(job: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = [{"id": "sent", "label": "Photo sent", "state": "done"}]
	for st in (job["stages"] as Array):
		if String(st["id"]) != "done":
			rows.append({"id": String(st["id"]), "label": String(st["label"]), "state": "done"})
	if String(job["status"]) == "running":
		rows[rows.size() - 1]["state"] = "current"
	return rows


func _ids(rows: Array[Dictionary]) -> Array:
	var out: Array = []
	for r in rows:
		out.append(String(r.get("id", "")))
	return out


func _states(rows: Array[Dictionary]) -> Array:
	var out: Array = []
	for r in rows:
		out.append(String(r.get("state", "")))
	return out


func _row(rows: Array[Dictionary], id: String) -> Dictionary:
	for r in rows:
		if String(r.get("id", "")) == id:
			return r
	return {}


const PHOTO_IDS: Array = ["received", "looking", "seen", "matching"]
const DESIGN_IDS: Array = ["received", "looking", "seen", "matching", "designing_species"]
const NEW_PREVIEW: Dictionary = {"first_discovery": true, "object_kind": "tension_spring", "species_id": null, "display_name": "Voltcoil", "body_family": null}
const KNOWN_PREVIEW: Dictionary = {"first_discovery": false, "object_kind": "coffee_mug", "species_id": "species_kilnmug", "display_name": "Kilnmug", "body_family": "biped_hopper"}


func _test_long_wait_rows() -> void:
	print("\n[9] the long wait, as rows")
	# A known object keeps the server's own log, untouched.
	var known := _job(PHOTO_IDS + ["saving"])
	var known_log := _log_rows(known)
	var known_rows := EmergeCls.wait_display_rows(known, known_log)
	_assert(_ids(known_rows) == _ids(known_log) and _states(known_rows) == _states(known_log), "a known object shows the server's own stage log (%s)" % str(_ids(known_rows)))

	# A new species on a server that sends no timing: the photo steps fold, what is to come is listed.
	var plain := _job(DESIGN_IDS)
	var rows := EmergeCls.wait_display_rows(plain, _log_rows(plain))
	_assert(_ids(rows) == ["sent", "photo_read", "matching", "designing_species", "building_body", "saving"], "a new species folds the photo steps and lists what is still to come (%s)" % str(_ids(rows)))
	_assert(_states(rows) == ["done", "done", "done", "current", "pending", "pending"], "the design is the running step, the body and the save have not started (%s)" % str(_states(rows)))
	_assert(int(_row(rows, "photo_read")["ms"]) == 2900 and int(_row(rows, "matching")["ms"]) == 150 and int(_row(rows, "designing_species")["since_ms"]) == 3100, "finished steps carry the server's own times and the design counts from when the server started it")

	# With timing, the design is split into the chapters the server marks.
	var started := _job(DESIGN_IDS, {"design_sent": 3150})
	rows = EmergeCls.wait_display_rows(started, _log_rows(started))
	_assert(rows.size() == 10 and _states(rows).slice(4, 8) == ["current", "pending", "pending", "pending"], "with timing marks the design shows four chapters, the first one running (%s)" % str(_states(rows)))
	_assert(int(_row(rows, "design_first_text").get("indent", 0)) == 1 and int(_row(rows, "design_first_text")["since_ms"]) == 3150, "a chapter is indented under the design and counts from the server's mark")
	var named := _job(DESIGN_IDS, {"design_sent": 3150, "design_first_text": 14200, "species_named": 15100}, true, NEW_PREVIEW, 21400)
	rows = EmergeCls.wait_display_rows(named, _log_rows(named))
	_assert(_states(rows).slice(4, 8) == ["done", "done", "current", "pending"], "each mark the server sets finishes its chapter (%s)" % str(_states(rows)))
	_assert(int(_row(rows, "design_first_text")["ms"]) == 11050 and int(_row(rows, "design_name")["ms"]) == 900 and int(_row(rows, "design_body_spec")["since_ms"]) == 15100, "a finished chapter took the time between two of the server's marks")
	var building := _job(DESIGN_IDS + ["building_body"], {"design_sent": 3150, "design_first_text": 14200, "design_name": 15100, "design_body_spec": 31800, "design_done": 44600, "body_start": 44800}, true, NEW_PREVIEW, 45300)
	rows = EmergeCls.wait_display_rows(building, _log_rows(building))
	_assert(_states(rows) == ["done", "done", "done", "done", "done", "done", "done", "done", "current", "pending"], "once the body is being built the design and all its chapters are finished (%s)" % str(_states(rows)))
	_assert(int(_row(rows, "designing_species")["ms"]) == 41500 and int(_row(rows, "design_body_spec")["ms"]) == 16700 and int(_row(rows, "design_done")["ms"]) == 12800 and int(_row(rows, "building_body")["since_ms"]) == 44800, "the design took 41.5 s by the server's clock and the body counts from its own start")
	var saving := _job(DESIGN_IDS + ["building_body", "saving"], {"design_done": 44600})
	rows = EmergeCls.wait_display_rows(saving, _log_rows(saving))
	_assert(String(_row(rows, "building_body")["state"]) == "done" and int(_row(rows, "building_body")["ms"]) == 1200 and String(_row(rows, "saving")["state"]) == "current", "the body took the time between two stages and the save is the running step")
	var finished := _job(DESIGN_IDS + ["building_body", "saving", "done"], {"design_done": 44600}, false, null, 46200, "done")
	rows = EmergeCls.wait_display_rows(finished, _log_rows(finished))
	_assert(not _states(rows).has("current") and not _states(rows).has("pending"), "a finished job has every step finished (%s)" % str(_states(rows)))
	var no_marks := _job(DESIGN_IDS + ["building_body"], {})
	rows = EmergeCls.wait_display_rows(no_marks, _log_rows(no_marks))
	_assert(String(_row(rows, "design_name")["state"]) == "done" and not _row(rows, "design_name").has("ms"), "a chapter the server never marked is finished without a made up time")

	# What a row says at its right edge: real seconds only.
	var list := EmergeCls.StageList.new()
	list.set_now_ms(21400)
	list.set_elapsed_text("21 s")
	_assert(list.time_text({"state": "current", "since_ms": 15100}) == "6 s", "a running step counts the server's seconds since it started (%s)" % list.time_text({"state": "current", "since_ms": 15100}))
	_assert(list.time_text({"state": "current"}) == "21 s", "a running step with no start mark shows the whole wait, as before")
	_assert(list.time_text({"state": "done", "ms": 11050}) == "11 s" and list.time_text({"state": "done", "ms": 150}) == "" and list.time_text({"state": "done"}) == "", "a finished step says how long it took, and nothing when that is unknown or under half a second")
	_assert(list.time_text({"state": "pending", "since_ms": -1}) == "" and list.time_text({"state": "failed", "ms": 900}) == "", "a step that has not started or that failed shows no time")
	list.free()

	# How awake the stage is: only from what the server has reported.
	_assert(is_zero_approx(EmergeCls.build_up_for(known, {})) and is_zero_approx(EmergeCls.build_up_for(plain, {})), "with nothing shared early the stage waits asleep, as before")
	_assert(is_equal_approx(EmergeCls.build_up_for(_job(["received", "looking"]), KNOWN_PREVIEW), 1.0), "a known species on its way wakes the stage fully before the creature is ready")
	_assert(is_equal_approx(EmergeCls.build_up_for(named, NEW_PREVIEW), 0.4) and is_equal_approx(EmergeCls.build_up_for(started, {}), 0.0), "a new species wakes the stage a step for each finished chapter (%.2f)" % EmergeCls.build_up_for(named, NEW_PREVIEW))
	_assert(is_equal_approx(EmergeCls.build_up_for(plain, NEW_PREVIEW), 0.4), "a name shared with no timing marks counts as the two chapters it ends")
	_assert(is_equal_approx(EmergeCls.build_up_for(building, NEW_PREVIEW), 1.0), "once the body is being built the stage is fully awake")
	_assert(EmergeCls.NEW_SPECIES_WAIT_S == 45, "the wait a new species is said to take is 45 seconds")


func _test_long_wait(res: Vector2) -> void:
	var tag := "long wait %dx%d" % [int(res.x), int(res.y)]
	print("\n[9] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var img := _banded_image(784, 784)
	var photo := ImageTexture.create_from_image(img)
	var bp: Dictionary = _with_tier(_blueprints[0], "rare")
	var names: Array = []
	em.species_named.connect(func(display_name: String, first: bool): names.append([display_name, first]))
	var lead := _find_named(em, "ScanWaitLead") as Label
	var box := _find_named(em, "SpeciesPreviewBox") as Control
	var name_lbl := _find_named(em, "SpeciesPreviewName") as Label
	var panel := _find_named(em, "ScanWaitPanel") as Control
	var back := _find_named(em, "BackToScanButton") as Control

	# Today's server and a known object: exactly as before.
	em.begin_scan(photo, img)
	em.apply_scan_seen(_seen_fixture())
	em._layout_tween.custom_step(1.0)
	await _settle(2)
	var known := _job(PHOTO_IDS)
	em.apply_scan_progress(known)
	_assert(not em.is_long_wait() and not lead.visible and not box.visible and em.get_species_preview().is_empty(), "%s: a known object on today's server shows no long wait and no early name" % tag)
	_assert(_ids(em.get_wait_display_rows()) == _ids(em.get_wait_rows()) and em.get_wait_note() == EmergeCls.wait_note_for_stage("matching") and em._header.title == "Making your creature", "%s: its list, note and title are the ones from before" % tag)
	_assert(is_zero_approx(em.get_build_up()) and not em.get_stage_fx().is_idle_clock_running(), "%s: the stage waits asleep and runs nothing" % tag)

	# A new species: said up front, the moment the server reports it.
	em.apply_scan_progress(_job(DESIGN_IDS, {"design_sent": 3150}, true, null, 4200))
	_assert(em.is_long_wait() and lead.is_visible_in_tree() and lead.text.contains("45") and em._header.title == "A brand new species", "%s: the wait is said up front: a new species, about 45 seconds (%s)" % [tag, lead.text])
	_assert(em._wait_caption.text == "A NEW SPECIES IS BEING DESIGNED" and em.get_wait_note().contains("new species"), "%s: the panel says what is happening and why" % tag)
	_assert(String(em.get_wait_rows()[em.get_wait_rows().size() - 1]["id"]) == "designing_species" and em.get_wait_rows().size() == 6, "%s: the server's own stage log is still what `get_wait_rows` answers" % tag)
	_assert(em.get_wait_display_rows().size() == 10 and _states(em.get_wait_display_rows()).count("current") == 2, "%s: the list shows the design, its chapters and what is to come (%s)" % [tag, str(_states(em.get_wait_display_rows()))])
	_assert(not box.visible and names.is_empty(), "%s: no name is shown before the server shares one" % tag)
	await _settle(2)
	_assert(back.get_global_rect().end.y <= panel.get_global_rect().end.y + 0.5 and lead.get_global_rect().position.y >= panel.get_global_rect().position.y, "%s: ten rows, the lead and the buttons all fit inside the panel (button ends %.0f, panel ends %.0f)" % [tag, back.get_global_rect().end.y, panel.get_global_rect().end.y])

	# The name arrives tens of seconds early.
	var named := _job(DESIGN_IDS, {"design_sent": 3150, "design_first_text": 14200, "species_named": 15100}, true, NEW_PREVIEW, 21400)
	em.apply_scan_progress(named)
	_assert(box.is_visible_in_tree() and name_lbl.text == "Voltcoil" and em._species_caption.text == "ITS NAME" and names == [["Voltcoil", true]], "%s: the new species' name is shown as soon as the server shares it (%s)" % [tag, str(names)])
	em.apply_scan_progress(named)
	_assert(names.size() == 1, "%s: the same name reported again does not land twice" % tag)
	if em._build_tween != null and em._build_tween.is_valid():
		em._build_tween.custom_step(1.0)
	var stage: Node = em.get_stage_fx()
	_assert(is_equal_approx(em.get_build_up(), 0.4) and is_equal_approx(_f(stage, "beam", "u_gain"), 0.42 * 0.4) and stage.is_idle_clock_running(), "%s: two finished chapters wake the stage two steps, its squares turning (%.2f)" % [tag, em.get_build_up()])
	await _settle(2)
	_assert(box.get_global_rect().end.y <= back.get_global_rect().position.y + 0.5, "%s: the name sits above the buttons (%.0f, %.0f)" % [tag, box.get_global_rect().end.y, back.get_global_rect().position.y])

	# The server takes the preview back: what was shown is dropped.
	em.apply_scan_progress(_job(DESIGN_IDS, {"design_sent": 3150, "design_first_text": 14200, "species_preview_withdrawn": 16000}, true, null, 22000))
	_assert(not box.visible and em.get_species_preview().is_empty() and em.is_long_wait(), "%s: a preview the server withdraws is dropped from the screen" % tag)
	em.apply_scan_progress(named)
	_assert(box.visible and names.size() == 2, "%s: a name shared again after that lands again" % tag)

	# The body is being built: the stage is fully awake, and is the reveal's own first frame.
	em.apply_scan_progress(_job(DESIGN_IDS + ["building_body"], {"design_sent": 3150, "design_first_text": 14200, "design_name": 15100, "design_body_spec": 31800, "design_done": 44600}, true, NEW_PREVIEW, 45300))
	if em._build_tween != null and em._build_tween.is_valid():
		em._build_tween.custom_step(1.0)
	_assert(is_equal_approx(em.get_build_up(), 1.0) and lead.visible, "%s: the stage is fully awake while the body is built" % tag)
	await _settle(2)
	var idle := {
		"halo": _f(stage, "room", "u_halo"), "halo_size": _f(stage, "room", "u_halo_size"), "pool": _f(stage, "floor", "u_pool"), "grid": _f(stage, "floor", "u_grid"),
		"beam": _f(stage, "beam", "u_gain"), "gather": _f(stage, "motes", "u_gather"), "gain": _f(stage, "motes", "u_gain"),
		"drift": _f(stage, "motes", "u_drift"), "idle": _f(stage, "motes", "u_idle"), "clock": _f(stage, "motes", "u_clock"), "cam": float(stage.get_camera_gain()),
		"width": (stage._beam as Node3D).scale.x,
	}
	_assert(idle["clock"] > 0.0, "%s: the gathering squares have been turning on their own clock (%.3f)" % [tag, idle["clock"]])
	em.present_scan_result(bp, {"is_first_discovery": true})
	_assert(not lead.visible and not _states(em.get_wait_display_rows()).has("current") and not _states(em.get_wait_display_rows()).has("pending"), "%s: when the creature arrives every step is finished and the 45 seconds line goes" % tag)
	em.skip_analysis()
	stage = em.get_stage_fx()
	var same: bool = true
	var now := {
		"halo": _f(stage, "room", "u_halo"), "halo_size": _f(stage, "room", "u_halo_size"), "pool": _f(stage, "floor", "u_pool"), "grid": _f(stage, "floor", "u_grid"),
		"beam": _f(stage, "beam", "u_gain"), "gather": _f(stage, "motes", "u_gather"), "gain": _f(stage, "motes", "u_gain"),
		"drift": _f(stage, "motes", "u_drift"), "idle": _f(stage, "motes", "u_idle"), "cam": float(stage.get_camera_gain()),
	}
	var diff: String = ""
	for key in now.keys():
		if absf(float(now[key]) - float(idle[key])) > 0.002:
			same = false
			diff += "%s %.3f to %.3f; " % [key, idle[key], now[key]]
	_assert(em.get_phase() == EmergeCls.Phase.REVEAL and is_zero_approx(em.get_reveal_time()) and same, "%s: the reveal's first frame is the built up stage, nothing jumps (%s)" % [tag, diff])
	_assert(not stage.is_idle_clock_running() and _f(stage, "motes", "u_clock") >= idle["clock"] and is_zero_approx(_f(stage, "motes", "u_t")), "%s: the reveal stops the waiting clock and carries on from where the squares were" % tag)
	_assert(_c(stage, "beam", "u_color").is_equal_approx(DS.INK_2) and is_equal_approx(_f(stage, "room", "u_halo_size"), 0.30), "%s: a rare creature's first frame still says nothing about its rarity" % tag)
	var built_s: float = em.get_reveal_duration()
	var built_beats: Array = []
	for b in range(EmergeCls.Beat.DONE + 1):
		built_beats.append(em.get_beat_start(b))
	em.skip_reveal()

	# The same reveal with no build-up before it is as long, beat for beat, and wakes from nothing.
	var plain := EmergeCls.new()
	host.add_child(plain)
	await _settle(2)
	plain.set_preview_state(bp, 0.0, 1.65, {"is_first_discovery": true})
	var plain_beats: Array = []
	for b in range(EmergeCls.Beat.DONE + 1):
		plain_beats.append(plain.get_beat_start(b))
	_assert(is_equal_approx(plain.get_reveal_duration(), built_s) and plain_beats == built_beats and is_equal_approx(built_s, NEW_SPECIES_S), "%s: a reveal that follows a build-up is not a moment longer (%.2f s, %.2f s)" % [tag, built_s, plain.get_reveal_duration()])
	_assert(_f(plain.get_stage_fx(), "beam", "u_gain") < 0.01 and is_equal_approx(_f(plain.get_stage_fx(), "motes", "u_idle"), 1.0), "%s: a reveal with nothing before it still wakes its stage from nothing" % tag)
	plain.queue_free()

	# A known kind announced early: the stage builds up before the creature is ready.
	em.begin_scan(photo, img)
	_assert(not em.is_long_wait() and em.get_species_preview().is_empty() and not box.visible and is_zero_approx(em.get_build_up()) and not em.get_stage_fx().is_idle_clock_running(), "%s: a new scan starts with nothing left of the last wait" % tag)
	names.clear()
	em.apply_scan_progress(_job(["received", "looking"], {"species_preview": 1500}, true, {"first_discovery": false, "object_kind": "coffee_mug", "species_id": "species_kilnmug", "display_name": null, "body_family": null}, 1600))
	_assert(not box.visible and names.is_empty() and em.get_wait_note().contains("knows this kind"), "%s: a known kind with no name yet says so and shows no name (%s)" % [tag, em.get_wait_note()])
	em.apply_scan_progress(_job(["received", "looking"], {"species_preview": 1500, "species_named": 2100}, true, KNOWN_PREVIEW, 2300))
	if em._build_tween != null and em._build_tween.is_valid():
		em._build_tween.custom_step(1.0)
	_assert(box.visible and name_lbl.text == "Kilnmug" and em._species_caption.text == "A SPECIES THE SERVER KNOWS" and names == [["Kilnmug", false]], "%s: a known species is named before its creature is ready (%s)" % [tag, str(names)])
	_assert(is_equal_approx(em.get_build_up(), 1.0) and not em.is_long_wait() and not lead.visible and is_equal_approx(_f(em.get_stage_fx(), "beam", "u_gain"), 0.42), "%s: the reveal's build-up starts before the creature is ready" % tag)

	# The scan fails during a long wait.
	em.begin_scan(photo, img)
	em.apply_scan_progress(_job(DESIGN_IDS, {"design_sent": 3150}, true, NEW_PREVIEW, 9000))
	em.show_scan_failure("The server could not finish the design.")
	if em._build_tween != null and em._build_tween.is_valid():
		em._build_tween.custom_step(1.0)
	_assert(String(_row(em.get_wait_display_rows(), "designing_species")["state"]) == "failed" and not lead.visible and is_zero_approx(em.get_build_up()), "%s: a failure marks the step that was running, drops the 45 seconds line and lets the stage fall asleep" % tag)

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])


# =============================================================================
# 10. The discoverer's name is kept with the creature and never sent to a room
# =============================================================================
func _test_discoverer_name() -> void:
	print("\n[10] the discoverer's name")
	var bp: Dictionary = (_blueprints[0] as Dictionary).duplicate(true)
	bp["is_first_discovery"] = true
	bp["first_discoverer_name"] = "Ada"
	var sent: Dictionary = RoomClientCls.blueprint_for_room(bp)
	var extra: PackedStringArray = PackedStringArray()
	for key in sent.keys():
		if not RoomClientCls.ROOM_BLUEPRINT_KEYS.has(String(key)):
			extra.append(String(key))
	_assert(not sent.is_empty() and extra.is_empty() and not sent.has("first_discoverer_name"), "a creature that carries its discoverer's name is sent to a room without it (%s)" % ", ".join(extra))
	_assert(bool((sent.get("taxonomy", {}) as Dictionary).get("is_first_discovery", false)) and String(bp["first_discoverer_name"]) == "Ada", "the room still hears it is a first discovery, and the game's own copy keeps the name")
	# The room's check on the server refuses a creature over one top-level field it does not
	# know. The fields the game sends must be exactly the ones that check allows.
	var path: String = ProjectSettings.globalize_path("res://").path_join("../../services/scanmon-gateway/src/scanmon_gateway/api/rooms_models.py").simplify_path()
	var src: String = FileAccess.get_file_as_string(path)
	var from: int = src.find("ALLOWED_BLUEPRINT_TOP_KEYS: frozenset[str] = frozenset(")
	var to: int = src.find(")", from + 60)
	var server_keys: Array = []
	if from >= 0 and to > from:
		var rx := RegEx.new()
		rx.compile("\"([a-z_]+)\"")
		for m in rx.search_all(src.substr(from, to - from)):
			server_keys.append(m.get_string(1))
	var client_keys: Array = []
	for key in RoomClientCls.ROOM_BLUEPRINT_KEYS:
		client_keys.append(String(key))
	server_keys.sort()
	client_keys.sort()
	_assert(server_keys.size() == 13 and ",".join(PackedStringArray(server_keys)) == ",".join(PackedStringArray(client_keys)) and not server_keys.has("first_discoverer_name"), "the fields sent to a room are exactly the ones the server's room check allows (server %s; game %s)" % [",".join(PackedStringArray(server_keys)), ",".join(PackedStringArray(client_keys))])


# =============================================================================
# 11. The tell is alive and says nothing; a wide screen gives the creature the height
# =============================================================================
func _test_tell_and_wide(res: Vector2) -> void:
	var tag := "tell and layout %dx%d" % [int(res.x), int(res.y)]
	print("\n[11] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var em := EmergeCls.new()
	host.add_child(em)
	await _settle(3)
	var common: Dictionary = _with_tier(_blueprints[0], "common")
	var mythic: Dictionary = _with_tier(_blueprints[0], "mythic")
	var B := EmergeCls.Beat

	# The tell: the room draws in, in neutral colour. Two rarities that share a pace (common and
	# uncommon, epic and mythic) have the very same tell.
	var stage: Node = null
	var seen: Array = []
	for tier in ["common", "uncommon", "epic", "mythic"]:
		var tier_bp: Dictionary = _with_tier(_blueprints[0], tier)
		_hold_at(em, tier_bp, B.SILHOUETTE, 0.0)
		var t_r: float = em.get_beat_start(B.RARITY)
		var widths: Array[float] = []
		var gains: Array[float] = []
		var pulls: Array[float] = []
		var pulses: Array[float] = []
		var neutral: bool = true
		for i in range(1, 12):
			_hold_at_time(em, tier_bp, t_r * float(i) / 12.0)
			stage = em.get_stage_fx()
			widths.append((stage._beam as Node3D).scale.x)
			gains.append(_f(stage, "beam", "u_gain"))
			pulls.append(_f(stage, "motes", "u_pull"))
			pulses.append(_f(stage, "floor", "u_pulse"))
			neutral = neutral and _c(stage, "beam", "u_color").is_equal_approx(DS.INK_2) and is_equal_approx(_f(stage, "room", "u_halo_size"), 0.30) and is_zero_approx(_f(stage, "floor", "u_marks")) and is_zero_approx(_f(stage, "motes", "u_tier_k"))
		seen.append(str([widths, gains, pulls, pulses]))
		var wraps: int = 0
		for i in range(1, pulses.size()):
			if pulses[i] < pulses[i - 1]:
				wraps += 1
		_assert(neutral, "%s: through the whole tell the room stays neutral and shows no rarity" % tag)
		_assert(widths[10] < widths[5] and widths[5] < widths[2] and gains[10] > gains[5] and gains[5] > gains[2], "%s: the column tightens and brightens as the tell builds (width %.2f to %.2f, light %.2f to %.2f)" % [tag, widths[2], widths[10], gains[2], gains[10]])
		_assert(pulls[10] > pulls[5] and pulls[5] > pulls[0] and pulls[0] >= 1.0, "%s: the squares spiral in faster and faster (%.2f to %.2f)" % [tag, pulls[0], pulls[10]])
		_assert(pulses.min() >= 0.0 and pulses.max() < 1.0 and wraps == 2, "%s: three rings run in along the floor, each quicker than the last (%d restarts)" % [tag, wraps])
	_assert(seen.size() == 4 and seen[0] == seen[1] and seen[2] == seen[3], "%s: an uncommon creature's tell is the common one's and a mythic one's is the epic one's, value for value" % tag)
	_hold_at(em, common, B.RARITY, 0.3)
	_assert(_f(em.get_stage_fx(), "floor", "u_pulse") < 0.0, "%s: the rings stop when the rarity is shown" % tag)
	_hold_at(em, mythic, B.RARITY, 0.3)
	_assert(_f(em.get_stage_fx(), "room", "u_halo_size") > 0.45 and (em.get_stage_fx()._beam as Node3D).scale.x > 0.0, "%s: from the rarity beat on the room does show how rare it is" % tag)

	# The layout: on a wide, short screen the plate goes beside the creature.
	var plate := _find_named(em, "EmergenceInfoPlate") as Control
	var card := _find_named(em, "RevealCard") as Control
	var skip := _find_named(em, "SkipRevealButton") as Control
	_hold_at(em, common, B.NAME, 0.4)
	await _settle(2)
	var subject: Rect2 = em.get_subject_rect()
	var wide: bool = res.x / res.y >= EmergeCls.WIDE_ASPECT
	_assert(em.is_plate_beside() == wide, "%s: the plate goes beside the creature only on a wide screen (%s)" % [tag, str(em.is_plate_beside())])
	_assert(not plate.get_global_rect().intersects(subject) and not skip.get_global_rect().intersects(subject) and Rect2(Vector2.ZERO, res).encloses(plate.get_global_rect()) and Rect2(Vector2.ZERO, res).encloses(subject), "%s: nothing covers the creature's square and all of it is on screen (%s)" % [tag, str(subject)])
	if wide:
		_assert(subject.size.y >= res.y * 0.74 and plate.get_global_rect().end.x <= subject.position.x and is_equal_approx(subject.get_center().x, res.x * 0.5), "%s: the creature has three quarters of the height, centred, with the plate at its left (%.0f px of %.0f)" % [tag, subject.size.y, res.y])
	else:
		_assert(plate.get_global_rect().position.y >= subject.end.y and absf(plate.get_global_rect().get_center().x - subject.get_center().x) <= 1.0, "%s: the plate stays centred under the creature (%.1f, %.1f)" % [tag, plate.get_global_rect().get_center().x, subject.get_center().x])
	_hold_at(em, common, B.MOVES, 0.2)
	await _settle(2)
	var with_card: Rect2 = em.get_subject_rect()
	_assert(em.is_plate_beside() == wide and not card.get_global_rect().intersects(with_card) and not plate.get_global_rect().intersects(with_card) and not plate.get_global_rect().intersects(card.get_global_rect()) and with_card.size.x >= 300.0, "%s: with the card on screen the creature keeps its square between plate and card (%s)" % [tag, str(with_card)])
	if wide:
		_assert(is_equal_approx(with_card.size.y, subject.size.y), "%s: the creature does not shrink when the card arrives (%.0f, %.0f)" % [tag, subject.size.y, with_card.size.y])

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() == before, "%s: nothing is left behind (%d orphans before, %d after)" % [tag, before, _orphans()])


# =============================================================================
# 12. Landing in the world: the new creature is seen in the light
# =============================================================================
func _test_landing_light() -> void:
	print("\n[12] landing in the world")
	# The game's own sun: light travelling down, toward -x and -z.
	var travel := Vector3(-0.4156, -0.6691, -0.6161)
	var yaw: float = MainCls.yaw_down_sun(travel, 1.0)
	var ahead := Vector3(sin(yaw), 0.0, cos(yaw))
	var flat := Vector3(travel.x, 0.0, travel.z).normalized()
	_assert(ahead.dot(flat) > 0.999, "the player lands looking the way the sunlight travels, so what is ahead is lit (%.3f)" % ahead.dot(flat))
	# The camera sits behind the player, so a creature ahead shows it the side the sun reaches.
	var to_camera: Vector3 = -ahead
	_assert(to_camera.dot(-travel.normalized()) > 0.5, "the side of the creature that faces the camera faces the sun (%.2f)" % to_camera.dot(-travel.normalized()))
	_assert(is_equal_approx(MainCls.yaw_down_sun(Vector3(0.1, -0.99, 0.05), 1.0), 1.0) and is_equal_approx(MainCls.yaw_down_sun(Vector3.DOWN, -2.0), -2.0), "with the sun overhead the player keeps the facing they had")

