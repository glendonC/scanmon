extends SceneTree
## Camera stage of the scan flow: searching, found, locked, captured, hand-off.
##
## Headless checks that the five states are driven by what the camera really shows. No camera
## and no renderer are needed: the signal is fed drawn probes, and the scan screen is fed the
## synthetic camera picture (ScanCaptureSyntheticFeed) in its moving, steady and dark states.
## Time is stepped by hand, so every number printed here is repeatable.
##
## Run: /opt/homebrew/bin/godot --headless --path client/godot-app --script res://tools/test_scan_capture_states.gd

const DS = preload("res://ui/design_system.gd")
const CameraCls = preload("res://platform/laptop_camera.gd")
const SignalCls = preload("res://platform/scan_capture_signal.gd")
const FeedCls = preload("res://platform/scan_capture_synthetic_feed.gd")
const ScanCls = preload("res://ui/scan_screen.gd")
const ViewCls = preload("res://ui/scan_capture_view.gd")
const HandoffCls = preload("res://ui/scan_capture_handoff.gd")

const RESOLUTIONS: Array[Vector2] = [Vector2(1280.0, 800.0), Vector2(1720.0, 720.0)]
const STEP: float = 1.0 / 30.0
const BANNED_WORDS: PackedStringArray = ["specimen", "gateway", "calibration", "detect"]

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
	print("scan capture: searching, found, locked, captured, hand-off")
	print("=================================================================")
	_test_signal()
	_test_signal_cost()
	await _test_fail_safe()
	_test_synthetic_feed()
	for res in RESOLUTIONS:
		await _test_stage(res)
	await _test_manual_shutter_and_switch()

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


func _probe(bg: Color, object: Rect2i = Rect2i(), obj_col: Color = Color(0.8, 0.3, 0.2), gain: float = 1.0) -> PackedByteArray:
	## A drawn probe: a flat scene with a soft top to bottom shade and one rectangle of cells.
	var g: int = SignalCls.GRID
	var out := PackedByteArray()
	out.resize(g * g * 4)
	for y in range(g):
		for x in range(g):
			var c: Color = obj_col if object.has_point(Vector2i(x, y)) else bg.darkened(0.12 * float(y) / float(g))
			var o: int = (y * g + x) * 4
			out[o] = clampi(roundi(c.r * gain * 255.0), 0, 255)
			out[o + 1] = clampi(roundi(c.g * gain * 255.0), 0, 255)
			out[o + 2] = clampi(roundi(c.b * gain * 255.0), 0, 255)
			out[o + 3] = 255
	return out


func _feed_signal(sig: SignalCls, bytes: PackedByteArray, seconds: float) -> void:
	## Feeds the same probe for `seconds`: one probe every SAMPLE_INTERVAL_S, a frame every STEP.
	var t: float = 0.0
	var since: float = SignalCls.SAMPLE_INTERVAL_S
	while t < seconds:
		if since >= SignalCls.SAMPLE_INTERVAL_S:
			sig.push_sample(bytes, 4, since)
			since = 0.0
		sig.advance(STEP)
		since += STEP
		t += STEP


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


func _tick(scan: ScanCls, seconds: float) -> void:
	var t: float = 0.0
	while t < seconds:
		scan.capture_tick(STEP)
		t += STEP


func _tick_until(scan: ScanCls, cond: Callable, limit_s: float) -> float:
	## Steps the stage until cond() is true. Returns the seconds it took, or -1 at the limit.
	var t: float = 0.0
	while t < limit_s:
		if bool(cond.call()):
			return t
		scan.capture_tick(STEP)
		t += STEP
	return t if bool(cond.call()) else -1.0


func _plain_words(tag: String, texts: Array) -> void:
	var hits: Array[String] = []
	for t in texts:
		var low: String = String(t).to_lower()
		for w in BANNED_WORDS:
			if low.contains(w):
				hits.append("'%s' in '%s'" % [w, t])
		if String(t).contains(char(0x2014)):
			hits.append("long dash in '%s'" % t)
	_assert(hits.is_empty(), "%s: plain words only (%s)" % [tag, ", ".join(hits)])


# =============================================================================
# 1. The signal on drawn probes
# =============================================================================
func _test_signal() -> void:
	print("\n[1] signal")
	var wall := Color(0.62, 0.60, 0.56)
	var empty: PackedByteArray = _probe(wall)
	var mid := Rect2i(7, 6, 10, 12)
	var with_obj: PackedByteArray = _probe(wall, mid)

	var sig := SignalCls.new()
	_assert(not sig.push_sample(PackedByteArray([1, 2, 3]), 4, 0.1), "a probe of the wrong size is refused")
	_assert(sig.state == SignalCls.State.SEARCHING and is_zero_approx(sig.lock_progress), "a new signal is searching with an empty lock")

	# Nothing shown: an empty steady scene never locks, however long it is held.
	_feed_signal(sig, empty, 4.0)
	_assert(sig.state == SignalCls.State.SEARCHING and not sig.present and sig.steady and not sig.lock_complete, "an empty steady scene stays searching (changed %.2f)" % sig.changed_share)
	_assert(sig.hint == SignalCls.Hint.SHOW_OBJECT and sig.hint_text() == "Hold your object up to the camera", "searching asks for an object (%s)" % sig.hint_text())
	_assert(sig.subject.is_equal_approx(Rect2(0.0, 0.0, 1.0, 1.0)), "with nothing shown the box is the whole frame")

	# An object that was already there when the stage opened is part of the scene, not a find.
	var seen := SignalCls.new()
	_feed_signal(seen, with_obj, 4.0)
	_assert(not seen.present and not seen.lock_complete, "a picture that never changes never takes a photo on its own")

	# An object comes in and is held steady: found, then the lock fills and completes.
	sig.push_sample(with_obj, 4, 0.1)
	_assert(sig.present and sig.changed_share >= SignalCls.PRESENT_ENTER, "an object in the middle is seen on the first probe (changed %.2f)" % sig.changed_share)
	var box: Rect2 = sig.subject
	var want := Rect2(7.0 / 24.0, 6.0 / 24.0, 10.0 / 24.0, 12.0 / 24.0)
	_assert(box.grow(0.03).encloses(want) and box.get_area() <= want.grow(0.08).get_area(), "the box sits on the object (%s for %s)" % [str(box), str(want)])
	_assert(sig.col_marks[12] > 0.3 and is_zero_approx(sig.col_marks[1]) and sig.row_marks[12] > 0.3 and is_zero_approx(sig.row_marks[22]), "the edge marks rise where the object is and nowhere else")
	sig.advance(STEP)
	_assert(sig.state == SignalCls.State.FOUND and sig.hint == SignalCls.Hint.HOLD_STEADY, "the frame it arrives in counts as moving: found, hold it steady")
	var t: float = 0.0
	var since: float = 0.0
	var locking_at: float = -1.0
	while not sig.lock_complete and t < 4.0:
		if since >= SignalCls.SAMPLE_INTERVAL_S:
			sig.push_sample(with_obj, 4, since)
			since = 0.0
		sig.advance(STEP)
		if locking_at < 0.0 and sig.state == SignalCls.State.LOCKING:
			locking_at = t
		since += STEP
		t += STEP
	_assert(sig.lock_complete and is_equal_approx(sig.lock_progress, 1.0), "holding it steady completes the lock (%.2f s after it stopped)" % t)
	_assert(locking_at >= 0.0 and locking_at <= 0.4 and t <= SignalCls.LOCK_S + 0.6, "locking starts within 0.4 s of stillness and completes within %.1f s (%.2f, %.2f)" % [SignalCls.LOCK_S + 0.6, locking_at, t])
	print("  measured: steady object to lock complete %.2f s (locking began at %.2f s)" % [t, locking_at])

	# The box follows the object.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	var left: PackedByteArray = _probe(wall, Rect2i(5, 8, 7, 8))
	var right: PackedByteArray = _probe(wall, Rect2i(13, 8, 7, 8))
	sig.push_sample(left, 4, 0.1)
	var cx_left: float = sig.subject.get_center().x
	sig.push_sample(right, 4, 0.1)
	var cx_right: float = sig.subject.get_center().x
	_assert(sig.present and cx_left < 0.42 and cx_right > 0.58, "the box follows the object from left to right (%.2f to %.2f)" % [cx_left, cx_right])

	# A moving object is found but never locks, and what was locked drains.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	_feed_signal(sig, with_obj, 0.7)
	var held: float = sig.lock_progress
	_assert(held > 0.2 and sig.state == SignalCls.State.LOCKING, "a steady hold starts to fill the ring (%.2f)" % held)
	for i in range(12):
		sig.push_sample(_probe(wall, Rect2i(5 + (i % 2) * 6, 6, 10, 12)), 4, 0.1)
		for _f in range(3):
			sig.advance(STEP)
	_assert(sig.state == SignalCls.State.FOUND and sig.present and not sig.steady, "an object that keeps moving stays found, not locking (motion %.1f)" % sig.motion)
	_assert(sig.lock_progress < held * 0.2 and not sig.lock_complete, "moving drains the ring (%.2f to %.2f)" % [held, sig.lock_progress])
	_assert(sig.hint_text() == "Hold it steady", "moving says hold it steady")

	# Losing the object drains the ring and goes back to searching.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	_feed_signal(sig, with_obj, 0.9)
	var before_loss: float = sig.lock_progress
	_feed_signal(sig, empty, 0.6)
	_assert(before_loss > 0.4 and is_zero_approx(sig.lock_progress) and sig.state == SignalCls.State.SEARCHING and not sig.present, "taking the object away drains the ring to empty (%.2f to %.2f)" % [before_loss, sig.lock_progress])

	# Too dark: no lock, and the prompt says so.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	_feed_signal(sig, _probe(wall, mid, Color(0.8, 0.3, 0.2), 0.12), 2.5)
	_assert(sig.dark and sig.hint == SignalCls.Hint.MORE_LIGHT and sig.hint_text() == "More light", "a dark frame asks for more light (light %.0f)" % sig.light)
	_assert(sig.state == SignalCls.State.SEARCHING and is_zero_approx(sig.lock_progress) and not sig.lock_complete, "a dark frame never locks")
	_feed_signal(sig, with_obj, 0.4)
	_assert(not sig.dark, "light coming back clears the prompt (light %.0f)" % sig.light)

	# The camera brightening the whole picture is not an object and not motion.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	sig.push_sample(_probe(wall, Rect2i(), Color(), 1.18), 4, 0.1)
	_assert(not sig.present and sig.motion < SignalCls.STEADY_MAX, "an exposure step is not read as an object or as motion (changed %.2f, motion %.2f)" % [sig.changed_share, sig.motion])

	# Something small at the edge of the frame is not the object being shown.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	_feed_signal(sig, _probe(wall, Rect2i(0, 0, 5, 9)), 2.0)
	_assert(not sig.present and not sig.lock_complete, "a change at the edge of the frame does not lock (changed %.2f)" % sig.changed_share)

	# A slow change while nothing is shown is taken into the scene, so it cannot build up.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	_feed_signal(sig, _probe(wall, Rect2i(9, 9, 4, 4)), 12.0)
	_feed_signal(sig, _probe(wall, Rect2i(9, 9, 4, 4)), 0.3)
	_assert(not sig.present and sig.changed_share < 0.02, "a small lasting change is absorbed into the scene (changed %.2f)" % sig.changed_share)

	for h in [SignalCls.Hint.SHOW_OBJECT, SignalCls.Hint.HOLD_STEADY, SignalCls.Hint.MORE_LIGHT]:
		_assert(SignalCls.text_for_hint(h).length() >= 8 and SignalCls.text_for_hint(h).length() <= 36, "hint %d has a short plain prompt" % h)


func _probe_cells(bg: Color, cells: Array, obj_col: Color = Color(0.8, 0.3, 0.2)) -> PackedByteArray:
	## A drawn probe with single cells set, for shapes that are not a rectangle.
	var out: PackedByteArray = _probe(bg)
	for cell in cells:
		var v := cell as Vector2i
		var o: int = (v.y * SignalCls.GRID + v.x) * 4
		out[o] = clampi(roundi(obj_col.r * 255.0), 0, 255)
		out[o + 1] = clampi(roundi(obj_col.g * 255.0), 0, 255)
		out[o + 2] = clampi(roundi(obj_col.b * 255.0), 0, 255)
	return out


func _test_fail_safe() -> void:
	## A photo taken on its own costs a scan and makes a creature from nothing, so the lock has
	## to stay shut on everything that is not an object held up and held still.
	print("\n[1c] the automatic photo fails safe")
	var wall := Color(0.62, 0.60, 0.56)
	var empty: PackedByteArray = _probe(wall)
	var mid := Rect2i(7, 6, 10, 12)

	# The object must be found for a minimum time before the lock may start.
	var sig := SignalCls.new()
	_feed_signal(sig, empty, 1.0)
	var with_obj: PackedByteArray = _probe(wall, mid)
	_feed_signal(sig, with_obj, SignalCls.FOUND_MIN_S - 0.1)
	_assert(sig.present and sig.state == SignalCls.State.FOUND and is_zero_approx(sig.lock_progress), "a steady object does not start the lock before it has been found for %.1f s (found %.2f s, state %d)" % [SignalCls.FOUND_MIN_S, sig.found_s, sig.state])
	_feed_signal(sig, with_obj, 0.3)
	_assert(sig.state == SignalCls.State.LOCKING and sig.lock_progress > 0.0, "after that the lock fills (%.2f)" % sig.lock_progress)

	# The whole scene changing (the laptop lid moved, a lamp) is not an object.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	var other_room: PackedByteArray = _probe(Color(0.36, 0.44, 0.60))
	var worst: float = 0.0
	var t: float = 0.0
	var since: float = SignalCls.SAMPLE_INTERVAL_S
	var ever_present: bool = false
	while t < 5.0:
		if since >= SignalCls.SAMPLE_INTERVAL_S:
			sig.push_sample(other_room, 4, since)
			since = 0.0
			ever_present = ever_present or sig.present
		sig.advance(STEP)
		worst = maxf(worst, sig.lock_progress)
		since += STEP
		t += STEP
	_assert(not ever_present and is_zero_approx(worst) and not sig.lock_complete, "the whole picture changing never counts as an object (ring share %.2f)" % sig.ring_share)
	_assert(sig.changed_share < 0.02 and not sig.scene_changed, "the new scene is learned within 5 s (changed %.2f)" % sig.changed_share)
	_feed_signal(sig, _probe(Color(0.36, 0.44, 0.60), mid), 0.5)
	_assert(sig.present, "and an object held up in the new scene is found")

	# Scattered cells (sensor noise that got past the threshold) are not one object.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	var speckle: Array = []
	for y in range(SignalCls.WIN_LO, SignalCls.WIN_HI):
		for x in range(SignalCls.WIN_LO, SignalCls.WIN_HI):
			if (x * 7 + y * 13) % 4 == 0:
				speckle.append(Vector2i(x, y))
	var speckled: PackedByteArray = _probe_cells(wall, speckle)
	sig.push_sample(speckled, 4, 0.1)
	_assert(not sig.present and sig.changed_share >= SignalCls.PRESENT_ENTER and sig.fill < SignalCls.FILL_MIN, "scattered changed cells are refused although there are enough of them (changed %.2f, fill %.2f)" % [sig.changed_share, sig.fill])
	_feed_signal(sig, speckled, 3.0)
	_assert(not sig.present and is_zero_approx(sig.lock_progress) and not sig.lock_complete, "and holding them for 3 s never starts the lock")

	# The thin outline left by a head that moved is not one object either.
	sig.reset()
	_feed_signal(sig, empty, 1.0)
	var outline: Array = []
	for x in range(7, 17):
		outline.append(Vector2i(x, 6))
		outline.append(Vector2i(x, 17))
	for y in range(7, 17):
		outline.append(Vector2i(7, y))
		outline.append(Vector2i(16, y))
	var outlined: PackedByteArray = _probe_cells(wall, outline)
	sig.push_sample(outlined, 4, 0.1)
	_assert(not sig.present and sig.changed_share >= SignalCls.PRESENT_ENTER and sig.fill < SignalCls.FILL_MIN, "a thin outline is refused although there is enough of it (changed %.2f, fill %.2f)" % [sig.changed_share, sig.fill])
	_feed_signal(sig, outlined, 3.0)
	_assert(not sig.present and is_zero_approx(sig.lock_progress) and not sig.lock_complete, "and holding it for 3 s never starts the lock")

	# A noisy camera whose exposure, white balance and mains flicker all wander, with nothing
	# held up: 60 seconds, no photo. First the signal alone, then the whole stage.
	var feed := FeedCls.new()
	feed.noise_levels = 4.0
	feed.exposure_drift = 0.25
	feed.flicker = 0.03
	feed.tint_drift = 0.06
	sig.reset()
	var peak_changed: float = 0.0
	var present_probes: int = 0
	var peak_lock: float = 0.0
	for i in range(600):
		feed.advance(SignalCls.SAMPLE_INTERVAL_S)
		sig.push_sample(feed.get_probe_bytes(), 4, SignalCls.SAMPLE_INTERVAL_S)
		if sig.present:
			present_probes += 1
		peak_changed = maxf(peak_changed, sig.changed_share)
		for _f in range(3):
			sig.advance(STEP)
			peak_lock = maxf(peak_lock, sig.lock_progress)
	_assert(present_probes == 0 and is_zero_approx(peak_lock) and not sig.lock_complete, "signal: 60 s of a noisy drifting camera with nothing held up, nothing found (peak changed %.2f of %.2f needed, %d probes found)" % [peak_changed, SignalCls.PRESENT_ENTER, present_probes])
	print("  measured: noisy drifting camera, nothing held up, 600 probes: peak changed share %.3f (an object needs %.2f), peak ring %.2f" % [peak_changed, SignalCls.PRESENT_ENTER, peak_lock])

	var res := Vector2(1280.0, 800.0)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var scan := ScanCls.new()
	host.add_child(scan)
	await _settle(3)
	scan.get_camera().set_synthetic_source(feed)
	scan.enter_camera_mode()
	scan.set_process(false)
	var sent: Array = []
	var states: Array[int] = []
	scan.camera_photo_scan_requested.connect(func(img: Image): sent.append(img))
	scan.capture_state_changed.connect(func(st: int): states.append(st))
	_tick(scan, 60.0)
	_assert(sent.is_empty() and not states.has(ScanCls.CaptureState.FOUND) and not states.has(ScanCls.CaptureState.LOCKING), "stage: 60 s of a noisy drifting camera with nothing held up takes no photo and never leaves searching (states %s)" % str(states))

	# The same troubled camera still finds a real object and takes its photo.
	feed.set_scene(FeedCls.Scene.STEADY)
	var took: float = _tick_until(scan, func() -> bool: return not sent.is_empty(), 4.0)
	_assert(took > 0.0 and took <= 2.5 and scan.was_last_shot_auto(), "stage: the same camera with a mug held up takes the photo on its own (%.2f s)" % took)
	print("  measured: noisy drifting camera, mug told to rest to photo sent %.2f s" % took)
	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "the fail safe stage frees with 0 orphans")

	# The owner's switch: SCANMON_AUTO_CAPTURE=0 turns the automatic photo off.
	var env_before: String = OS.get_environment(ScanCls.AUTO_CAPTURE_ENV)
	for off in ["0", "false", "off", "no", " OFF "]:
		OS.set_environment(ScanCls.AUTO_CAPTURE_ENV, off)
		_assert(not ScanCls.auto_capture_from_env(), "%s=%s switches the automatic photo off" % [ScanCls.AUTO_CAPTURE_ENV, off])
	OS.set_environment(ScanCls.AUTO_CAPTURE_ENV, "1")
	_assert(ScanCls.auto_capture_from_env(), "%s=1 leaves it on" % ScanCls.AUTO_CAPTURE_ENV)
	OS.unset_environment(ScanCls.AUTO_CAPTURE_ENV)
	_assert(ScanCls.auto_capture_from_env(), "with the variable unset it is on")
	if not env_before.is_empty():
		OS.set_environment(ScanCls.AUTO_CAPTURE_ENV, env_before)


func _test_signal_cost() -> void:
	print("\n[1b] cost of one probe")
	var sig := SignalCls.new()
	var a: PackedByteArray = _probe(Color(0.6, 0.6, 0.6))
	var b: PackedByteArray = _probe(Color(0.6, 0.6, 0.6), Rect2i(7, 6, 10, 12))
	_feed_signal(sig, a, 1.0)
	var runs: int = 400
	var t0: int = Time.get_ticks_usec()
	for i in range(runs):
		sig.push_sample(b if i % 2 == 0 else a, 4, 0.1)
	var per_probe_us: float = float(Time.get_ticks_usec() - t0) / float(runs)
	var t1: int = Time.get_ticks_usec()
	for i in range(runs):
		sig.advance(STEP)
	var per_frame_us: float = float(Time.get_ticks_usec() - t1) / float(runs)
	print("  measured: push_sample %.0f us per probe (10 a second), advance %.2f us per frame" % [per_probe_us, per_frame_us])
	_assert(per_probe_us < 2500.0, "one probe is analysed in under 2.5 ms (%.0f us)" % per_probe_us)
	_assert(per_frame_us < 50.0, "the per frame step is under 0.05 ms (%.2f us)" % per_frame_us)


# =============================================================================
# 2. The synthetic camera picture
# =============================================================================
func _test_synthetic_feed() -> void:
	print("\n[2] synthetic feed")
	var feed := FeedCls.new()
	_assert(feed.get_texture() != null and feed.get_frame().get_width() == FeedCls.DIM and feed.get_frame().get_format() == Image.FORMAT_RGB8, "the feed gives a 784 px RGB frame")
	_assert(feed.get_probe_bytes().size() == SignalCls.GRID * SignalCls.GRID * 4, "the feed gives a probe of the size the signal reads")
	_assert(not feed.is_object_in_view(), "an empty scene has no object in view")
	var empty_probe: PackedByteArray = feed.get_probe_bytes()

	feed.set_scene(FeedCls.Scene.STEADY)
	var moved: int = 0
	for i in range(60):
		if feed.advance(STEP):
			moved += 1
	_assert(feed.is_object_in_view() and moved > 5 and not feed.advance(STEP), "steady: the object comes in, then the picture stops changing (%d moving frames)" % moved)
	_assert(feed.get_object_rect().get_center().distance_to(Vector2(0.5, 0.5)) < 0.12, "steady: the object rests near the middle (%s)" % str(feed.get_object_rect().get_center()))
	_assert(feed.get_probe_bytes() != empty_probe, "the probe changes when the object is in view")

	feed.set_scene(FeedCls.Scene.MOVING)
	var still_frames: int = 0
	var xs: Array[float] = []
	for i in range(60):
		if not feed.advance(STEP):
			still_frames += 1
		xs.append(feed.get_object_rect().get_center().x)
	_assert(still_frames == 0 and xs.max() - xs.min() > 0.15, "moving: the picture changes every frame and the object travels (%.2f of the frame)" % (xs.max() - xs.min()))

	feed.set_scene(FeedCls.Scene.DARK)
	for i in range(60):
		feed.advance(STEP)
	var mid: Color = feed.get_frame().get_pixel(392, 392)
	_assert(mid.get_luminance() < 0.14, "dark: the middle of the frame is dark (%.2f)" % mid.get_luminance())

	# The camera node shows, captures and probes the drawn picture.
	var cam := CameraCls.new()
	root.add_child(cam)
	cam.set_synthetic_source(feed)
	cam.start()
	_assert(cam.is_live() and cam.get_preview_texture() == feed.get_texture() and cam.get_active_feed_name() == "Test camera", "the camera node goes live on the drawn picture")
	var shot: Image = cam.capture_image()
	_assert(shot != null and shot.get_width() == CameraCls.FRAME_DIM and shot.get_format() == Image.FORMAT_RGB8, "the captured frame is 784 px RGB")
	var serial: int = cam.get_probe_serial()
	cam.request_probe()
	_assert(cam.get_probe_serial() == serial + 1 and cam.get_probe_bytes().size() == CameraCls.PROBE_DIM * CameraCls.PROBE_DIM * cam.get_probe_stride(), "a probe arrives with the expected size")
	cam.set_still_source(Image.create(640, 480, false, Image.FORMAT_RGB8))
	cam.start()
	cam.request_probe()
	_assert(cam.get_probe_stride() == 3 and cam.get_probe_bytes().size() == CameraCls.PROBE_DIM * CameraCls.PROBE_DIM * 3, "a fixed test picture gives a probe as well")
	cam.stop()
	cam.request_probe()
	root.remove_child(cam)
	cam.free()


# =============================================================================
# 3. The camera stage on the scan screen, through all five states
# =============================================================================
func _test_stage(res: Vector2) -> void:
	var tag := "stage %dx%d" % [int(res.x), int(res.y)]
	print("\n[3] ", tag)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var scan := ScanCls.new()
	host.add_child(scan)
	await _settle(3)

	var feed := FeedCls.new()
	scan.get_camera().set_synthetic_source(feed)
	scan.enter_camera_mode()
	scan.set_process(false)
	var view: ViewCls = scan.get_capture_view()
	var sig: SignalCls = scan.get_capture_signal()
	var overlay := _find_named(scan, "StageOverlay") as ScanCls.StageOverlay
	var panel := _find_named(scan, "ScanDeckPanel") as Control
	var primary := _find_named(scan, "PrimaryScanButton") as DS.DSButton
	var states: Array[int] = []
	var cues: Array[String] = []
	var shutters: Array[int] = [0]
	var sent: Array = []
	scan.capture_state_changed.connect(func(s: int): states.append(s))
	scan.capture_cue.connect(func(cue: String, _pitch: float): cues.append(cue))
	scan.shutter_fired.connect(func(): shutters[0] += 1)
	scan.camera_photo_scan_requested.connect(func(img: Image): sent.append(img))

	# Layout: one big square for the live picture, clear of the panel and the mode buttons.
	var live: Rect2 = scan.get_subject_rect()
	var region := _find_named(scan, "StageRegion") as Control
	var presets := _find_named(scan, "PresetRow") as Control
	_assert(view != null and view.is_visible_in_tree() and overlay.picture_hidden, "%s: the camera stage draws the live picture" % tag)
	_assert(is_equal_approx(live.size.x, live.size.y) and live.size.x >= 400.0 and int(live.size.x) % 4 == 0, "%s: the live picture is a square of at least 400 px on the 4 px grid (%s)" % [tag, str(live)])
	_assert(region.get_global_rect().encloses(Rect2(scan.get_global_position() + live.position, live.size)), "%s: the live picture stays inside the stage" % tag)
	_assert(not Rect2(scan.get_global_position() + live.position, live.size).intersects(panel.get_global_rect()), "%s: the panel does not cover the live picture" % tag)
	_assert(presets.get_global_rect().position.y >= scan.get_global_position().y + live.end.y + 8.0, "%s: the mode buttons sit under the live picture (%s)" % [tag, str(presets.get_global_rect())])
	var crop: Rect2 = overlay.get_crop_rect()
	_assert(live.size.x > crop.size.x + 40.0, "%s: the live picture is larger than the photo frame it hands over to (%d against %d)" % [tag, int(live.size.x), int(crop.size.x)])
	_assert(primary.caption == "TAKE PHOTO" and not primary.disabled, "%s: the shutter is offered at once (%s)" % [tag, primary.caption])

	# Searching: nothing shown.
	_tick(scan, 1.6)
	_assert(scan.get_capture_state() == ScanCls.CaptureState.SEARCHING and view.phase == ViewCls.Phase.SEARCHING, "%s: an empty scene is searching" % tag)
	_assert(view.get_tag_text() == "SEARCHING" and view.get_prompt_text() == "Hold your object up to the camera", "%s: searching says so (%s, %s)" % [tag, view.get_tag_text(), view.get_prompt_text()])
	var rest_box: Rect2 = view.get_box_rect()
	var live_local: Rect2 = view.get_live_rect()
	_assert(live_local.encloses(rest_box) and rest_box.size.x >= live_local.size.x - 100.0, "%s: while searching the brackets rest on the frame (%s)" % [tag, str(rest_box)])
	_assert(live_local.encloses(view.get_tag_rect()) and live_local.encloses(view.get_prompt_rect()) and not view.get_tag_rect().intersects(view.get_prompt_rect()), "%s: the state plate and the prompt plate sit inside the picture and apart" % tag)
	_assert(view.get_tag_rect().size.y >= 40.0 and view.get_prompt_rect().size.y >= 36.0, "%s: both plates are large type, tall enough to read from across a room" % tag)
	_assert(view.get_percent_text().is_empty() and view.get_percent_rect().size.x <= 0.0, "%s: no numerals while nothing is locking" % tag)
	# The resting brackets breathe in and out: at both ends no bracket leg runs behind a plate.
	var legs_clear: bool = true
	for breath in [0.0, ViewCls.BREATH_PX]:
		var bb: Rect2 = view.get_rest_rect().grow(-float(breath))
		var leg: float = view.get_rest_leg()
		for sx in [0.0, 1.0]:
			for sy in [0.0, 1.0]:
				var corner := Vector2(bb.position.x + sx * bb.size.x, bb.position.y + sy * bb.size.y)
				var hx: float = corner.x if sx == 0.0 else corner.x - leg
				var vy: float = corner.y if sy == 0.0 else corner.y - leg
				for leg_rect in [Rect2(hx, corner.y - 4.0, leg, 8.0), Rect2(corner.x - 4.0, vy, 8.0, leg)]:
					if (leg_rect as Rect2).intersects(view.get_tag_rect().grow(4.0)) or (leg_rect as Rect2).intersects(view.get_prompt_rect().grow(4.0)):
						legs_clear = false
	_assert(legs_clear and view.get_rest_leg() >= ViewCls.LEG_MIN, "%s: no bracket leg runs behind the state plate or the prompt plate (legs %d px)" % [tag, int(view.get_rest_leg())])

	# Found: the object comes in and keeps moving. The brackets close on it and follow it.
	feed.set_scene(FeedCls.Scene.MOVING)
	var found_s: float = _tick_until(scan, func() -> bool: return scan.get_capture_state() == ScanCls.CaptureState.FOUND, 3.0)
	_assert(found_s >= 0.0 and found_s <= 1.0, "%s: a moving object is found within a second of coming in (%.2f s)" % [tag, found_s])
	# The catch: the brackets fly in from the frame, go past the object once, then settle.
	_assert(view.is_catching(), "%s: finding the object starts the catch" % tag)
	var catch_frames: int = 0
	var overshoot_px: float = 0.0
	while view.is_catching() and catch_frames < 60:
		scan.capture_tick(STEP)
		catch_frames += 1
		overshoot_px = maxf(overshoot_px, view.get_subject_px().size.x - view.get_box_rect().size.x)
	var catch_s: float = float(catch_frames) * STEP
	_assert(catch_s >= 0.2 and catch_s <= ViewCls.CATCH_S + 0.05, "%s: the brackets reach the object in about a third of a second (%.2f s)" % [tag, catch_s])
	_assert(overshoot_px >= 6.0 and overshoot_px <= 80.0, "%s: they overshoot the object once, visibly, before settling (%.0f px inside it)" % [tag, overshoot_px])
	_tick(scan, 1.2 - catch_s)
	_assert(scan.get_capture_state() == ScanCls.CaptureState.FOUND and view.get_tag_text() == "FOUND" and view.get_prompt_text() == "Hold it steady", "%s: found says hold it steady (%s, %s)" % [tag, view.get_tag_text(), view.get_prompt_text()])
	_assert(sig.lock_progress < 0.25 and sent.is_empty(), "%s: a moving object does not fill the ring (%.2f)" % [tag, sig.lock_progress])
	var obj: Rect2 = feed.get_object_rect()
	var obj_px := Rect2(live_local.position + Vector2(1.0 - obj.position.x - obj.size.x, obj.position.y) * live_local.size, obj.size * live_local.size)
	var found_box: Rect2 = view.get_box_rect()
	_assert(found_box.size.x < rest_box.size.x - 40.0, "%s: the brackets have closed in from the frame (%d to %d px)" % [tag, int(rest_box.size.x), int(found_box.size.x)])
	_assert(found_box.get_center().distance_to(obj_px.get_center()) < live_local.size.x * 0.16, "%s: the brackets sit on the object, mirrored like the picture (%s for %s)" % [tag, str(found_box.get_center()), str(obj_px.get_center())])
	_assert(cues.has("found"), "%s: finding the object raises the found cue" % tag)

	# Locked: the object is held steady, the ring fills, the photo is taken on its own.
	feed.set_scene(FeedCls.Scene.STEADY)
	var progress_seen: Array[float] = []
	var t: float = 0.0
	var locking_s: float = -1.0
	var pct_bad: int = 0
	while sent.is_empty() and t < 5.0:
		scan.capture_tick(STEP)
		t += STEP
		if scan.get_capture_state() == ScanCls.CaptureState.LOCKING:
			if locking_s < 0.0:
				locking_s = t
			progress_seen.append(sig.lock_progress)
			var pct_rect: Rect2 = view.get_percent_rect()
			var pct_text: String = view.get_percent_text()
			if not (pct_text.ends_with("%") and pct_text.trim_suffix("%").is_valid_int() and int(pct_text.trim_suffix("%")) == int(sig.lock_progress * 100.0)):
				pct_bad += 1
			if not (live_local.encloses(pct_rect) and pct_rect.size.y >= 48.0 and not pct_rect.intersects(view.get_tag_rect()) and not pct_rect.intersects(view.get_prompt_rect()) and not pct_rect.intersects(view.get_subject_px().grow(-10.0))):
				pct_bad += 1
			if view.get_tag_text() != "LOCKING":
				pct_bad += 1
	var rising: bool = progress_seen.size() >= 10
	for i in range(1, progress_seen.size()):
		if progress_seen[i] < progress_seen[i - 1] - 0.001:
			rising = false
	_assert(locking_s >= 0.0 and rising, "%s: holding steady fills the ring without a step back (%d frames of locking)" % [tag, progress_seen.size()])
	_assert(pct_bad == 0, "%s: while locking the tag says LOCKING and the percentage counts in large numerals beside the box, inside the picture, clear of the object and of both plates (%d bad frames)" % [tag, pct_bad])
	_assert(sent.size() == 1 and shutters[0] == 1 and scan.was_last_shot_auto(), "%s: the photo is taken on its own when the ring completes (%d sent, %d shutters)" % [tag, sent.size(), shutters[0]])
	_assert(t <= 2.4, "%s: a steady object is captured within 2.4 s of being told to rest (%.2f s)" % [tag, t])
	print("  measured: object told to rest to photo sent %.2f s (ring began filling at %.2f s)" % [t, locking_s])
	if sent.size() == 1:
		var img: Image = sent[0]
		_assert(img.get_width() == 784 and img.get_height() == 784, "%s: the photo taken by the lock is 784 x 784" % tag)
	_assert(cues.has("lock_step") and cues.has("locked"), "%s: the ring raises its step cues and the locked cue (%s)" % [tag, ", ".join(cues)])
	_assert(states.has(ScanCls.CaptureState.LOCKING) and states.has(ScanCls.CaptureState.CAPTURED) and scan.get_capture_state() == ScanCls.CaptureState.HANDOFF, "%s: locking, captured, then hand-off (%s)" % [tag, str(states)])
	_assert(scan.get_mode() == ScanCls.Mode.REVIEW and scan.is_busy() and scan.get_camera().get_state() == CameraCls.State.OFF, "%s: the camera is released and the scan is in flight" % tag)
	_assert(view.phase == ViewCls.Phase.CAPTURED and view.get_tag_text() == "CAPTURED", "%s: the stage shows captured" % tag)

	# Hand-off: the frozen photo itself travels from the camera rect to the photo frame.
	var handoff: HandoffCls = scan.get_handoff()
	handoff.set_process(false)
	var from := Rect2(view.get_global_position() + live_local.position, live_local.size)
	var to := Rect2(overlay.get_global_position() + crop.position, crop.size)
	_assert(scan.is_handoff_active() and handoff.get_photo_rect().is_equal_approx(from), "%s: the hand-off starts with the photo where the camera showed it (%s)" % [tag, str(handoff.get_photo_rect())])
	_assert((scan.get_handoff_target().get("rect", Rect2()) as Rect2).is_equal_approx(to), "%s: with no next stage beside it, the photo goes to this screen's photo frame" % tag)
	handoff.advance(HandoffCls.HOLD_S * 0.5)
	_assert(handoff.get_photo_rect().is_equal_approx(from), "%s: the photo is held frozen before it moves" % tag)
	var last_d: float = handoff.get_photo_rect().get_center().distance_to(to.get_center()) + absf(handoff.get_photo_rect().size.x - to.size.x)
	var converges: bool = true
	var finished: Array[int] = [0]
	scan.handoff_finished.connect(func(): finished[0] += 1)
	var steps: int = 0
	var min_alpha: float = handoff.get_photo_alpha()
	while scan.is_handoff_active() and steps < 200:
		handoff.advance(1.0 / 120.0)
		steps += 1
		if scan.is_handoff_active():
			min_alpha = minf(min_alpha, handoff.get_photo_alpha())
		var r: Rect2 = handoff.get_photo_rect()
		var d: float = r.get_center().distance_to(to.get_center()) + absf(r.size.x - to.size.x)
		if d > last_d + 0.01:
			converges = false
		last_d = d
	_assert(converges and last_d < 0.5, "%s: the photo closes on the photo frame every step and ends on it (%.2f px off)" % [tag, last_d])
	_assert(is_equal_approx(min_alpha, 1.0), "%s: with no photo shown under it the layer stays solid to the end (%.2f)" % [tag, min_alpha])
	_assert(finished[0] == 1 and not scan.is_handoff_active() and is_equal_approx(handoff.get_elapsed(), HandoffCls.TOTAL_S) or absf(handoff.get_elapsed() - HandoffCls.TOTAL_S) < 0.02, "%s: the hand-off ends after %.2f s (%.2f)" % [tag, HandoffCls.TOTAL_S, handoff.get_elapsed()])
	_assert(scan.get_capture_state() == ScanCls.CaptureState.IDLE and not view.visible and not overlay.picture_hidden and overlay.picture_texture == scan.get_staged_photo_texture(), "%s: after the hand-off the photo rests in the photo frame" % tag)
	_assert(scan.get_subject_rect().is_equal_approx(Rect2(crop.position + region.position, crop.size)), "%s: the subject rect is the photo frame again" % tag)
	_plain_words(tag, [view.get_tag_text(), view.get_prompt_text(), "SEARCHING", "FOUND", "LOCKING", "TOO DARK", "CAPTURED", HandoffCls.STAMP_TEXT])

	# Dark: an object in a dark room asks for light and is not captured.
	scan.set_busy(false)
	sent.clear()
	feed.set_scene(FeedCls.Scene.EMPTY)
	feed.snap()
	scan.retake_photo()
	scan.set_process(false)
	_tick(scan, 1.2)
	feed.set_scene(FeedCls.Scene.DARK)
	_tick(scan, 3.0)
	_assert(scan.get_capture_state() == ScanCls.CaptureState.SEARCHING and view.get_tag_text() == "TOO DARK" and view.get_prompt_text() == "More light" and view.prompt_is_problem, "%s: a dark room asks for more light (%s, %s)" % [tag, view.get_tag_text(), view.get_prompt_text()])
	_assert(sent.is_empty() and is_zero_approx(sig.lock_progress), "%s: nothing is captured in the dark" % tag)

	# Losing the object drains the ring.
	feed.set_scene(FeedCls.Scene.EMPTY)
	feed.snap()
	scan.retake_photo()
	scan.set_process(false)
	_tick(scan, 1.2)
	feed.set_scene(FeedCls.Scene.STEADY)
	var half_s: float = _tick_until(scan, func() -> bool: return sig.lock_progress >= 0.45, 4.0)
	feed.set_scene(FeedCls.Scene.EMPTY)
	var drained_s: float = _tick_until(scan, func() -> bool: return is_zero_approx(sig.lock_progress) and scan.get_capture_state() == ScanCls.CaptureState.SEARCHING, 3.0)
	_assert(half_s >= 0.0 and drained_s >= 0.0 and drained_s <= 1.2 and sent.is_empty(), "%s: taking the object away drains the ring and nothing is sent (%.2f s)" % [tag, drained_s])
	_assert(cues.has("lost"), "%s: a drained ring raises the lost cue" % tag)

	# With the lock switched off the ring still fills, but only the button takes the photo.
	ScanCls.auto_capture = false
	feed.set_scene(FeedCls.Scene.STEADY)
	_tick(scan, 3.5)
	_assert(sig.lock_complete and sent.is_empty() and scan.get_mode() == ScanCls.Mode.CAMERA, "%s: with the lock off the complete ring takes no photo" % tag)
	ScanCls.auto_capture = true

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "%s: the stage frees with 0 orphans (before %d, after %d)" % [tag, before, _orphans()])


# =============================================================================
# 4. The shutter from the first frame, and a next stage beside the screen
# =============================================================================
func _test_manual_shutter_and_switch() -> void:
	print("\n[4] shutter and next stage")
	var res := Vector2(1280.0, 800.0)
	var before := _orphans()
	var sv := _make_viewport(res)
	var host := _make_host(sv, res)
	var scan := ScanCls.new()
	host.add_child(scan)
	# A stand-in for the next stage: a screen beside this one with a "PhotoOverlay".
	var next := Control.new()
	next.name = "NextStage"
	next.size = res
	next.visible = false
	host.add_child(next)
	var peer := ScanCls.StageOverlay.new()
	peer.name = "PhotoOverlay"
	peer.position = Vector2(40.0, 120.0)
	peer.size = Vector2(700.0, 560.0)
	peer.picture_mirrored = false
	next.add_child(peer)
	await _settle(3)

	var feed := FeedCls.new()
	feed.set_scene(FeedCls.Scene.STEADY)
	feed.snap()
	scan.get_camera().set_synthetic_source(feed)
	scan.enter_camera_mode()
	scan.set_process(false)
	var sent_at: Array[int] = []
	# The game hides the camera screen and shows the next one inside this very signal.
	scan.camera_photo_scan_requested.connect(func(img: Image):
		sent_at.append(Time.get_ticks_usec())
		scan.visible = false
		next.visible = true
		# Like the game: the next stage shows the photo in the same call.
		peer.picture_kind = 2
		peer.picture_texture = ImageTexture.create_from_image(img))

	# The very first frame: no probe has been read, the shutter still works.
	_assert(scan.get_capture_signal().samples == 0 and scan.get_capture_state() == ScanCls.CaptureState.SEARCHING, "the stage opens searching with no probe read yet")
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	var t0: int = Time.get_ticks_usec()
	scan._unhandled_key_input(key)
	var press_to_sent_ms: float = (float(sent_at[0] - t0) / 1000.0) if sent_at.size() == 1 else -1.0
	_assert(sent_at.size() == 1 and not scan.was_last_shot_auto(), "Space on the first frame takes and sends the photo, without waiting for the lock")
	_assert(press_to_sent_ms >= 0.0 and press_to_sent_ms < 60.0, "the press reaches the send within 60 ms without a GPU (%.1f ms)" % press_to_sent_ms)
	print("  measured: press to camera_photo_scan_requested %.2f ms (headless, drawn picture)" % press_to_sent_ms)

	# The camera screen is hidden now. The hand-off layer still shows the photo and takes it to
	# the next stage's photo, in the orientation that stage uses.
	var handoff: HandoffCls = scan.get_handoff()
	handoff.set_process(false)
	_assert(not scan.is_visible_in_tree() and scan.is_handoff_active() and handoff.visible, "the hand-off outlives the camera screen being hidden")
	var want: Rect2 = Rect2(peer.get_global_position() + peer.get_crop_rect().position, peer.get_crop_rect().size)
	var goal: Dictionary = scan.get_handoff_target()
	_assert((goal.get("rect", Rect2()) as Rect2).is_equal_approx(want) and not bool(goal.get("mirrored", true)), "the photo is sent to the next stage's photo frame, not mirrored like that stage (%s)" % str(goal))
	_assert(bool(goal.get("under", false)), "the hand-off knows the next stage already shows the photo under it")
	handoff.advance(HandoffCls.HOLD_S + HandoffCls.MOVE_S)
	_assert(handoff.get_photo_rect().is_equal_approx(want) and is_equal_approx(handoff.get_photo_alpha(), 1.0), "the photo comes to rest on the next stage's photo with the layer still solid (%s, %.2f)" % [str(handoff.get_photo_rect()), handoff.get_photo_alpha()])
	handoff.advance(HandoffCls.SETTLE_S * 0.5)
	var half_alpha: float = handoff.get_photo_alpha()
	handoff.advance(HandoffCls.SETTLE_S * 0.5 - 0.01)
	_assert(handoff.get_photo_rect().is_equal_approx(want), "the photo is at rest on the next stage's photo before the layer lets go (%s)" % str(handoff.get_photo_rect()))
	_assert(absf(half_alpha - 0.5) < 0.05 and handoff.get_photo_alpha() < 0.25 and handoff.get_photo_alpha() > 0.0, "at rest the layer dissolves onto the next stage's photo instead of cutting (%.2f then %.2f)" % [half_alpha, handoff.get_photo_alpha()])
	handoff.advance(0.02)
	_assert(not handoff.visible and not scan.is_handoff_active(), "the layer hides once the photo is handed over")

	# A stage that asks for another place gets it.
	scan.set_handoff_target(func() -> Dictionary: return {"rect": Rect2(100.0, 100.0, 300.0, 300.0), "mirrored": true})
	_assert((scan.get_handoff_target()["rect"] as Rect2).is_equal_approx(Rect2(100.0, 100.0, 300.0, 300.0)), "a hand-off target given by the next stage is used")
	scan.set_handoff_target(Callable())

	# Coming back to the camera screen starts clean, and a hand-off still in flight is dropped.
	scan.set_busy(false)
	next.visible = false
	scan.visible = true
	scan.enter_camera_mode()
	scan.set_process(false)
	_assert(scan.get_capture_state() == ScanCls.CaptureState.SEARCHING and scan.get_capture_view().is_visible_in_tree() and is_zero_approx(scan.get_capture_signal().lock_progress), "the camera stage opens clean the second time")
	scan.take_photo()
	_assert(scan.is_handoff_active(), "a second photo starts a second hand-off")
	scan.visible = false
	scan.visible = true
	_assert(not scan.is_handoff_active(), "opening the camera screen again drops a hand-off in flight")

	_free_host(sv, host)
	await _settle(2)
	_assert(_orphans() <= before, "the screen and its hand-off layer free with 0 orphans (before %d, after %d)" % [before, _orphans()])
