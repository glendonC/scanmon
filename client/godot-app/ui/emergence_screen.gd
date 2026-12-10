# ui-system: unified
class_name EmergenceScreen
extends Control
## Screen 2 of the scan flow: the wait for the server, then the emergence reveal.
##
## While the server works, the photo that was sent stays where the camera showed it and a docked
## panel lists the stages the server has really entered, with the seconds counting. A line passes
## over the photo while the server studies it; once the server says what it saw, those facts
## (object, size, materials, colours, seven physical traits) appear one at a time beside the
## photo. A scan that fails says why and offers to try again. Nothing here runs on a pretend
## timer: every stage and every fact comes from a server reply.
##
## Then the new creature materializes on the same full-bleed 3D stage the scan studio uses and is
## the star of the frame. Chrome is the shared flow header (step 2 active) and one plate under the
## creature with its name, origin, material, pigments, the progress bar and the two actions. The
## meet action unlocks only when the creature is ready.

const UIKit = preload("res://ui/ui_theme_kit.gd")
const DS = preload("res://ui/design_system.gd")
const ScanScreenCls = preload("res://ui/scan_screen.gd")
const Assembler = preload("res://creatures/pipeline3b_assembler.gd")
const RigDriver = preload("res://creatures/creature_rig_driver.gd")
const ProgressionStoreCls = preload("res://sim_core/progression_store.gd")
const RevealStageCls = preload("res://ui/scan_reveal_stage.gd")
const PhotoFxCls = preload("res://ui/scan_reveal_photo_fx.gd")

signal reveal_specimen_pressed(blueprint: Dictionary)
signal rescan_pressed
## The player asked to send the same photo again after a failed scan.
signal retry_scan_pressed
## One more fact about the photo has just appeared (for the tick sound).
signal fact_revealed(index: int)
## The reading ends on the fact that stands out most. `info` is `standout_fact`'s answer.
signal standout_revealed(info: Dictionary)
## The server has shared the species' name before the creature is ready (`species_preview`).
signal species_named(display_name: String, first_discovery: bool)
## The reveal has reached a beat: "silhouette", "rarity", "entrance", "voice", "name", "discovery",
## "stats", "moves", "done", and "stat" or "move" for each one dealt onto the card. `info` carries
## what a sound needs: tier, index, first_discovery, and for "done" skipped and voiced.
signal reveal_beat(beat_id: String, info: Dictionary)
## A moment inside a beat that has a sound of its own: "impact" when the creature lands solid
## (the hit-stop starts here), then "call" when the hold is over and the creature calls out.
## `info` carries tier, rank and first_discovery.
signal reveal_cue(cue_id: String, info: Dictionary)

enum Phase { IDLE, WAITING, FAILED, REVEAL }

## The reveal, in the order things are shown. The creature is a dark shape first; its rarity is
## seen and heard before it is; a line then passes up it and leaves it solid; it calls out; its
## name lands; a new species gets its own moment; then its stats and its four moves are dealt.
enum Beat { SILHOUETTE, RARITY, ENTRANCE, VOICE, NAME, DISCOVERY, STATS, MOVES, DONE }
const BEAT_IDS: PackedStringArray = ["silhouette", "rarity", "entrance", "voice", "name", "discovery", "stats", "moves", "done"]
## How long each beat lasts. A rarer creature gets a longer entrance: the grand pace is for epic
## and mythic creatures and for a new species, the standard pace for a rare one, and the fast
## pace for the common ones a player meets most, so a known object is on screen in two seconds.
enum Pace { FAST, STANDARD, GRAND }
const BEAT_LEN_S: PackedFloat32Array = [1.6, 1.5, 1.0, 0.9, 1.3, 2.6, 1.6, 1.6]
const BEAT_LEN_STANDARD_S: PackedFloat32Array = [1.0, 1.0, 0.9, 0.6, 0.9, 2.6, 1.4, 1.2]
const BEAT_LEN_FAST_S: PackedFloat32Array = [0.6, 0.7, 0.8, 0.5, 0.7, 2.6, 1.2, 1.0]
const STAT_LEAD_S: float = 0.45
const STAT_INTERVAL_S: float = 0.22
const MOVE_LEAD_S: float = 0.20
const MOVE_INTERVAL_S: float = 0.28
const CARD_IN_S: float = 0.35
const SPIN_S: float = 1.5
const SWEEP_S: float = 0.7
const REST_YAW: float = 0.58
## The name lands like a stamp: it arrives large, slams to its size, and the plate flashes once.
const NAME_STAMP_S: float = 0.14
const STAMP_FLASH_S: float = 0.10
## The creature calls out this long after the hit-stop lets go.
const CALL_LEAD_S: float = 0.03
## How far behind the creature the floor is taken to meet the wall, for the wall's band of light.
const FLOOR_REACH_M: float = 7.0
const STAT_FULL: float = 150.0
const STAT_ROWS: Array[Dictionary] = [
	{"key": "coherence_max", "label": "Health"},
	{"key": "poise_max", "label": "Guard"},
	{"key": "speed_rating", "label": "Speed"},
	{"key": "recovery_rating", "label": "Recovery"},
	{"key": "capacity_rating", "label": "Energy"},
]
const MOVE_SLOT_WORDS: Dictionary = {"basic": "Basic", "core_1": "Core", "core_2": "Core", "signature": "Signature"}
const SHELL_SHADER: Shader = preload("res://shaders/creature_reveal_shell.gdshader")
const INFO_W: float = 480.0
## From this width to height on, the name plate goes beside the creature instead of under it.
const WIDE_ASPECT: float = 2.0
const SKIP_W: float = 148.0
const FACTS_W: float = 400.0
const FACT_INTERVAL_S: float = 0.16
## Once the creature has arrived, the facts still to show arrive this fast.
const FACT_FLUSH_S: float = 0.06
const ANALYSIS_HOLD_S: float = 0.35
const SCAN_PASS_S: float = 1.6
## A new species takes the server about this long to design (measured: the design call alone is
## about 42 s). Said up front, the moment the server reports that it has started.
const NEW_SPECIES_WAIT_S: int = 45
## The chapters of a species design, in the order the server marks them on the scan job's
## `timing`: [the mark that ends the chapter, what the chapter is called].
const DESIGN_CHAPTERS: Array = [
	["design_first_text", "Thinking it through"],
	["design_name", "Choosing its name"],
	["design_body_spec", "Planning its body"],
	["design_done", "Finishing the design"],
]
## How long the stage takes to follow a new level of build-up while the scan waits.
const BUILD_UP_S: float = 0.6
## The standout fact lands this long after the last fact, inside the hold that was already there.
const STANDOUT_LEAD_S: float = 0.12
## The photo flows into the reveal over the first part of the reveal's first beat: it travels to
## where the creature stands and shrinks into it. It overlaps the beat, so it adds no time.
const HANDOFF_S: float = 0.40
const HANDOFF_SCALE: float = 0.26
## What to say about a trait that is far from ordinary: [when it is high, when it is low].
const STANDOUT_WORDS: Dictionary = {
	"rigidity": ["Very stiff", "Very soft"],
	"elasticity": ["Very bouncy", "Almost no bounce"],
	"inertia_mass": ["Very heavy", "Very light"],
	"conductivity": ["Carries electricity well", "Barely carries electricity"],
	"thermal_responsiveness": ["Reacts strongly to heat", "Barely reacts to heat"],
	"optical_reflectivity": ["Very shiny", "Almost no shine"],
	"acoustic_resonance": ["Rings loudly when hit", "Barely rings when hit"],
}

## Plain names for what the server calls material families and physical axes.
const MATERIAL_WORDS: Dictionary = {
	"ceramic_mineral": "Ceramic",
	"metal_alloy": "Metal",
	"glass_crystalline": "Glass",
	"polymer_plastic": "Plastic",
	"elastomer_rubber": "Rubber",
	"organic_fibrous": "Natural fibre",
	"composite_hybrid": "Mixed",
}
const TRAIT_WORDS: Dictionary = {
	"rigidity": "Stiffness",
	"elasticity": "Bounce",
	"inertia_mass": "Weight",
	"conductivity": "Conducts electricity",
	"thermal_responsiveness": "Reacts to heat",
	"optical_reflectivity": "Shine",
	"acoustic_resonance": "Rings when hit",
}
## The same traits when they have to be worked out from a blueprint (a creature met before).
const AXIS_CODE_TO_TRAIT: Dictionary = {
	"RIG": "rigidity", "ELS": "elasticity", "DNS": "inertia_mass", "CND": "conductivity",
	"THM": "thermal_responsiveness", "OPT": "optical_reflectivity", "ACO": "acoustic_resonance",
}


class StageList extends Control:
	## The stages of a scan, one row each: finished rows carry a check, the row the server is on
	## carries the signal square and the seconds so far, a failed row carries the alert glyph.
	## A row may also carry: `indent` (1 for a chapter inside a stage), `ms` (how long a finished
	## row took, by the server's clock) and `since_ms` (when a running row started, same clock).
	## A row whose state is "pending" has not started: the server will report it later.
	const ROW_H: float = 28.0
	const INDENT_PX: float = 20.0
	var rows: Array[Dictionary] = []
	var elapsed_text: String = ""
	## The server's clock now, in ms since it received the photo. Under 0 when it is not known.
	var now_ms: int = -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_rows(next: Array[Dictionary]) -> void:
		rows = next
		custom_minimum_size = Vector2(0.0, ROW_H * float(maxi(1, rows.size())))
		queue_redraw()

	func set_elapsed_text(text: String) -> void:
		if text != elapsed_text:
			elapsed_text = text
			queue_redraw()

	func set_now_ms(ms: int) -> void:
		if ms != now_ms:
			now_ms = ms
			queue_redraw()

	func time_text(row: Dictionary) -> String:
		## The seconds shown at the right of a row: a running row counts up, a finished row says
		## how long it took. Empty when neither is known.
		var state: String = String(row.get("state", "done"))
		if state == "current":
			if row.has("since_ms") and int(row["since_ms"]) >= 0 and now_ms >= 0:
				return "%d s" % int(maxi(0, now_ms - int(row["since_ms"])) / 1000.0)
			return elapsed_text
		if state == "done" and int(row.get("ms", -1)) >= 500:
			# A step that took under half a second shows no time: "0 s" says nothing.
			return "%d s" % int(round(float(int(row["ms"])) / 1000.0))
		return ""

	func _draw() -> void:
		for i in range(rows.size()):
			var row: Dictionary = rows[i]
			var y: float = ROW_H * float(i)
			var state: String = String(row.get("state", "done"))
			var x0: float = INDENT_PX * float(int(row.get("indent", 0)))
			var mark := Rect2(x0, y + (ROW_H - 16.0) * 0.5, 16.0, 16.0)
			var ink: Color = DS.INK_2
			match state:
				"current":
					DS.draw_pip(self, mark.get_center(), 8.0, DS.SIGNAL)
					ink = DS.INK
				"failed":
					DS.draw_glyph(self, "alert", mark, DS.SEM_DANGER_TEXT)
					ink = DS.INK
				"pending":
					DS.draw_pip(self, mark.get_center(), 4.0, DS.INK_3)
					ink = DS.INK_3
				_:
					DS.draw_glyph(self, "check", mark, DS.INK_2)
			var secs: String = time_text(row)
			var num_w: float = 64.0 if not secs.is_empty() else 0.0
			DS.draw_text(self, Rect2(x0 + 28.0, y, size.x - x0 - 28.0 - num_w, ROW_H), String(row.get("label", "")), DS.Type.BODY, ink)
			if num_w > 0.0:
				DS.draw_text(self, Rect2(size.x - num_w, y, num_w, ROW_H), secs, DS.Type.NUM, DS.INK_2 if state == "current" else DS.INK_3, HORIZONTAL_ALIGNMENT_RIGHT)


class FactList extends Control:
	## What the server read off the photo, one row each. Rows appear one at a time: only the
	## first `shown` rows are drawn. A row is text, a strip of colour swatches, or a 0..1 bar.
	const ROW_H: float = 28.0
	var label_w: float = 152.0
	var rows: Array[Dictionary] = []
	var shown: int = 0
	## Seconds a row takes to land when it appears: a short flash and a slide. 0 (the default)
	## means rows simply appear, which the reveal's card needs so any moment of it can be held.
	var land_s: float = 0.0
	var land_row: int = -1
	var land_k: float = 1.0
	## How many chips of a swatch row are drawn. The rest are still on their way from the photo.
	var swatches_landed: int = 99
	## The row that stands out most, marked with a bar. -1 for none.
	var marked: int = -1
	var _land_tween: Tween = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_rows(next: Array[Dictionary]) -> void:
		rows = next
		shown = 0
		marked = -1
		land_row = -1
		land_k = 1.0
		custom_minimum_size = Vector2(0.0, ROW_H * float(maxi(1, rows.size())))
		queue_redraw()

	func set_marked(index: int) -> void:
		if index != marked:
			marked = index
			queue_redraw()

	func set_swatches_landed(n: int) -> void:
		if n != swatches_landed:
			swatches_landed = n
			queue_redraw()

	func get_swatch_center(row_index: int, chip: int) -> Vector2:
		## The middle of one chip of a swatch row, in this control's own pixels.
		return Vector2(label_w + 4.0 + float(chip) * 14.0, ROW_H * float(row_index) + ROW_H * 0.5)

	func _land(index: int) -> void:
		land_row = index
		if _land_tween != null and _land_tween.is_valid():
			_land_tween.kill()
		if not is_inside_tree() or not is_visible_in_tree():
			land_k = 1.0
			return
		land_k = 0.0
		_land_tween = create_tween()
		_land_tween.tween_method(_set_land_k, 0.0, 1.0, land_s)

	func _set_land_k(v: float) -> void:
		land_k = v
		queue_redraw()

	func update_rows(next: Array[Dictionary]) -> void:
		## New or changed rows, keeping the ones already shown on screen.
		rows = next
		shown = mini(shown, rows.size())
		custom_minimum_size = Vector2(0.0, ROW_H * float(maxi(1, rows.size())))
		queue_redraw()

	func set_shown(n: int) -> void:
		var k: int = clampi(n, 0, rows.size())
		if k != shown:
			var grew: bool = k > shown
			shown = k
			if grew and land_s > 0.0:
				_land(k - 1)
			queue_redraw()

	func _draw() -> void:
		for i in range(mini(shown, rows.size())):
			var row: Dictionary = rows[i]
			var y: float = ROW_H * float(i)
			var slide: float = 0.0
			if i == land_row and land_k < 1.0:
				# The row lands: one flash across it, and its value slides in from the right.
				draw_rect(Rect2(-8.0, y + 2.0, size.x + 16.0, ROW_H - 4.0), DS.alpha(DS.INK, 0.18 * (1.0 - land_k)), true)
				slide = roundf(12.0 * (1.0 - land_k) * (1.0 - land_k))
			if i == marked:
				draw_rect(Rect2(-10.0, y + 6.0, 2.0, ROW_H - 12.0), DS.INK, true)
			DS.draw_text(self, Rect2(0.0, y, label_w - float(DS.SPACE_SM), ROW_H), String(row.get("label", "")), DS.Type.LABEL, DS.INK if i == marked else DS.INK_2)
			var vx: float = label_w + slide
			var vw: float = size.x - label_w - slide
			match String(row.get("kind", "text")):
				"move":
					# A move: its name, then one 8 px square for each kind of energy it uses.
					var kinds: Array = row.get("colors", [])
					var pips_w: float = 14.0 * float(mini(2, kinds.size()))
					var name_w: float = vw - pips_w - float(DS.SPACE_SM)
					DS.draw_text(self, Rect2(vx, y, name_w, ROW_H), DS.fit_text(String(row.get("value", "")), DS.Type.BODY, name_w), DS.Type.BODY, DS.INK)
					for c in range(mini(2, kinds.size())):
						DS.draw_pip(self, Vector2(size.x - pips_w + 6.0 + float(c) * 14.0, y + ROW_H * 0.5), 8.0, kinds[c])
				"swatches":
					var cols: Array = row.get("colors", [])
					for c in range(mini(mini(4, cols.size()), swatches_landed)):
						DS.draw_pip(self, get_swatch_center(i, c), 8.0, cols[c])
				"bar":
					var num_w: float = 36.0
					DS.draw_bar(self, Rect2(vx, y + (ROW_H - 4.0) * 0.5, vw - num_w - float(DS.SPACE_SM), 4.0), float(row.get("ratio", 0.0)), DS.INK)
					DS.draw_text(self, Rect2(size.x - num_w, y, num_w, ROW_H), String(row.get("value", "")), DS.Type.NUM, DS.INK, HORIZONTAL_ALIGNMENT_RIGHT)
				_:
					DS.draw_text(self, Rect2(vx, y, vw, ROW_H), DS.fit_text(String(row.get("value", "")), DS.Type.BODY, vw), DS.Type.BODY, DS.INK)


var _phase: int = Phase.IDLE
var _wait_started_msec: int = 0
var _wait_rows: Array[Dictionary] = []
var _wait_panel: PanelContainer = null
var _wait_caption: Label = null
var _stage_list: StageList = null
var _wait_note: Label = null
var _btn_retry: DS.DSButton = null
var _btn_back: DS.DSButton = null
var _wait_timer: Timer = null
var _photo_region: Control = null
var _photo_overlay: ScanScreenCls.StageOverlay = null
var _btn_show: DS.DSButton = null
var _facts_plate: PanelContainer = null
var _fact_list: FactList = null
var _facts: Array[Dictionary] = []
var _facts_shown: int = 0
var _fact_timer: Timer = null
var _hold_timer: Timer = null
var _pass_tween: Tween = null
var _layout_tween: Tween = null
var _pending_bp: Dictionary = {}
var _pending_meta: Dictionary = {}
var _photo_fx: PhotoFxCls = null
var _photo_image: Image = null
var _standout: Dictionary = {}
var _standout_box: Control = null
var _standout_title: Label = null
var _standout_value: Label = null
var _standout_timer: Timer = null
var _standout_tween: Tween = null
var _handoff: bool = false
var _last_job: Dictionary = {}
var _job_seen_msec: int = 0
var _preview: Dictionary = {}
var _named_shown: String = ""
var _wait_lead: Label = null
var _species_box: Control = null
var _species_caption: Label = null
var _species_name_lbl: Label = null
var _species_tween: Tween = null
var _build_up: float = 0.0
var _build_tween: Tween = null
var _reveal_prebuilt: float = 0.0
var _photo_landing: bool = false
var _pending_tag: String = ""

var _blueprint: Dictionary = {}
var _discovery_meta: Dictionary = {}
var _progress: float = 0.0
var _auto_running: bool = false
var _completed_emitted: bool = false
var _reveal_t: float = 0.0
var _beat_start: PackedFloat32Array = PackedFloat32Array()
var _beat_len: PackedFloat32Array = BEAT_LEN_S
var _pace: int = Pace.GRAND
var _reveal_first: bool = false
var _next_beat: int = 0
var _stats_fired: int = 0
var _moves_fired: int = 0
var _voiced: bool = false
var _rarity_tier: String = "common"
var _rarity_color: Color = DS.INK_2
var _stat_rows: Array[Dictionary] = []
var _move_rows: Array[Dictionary] = []
var _card_k: float = -1.0
var _title_beat: int = -1
var _stamp_full_h: float = 168.0
var _shell_mat: ShaderMaterial = null
var _shell_meshes: Array[MeshInstance3D] = []
var _shell_saved: Array = []
var _shell_on: bool = false
var _stage_rim: DirectionalLight3D = null
var _stage_key: DirectionalLight3D = null
var _stage_env: Environment = null
var _stage_fx: RevealStageCls = null
var _cam_base: Vector3 = Vector3(0.0, 0.0, 2.75)
var _foot_y: float = 0.0
var _mid_y: float = 0.42
var _tall_m: float = 1.0
var _rarity_rank: int = 0
var _impact_fired: bool = false
var _call_fired: bool = false
var _driver_held: bool = false
var _stamp_flash: ColorRect = null
var _species_lbl: Label = null

var _sub_container: SubViewportContainer = null
var _sub_viewport: SubViewport = null
var _stage_root: Node3D = null
var _turntable_pivot: Node3D = null
var _stage_cam: Camera3D = null
var _driver: RigDriver = null
var _driver_species: String = ""
var _subject_m: float = 1.0
var _spin_yaw: float = 0.58

var _top_bar: PanelContainer = null
var _header: DS.DSScreenHeader = null
var _steps: DS.DSProgressSteps = null
var _info_plate: PanelContainer = null
var _rarity_chip: DS.DSStatChip = null
var _name_lbl: Label = null
var _origin_lbl: Label = null
var _discovery_box: VBoxContainer = null
var _discovery_lbl: Label = null
var _card: PanelContainer = null
var _stat_list: FactList = null
var _move_list: FactList = null
var _btn_skip: DS.DSButton = null
var _btn_reveal: DS.DSButton = null
var _btn_rescan: DS.DSButton = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_build_wait_ui()
	set_process(false)
	visibility_changed.connect(_sync_active_state)
	_sync_active_state()
	_sync_phase_ui()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _stage_cam != null:
		_card_k = -1.0
		if _phase == Phase.REVEAL:
			_apply_reveal()
		else:
			_update_stage_framing()


func _exit_tree() -> void:
	_free_driver()
	_free_stage_fx()


func _sync_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _sub_viewport != null and is_instance_valid(_sub_viewport):
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _driver != null and is_instance_valid(_driver):
		_driver.set_process(active)
	# The reveal's stage (wall, floor, column, squares) exists only while this screen is on.
	if not active:
		_free_stage_fx()
	elif _phase != Phase.IDLE:
		_ensure_stage_fx()
		if _phase == Phase.REVEAL:
			_apply_reveal()


# =============================================================================
# Public API: waiting for the server
# =============================================================================
func begin_scan(photo: Texture2D, photo_image: Image = null, from_camera: bool = false) -> void:
	## The photo has just been sent. Shows it and starts the list of server stages. `photo_image`
	## is the same picture as an image, when the caller has it, so colours can be found in it
	## without reading the texture back. `from_camera` says the player took it with the camera a
	## moment ago: it is then shown mirrored, as the camera showed it, and it is still flying in
	## from the camera stage, so its tag waits until it has landed (`photo_landed`).
	_photo_landing = from_camera
	_pending_tag = ""
	_handoff = false
	_photo_image = photo_image
	_last_job = {}
	_preview = {}
	_named_shown = ""
	_sync_species_box()
	_set_build_up(0.0, true)
	_phase = Phase.WAITING
	_auto_running = false
	set_process(false)
	_free_driver()
	_blueprint = {}
	if _stage_rim != null:
		_stage_rim.light_color = DS.SIGNAL
	_wait_started_msec = Time.get_ticks_msec()
	_wait_rows = [{"id": "sent", "label": "Photo sent", "state": "current"}]
	_clear_analysis()
	_start_scan_pass()
	if is_visible_in_tree():
		_ensure_stage_fx()
	if _stage_fx != null:
		# A stage left over from the last reveal forgets that creature's colours.
		var no_colors: Array[Color] = []
		_stage_fx.set_look(no_colors, DS.INK_2, 0, false)
		_stage_fx.set_idle(0.0)
	_apply_camera_fx()
	if _photo_overlay != null:
		_photo_overlay.picture_kind = 2
		_photo_overlay.picture_texture = photo
		_photo_overlay.picture_mirrored = from_camera
		_photo_overlay.tag_text = "" if from_camera else "YOUR PHOTO"
		_photo_overlay.caption_text = ""
		_photo_overlay.queue_redraw()
	if _header != null:
		_header.set_title("Making your creature", "Optical scan")
	if _steps != null:
		_steps.set_progress(1, 0.0)
	if _wait_note != null:
		_wait_note.text = "The server reports each step as it starts it."
	if _wait_timer != null:
		_wait_timer.start()
	_sync_wait_rows()
	_sync_phase_ui()


func photo_landed() -> void:
	## The photo from the camera stage has come to rest on this screen: its tag may appear.
	if not _photo_landing:
		return
	_photo_landing = false
	if _photo_overlay == null or (_phase != Phase.WAITING and _phase != Phase.FAILED):
		return
	_photo_overlay.tag_text = _pending_tag if not _pending_tag.is_empty() else "YOUR PHOTO"
	_photo_overlay.queue_redraw()


func is_photo_landing() -> bool:
	return _photo_landing


func apply_scan_progress(job: Dictionary) -> void:
	## One report from the server. Its stage log becomes the list, in the server's own words.
	if _phase != Phase.WAITING:
		return
	var rows: Array[Dictionary] = [{"id": "sent", "label": "Photo sent", "state": "done"}]
	var stages: Variant = job.get("stages", [])
	if typeof(stages) == TYPE_ARRAY:
		for st in (stages as Array):
			if typeof(st) != TYPE_DICTIONARY:
				continue
			var sid: String = String((st as Dictionary).get("id", ""))
			if sid.is_empty() or sid == "done":
				continue
			rows.append({"id": sid, "label": String((st as Dictionary).get("label", sid.capitalize())), "state": "done"})
	if String(job.get("status", "running")) == "running":
		rows[rows.size() - 1]["state"] = "current"
	_wait_rows = rows
	_last_job = job
	_job_seen_msec = Time.get_ticks_msec()
	_take_species_preview(job)
	_sync_long_wait()
	_sync_wait_rows()


func apply_scan_seen(seen: Dictionary) -> void:
	## The server's reading of the photo. It arrives in parts while the model is still writing
	## it (`partial`), then whole: each part adds rows beside the photo, and a row already there
	## keeps its place. The line keeps passing over the photo until the reading is whole.
	if _phase != Phase.WAITING:
		return
	var rows: Array[Dictionary] = facts_from_seen(seen)
	var partial: bool = bool(seen.get("partial", false))
	if _facts.is_empty():
		if not rows.is_empty():
			_set_facts(rows, partial)
		return
	_merge_facts(rows)
	if not partial:
		_stop_scan_pass()


func present_scan_result(bp: Dictionary, discovery_meta: Dictionary = {}) -> void:
	## The creature has arrived. The facts finish appearing first (a creature met before has no
	## fresh reading, so its facts come from the blueprint), then the reveal starts by itself.
	if _phase != Phase.WAITING:
		start_emergence(bp, true, discovery_meta)
		return
	_pending_bp = bp
	_pending_meta = discovery_meta.duplicate()
	if _wait_timer != null:
		_wait_timer.stop()
	for row in _wait_rows:
		row["state"] = "done"
	_set_build_up(1.0)
	_sync_wait_rows()
	if _header != null:
		_header.set_title("Your creature is ready", "Optical scan")
	if _wait_note != null:
		_wait_note.text = "This is what the server saw in your photo."
	_sync_phase_ui()
	_stop_scan_pass()
	if _facts.is_empty():
		_set_facts(facts_from_blueprint(bp))
	elif _facts_shown >= _facts.size() and _hold_timer != null:
		_hold_timer.start(ANALYSIS_HOLD_S)
	elif _fact_timer != null:
		_fact_timer.start(FACT_FLUSH_S)


func skip_analysis() -> void:
	## Goes straight to the reveal once the creature has arrived.
	if _phase == Phase.WAITING and not _pending_bp.is_empty():
		_begin_pending_reveal()


func has_pending_reveal() -> bool:
	return not _pending_bp.is_empty()


func get_facts() -> Array[Dictionary]:
	return _facts.duplicate(true)


func get_facts_shown() -> int:
	return _facts_shown


func get_standout() -> Dictionary:
	## The fact the reading ended on, or {} while it has not been shown.
	return _standout.duplicate()


func get_photo_fx() -> PhotoFxCls:
	return _photo_fx


func is_handing_off() -> bool:
	## True while the photo is still on its way into the reveal.
	return _phase == Phase.REVEAL and _handoff and _reveal_t < HANDOFF_S


static func standout_fact(rows: Array[Dictionary]) -> Dictionary:
	## The most surprising fact of a reading: the trait whose value is furthest from the middle.
	## {} when the reading has no trait yet. A value within 20 of either end is said in words,
	## anything nearer the middle is given as the plain number.
	var best: int = -1
	var best_d: float = -1.0
	for i in range(rows.size()):
		if String(rows[i].get("kind", "")) != "bar":
			continue
		var d: float = absf(float(rows[i].get("ratio", 0.5)) - 0.5)
		if d > best_d + 0.0001:
			best = i
			best_d = d
	if best < 0:
		return {}
	var row: Dictionary = rows[best]
	var ratio: float = float(row.get("ratio", 0.5))
	var number: String = "%d of 100" % int(round(ratio * 100.0))
	var words: Array = STANDOUT_WORDS.get(String(row.get("id", "")), [])
	var said: bool = words.size() == 2 and best_d >= 0.3
	return {
		"index": best,
		"id": String(row.get("id", "")),
		"label": String(row.get("label", "")),
		"ratio": ratio,
		"title": String(words[0] if ratio > 0.5 else words[1]) if said else "%s: %s" % [String(row.get("label", "")), number],
		"value": number if said else "",
	}


static func facts_from_seen(seen: Dictionary) -> Array[Dictionary]:
	## The server's reading of the photo as rows for the fact list, in the order they appear.
	var rows: Array[Dictionary] = []
	var label: String = String(seen.get("object_label", "")).strip_edges()
	if not label.is_empty():
		rows.append({"kind": "text", "label": "Object", "value": label.left(1).to_upper() + label.substr(1)})
	var cm: float = float(seen.get("longest_axis_cm", 0.0))
	if cm > 0.0:
		rows.append({"kind": "text", "label": "Size", "value": "About %d cm across" % int(round(cm))})
	var mats: PackedStringArray = PackedStringArray()
	var raw_mats: Variant = seen.get("materials", [])
	if typeof(raw_mats) == TYPE_ARRAY:
		for m in (raw_mats as Array):
			if typeof(m) == TYPE_DICTIONARY:
				var fam: String = String((m as Dictionary).get("family", ""))
				mats.append("%s %d%%" % [String(MATERIAL_WORDS.get(fam, fam.replace("_", " ").capitalize())), int(round(float((m as Dictionary).get("share", 0.0)) * 100.0))])
	if not mats.is_empty():
		rows.append({"kind": "text", "label": "Made of", "value": " · ".join(mats)})
	var cols: Array[Color] = []
	var raw_pal: Variant = seen.get("palette", [])
	if typeof(raw_pal) == TYPE_ARRAY:
		for c in (raw_pal as Array):
			if typeof(c) == TYPE_DICTIONARY and Color.html_is_valid(String((c as Dictionary).get("hex", ""))):
				cols.append(Color.html(String((c as Dictionary).get("hex", ""))))
	if not cols.is_empty():
		rows.append({"kind": "swatches", "label": "Colours", "colors": cols})
	var raw_traits: Variant = seen.get("traits", [])
	if typeof(raw_traits) == TYPE_ARRAY:
		for t in (raw_traits as Array):
			if typeof(t) != TYPE_DICTIONARY:
				continue
			var tid: String = String((t as Dictionary).get("id", ""))
			var v: float = clampf(float((t as Dictionary).get("value", 0.0)), 0.0, 1.0)
			rows.append({"kind": "bar", "id": tid, "label": String(TRAIT_WORDS.get(tid, tid.replace("_", " ").capitalize())), "ratio": v, "value": "%d" % int(round(v * 100.0))})
	return rows


static func facts_from_blueprint(bp: Dictionary) -> Array[Dictionary]:
	## The same rows worked out from a blueprint, for a reply that carries no fresh reading.
	var card: Dictionary = bp.get("origin_swatch_card", {}) as Dictionary
	var seen: Dictionary = {"object_label": String(card.get("generic_origin_label", ""))}
	var mats: Array = []
	var tags: Variant = card.get("material_tags", [])
	if typeof(tags) == TYPE_ARRAY:
		for tag in (tags as Array):
			mats.append(String(tag))
	var palette: Array = []
	var hexes: Variant = card.get("swatch_hex_colors", [])
	if typeof(hexes) == TYPE_ARRAY:
		for hx in (hexes as Array):
			palette.append({"hex": String(hx)})
	seen["palette"] = palette
	var traits: Array = []
	for axis in UIKit.compute_physical_axes(bp):
		traits.append({"id": String(AXIS_CODE_TO_TRAIT.get(String(axis.get("code", "")), "")), "value": float(axis.get("val", 0.0))})
	seen["traits"] = traits
	var rows: Array[Dictionary] = facts_from_seen(seen)
	if not mats.is_empty():
		var words: PackedStringArray = PackedStringArray()
		for m in mats:
			words.append(String(MATERIAL_WORDS.get(m, String(m).replace("_", " ").capitalize())))
		rows.insert(mini(1, rows.size()), {"kind": "text", "label": "Made of", "value": " · ".join(words)})
	return rows


func show_scan_failure(message: String) -> void:
	## The scan ended without a creature. Says why, keeps the photo, offers to send it again.
	_phase = Phase.FAILED
	_auto_running = false
	set_process(false)
	_stop_scan_pass()
	_pending_bp = {}
	if _fact_timer != null:
		_fact_timer.stop()
	if _hold_timer != null:
		_hold_timer.stop()
	if _standout_timer != null:
		_standout_timer.stop()
	if _wait_timer != null:
		_wait_timer.stop()
	if _wait_rows.is_empty():
		_wait_rows = [{"id": "sent", "label": "Photo sent", "state": "failed"}]
	else:
		_wait_rows[_wait_rows.size() - 1]["state"] = "failed"
	_set_build_up(0.0)
	_sync_long_wait()
	if _header != null:
		_header.set_title("The scan did not finish", "Optical scan")
	if _wait_note != null:
		_wait_note.text = message
	_sync_wait_rows()
	_sync_phase_ui()


func get_phase() -> int:
	return _phase


func get_wait_rows() -> Array[Dictionary]:
	return _wait_rows.duplicate(true)


func get_wait_display_rows() -> Array[Dictionary]:
	## What the stage list draws: the server's log for a known object, chapters for a new species.
	return _display_rows().duplicate(true)


func is_long_wait() -> bool:
	## True once the server has said it is designing a new species.
	for row in _wait_rows:
		if String(row.get("id", "")) == "designing_species":
			return true
	return false


func get_species_preview() -> Dictionary:
	## What the server has shared about the species before the creature is ready. {} for none.
	return _preview.duplicate()


func get_build_up() -> float:
	## How far the stage's build-up has come while the scan waits, 0..1.
	return _build_up


static func wait_display_rows(job: Dictionary, log_rows: Array[Dictionary]) -> Array[Dictionary]:
	## The rows the stage list shows for one report from the server. A known object keeps the
	## server's own log. Once the server says it is designing a new species, the steps that read
	## the photo fold into one row and the design is split into the chapters the server marks on
	## `timing`, with the steps still to come listed under them. Every time shown is the server's.
	var at: Dictionary = {}
	var stages: Variant = job.get("stages", [])
	if typeof(stages) == TYPE_ARRAY:
		for st in (stages as Array):
			if typeof(st) == TYPE_DICTIONARY:
				at[String((st as Dictionary).get("id", ""))] = int((st as Dictionary).get("at_ms", -1))
	if not at.has("designing_species"):
		return log_rows
	var running: bool = String(job.get("status", "running")) == "running"
	var timing: Dictionary = job.get("timing", {}) if typeof(job.get("timing", {})) == TYPE_DICTIONARY else {}
	var t_design: int = int(at["designing_species"])
	var t_body: int = int(at.get("building_body", -1))
	var t_save: int = int(at.get("saving", -1))
	var rows: Array[Dictionary] = [{"id": "sent", "label": "Photo sent", "state": "done"}]
	rows.append({"id": "photo_read", "label": "Photo read and understood", "state": "done", "ms": int(at.get("seen", at.get("matching", -1)))})
	var t_match: int = int(at.get("matching", -1))
	rows.append({"id": "matching", "label": "No species like it yet", "state": "done", "ms": t_design - t_match if t_match >= 0 and t_design >= 0 else -1})
	var design_over: bool = at.has("building_body") or at.has("saving") or not running
	var t_design_end: int = int(timing.get("design_done", t_body if t_body >= 0 else t_save))
	rows.append({
		"id": "designing_species", "label": "Designing a new species",
		"state": "done" if design_over else "current",
		"ms": t_design_end - t_design if design_over and t_design_end >= 0 and t_design >= 0 else -1,
		"since_ms": t_design,
	})
	if job.has("timing"):
		var prev: int = int(timing.get("design_sent", t_design))
		var open: bool = not design_over
		for ch in DESIGN_CHAPTERS:
			var mark: String = String(ch[0])
			var row: Dictionary = {"id": mark, "label": String(ch[1]), "indent": 1}
			var ended: int = int(timing.get(mark, timing.get("species_named", -1) if mark == "design_name" else -1))
			if ended >= 0:
				row["state"] = "done"
				row["ms"] = maxi(0, ended - prev) if prev >= 0 else -1
				prev = ended
			elif design_over:
				row["state"] = "done"
			elif open:
				row["state"] = "current"
				row["since_ms"] = prev
				open = false
			else:
				row["state"] = "pending"
			rows.append(row)
	var body_done: bool = at.has("saving") or (not running and at.has("building_body"))
	rows.append({
		"id": "building_body", "label": "Building its body",
		"state": "done" if body_done or not running else ("current" if at.has("building_body") else "pending"),
		"ms": t_save - t_body if t_save >= 0 and t_body >= 0 else -1,
		"since_ms": t_body,
	})
	rows.append({
		"id": "saving", "label": "Saving your creature",
		"state": "done" if not running else ("current" if at.has("saving") else "pending"),
		"since_ms": t_save,
	})
	return rows


static func build_up_for(job: Dictionary, preview: Dictionary) -> float:
	## How awake the stage is while the scan waits, 0..1, from what the server has really
	## reported: a known species coming wakes it fully; a new species wakes it a step for each
	## chapter of its design that is finished, and fully once its body is being built.
	if not preview.is_empty() and not bool(preview.get("first_discovery", false)):
		return 1.0
	var ids: Array = []
	var stages: Variant = job.get("stages", [])
	if typeof(stages) == TYPE_ARRAY:
		for st in (stages as Array):
			if typeof(st) == TYPE_DICTIONARY:
				ids.append(String((st as Dictionary).get("id", "")))
	if not ids.has("designing_species"):
		return 0.0
	if ids.has("building_body") or ids.has("saving"):
		return 1.0
	var timing: Dictionary = job.get("timing", {}) if typeof(job.get("timing", {})) == TYPE_DICTIONARY else {}
	var done: int = 0
	for ch in DESIGN_CHAPTERS:
		if timing.has(String(ch[0])) or (String(ch[0]) == "design_name" and timing.has("species_named")):
			done += 1
	if done == 0 and not String(preview.get("display_name", "")).is_empty():
		done = 2
	return 0.2 * float(done)


func get_wait_note() -> String:
	return _wait_note.text if _wait_note != null else ""


func get_wait_elapsed_s() -> float:
	return float(Time.get_ticks_msec() - _wait_started_msec) / 1000.0 if _phase == Phase.WAITING else 0.0


static func wait_note_for_stage(stage_id: String) -> String:
	## What the player can expect at this stage. Only said for stages the server reported.
	match stage_id:
		"looking":
			return "The server is studying your photo. This takes a few seconds."
		"seen", "matching":
			return "It knows what the object is and is looking for its species."
		"designing_species":
			return "Nobody has scanned anything like this, so the server is designing a new species. Every step and time above is the server's own report."
		"building_body":
			return "The species is designed. Its body is being built."
		"saving":
			return "Almost there."
		"recognised":
			return "You have scanned this object before. Your creature is coming back."
		_:
			return "The server reports each step as it starts it."


# =============================================================================
# Public API: the reveal
# =============================================================================
func start_emergence(bp: Dictionary, auto_advance: bool = true, discovery_meta: Dictionary = {}) -> void:
	## Plays the reveal from its first beat. With `auto_advance` off it holds on the first frame.
	_enter_reveal(bp, discovery_meta)
	_reveal_t = 0.0
	_auto_running = auto_advance
	set_process(auto_advance)
	_apply_reveal()
	if auto_advance:
		_fire_due_beats()


func set_preview_state(bp: Dictionary, progress: float, _shader_time: float = 1.65, discovery_meta: Dictionary = {}) -> void:
	## Holds the reveal still at a fraction of its length, silently (captures and layout checks).
	_enter_reveal(bp, discovery_meta)
	_auto_running = false
	set_process(false)
	_reveal_t = clampf(progress, 0.0, 1.0) * get_reveal_duration()
	_next_beat = Beat.DONE + 1
	_stats_fired = _stat_rows.size()
	_moves_fired = _move_rows.size()
	_impact_fired = true
	_call_fired = true
	_apply_reveal()


func skip_reveal() -> void:
	## Jumps to the end of the reveal: everything shown, the way into the world open.
	if _phase != Phase.REVEAL or _reveal_t >= get_reveal_duration():
		return
	_reveal_t = get_reveal_duration()
	_auto_running = false
	set_process(false)
	_next_beat = Beat.DONE + 1
	_stats_fired = _stat_rows.size()
	_moves_fired = _move_rows.size()
	_impact_fired = true
	_call_fired = true
	_apply_reveal()
	reveal_beat.emit("done", {"tier": _rarity_tier, "first_discovery": _reveal_first, "skipped": true, "voiced": _voiced})


func enter_world() -> void:
	## The player takes the creature into the world. Only once, and only when the reveal is over.
	if _phase != Phase.REVEAL or _completed_emitted or not is_meet_enabled():
		return
	_completed_emitted = true
	reveal_specimen_pressed.emit(_blueprint)


func get_blueprint() -> Dictionary:
	return _blueprint


func get_reveal_duration() -> float:
	return _beat_start[Beat.DONE] if _beat_start.size() > Beat.DONE else 0.0


func get_reveal_time() -> float:
	return _reveal_t


func get_beat_start(beat: int) -> float:
	return _beat_start[beat] if beat >= 0 and beat < _beat_start.size() else 0.0


func get_reveal_beat() -> int:
	## The beat the reveal is in. A creature that is not a new species never enters DISCOVERY.
	var beat: int = Beat.SILHOUETTE
	for i in range(_beat_start.size()):
		if i == Beat.DISCOVERY and not _reveal_first:
			continue
		if _reveal_t >= _beat_start[i] - 0.0001:
			beat = i
	return beat


func is_first_discovery_reveal() -> bool:
	return _reveal_first


func is_shell_on() -> bool:
	return _shell_on


func get_stats_shown() -> int:
	return _stat_list.shown if _stat_list != null else 0


func get_moves_shown() -> int:
	return _move_list.shown if _move_list != null else 0


func get_shader_material() -> ShaderMaterial:
	## The shell the creature wears until the line has passed up it.
	return _shell_mat


func get_progress() -> float:
	return _progress


func is_meet_enabled() -> bool:
	return _btn_reveal != null and not _btn_reveal.disabled


func is_plate_beside() -> bool:
	## On a wide, short screen the name plate sits beside the creature instead of under it, so
	## the creature is framed in the full height. It is decided for the tightest moment of the
	## reveal (the card on screen), so it never changes while a reveal plays.
	if size.y < 10.0 or size.x / size.y < WIDE_ASPECT:
		return false
	var full_h: float = size.y - ScanScreenCls.FLOW_TOP - float(DS.SPACE_XL) * 3.0
	var free_w: float = size.x - (ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN) - ScanScreenCls.FLOW_MARGIN - INFO_W - float(DS.SPACE_XL) * 2.0
	return full_h >= 300.0 and free_w >= full_h


func get_subject_rect() -> Rect2:
	## The square the creature is framed in: under the header, above the name plate (or beside it
	## on a wide screen), and to the left of the card once the card is on screen.
	var k: float = clampf(_card_k, 0.0, 1.0)
	var region_w: float = size.x - k * (ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	var top: float = ScanScreenCls.FLOW_TOP
	if is_plate_beside():
		var full_h: float = size.y - top - float(DS.SPACE_XL) * 3.0
		var left: float = ScanScreenCls.FLOW_MARGIN + INFO_W + float(DS.SPACE_XL)
		var right: float = region_w - float(DS.SPACE_XL)
		var wide_side: float = minf(full_h, right - left)
		var cx: float = clampf(region_w * 0.5, left + wide_side * 0.5, right - wide_side * 0.5)
		return Rect2(roundf(cx - wide_side * 0.5), roundf(top + float(DS.SPACE_XL) + (full_h - wide_side) * 0.5), wide_side, wide_side)
	var bottom: float = size.y - float(DS.SPACE_XL) - _stamp_full_h
	var avail_h: float = maxf(0.0, bottom - top - float(DS.SPACE_XL) * 2.0)
	var side: float = minf(avail_h, region_w - float(DS.SPACE_XXXL) * 2.0)
	var cy: float = top + float(DS.SPACE_XL) + avail_h * 0.5
	return Rect2(roundf(region_w * 0.5 - side * 0.5), roundf(cy - side * 0.5), side, side)


static func stat_rows_for(bp: Dictionary) -> Array[Dictionary]:
	## The five stats, in the order they are dealt.
	var rows: Array[Dictionary] = []
	var budget: Dictionary = bp.get("combat_budget", {}) as Dictionary
	var stats: Dictionary = budget.get("stats", {}) as Dictionary
	for spec in STAT_ROWS:
		if not stats.has(String(spec["key"])):
			continue
		var v: float = float(stats[String(spec["key"])])
		rows.append({"kind": "bar", "id": String(spec["key"]), "label": String(spec["label"]), "ratio": clampf(v / STAT_FULL, 0.0, 1.0), "value": "%d" % int(round(v))})
	return rows


static func move_rows_for(bp: Dictionary) -> Array[Dictionary]:
	## The creature's moves (four of them), in the order they are dealt.
	var rows: Array[Dictionary] = []
	var raw: Variant = bp.get("abilities", [])
	if typeof(raw) != TYPE_ARRAY:
		return rows
	for ab in (raw as Array):
		if typeof(ab) != TYPE_DICTIONARY or rows.size() >= 4:
			continue
		var d: Dictionary = ab
		var slot: String = String(d.get("slot", ""))
		var cols: Array[Color] = []
		var tags: Variant = d.get("channel_tags", [])
		if typeof(tags) == TYPE_ARRAY:
			for tag in (tags as Array):
				cols.append(UIKit.get_channel_color(String(tag)))
		rows.append({"kind": "move", "id": slot, "label": String(MOVE_SLOT_WORDS.get(slot, slot.replace("_", " ").capitalize())), "value": ScanScreenCls.clean_copy(String(d.get("display_name", "Move"))), "colors": cols})
	return rows


# =============================================================================
# Internals: the reveal
# =============================================================================
func _enter_reveal(bp: Dictionary, discovery_meta: Dictionary) -> void:
	# Coming from the photo, the photo flows into the reveal instead of being cut away. Holding
	# the same reveal at another moment (a preview) keeps that, anything else drops it.
	var from_photo: bool = _phase == Phase.WAITING and _photo_overlay != null and _photo_overlay.picture_texture != null and is_inside_tree() and is_visible_in_tree()
	var same_reveal: bool = _phase == Phase.REVEAL and _handoff and bp == _blueprint
	if _phase == Phase.WAITING:
		_reveal_prebuilt = _build_up
	elif not same_reveal:
		_reveal_prebuilt = 0.0
	if _build_tween != null and _build_tween.is_valid():
		_build_tween.kill()
	_handoff = from_photo or same_reveal
	_phase = Phase.REVEAL
	_clear_analysis(_handoff)
	if from_photo:
		# The clock starts now: a moment left over from an earlier reveal must not end the hand-off.
		_reveal_t = 0.0
		_photo_overlay.tag_text = ""
		_photo_overlay.queue_redraw()
	if _wait_timer != null:
		_wait_timer.stop()
	_blueprint = bp
	_discovery_meta = discovery_meta.duplicate()
	_completed_emitted = false
	_next_beat = 0
	_stats_fired = 0
	_moves_fired = 0
	_voiced = false
	_impact_fired = false
	_call_fired = false
	_card_k = -1.0
	_title_beat = -1
	_reveal_first = bool(_discovery_meta.get("is_first_discovery", false))
	_apply_blueprint_visuals(bp)
	_pace = pace_for(_rarity_tier, _reveal_first)
	_beat_len = beat_lengths_for(_pace)
	_beat_start.resize(Beat.DONE + 1)
	var at: float = 0.0
	for i in range(Beat.DONE):
		_beat_start[i] = at
		if i != Beat.DISCOVERY or _reveal_first:
			at += _beat_len[i]
	_beat_start[Beat.DONE] = at
	_ensure_stage_fx()
	_sync_stage_look()
	_sync_phase_ui()


static func pace_for(tier: String, first_discovery: bool) -> int:
	## A new species and the two rarest tiers get the long entrance. Common creatures are quick.
	if first_discovery or tier in ["epic", "mythic"]:
		return Pace.GRAND
	return Pace.STANDARD if tier == "rare" else Pace.FAST


static func beat_lengths_for(pace: int) -> PackedFloat32Array:
	match pace:
		Pace.FAST:
			return BEAT_LEN_FAST_S
		Pace.STANDARD:
			return BEAT_LEN_STANDARD_S
	return BEAT_LEN_S


func get_pace() -> int:
	return _pace


func get_creature_visible_at() -> float:
	## Seconds into the reveal at which the creature stands solid and in colour.
	return get_beat_start(Beat.VOICE)


func get_impact_time() -> float:
	## Seconds into the reveal at which the creature lands: the flash, the wave, the pop, the kick.
	return get_beat_start(Beat.VOICE)


func get_hitstop_s() -> float:
	## How long the picture holds at the impact. The reveal is no longer for it.
	return RevealStageCls.hitstop_s(_rarity_rank)


func get_stage_fx() -> RevealStageCls:
	## The reveal's stage, or null while this screen is off.
	return _stage_fx


func get_name_stamp_scale() -> float:
	return _name_lbl.scale.x if _name_lbl != null else 1.0


static func origin_phrase(bp: Dictionary) -> String:
	## The object the creature came from, as the server named it, with an article: "a glazed
	## ceramic coffee mug". A trailing "with ..." detail is left off and long names keep their
	## last words, where the noun is.
	var card: Variant = bp.get("origin_swatch_card", null)
	var label: String = ""
	if typeof(card) == TYPE_DICTIONARY:
		label = ScanScreenCls.clean_copy(str((card as Dictionary).get("generic_origin_label", ""))).strip_edges().to_lower()
	var cut: int = label.find(" with ")
	if cut > 0:
		label = label.left(cut)
	var words: PackedStringArray = label.split(" ", false)
	if words.is_empty():
		return ScanScreenCls.clean_copy(UIKit.short_origin_descriptor(bp))
	if words.size() > 5:
		words = words.slice(words.size() - 5)
	if words[0] in ["a", "an", "the"]:
		return " ".join(words)
	return "%s %s" % ["an" if words[0].left(1) in ["a", "e", "i", "o", "u"] else "a", " ".join(words)]


func _apply_blueprint_visuals(bp: Dictionary) -> void:
	var display_name: String = ScanScreenCls.clean_copy(String(bp.get("display_name", "Scanmon")))
	_rarity_tier = ProgressionStoreCls.get_blueprint_rarity_tier(bp)
	var rarity: Dictionary = ProgressionStoreCls.get_rarity_meta(_rarity_tier)
	_rarity_color = Color.html(String(rarity.get("color", ""))) if Color.html_is_valid(String(rarity.get("color", ""))) else DS.INK_2
	_rarity_rank = int(rarity.get("rank_order", 0))
	if _rarity_chip != null:
		_rarity_chip.configure("Rarity", String(rarity.get("label", _rarity_tier)).to_upper(), _rarity_color)
	if _name_lbl != null:
		_name_lbl.text = display_name
	if _origin_lbl != null:
		var ident: Dictionary = bp.get("personal_identity", {}) as Dictionary
		var mood: String = String(ident.get("temperament", "")).strip_edges()
		var origin: String = origin_phrase(bp)
		_origin_lbl.text = ("%s creature, from %s" % [mood.capitalize(), origin]) if not mood.is_empty() else ("From %s" % origin)
	if _discovery_lbl != null:
		var pioneer: String = String(_discovery_meta.get("first_discoverer_name", "")).strip_edges()
		_discovery_lbl.text = ("First found by %s" % pioneer) if not pioneer.is_empty() else "Nobody has found one before"
	_stat_rows = stat_rows_for(bp)
	_move_rows = move_rows_for(bp)
	if _stat_list != null:
		_stat_list.set_rows(_stat_rows)
	if _move_list != null:
		_move_list.set_rows(_move_rows)

	# The name plate keeps the room it needs at its fullest, so the creature never moves under it.
	if _info_plate != null and _discovery_box != null:
		_rarity_chip.visible = true
		_name_lbl.visible = true
		_origin_lbl.visible = true
		_discovery_box.visible = _reveal_first
		_stamp_full_h = maxf(96.0, _info_plate.get_combined_minimum_size().y)

	var species: String = String(bp.get("species_id", display_name))
	if _driver == null or species != _driver_species:
		_mount_creature(bp, species)


func _mount_creature(bp: Dictionary, species: String) -> void:
	_free_driver()
	if _stage_root == null or bp.is_empty():
		return
	var drv := Assembler.assemble_creature(bp)
	if drv == null:
		return
	drv.studio_alive_mode = true
	_driver = drv
	_driver_species = species
	_stage_root.add_child(_driver)
	_driver.position = Vector3.ZERO
	_driver._process(0.02)
	var h_m: float = float(drv.get_capsule_spec().get("height_m", 0.9))
	_subject_m = ScanScreenCls.subject_extent_m(drv)
	var mid_y: float = clampf(h_m * 0.52, 0.30, 0.70)
	var foot_y: float = 0.0
	var tall_m: float = clampf(h_m * 1.12, 0.65, 2.4)
	_collect_shell_meshes(_driver)
	# Frame and reveal the creature by what is really there: some float well above their feet.
	var box: AABB = _measure_creature()
	if box.size.y > 0.05:
		mid_y = box.get_center().y
		foot_y = box.position.y
		tall_m = clampf(box.size.y, 0.25, 3.0)
		_subject_m = clampf(maxf(box.size.y, maxf(box.size.x, box.size.z)) * 1.14, 0.5, 3.4)
	_foot_y = foot_y
	_mid_y = mid_y
	_tall_m = tall_m
	if _turntable_pivot != null:
		_turntable_pivot.position = Vector3(0.0, mid_y, 0.0)
	if _shell_mat != null:
		_shell_mat.set_shader_parameter("u_origin_y", foot_y)
		_shell_mat.set_shader_parameter("u_height_m", tall_m)
	_update_stage_framing()
	_sync_active_state()


func _ensure_stage_fx() -> void:
	## Builds the reveal's stage if it is not there. It is built while the scan still waits, so
	## its shaders are ready before the first beat needs them.
	if _stage_fx != null or _stage_root == null:
		return
	_stage_fx = RevealStageCls.new()
	_stage_fx.name = "RevealStageFX"
	_stage_root.add_child(_stage_fx)
	_stage_fx.setup(_stage_cam, _stage_key, _stage_env)
	_sync_stage_look()
	_apply_camera_fx()


func _free_stage_fx() -> void:
	if _stage_fx == null:
		return
	if is_instance_valid(_stage_fx):
		_stage_fx.teardown()
		if _stage_fx.get_parent() != null:
			_stage_fx.get_parent().remove_child(_stage_fx)
		_stage_fx.free()
	_stage_fx = null
	if _stage_cam != null and is_instance_valid(_stage_cam):
		_stage_cam.rotation.z = 0.0


func _sync_stage_look() -> void:
	## Hands the stage the creature: where it stands, its own colours, its rarity, its beats.
	if _stage_fx == null:
		return
	var palette: Array[Color] = []
	if not _blueprint.is_empty():
		for hx in UIKit.extract_four_swatches(_blueprint):
			if Color.html_is_valid(String(hx)):
				palette.append(Color.html(String(hx)))
	_stage_fx.set_subject(_foot_y, _tall_m, _subject_m)
	_stage_fx.set_look(palette, _rarity_color, _rarity_rank, _reveal_first)
	_stage_fx.set_beats(_beat_start)
	_stage_fx.set_prebuilt(_reveal_prebuilt if _phase == Phase.REVEAL else 0.0)


func _free_driver() -> void:
	_shell_meshes.clear()
	_shell_saved.clear()
	_shell_on = false
	_driver_held = false
	if _driver != null and is_instance_valid(_driver):
		if _driver.get_parent() != null:
			_driver.get_parent().remove_child(_driver)
		_driver.free()
	_driver = null
	_driver_species = ""


func _collect_shell_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		_shell_meshes.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_shell_meshes(child)


func _measure_creature() -> AABB:
	## The box around every visible part of the creature, in the stage's space.
	var box := AABB()
	var any: bool = false
	if _driver == null or not _driver.is_inside_tree():
		return box
	for mi in _shell_meshes:
		if not is_instance_valid(mi) or mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var part: AABB = mi.global_transform * mi.get_aabb()
		box = part if not any else box.merge(part)
		any = true
	return box


func _set_shell(on: bool) -> void:
	## Lays the shell over every part of the creature, or takes it off and puts back what was there.
	if on == _shell_on or _shell_mat == null:
		return
	_shell_on = on
	if on:
		_shell_saved.clear()
		for mi in _shell_meshes:
			_shell_saved.append(mi.material_overlay if is_instance_valid(mi) else null)
			if is_instance_valid(mi):
				mi.material_overlay = _shell_mat
	else:
		for i in range(_shell_meshes.size()):
			if is_instance_valid(_shell_meshes[i]):
				_shell_meshes[i].material_overlay = _shell_saved[i] if i < _shell_saved.size() else null
		_shell_saved.clear()


func _process(delta: float) -> void:
	if not visible or not _auto_running or _phase != Phase.REVEAL:
		return
	_reveal_t = minf(get_reveal_duration(), _reveal_t + delta)
	_apply_reveal()
	_fire_due_beats()
	_hold_driver(_reveal_t >= get_impact_time() and _reveal_t < get_impact_time() + get_hitstop_s())
	if _reveal_t >= get_reveal_duration():
		_auto_running = false
		set_process(false)


func _fire_due_beats() -> void:
	while _next_beat <= Beat.DONE and _reveal_t >= _beat_start[_next_beat] - 0.0001:
		var beat: int = _next_beat
		_next_beat += 1
		if beat == Beat.DISCOVERY and not _reveal_first:
			continue
		if beat == Beat.DONE:
			_fire_due_cues()
			_fire_due_deals()
		if beat == Beat.DISCOVERY and _driver != null and is_instance_valid(_driver):
			_driver.trigger_studio_showcase("special", _rarity_color)
		reveal_beat.emit(BEAT_IDS[beat], {"tier": _rarity_tier, "first_discovery": _reveal_first, "skipped": false, "voiced": _voiced})
	_fire_due_cues()
	_fire_due_deals()


func _fire_due_cues() -> void:
	## The impact, then the creature's call once the hit-stop has let go.
	var t_impact: float = get_impact_time()
	if not _impact_fired and _reveal_t >= t_impact - 0.0001:
		_impact_fired = true
		reveal_cue.emit("impact", {"tier": _rarity_tier, "rank": _rarity_rank, "first_discovery": _reveal_first})
	if not _call_fired and _reveal_t >= t_impact + get_hitstop_s() + CALL_LEAD_S - 0.0001:
		_call_fired = true
		_voiced = true
		_hold_driver(false)
		if _driver != null and is_instance_valid(_driver):
			_driver.trigger_studio_showcase("pet", _rarity_color)
		reveal_cue.emit("call", {"tier": _rarity_tier, "rank": _rarity_rank, "first_discovery": _reveal_first})


func _hold_driver(hold: bool) -> void:
	## The hit-stop: the creature itself stands still for the length of the hold.
	if hold == _driver_held:
		return
	_driver_held = hold
	if _driver != null and is_instance_valid(_driver):
		_driver.set_process(not hold and is_visible_in_tree())


func _fire_due_deals() -> void:
	var stats: int = _dealt(Beat.STATS, STAT_LEAD_S, STAT_INTERVAL_S, _stat_rows.size())
	while _stats_fired < stats:
		reveal_beat.emit("stat", {"index": _stats_fired})
		_stats_fired += 1
	var moves: int = _dealt(Beat.MOVES, MOVE_LEAD_S, MOVE_INTERVAL_S, _move_rows.size())
	while _moves_fired < moves:
		reveal_beat.emit("move", {"index": _moves_fired})
		_moves_fired += 1


func _dealt(beat: int, lead_s: float, interval_s: float, total: int) -> int:
	## How many rows of a list are on the card at the current time. The dealing keeps step with
	## the beat: a shorter beat deals faster.
	var k: float = _beat_len[beat] / BEAT_LEN_S[beat] if _beat_len.size() > beat else 1.0
	var since: float = _reveal_t - _beat_start[beat] - lead_s * k
	if since < 0.0:
		return 0
	return clampi(int(floor(since / (interval_s * k))) + 1, 0, total)


func get_deal_time(beat: int, index: int) -> float:
	## Seconds after the stats or moves beat starts at which its row `index` is dealt.
	var k: float = _beat_len[beat] / BEAT_LEN_S[beat] if _beat_len.size() > beat else 1.0
	if beat == Beat.MOVES:
		return (MOVE_LEAD_S + MOVE_INTERVAL_S * float(index)) * k
	return (STAT_LEAD_S + STAT_INTERVAL_S * float(index)) * k


func _apply_reveal() -> void:
	## Everything on screen during the reveal follows from the time cursor, so any moment of it
	## can be shown, held or skipped to.
	if _beat_start.size() <= Beat.DONE:
		return
	var t: float = _reveal_t
	var total: float = maxf(0.001, get_reveal_duration())
	_progress = clampf(t / total, 0.0, 1.0)
	var beat: int = get_reveal_beat()
	var t_rarity: float = _beat_start[Beat.RARITY]
	var t_entrance: float = _beat_start[Beat.ENTRANCE]
	var t_name: float = _beat_start[Beat.NAME]
	var t_discovery: float = _beat_start[Beat.DISCOVERY]
	var t_stats: float = _beat_start[Beat.STATS]
	var rarity_k: float = smoothstep(t_rarity, t_rarity + 0.25, t)
	var done: bool = t >= total - 0.0001
	# The picture's own clock: it holds at the impact (the hit-stop) and then catches up.
	var tv: float = RevealStageCls.visual_time(t, _beat_start[Beat.VOICE], get_hitstop_s())

	_apply_handoff()

	# The stage: the wall of light, the floor and its rarity marks, the column, the squares.
	if _stage_fx != null:
		_stage_fx.set_time(t)
		if _driver != null and is_instance_valid(_driver):
			_driver.scale = Vector3.ONE * _stage_fx.get_pop_scale()

	# The creature: a dark shape, then its rarity on its edge, then the line that leaves it solid.
	_set_shell(t < t_stats)
	if _shell_mat != null:
		var sweep: float = -1.0
		if _reveal_first and t >= t_discovery and t < t_discovery + SWEEP_S * 2.0:
			sweep = pingpong((t - t_discovery) / SWEEP_S, 1.0)
		_shell_mat.set_shader_parameter("u_rim_color", DS.INK_2.lerp(_rarity_color, rarity_k))
		_shell_mat.set_shader_parameter("u_rim_gain", smoothstep(0.0, 0.6, t) * lerpf(0.85, 1.25, rarity_k))
		_shell_mat.set_shader_parameter("u_reveal", smoothstep(0.0, 1.0, (t - t_entrance) / _beat_len[Beat.ENTRANCE]))
		_shell_mat.set_shader_parameter("u_sweep", sweep)
	if _stage_rim != null:
		_stage_rim.light_color = DS.SIGNAL.lerp(_rarity_color, rarity_k)
	if _turntable_pivot != null:
		# A slow turn while it is a shape, one full turn as it becomes solid, then it faces the player.
		var spin_s: float = SPIN_S * _beat_len[Beat.ENTRANCE] / BEAT_LEN_S[Beat.ENTRANCE]
		var left: float = TAU + (t_entrance - tv) * 0.42 if tv < t_entrance else TAU * (1.0 - smoothstep(0.0, 1.0, (tv - t_entrance) / spin_s))
		_spin_yaw = REST_YAW - left
		var pitch: float = ScanScreenCls.STAGE_PITCH + (_stage_fx.get_camera_pitch() if _stage_fx != null else 0.0)
		_turntable_pivot.rotation = Vector3(pitch, _spin_yaw, 0.0)
	_apply_camera_fx()

	# The plate under the creature: rarity, then the name, then a new species.
	if _info_plate != null:
		_info_plate.visible = t >= t_rarity
		_rarity_chip.visible = t >= t_rarity
		_name_lbl.visible = t >= t_name
		_origin_lbl.visible = t >= t_name
		_discovery_box.visible = _reveal_first and t >= t_discovery
		_apply_stamps()
	if _header != null and beat != _title_beat:
		_title_beat = beat
		_header.set_title(_reveal_title(beat), "Optical scan")
	if _steps != null:
		_steps.set_progress(1, _progress)

	# The card: stats, then moves, one at a time.
	var card_k: float = smoothstep(t_stats, t_stats + CARD_IN_S, t)
	if _card != null:
		_card.visible = card_k > 0.0
		_card.modulate.a = card_k
	if _stat_list != null:
		_stat_list.set_shown(_dealt(Beat.STATS, STAT_LEAD_S, STAT_INTERVAL_S, _stat_rows.size()))
	if _move_list != null:
		_move_list.set_shown(_dealt(Beat.MOVES, MOVE_LEAD_S, MOVE_INTERVAL_S, _move_rows.size()))
	if _btn_reveal != null:
		_btn_reveal.set_disabled(not done)
	if _btn_skip != null:
		_btn_skip.visible = not done
	if not is_equal_approx(card_k, _card_k):
		_card_k = card_k
		_layout_reveal()


func _apply_stamps() -> void:
	## The name, and for a new species its title, land like stamps: large at first, slammed to
	## size in a few frames, and the plate flashes once as they hit. Called again whenever the
	## plate lays itself out, because a layout puts every label back to its plain size.
	if _name_lbl == null or _beat_start.size() <= Beat.DONE:
		return
	var t: float = _reveal_t
	var t_name: float = _beat_start[Beat.NAME]
	var t_disc: float = _beat_start[Beat.DISCOVERY]
	var name_k: float = clampf((t - t_name) / NAME_STAMP_S, 0.0, 1.0)
	_name_lbl.pivot_offset = Vector2(0.0, _name_lbl.size.y * 0.5)
	_name_lbl.scale = Vector2.ONE * (1.0 + 0.5 * (1.0 - name_k * name_k))
	_name_lbl.modulate.a = smoothstep(0.0, 0.5, name_k)
	_origin_lbl.modulate.a = smoothstep(t_name + NAME_STAMP_S, t_name + NAME_STAMP_S + DS.T_BASE, t)
	var flash: float = exp(-(t - t_name - NAME_STAMP_S) / STAMP_FLASH_S) if t >= t_name + NAME_STAMP_S else 0.0
	if _reveal_first and _species_lbl != null:
		var disc_k: float = clampf((t - t_disc) / NAME_STAMP_S, 0.0, 1.0)
		_species_lbl.pivot_offset = Vector2(0.0, _species_lbl.size.y * 0.5)
		_species_lbl.scale = Vector2.ONE * (1.0 + 0.5 * (1.0 - disc_k * disc_k))
		_species_lbl.modulate.a = smoothstep(0.0, 0.5, disc_k)
		_discovery_lbl.modulate.a = smoothstep(t_disc + NAME_STAMP_S + 0.12, t_disc + NAME_STAMP_S + 0.12 + DS.T_SLOW, t)
		if t >= t_disc + NAME_STAMP_S:
			flash = maxf(flash, exp(-(t - t_disc - NAME_STAMP_S) / STAMP_FLASH_S))
	if _stamp_flash != null:
		_stamp_flash.color = DS.alpha(DS.INK, 0.22 * flash)
		_stamp_flash.visible = flash > 0.01 and _info_plate.visible
		_stamp_flash.position = _info_plate.position
		_stamp_flash.size = _info_plate.size


func _apply_camera_fx() -> void:
	## The camera's part in the reveal: a slow approach, the kick at the impact and its shake, and
	## the closer, lower look at a new species. The stage says how much; this applies it on top of
	## the framing, and tells the wall behind the creature where things sit on screen.
	if _stage_cam == null:
		return
	var gain: float = 1.0
	var roll: float = 0.0
	if _stage_fx != null and _phase == Phase.REVEAL:
		gain = _stage_fx.get_camera_gain()
		roll = _stage_fx.get_camera_roll()
	_stage_cam.position = Vector3(0.0, 0.0, _cam_base.z * gain)
	_stage_cam.h_offset = _cam_base.x * gain
	_stage_cam.v_offset = _cam_base.y * gain
	_stage_cam.rotation.z = roll
	if _stage_fx == null or size.y < 10.0:
		return
	# Where the floor's far reach meets the wall, as a height on screen.
	var subject: Rect2 = get_subject_rect()
	var down: float = -(_turntable_pivot.rotation.x if _turntable_pivot != null else ScanScreenCls.STAGE_PITCH)
	var dist: float = _stage_cam.position.z
	var cam_h: float = maxf(0.05, _mid_y - _foot_y + dist * sin(down))
	var below: float = atan(cam_h / (dist * cos(down) + FLOOR_REACH_M))
	var half_tan: float = tan(deg_to_rad(_stage_cam.fov) * 0.5)
	var horizon_y: float = subject.get_center().y - tan(down - below) / half_tan * size.y * 0.5
	_stage_fx.set_screen(subject.get_center() / size, size.x / size.y, clampf(horizon_y / size.y, 0.0, 1.0))


func _layout_reveal() -> void:
	## The creature and its plate sit in the middle of whatever the card leaves free.
	var region_w: float = size.x - clampf(_card_k, 0.0, 1.0) * (ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	if _info_plate != null:
		if is_plate_beside():
			# Wide screen: the plate sits at the creature's left, low, like a caption.
			_info_plate.offset_right = get_subject_rect().position.x - float(DS.SPACE_XL)
			_info_plate.offset_left = _info_plate.offset_right - INFO_W
		else:
			var cx: float = roundf(region_w * 0.5)
			_info_plate.offset_left = cx - INFO_W * 0.5
			_info_plate.offset_right = cx + INFO_W * 0.5
	_update_stage_framing()


func _reveal_title(beat: int) -> String:
	var creature: String = ScanScreenCls.clean_copy(String(_blueprint.get("display_name", "your creature")))
	match beat:
		Beat.SILHOUETTE:
			return "Nobody has seen this before" if _reveal_first else "Something is taking shape"
		Beat.RARITY, Beat.ENTRANCE, Beat.VOICE:
			var tier: String = _rarity_tier.to_lower()
			return "%s %s creature" % ["An" if tier.left(1) in ["a", "e", "i", "o", "u"] else "A", tier]
		Beat.NAME:
			return "%s has arrived" % creature
		Beat.DISCOVERY:
			return "New species discovered"
	return "Meet %s" % creature


func _sync_phase_ui() -> void:
	## Which parts are on screen in each phase. The wait panel and the info plate never share it.
	var waiting: bool = _phase == Phase.WAITING or _phase == Phase.FAILED
	if _wait_panel != null:
		_wait_panel.visible = waiting
	if _photo_region != null:
		_photo_region.visible = waiting
	if _phase != Phase.REVEAL:
		if _info_plate != null:
			_info_plate.visible = false
		if _card != null:
			_card.visible = false
		if _btn_skip != null:
			_btn_skip.visible = false
	if _btn_retry != null:
		_btn_retry.visible = _phase == Phase.FAILED
	if _btn_show != null:
		_btn_show.visible = _phase == Phase.WAITING and not _pending_bp.is_empty()
	if _wait_caption != null:
		_wait_caption.text = "WHAT HAPPENED" if _phase == Phase.FAILED else ("A NEW SPECIES IS BEING DESIGNED" if is_long_wait() else "WHAT THE SERVER IS DOING")
	if _wait_lead != null:
		_wait_lead.visible = _phase == Phase.WAITING and is_long_wait() and _pending_bp.is_empty()


func _sync_wait_rows() -> void:
	if _stage_list == null:
		return
	_stage_list.set_rows(_display_rows())
	_on_wait_tick()


func _display_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = wait_display_rows(_last_job, _wait_rows)
	if _phase == Phase.WAITING and not _pending_bp.is_empty():
		# The creature has arrived: every step is finished.
		for row in rows:
			row["state"] = "done"
	elif _phase == Phase.FAILED:
		for row in rows:
			if String(row.get("state", "")) == "current":
				row["state"] = "failed"
	return rows


func _server_now_ms() -> int:
	## The server's clock now: what its last report said, plus the time since that report.
	if _phase != Phase.WAITING or not _last_job.has("elapsed_ms"):
		return -1
	return int(_last_job["elapsed_ms"]) + (Time.get_ticks_msec() - _job_seen_msec)


func _on_wait_tick() -> void:
	if _stage_list != null:
		_stage_list.set_elapsed_text("%d s" % int(get_wait_elapsed_s()) if _phase == Phase.WAITING else "")
		_stage_list.set_now_ms(_server_now_ms())


func _sync_long_wait() -> void:
	## A new species: said up front, the moment the server reports it, with how long it takes.
	if _phase != Phase.WAITING:
		return
	var long_wait: bool = is_long_wait()
	if _header != null:
		_header.set_title("A brand new species" if long_wait else "Making your creature", "Optical scan")
	if _wait_note != null:
		var note: String = wait_note_for_stage(String(_wait_rows[_wait_rows.size() - 1]["id"])) if not _wait_rows.is_empty() else ""
		if not long_wait and not _preview.is_empty() and not bool(_preview.get("first_discovery", false)):
			note = "The server knows this kind of object. Your own creature is on its way."
		_wait_note.text = note
	_sync_phase_ui()
	_sync_species_box()
	_set_build_up(build_up_for(_last_job, _preview))


func _take_species_preview(job: Dictionary) -> void:
	## The species, shared before the creature is ready. A job without the key (today's server)
	## changes nothing. A preview that goes back to nothing is dropped from the screen.
	if not job.has("species_preview"):
		return
	var raw: Variant = job["species_preview"]
	_preview = (raw as Dictionary).duplicate() if typeof(raw) == TYPE_DICTIONARY else {}


func _sync_species_box() -> void:
	if _species_box == null:
		return
	var shown_name: String = ScanScreenCls.clean_copy(String(_preview.get("display_name", ""))) if _preview.get("display_name", null) != null else ""
	if shown_name.is_empty():
		_species_box.visible = false
		_named_shown = ""
		return
	var first: bool = bool(_preview.get("first_discovery", false))
	_species_caption.text = "ITS NAME" if first else "A SPECIES THE SERVER KNOWS"
	_species_name_lbl.text = shown_name
	_species_box.visible = true
	if shown_name == _named_shown:
		return
	_named_shown = shown_name
	# The name lands like the creature's name will in the reveal: large, then to size.
	if _species_tween != null and _species_tween.is_valid():
		_species_tween.kill()
	if is_inside_tree() and is_visible_in_tree():
		_species_box.modulate.a = 0.0
		_species_name_lbl.pivot_offset = Vector2(0.0, _species_name_lbl.size.y * 0.5)
		_species_name_lbl.scale = Vector2.ONE * 1.4
		_species_tween = create_tween().set_parallel(true)
		_species_tween.tween_property(_species_box, "modulate:a", 1.0, DS.T_FAST)
		_species_tween.tween_property(_species_name_lbl, "scale", Vector2.ONE, NAME_STAMP_S).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	else:
		_species_box.modulate.a = 1.0
	species_named.emit(shown_name, first)


func _set_build_up(target: float, at_once: bool = false) -> void:
	## The stage behind the photo wakes as the server reports real progress.
	var to: float = clampf(target, 0.0, 1.0)
	if _build_tween != null and _build_tween.is_valid():
		_build_tween.kill()
	if at_once or is_equal_approx(to, _build_up) or not is_inside_tree() or not is_visible_in_tree():
		_apply_build_up(to)
		return
	_build_tween = create_tween()
	_build_tween.tween_method(_apply_build_up, _build_up, to, BUILD_UP_S)


func _apply_build_up(v: float) -> void:
	_build_up = v
	if _stage_fx != null and (_phase == Phase.WAITING or _phase == Phase.FAILED):
		_stage_fx.set_idle(v)


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode != KEY_SPACE and key.keycode != KEY_ENTER:
		return
	if _phase == Phase.FAILED:
		get_viewport().set_input_as_handled()
		retry_scan_pressed.emit()
	elif _phase == Phase.WAITING and not _pending_bp.is_empty():
		get_viewport().set_input_as_handled()
		skip_analysis()
	elif _phase == Phase.REVEAL and _reveal_t < get_reveal_duration():
		get_viewport().set_input_as_handled()
		skip_reveal()
	elif _phase == Phase.REVEAL and not _completed_emitted:
		get_viewport().set_input_as_handled()
		enter_world()


# =============================================================================
# Analysis: the scan pass and the facts
# =============================================================================
func _start_scan_pass() -> void:
	## The line keeps passing over the photo for as long as the server has not said what it saw.
	_stop_scan_pass()
	if _photo_overlay == null or not is_inside_tree():
		return
	_set_scan_pass(0.0)
	_pass_tween = create_tween().set_loops()
	_pass_tween.tween_method(_set_scan_pass, 0.0, 1.0, SCAN_PASS_S)
	_pass_tween.tween_method(_set_scan_pass, 1.0, 0.0, SCAN_PASS_S)


func _set_scan_pass(v: float) -> void:
	## The line on the photo, and the band of light that trails it.
	if _photo_overlay != null:
		_photo_overlay.set_scan_pass(v)
	if _photo_fx != null:
		_photo_fx.set_band(v)


func _stop_scan_pass() -> void:
	if _pass_tween != null and _pass_tween.is_valid():
		_pass_tween.kill()
	_pass_tween = null
	_set_scan_pass(-1.0)


func is_scan_pass_running() -> bool:
	return _pass_tween != null and _pass_tween.is_valid()


func _clear_analysis(keep_on_screen: bool = false) -> void:
	## Forgets the reading. With `keep_on_screen` what is drawn stays as it is for the hand-off
	## into the reveal, which clears it when it is over.
	_stop_scan_pass()
	_pending_bp = {}
	_pending_meta = {}
	_facts = []
	_facts_shown = 0
	_standout = {}
	if _fact_timer != null:
		_fact_timer.stop()
	if _hold_timer != null:
		_hold_timer.stop()
	if _standout_timer != null:
		_standout_timer.stop()
	if _layout_tween != null and _layout_tween.is_valid():
		_layout_tween.kill()
	if _standout_tween != null and _standout_tween.is_valid():
		_standout_tween.kill()
	if _photo_fx != null:
		_photo_fx.settle()
	if not keep_on_screen:
		_reset_analysis_view()


func _reset_analysis_view() -> void:
	## Puts the photo, the fact plate and the wait panel back as a new scan expects them.
	if _fact_list != null:
		_fact_list.set_rows(_facts)
		_fact_list.set_swatches_landed(0)
	if _facts_plate != null:
		_facts_plate.visible = false
		_facts_plate.modulate.a = 1.0
	if _standout_box != null:
		_standout_box.modulate.a = 0.0
		_standout_title.text = ""
		_standout_value.text = ""
	if _photo_fx != null:
		_photo_fx.clear()
		_photo_fx.visible = true
	if _photo_overlay != null:
		_photo_overlay.offset_right = 0.0
		_photo_overlay.scale = Vector2.ONE
		_photo_overlay.pivot_offset = Vector2.ZERO
		_photo_overlay.modulate.a = 1.0
	if _wait_panel != null:
		_wait_panel.modulate.a = 1.0


func _apply_handoff() -> void:
	## The photo flows into the reveal: over the first HANDOFF_S of the first beat it travels to
	## where the creature stands and shrinks into it, while the plates beside it fade. It follows
	## the reveal's clock like everything else in the reveal.
	if not _handoff or _photo_overlay == null or _photo_region == null:
		return
	var k: float = clampf(_reveal_t / HANDOFF_S, 0.0, 1.0)
	if k >= 1.0:
		_handoff = false
		_reset_analysis_view()
		_photo_region.visible = false
		if _wait_panel != null:
			_wait_panel.visible = false
		return
	_photo_region.visible = true
	var aside: float = 1.0 - smoothstep(0.0, 0.5, k)
	if _wait_panel != null:
		_wait_panel.visible = true
		_wait_panel.modulate.a = aside
	if _facts_plate != null:
		_facts_plate.modulate.a = aside
	if _photo_fx != null:
		_photo_fx.visible = false
	var crop: Rect2 = _photo_overlay.get_crop_rect()
	var center: Vector2 = crop.get_center()
	var target: Vector2 = get_subject_rect().get_center() - _photo_region.position - _photo_overlay.position
	# Scaling about this one fixed point carries the photo's middle onto the creature's place.
	_photo_overlay.pivot_offset = (target - center * HANDOFF_SCALE) / (1.0 - HANDOFF_SCALE)
	_photo_overlay.scale = Vector2.ONE * lerpf(1.0, HANDOFF_SCALE, k * k * (3.0 - 2.0 * k))
	_photo_overlay.modulate.a = 1.0 - smoothstep(0.45, 1.0, k)


func _merge_facts(rows: Array[Dictionary]) -> void:
	## Later parts of the reading: a row with a label already on the plate is updated in place,
	## a new one joins the end and appears on the next tick.
	for row in rows:
		var at: int = -1
		for i in range(_facts.size()):
			if String(_facts[i].get("label", "")) == String(row.get("label", "")):
				at = i
				break
		if at >= 0:
			_facts[at] = row
		else:
			_facts.append(row)
	if _fact_list != null:
		_fact_list.update_rows(_facts)
		_fact_list.set_shown(_facts_shown)
	# A row already on screen that the server has since corrected keeps the photo in step.
	for i in range(mini(_facts_shown, _facts.size())):
		if String(_facts[i].get("label", "")) == "Object":
			_tag_photo(String(_facts[i].get("value", "")))
		elif String(_facts[i].get("kind", "")) == "swatches" and _photo_fx != null and not _photo_fx.is_lifting():
			_lift_colors(i, true)
	if _facts_shown < _facts.size() and _fact_timer != null and _fact_timer.is_stopped():
		_fact_timer.start(FACT_FLUSH_S if not _pending_bp.is_empty() else FACT_INTERVAL_S)


func _set_facts(rows: Array[Dictionary], keep_scan_pass: bool = false) -> void:
	## The photo moves aside and the fact plate takes the freed space; rows then arrive on a timer.
	if not keep_scan_pass:
		_stop_scan_pass()
	_facts = rows
	_facts_shown = 0
	if _fact_list != null:
		_fact_list.set_rows(_facts)
		_fact_list.set_swatches_landed(0)
	if _facts_plate == null or _photo_overlay == null:
		return
	_facts_plate.visible = true
	var target: float = -(FACTS_W + float(DS.SPACE_XL) * 2.0)
	if is_inside_tree() and is_visible_in_tree():
		_facts_plate.modulate.a = 0.0
		if _layout_tween != null and _layout_tween.is_valid():
			_layout_tween.kill()
		_layout_tween = create_tween().set_parallel(true).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		_layout_tween.tween_property(_photo_overlay, "offset_right", target, DS.T_SLOW)
		_layout_tween.tween_property(_facts_plate, "modulate:a", 1.0, DS.T_SLOW)
	else:
		_photo_overlay.offset_right = target
		_facts_plate.modulate.a = 1.0
	if _fact_timer != null:
		_fact_timer.start(FACT_FLUSH_S if not _pending_bp.is_empty() else FACT_INTERVAL_S)


func _on_fact_tick() -> void:
	## One more fact appears. After the last one, a creature that has arrived waits a beat, then
	## the reveal starts.
	if _facts_shown < _facts.size():
		_facts_shown += 1
		if _fact_list != null:
			_fact_list.set_shown(_facts_shown)
		_fact_landed(_facts_shown - 1)
		fact_revealed.emit(_facts_shown - 1)
	if _facts_shown >= _facts.size():
		if _fact_timer != null:
			_fact_timer.stop()
		if _standout_timer != null and _standout_timer.is_stopped() and is_inside_tree():
			_standout_timer.start(STANDOUT_LEAD_S)
		if not _pending_bp.is_empty() and _hold_timer != null and _hold_timer.is_stopped():
			_hold_timer.start(ANALYSIS_HOLD_S)


func _fact_landed(index: int) -> void:
	## What a fact does to the photo as it lands: the object's name becomes the photo's tag, and
	## the colours are lifted out of the places in the photo where they were found.
	if index < 0 or index >= _facts.size():
		return
	if String(_facts[index].get("label", "")) == "Object":
		_tag_photo(String(_facts[index].get("value", "")))
	elif String(_facts[index].get("kind", "")) == "swatches":
		_lift_colors(index, false)


func _tag_photo(object_name: String) -> void:
	if _photo_overlay == null or _photo_region == null or object_name.is_empty():
		return
	var room: float = _photo_region.size.x - (FACTS_W + float(DS.SPACE_XL) * 2.0) - float(DS.SPACE_XL) * 2.0 - float(DS.SPACE_MD) * 2.0
	var text: String = DS.fit_text(object_name.to_upper(), DS.Type.CAPTION, maxf(96.0, room))
	if _photo_landing:
		# The photo is still flying in from the camera stage: the tag appears when it lands.
		_pending_tag = text
		return
	if text != _photo_overlay.tag_text:
		_photo_overlay.tag_text = text
		_photo_overlay.queue_redraw()


func _lift_colors(index: int, at_once: bool) -> void:
	## Finds each of the server's colours in the photo and sends it to row `index` of the list.
	if _fact_list == null:
		return
	var cols: Array[Color] = []
	for c in (_facts[index].get("colors", []) as Array):
		if cols.size() < 4 and c is Color:
			cols.append(c)
	if _photo_image == null and _photo_overlay != null and _photo_overlay.picture_texture != null:
		_photo_image = _photo_overlay.picture_texture.get_image()
	var uvs: Array[Vector2] = PhotoFxCls.locate_colors(_photo_image, cols)
	if _photo_overlay != null and _photo_overlay.picture_mirrored:
		# A camera photo is shown mirrored, so a mark sits on the other side of the middle.
		for i in range(uvs.size()):
			uvs[i] = Vector2(1.0 - uvs[i].x, uvs[i].y)
	if _photo_fx == null or uvs.size() != cols.size() or cols.is_empty():
		_fact_list.set_swatches_landed(99)
		return
	_photo_fx.lift(cols, uvs, index)
	if at_once:
		_photo_fx.settle()


func _show_standout() -> void:
	## The reading ends on its most surprising fact: its row is marked and it is said in words
	## under the list, landing like the creature's name will.
	if _phase != Phase.WAITING or _facts_shown < _facts.size() or _standout_box == null:
		return
	var found: Dictionary = standout_fact(_facts)
	if found.is_empty() or (String(found["title"]) == String(_standout.get("title", "")) and int(found["index"]) == int(_standout.get("index", -1))):
		return
	_standout = found
	_standout_title.text = String(found["title"])
	_standout_value.text = String(found["value"])
	if _fact_list != null:
		_fact_list.set_marked(int(found["index"]))
	if _standout_tween != null and _standout_tween.is_valid():
		_standout_tween.kill()
	if is_inside_tree() and is_visible_in_tree():
		_standout_box.modulate.a = 0.0
		_standout_title.pivot_offset = Vector2(0.0, _standout_title.size.y * 0.5)
		_standout_title.scale = Vector2.ONE * 1.3
		_standout_tween = create_tween().set_parallel(true)
		_standout_tween.tween_property(_standout_box, "modulate:a", 1.0, DS.T_FAST)
		_standout_tween.tween_property(_standout_title, "scale", Vector2.ONE, NAME_STAMP_S).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	else:
		_standout_box.modulate.a = 1.0
	standout_revealed.emit(found)


func _begin_pending_reveal() -> void:
	if _pending_bp.is_empty():
		return
	var bp: Dictionary = _pending_bp
	var meta: Dictionary = _pending_meta
	start_emergence(bp, true, meta)


func _build_wait_ui() -> void:
	# The photo, in the same square of the screen the camera showed it in.
	_photo_region = Control.new()
	_photo_region.name = "PhotoRegion"
	_photo_region.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_photo_region.anchor_right = 1.0
	_photo_region.anchor_bottom = 1.0
	_photo_region.offset_top = ScanScreenCls.FLOW_TOP
	_photo_region.offset_right = -(ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	add_child(_photo_region)
	_photo_overlay = ScanScreenCls.StageOverlay.new()
	_photo_overlay.name = "PhotoOverlay"
	_photo_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_photo_region.add_child(_photo_overlay)

	# What the server saw, beside the photo.
	_facts_plate = DS.make_panel(DS.SPACE_LG)
	_facts_plate.name = "ScanFactsPlate"
	_facts_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_facts_plate.visible = false
	_facts_plate.anchor_left = 1.0
	_facts_plate.anchor_right = 1.0
	_facts_plate.anchor_top = 0.45
	_facts_plate.anchor_bottom = 0.45
	_facts_plate.offset_left = -(FACTS_W + float(DS.SPACE_XL))
	_facts_plate.offset_right = -float(DS.SPACE_XL)
	_facts_plate.grow_vertical = Control.GROW_DIRECTION_BOTH
	_photo_region.add_child(_facts_plate)
	var fcol := DS.make_col(DS.SPACE_SM)
	_facts_plate.add_child(fcol)
	fcol.add_child(DS.make_label("WHAT THE SERVER SAW IN YOUR PHOTO", DS.Type.CAPTION, DS.INK_3))
	_fact_list = FactList.new()
	_fact_list.name = "ScanFactList"
	_fact_list.land_s = NAME_STAMP_S
	fcol.add_child(_fact_list)
	# The fact the reading ends on. Its room is kept from the start so the plate never jumps.
	_standout_box = DS.make_col(DS.SPACE_XS)
	_standout_box.name = "StandoutBox"
	_standout_box.modulate.a = 0.0
	fcol.add_child(_standout_box)
	_standout_box.add_child(DS.make_hairline())
	_standout_box.add_child(DS.make_label("WHAT STANDS OUT", DS.Type.CAPTION, DS.INK_3))
	var srow := DS.make_row(DS.SPACE_SM)
	_standout_box.add_child(srow)
	_standout_title = DS.make_label("", DS.Type.HEADING, DS.INK)
	_standout_title.name = "StandoutTitle"
	_standout_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_standout_title.clip_text = true
	srow.add_child(_standout_title)
	_standout_value = DS.make_label("", DS.Type.NUM, DS.INK_2)
	_standout_value.name = "StandoutValue"
	srow.add_child(_standout_value)
	# What happens on the photo itself: drawn over the photo and over the plate beside it.
	_photo_fx = PhotoFxCls.new()
	_photo_fx.name = "PhotoFx"
	_photo_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_photo_fx.photo = _photo_overlay
	_photo_fx.list = _fact_list
	_photo_region.add_child(_photo_fx)
	_standout_timer = Timer.new()
	_standout_timer.name = "StandoutTimer"
	_standout_timer.one_shot = true
	_standout_timer.timeout.connect(_show_standout)
	add_child(_standout_timer)
	_fact_timer = Timer.new()
	_fact_timer.name = "FactTimer"
	_fact_timer.one_shot = false
	_fact_timer.timeout.connect(_on_fact_tick)
	add_child(_fact_timer)
	_hold_timer = Timer.new()
	_hold_timer.name = "AnalysisHoldTimer"
	_hold_timer.one_shot = true
	_hold_timer.timeout.connect(_begin_pending_reveal)
	add_child(_hold_timer)

	# The docked panel, in the place of the scan screen's panel.
	_wait_panel = DS.make_panel(DS.SPACE_XL)
	_wait_panel.name = "ScanWaitPanel"
	_wait_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_wait_panel.anchor_left = 1.0
	_wait_panel.anchor_right = 1.0
	_wait_panel.anchor_bottom = 1.0
	_wait_panel.offset_left = -(ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	_wait_panel.offset_right = -ScanScreenCls.FLOW_MARGIN
	_wait_panel.offset_top = ScanScreenCls.FLOW_TOP
	_wait_panel.offset_bottom = -ScanScreenCls.FLOW_MARGIN
	add_child(_wait_panel)

	var col := DS.make_col(DS.SPACE_MD)
	_wait_panel.add_child(col)
	_wait_caption = DS.make_label("WHAT THE SERVER IS DOING", DS.Type.CAPTION, DS.INK_3)
	col.add_child(_wait_caption)
	_wait_lead = DS.make_label("This takes about %d seconds." % NEW_SPECIES_WAIT_S, DS.Type.HEADING, DS.INK)
	_wait_lead.name = "ScanWaitLead"
	_wait_lead.visible = false
	col.add_child(_wait_lead)
	_stage_list = StageList.new()
	_stage_list.name = "ScanStageList"
	col.add_child(_stage_list)
	col.add_child(DS.make_hairline())
	_wait_note = DS.make_label("", DS.Type.BODY, DS.INK_2)
	_wait_note.name = "ScanWaitNote"
	_wait_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_wait_note)
	# The species' name, as soon as the server shares it.
	_species_box = DS.make_col(DS.SPACE_XS)
	_species_box.name = "SpeciesPreviewBox"
	_species_box.visible = false
	col.add_child(_species_box)
	_species_box.add_child(DS.make_hairline())
	_species_caption = DS.make_label("ITS NAME", DS.Type.CAPTION, DS.INK_3)
	_species_box.add_child(_species_caption)
	_species_name_lbl = DS.make_label("", DS.Type.TITLE, DS.INK)
	_species_name_lbl.name = "SpeciesPreviewName"
	_species_name_lbl.clip_text = true
	_species_box.add_child(_species_name_lbl)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_btn_show = DS.make_button("Show my creature", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "SPACE", DS.BTN_H_LG, true)
	_btn_show.name = "ShowCreatureButton"
	_btn_show.visible = false
	_btn_show.pressed.connect(skip_analysis)
	col.add_child(_btn_show)
	_btn_retry = DS.make_button("Try again", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "SPACE", DS.BTN_H_LG)
	_btn_retry.name = "RetryScanButton"
	_btn_retry.visible = false
	_btn_retry.pressed.connect(func(): retry_scan_pressed.emit())
	col.add_child(_btn_retry)
	_btn_back = DS.make_button("Back to scan", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_back.name = "BackToScanButton"
	_btn_back.pressed.connect(func(): rescan_pressed.emit())
	col.add_child(_btn_back)

	_wait_timer = Timer.new()
	_wait_timer.name = "WaitSecondsTimer"
	_wait_timer.wait_time = 0.5
	_wait_timer.one_shot = false
	_wait_timer.timeout.connect(_on_wait_tick)
	add_child(_wait_timer)


func _update_stage_framing() -> void:
	if _stage_cam == null:
		return
	var r := get_subject_rect()
	if r.size.x < 10.0:
		return
	ScanScreenCls.frame_stage(_stage_cam, _subject_m, r, size, 1.0)
	_cam_base = Vector3(_stage_cam.h_offset, _stage_cam.v_offset, _stage_cam.position.z)
	_apply_camera_fx()


func _build_ui() -> void:
	# 1. Full-bleed 3D stage, shared with the scan studio look.
	_sub_container = SubViewportContainer.new()
	_sub_container.name = "EmergenceStage3DContainer"
	_sub_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sub_container.stretch = true
	_sub_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sub_container)

	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "EmergenceStageSubViewport"
	_sub_viewport.own_world_3d = true
	_sub_viewport.msaa_3d = Viewport.MSAA_4X
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sub_container.add_child(_sub_viewport)
	if _sub_viewport.world_3d != null:
		PhysicsServer3D.space_set_active(_sub_viewport.world_3d.space, false)
	var stage := ScanScreenCls.build_stage(_sub_viewport)
	_stage_root = stage["root"]
	_turntable_pivot = stage["pivot"]
	_stage_cam = stage["cam"]

	# 2. Shared flow header (step 2 active).
	_header = ScanScreenCls.make_flow_header("emerge", "Your companion is emerging")
	_steps = _header.actions.get_node_or_null("FlowSteps") as DS.DSProgressSteps
	_top_bar = ScanScreenCls.make_top_bar(_header)
	add_child(_top_bar)

	_stage_rim = stage["rim"]
	_stage_key = stage["key"]
	for child in _stage_root.get_children():
		if child is WorldEnvironment:
			_stage_env = (child as WorldEnvironment).environment
	_shell_mat = ShaderMaterial.new()
	_shell_mat.shader = SHELL_SHADER
	_shell_mat.set_shader_parameter("u_body_color", Color(DS.INPUT, 1.0))

	# 3. The plate under the creature: its rarity, then its name, then a new species.
	_info_plate = DS.make_panel(DS.SPACE_LG)
	_info_plate.name = "EmergenceInfoPlate"
	_info_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info_plate.visible = false
	_info_plate.anchor_top = 1.0
	_info_plate.anchor_bottom = 1.0
	_info_plate.offset_left = 0.0
	_info_plate.offset_right = INFO_W
	_info_plate.offset_bottom = -float(DS.SPACE_XL)
	_info_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_info_plate)

	var col := DS.make_col(DS.SPACE_SM)
	col.sort_children.connect(_apply_stamps)
	_info_plate.add_child(col)
	_rarity_chip = DS.make_stat_chip("Rarity", "COMMON", DS.INK_2)
	_rarity_chip.name = "RarityChip"
	_rarity_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(_rarity_chip)
	_name_lbl = DS.make_label("Kilnmug", DS.Type.DISPLAY, DS.INK)
	_name_lbl.name = "CreatureName"
	_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_lbl.clip_text = true
	col.add_child(_name_lbl)
	_origin_lbl = DS.make_label("from ceramic mug", DS.Type.BODY, DS.INK_2)
	_origin_lbl.name = "CreatureOrigin"
	_origin_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_origin_lbl.clip_text = true
	col.add_child(_origin_lbl)
	_discovery_box = DS.make_col(DS.SPACE_SM)
	_discovery_box.name = "DiscoveryBox"
	_discovery_box.visible = false
	col.add_child(_discovery_box)
	_discovery_box.sort_children.connect(_apply_stamps)
	_discovery_box.add_child(DS.make_hairline())
	_species_lbl = DS.make_label("NEW SPECIES", DS.Type.TITLE, DS.INK)
	_species_lbl.name = "NewSpeciesTitle"
	_discovery_box.add_child(_species_lbl)
	_discovery_lbl = DS.make_label("Nobody has found one before", DS.Type.HEADING, DS.INK)
	_discovery_lbl.name = "DiscoveryLine"
	_discovery_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_discovery_lbl.clip_text = true
	_discovery_box.add_child(_discovery_lbl)

	# The flash of a stamp, laid over the whole plate for a few frames.
	_stamp_flash = ColorRect.new()
	_stamp_flash.name = "StampFlash"
	_stamp_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp_flash.color = DS.alpha(DS.INK, 0.0)
	_stamp_flash.visible = false
	add_child(_stamp_flash)

	# 4. The card: stats and moves are dealt onto it, and the way into the world is at its foot.
	_card = DS.make_panel(DS.SPACE_XL)
	_card.name = "RevealCard"
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.visible = false
	_card.anchor_left = 1.0
	_card.anchor_right = 1.0
	_card.anchor_bottom = 1.0
	_card.offset_left = -(ScanScreenCls.PANEL_W + ScanScreenCls.FLOW_MARGIN)
	_card.offset_right = -ScanScreenCls.FLOW_MARGIN
	_card.offset_top = ScanScreenCls.FLOW_TOP
	_card.offset_bottom = -ScanScreenCls.FLOW_MARGIN
	add_child(_card)
	var ccol := DS.make_col(DS.SPACE_MD)
	_card.add_child(ccol)
	ccol.add_child(DS.make_label("STATS", DS.Type.CAPTION, DS.INK_3))
	_stat_list = FactList.new()
	_stat_list.name = "RevealStatList"
	_stat_list.label_w = 112.0
	ccol.add_child(_stat_list)
	ccol.add_child(DS.make_hairline())
	ccol.add_child(DS.make_label("MOVES", DS.Type.CAPTION, DS.INK_3))
	_move_list = FactList.new()
	_move_list.name = "RevealMoveList"
	_move_list.label_w = 112.0
	ccol.add_child(_move_list)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ccol.add_child(spacer)
	_btn_reveal = DS.make_button("Enter the world", DS.DSButton.Kind.PRIMARY, DS.SIGNAL, "SPACE", DS.BTN_H_LG, true)
	_btn_reveal.name = "MeetCompanionButton"
	_btn_reveal.set_disabled(true)
	_btn_reveal.pressed.connect(enter_world)
	ccol.add_child(_btn_reveal)
	_btn_rescan = DS.make_button("Scan another", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "", DS.BTN_H)
	_btn_rescan.name = "RescanButton"
	_btn_rescan.pressed.connect(func():
		_auto_running = false
		set_process(false)
		rescan_pressed.emit()
	)
	ccol.add_child(_btn_rescan)

	# 5. Skipping: the whole reveal can be passed over at any moment.
	_btn_skip = DS.make_button("Skip", DS.DSButton.Kind.SECONDARY, DS.SIGNAL, "SPACE", DS.BTN_H)
	_btn_skip.name = "SkipRevealButton"
	_btn_skip.visible = false
	_btn_skip.offset_left = ScanScreenCls.FLOW_MARGIN
	_btn_skip.offset_top = ScanScreenCls.FLOW_TOP + float(DS.SPACE_SM)
	_btn_skip.offset_right = ScanScreenCls.FLOW_MARGIN + SKIP_W
	_btn_skip.offset_bottom = ScanScreenCls.FLOW_TOP + float(DS.SPACE_SM) + float(DS.BTN_H)
	_btn_skip.pressed.connect(skip_reveal)
	add_child(_btn_skip)
