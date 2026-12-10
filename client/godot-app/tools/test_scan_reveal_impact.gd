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
const AudioCls = preload("res://audio/scanmon_audio_engine.gd")
const StoreCls = preload("res://sim_core/progression_store.gd")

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
