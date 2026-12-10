class_name LaptopCamera
extends Node
## Desktop camera for the scan screen: live square preview and one still frame.
##
## Uses Godot's CameraServer (AVFoundation on macOS). The chosen feed is drawn into a private
## 784 x 784 SubViewport through a small conversion shader (the macOS driver delivers two planes,
## Y and CbCr), center cropped to a square. `get_preview_texture()` is what the scan screen shows
## and `capture_image()` returns exactly that picture, so the photo that is sent is the photo
## that was framed.
##
## macOS asks for camera permission the first time a feed is switched on. Godot gives no way to
## read the answer, so this node watches for frames instead: no frame after BLOCKED_AFTER_S means
## the camera is blocked, and it keeps trying once a second so the picture appears the moment the
## player allows it.

signal state_changed(state: int, message: String)
signal feeds_changed

enum State { OFF, STARTING, LIVE, NO_CAMERA, BLOCKED }

const FRAME_DIM: int = 784
const BLOCKED_AFTER_S: float = 4.0
const DISCOVERY_WAIT_S: float = 1.5
const RETRY_INTERVAL_S: float = 1.0
## Names that mark the camera built into the laptop. It wins over virtual and phone cameras.
const BUILT_IN_HINTS: PackedStringArray = ["macbook", "facetime", "built-in", "integrated"]
const VIRTUAL_HINTS: PackedStringArray = ["virtual", "obs", "snap camera"]

const MSG_NO_CAMERA: String = "No camera found on this computer. Use a photo or your phone instead."
const MSG_STARTING: String = "Starting the camera."
const MSG_LIVE: String = "Hold your object inside the square."
const MSG_BLOCKED: String = "The camera is not sending a picture. If macOS asks, choose Allow. Otherwise open System Settings, Privacy and Security, Camera, and switch on the app you started the game from."

const CONVERT_SHADER: String = """shader_type canvas_item;
render_mode unshaded;
// mode 0: RGB feed. mode 1: two planes (Y, CbCr), BT.601 full range. mode 2: packed YCbCr.
uniform sampler2D rgb_texture : filter_linear;
uniform sampler2D y_texture : filter_linear;
uniform sampler2D cbcr_texture : filter_linear;
uniform int mode = 0;
uniform vec2 crop_scale = vec2(1.0, 1.0);
uniform float quarter_turns = 0.0;

vec3 ycbcr_to_rgb(float y, vec2 cbcr) {
	vec2 c = cbcr - vec2(0.5);
	return vec3(y + 1.402 * c.y, y - 0.344136 * c.x - 0.714136 * c.y, y + 1.772 * c.x);
}

void fragment() {
	vec2 p = UV - vec2(0.5);
	float a = quarter_turns * 1.5707963;
	p = vec2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a));
	vec2 uv = p * crop_scale + vec2(0.5);
	vec3 col;
	if (mode == 1) {
		col = ycbcr_to_rgb(texture(y_texture, uv).r, texture(cbcr_texture, uv).rg);
	} else if (mode == 2) {
		vec3 ycc = texture(rgb_texture, uv).rgb;
		col = ycbcr_to_rgb(ycc.r, ycc.gb);
	} else {
		col = texture(rgb_texture, uv).rgb;
	}
	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
"""

var _state: int = State.OFF
var _feed: CameraFeed = null
var _feed_index: int = -1
var _frames: int = 0
var _elapsed_s: float = 0.0
var _configured: bool = false

var _viewport: SubViewport = null
var _rect: ColorRect = null
var _material: ShaderMaterial = null
var _tex_rgb: CameraTexture = null
var _tex_y: CameraTexture = null
var _tex_cbcr: CameraTexture = null
var _timer: Timer = null
var _still: Image = null
var _still_tex: ImageTexture = null


func _exit_tree() -> void:
	stop()


# =============================================================================
# Public API
# =============================================================================
func start(feed_index: int = -1) -> void:
	## Switches the camera on. With no index it picks the laptop's own camera when it has one.
	if _still != null:
		_set_state(State.LIVE)
		return
	if is_headless():
		_set_state(State.NO_CAMERA)
		return
	_ensure_nodes()
	if not CameraServer.monitoring_feeds:
		CameraServer.monitoring_feeds = true
	if not CameraServer.camera_feeds_updated.is_connected(_on_feeds_updated):
		CameraServer.camera_feeds_updated.connect(_on_feeds_updated)
	_release_feed()
	_feed_index = feed_index
	_elapsed_s = 0.0
	_frames = 0
	_set_state(State.STARTING)
	_try_open_feed()
	_timer.start(0.25)


func stop() -> void:
	## Switches the camera off and releases the device (the indicator light goes out).
	_release_feed()
	if _timer != null and is_instance_valid(_timer):
		_timer.stop()
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _state != State.OFF:
		_set_state(State.OFF)


func retry() -> void:
	start(_feed_index)


func get_state() -> int:
	return _state


func is_live() -> bool:
	return _state == State.LIVE


func get_state_message() -> String:
	return message_for_state(_state)


static func message_for_state(state: int) -> String:
	match state:
		State.NO_CAMERA:
			return MSG_NO_CAMERA
		State.STARTING:
			return MSG_STARTING
		State.LIVE:
			return MSG_LIVE
		State.BLOCKED:
			return MSG_BLOCKED
		_:
			return ""


func get_preview_texture() -> Texture2D:
	## The square picture, not mirrored. The scan screen mirrors it for display only.
	if _still_tex != null:
		return _still_tex
	if _viewport != null and is_instance_valid(_viewport):
		return _viewport.get_texture()
	return null


func capture_image() -> Image:
	## The current square frame as an RGB8 image, or null when there is no picture.
	if _still != null:
		return _still.duplicate() as Image
	if _state != State.LIVE or _viewport == null or not is_instance_valid(_viewport):
		return null
	var tex := _viewport.get_texture()
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_RGB8)
	return img


func get_feed_names() -> PackedStringArray:
	var out := PackedStringArray()
	if is_headless():
		return out
	for f in CameraServer.feeds():
		out.append((f as CameraFeed).get_name())
	return out


func get_active_feed_name() -> String:
	if _still != null:
		return "Test picture"
	return _feed.get_name() if _feed != null else ""


func get_feed_count() -> int:
	return 0 if is_headless() else CameraServer.get_feed_count()


func switch_to_next_feed() -> void:
	## Cycles to the next camera (external webcam, phone camera).
	var n: int = get_feed_count()
	if n <= 1:
		return
	start((maxi(0, _feed_index) + 1) % n)


func set_still_source(img: Image) -> void:
	## Feeds one fixed picture instead of a camera. For tests and for screenshots on a machine
	## whose camera cannot be opened. Pass null to go back to the real camera.
	_release_feed()
	if img == null or img.is_empty():
		_still = null
		_still_tex = null
		return
	var sq: Image = crop_center_square(img)
	if sq.get_width() != FRAME_DIM:
		sq.resize(FRAME_DIM, FRAME_DIM, Image.INTERPOLATE_LANCZOS)
	sq.convert(Image.FORMAT_RGB8)
	_still = sq
	_still_tex = ImageTexture.create_from_image(sq)


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func pick_default_feed_index(names: PackedStringArray) -> int:
	## The laptop's own camera first, then any real camera, then whatever is left. -1 when empty.
	var first_real: int = -1
	for i in range(names.size()):
		var low: String = names[i].to_lower()
		for hint in BUILT_IN_HINTS:
			if low.contains(hint):
				return i
		var is_virtual: bool = false
		for v in VIRTUAL_HINTS:
			if low.contains(v):
				is_virtual = true
		if not is_virtual and first_real < 0:
			first_real = i
	if first_real >= 0:
		return first_real
	return 0 if names.size() > 0 else -1


static func crop_center_square(img: Image) -> Image:
	## Center crop to a square without scaling. Returns a new image.
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w == h:
		return img.duplicate() as Image
	var side: int = mini(w, h)
	return img.get_region(Rect2i(int((w - side) / 2.0), int((h - side) / 2.0), side, side))


static func crop_scale_for(feed_size: Vector2) -> Vector2:
	## UV scale that samples the centered square of a frame of this size.
	if feed_size.x <= 0.0 or feed_size.y <= 0.0:
		return Vector2.ONE
	if feed_size.x >= feed_size.y:
		return Vector2(feed_size.y / feed_size.x, 1.0)
	return Vector2(1.0, feed_size.x / feed_size.y)


# =============================================================================
# Internals
# =============================================================================
func _set_state(next: int) -> void:
	if next == _state:
		return
	_state = next
	state_changed.emit(_state, message_for_state(_state))


func _ensure_nodes() -> void:
	if _viewport != null and is_instance_valid(_viewport):
		return
	_viewport = SubViewport.new()
	_viewport.name = "CameraFrameViewport"
	_viewport.size = Vector2i(FRAME_DIM, FRAME_DIM)
	_viewport.disable_3d = true
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var shader := Shader.new()
	shader.code = CONVERT_SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_rect = ColorRect.new()
	_rect.name = "CameraFrame"
	_rect.size = Vector2(FRAME_DIM, FRAME_DIM)
	_rect.material = _material
	_viewport.add_child(_rect)

	_tex_rgb = CameraTexture.new()
	_tex_rgb.which_feed = CameraServer.FEED_RGBA_IMAGE
	_tex_y = CameraTexture.new()
	_tex_y.which_feed = CameraServer.FEED_Y_IMAGE
	_tex_cbcr = CameraTexture.new()
	_tex_cbcr.which_feed = CameraServer.FEED_CBCR_IMAGE

	_timer = Timer.new()
	_timer.name = "CameraWatch"
	_timer.one_shot = false
	_timer.timeout.connect(_on_watch_tick)
	add_child(_timer)


func _try_open_feed() -> void:
	if _feed == null:
		var n: int = CameraServer.get_feed_count()
		if n <= 0:
			return
		if _feed_index < 0 or _feed_index >= n:
			_feed_index = pick_default_feed_index(get_feed_names())
		_feed = CameraServer.get_feed(_feed_index)
		if _feed == null:
			return
		_configured = false
		if not _feed.frame_changed.is_connected(_on_frame_changed):
			_feed.frame_changed.connect(_on_frame_changed)
		var fid: int = _feed.get_id()
		_tex_rgb.camera_feed_id = fid
		_tex_y.camera_feed_id = fid
		_tex_cbcr.camera_feed_id = fid
		# A material keeps the texture it was handed, and a CameraTexture hands out a placeholder
		# until it points at a feed, so the three planes are bound again for every feed.
		_material.set_shader_parameter("rgb_texture", _tex_rgb)
		_material.set_shader_parameter("y_texture", _tex_y)
		_material.set_shader_parameter("cbcr_texture", _tex_cbcr)
		feeds_changed.emit()
	if not _feed.is_active():
		# Returns without switching on while macOS still waits for the permission answer.
		_feed.set_active(true)
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _release_feed() -> void:
	if _feed != null:
		if _feed.frame_changed.is_connected(_on_frame_changed):
			_feed.frame_changed.disconnect(_on_frame_changed)
		if _feed.is_active():
			_feed.set_active(false)
	_feed = null
	_configured = false
	_frames = 0


func _on_frame_changed() -> void:
	_frames += 1
	if not _configured:
		_configure_for_feed()
	if _state != State.LIVE:
		_set_state(State.LIVE)
		if _timer != null:
			_timer.stop()


func _configure_for_feed() -> void:
	## Reads the feed's data layout and size once the first frame is in.
	if _feed == null or _material == null:
		return
	var mode: int = 0
	var size_tex: CameraTexture = _tex_rgb
	match _feed.get_datatype():
		CameraFeed.FEED_YCBCR_SEP:
			mode = 1
			size_tex = _tex_y
		CameraFeed.FEED_YCBCR:
			mode = 2
	_material.set_shader_parameter("mode", mode)
	var sz: Vector2 = size_tex.get_size()
	if sz.x < 2.0 or sz.y < 2.0:
		return
	var turns: int = posmod(roundi(_feed.feed_transform.get_rotation() / (PI * 0.5)), 4)
	if turns % 2 == 1:
		sz = Vector2(sz.y, sz.x)
	_material.set_shader_parameter("quarter_turns", float(turns))
	_material.set_shader_parameter("crop_scale", crop_scale_for(sz))
	_configured = true


func _on_feeds_updated() -> void:
	feeds_changed.emit()
	if _feed == null and (_state == State.STARTING or _state == State.NO_CAMERA):
		_step_watch(0.0)


func _on_watch_tick() -> void:
	## Runs only while the camera has not produced a frame yet.
	_step_watch(_timer.wait_time)


func _step_watch(dt: float) -> void:
	_elapsed_s += dt
	if _state == State.LIVE or _state == State.OFF:
		_timer.stop()
		return
	_try_open_feed()
	if _feed == null:
		if _elapsed_s >= DISCOVERY_WAIT_S and _state != State.NO_CAMERA:
			_set_state(State.NO_CAMERA)
			_timer.wait_time = RETRY_INTERVAL_S
		return
	if _state == State.NO_CAMERA:
		# A camera was plugged in after the search gave up.
		_elapsed_s = 0.0
		_set_state(State.STARTING)
	if _frames == 0 and _elapsed_s >= BLOCKED_AFTER_S and _state == State.STARTING:
		_set_state(State.BLOCKED)
		_timer.wait_time = RETRY_INTERVAL_S
