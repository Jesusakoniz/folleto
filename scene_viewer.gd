extends Node3D

# ── Texturas normales (carga inmediata) ──────────
@export var texture_front: Texture2D
@export var texture_back: Texture2D

# ── Texturas HD (lazy load al hacer zoom) ────────
@export var texture_front_hd: Texture2D # deja vacío en Inspector
@export var texture_back_hd: Texture2D # deja vacío en Inspector
@export var hd_path_front: String = "res://textures/front_hd.png"
@export var hd_path_back: String = "res://textures/back_hd.png"

# ── URL del QR ───────────────────────────────────
@export var qr_url: String = "https://www.youtube.com/watch?v=imFmu1o2mXo&t=615s"

# ── Nodos ────────────────────────────────────────
@onready var front := $Front as Sprite3D
@onready var back := $Back as Sprite3D
@onready var camera := $Camera3D
@onready var qr_area := $Back/QRArea as Area3D
@onready var mobile_controls := get_node_or_null("CanvasLayer/Mobile Control") as Control
@onready var move_pad := get_node_or_null("CanvasLayer/Mobile Control/MovePad") as Control
@onready var move_knob := get_node_or_null("CanvasLayer/Mobile Control/MovePad/Knob") as Control
@onready var orbit_pad := get_node_or_null("CanvasLayer/Mobile Control/OrbitPad") as Control
@onready var orbit_knob := get_node_or_null("CanvasLayer/Mobile Control/OrbitPad/Knob") as Control
@onready var btn_zoom_in := get_node_or_null("CanvasLayer/Mobile Control/Actions/ZoomIn") as Button
@onready var btn_zoom_out := get_node_or_null("CanvasLayer/Mobile Control/Actions/ZoomOut") as Button
@onready var btn_reset := get_node_or_null("CanvasLayer/Mobile Control/Actions/Reset") as Button

# ── Cámara ───────────────────────────────────────
const CAM_DISTANCE := 5.0
const ORBIT_SPEED := 0.005
const MOVE_SPEED := 3.0
const ZOOM_SPEED := 0.5
const PITCH_MIN := -PI / 2.5
const PITCH_MAX := PI / 2.5
const ORBIT_TOUCH_SPEED := 1.8
const ZOOM_TOUCH_SPEED := 2.0
const STICK_DEADZONE := 0.12

# distancia a la que se activa la carga HD
const HD_TRIGGER_DIST := 2.5
const HD_LOAD_DELAY := 1.2
const SPRITE_SCALE := 0.75

var cam_yaw := 0.0
var cam_pitch := 0.0
var cam_dist := CAM_DISTANCE
var target_pos := Vector3.ZERO

# ── Estado lazy load ─────────────────────────────
var hd_loaded := false
var hd_loading := false # evita cargar dos veces
var hd_request_started := false
var hd_close_time := 0.0
var move_touch_id := -1
var orbit_touch_id := -1
var move_vec := Vector2.ZERO
var orbit_vec := Vector2.ZERO
const MOUSE_MOVE_ID := -100
const MOUSE_ORBIT_ID := -101

# ── Filtro de textura ────────────────────────────
# Cambia a LINEAR para arte no-pixel, NEAREST para pixel art
const TEX_FILTER = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
func _ready():
	_apply_texture(front, texture_front)
	_apply_texture(back, texture_back)
	back.rotation.y = PI
	front.scale = Vector3.ONE * SPRITE_SCALE
	back.scale = Vector3.ONE * SPRITE_SCALE

	# Mantiene el render propio de Sprite3D y solo ajusta el filtrado
	front.texture_filter = TEX_FILTER
	back.texture_filter = TEX_FILTER
	front.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	back.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED

	qr_area.input_ray_pickable = true
	qr_area.connect("input_event", _on_qr_clicked)
	if btn_reset:
		btn_reset.connect("pressed", _reset)
	_reset_joystick_visual(move_pad, move_knob)
	_reset_joystick_visual(orbit_pad, orbit_knob)
	_update_camera()
	_check_hd_load()

func _input(event: InputEvent) -> void:
	_on_mobile_controls_input(event)

func _apply_texture(sprite: Sprite3D, texture: Texture2D) -> void:
	sprite.texture = texture

# ── Input ────────────────────────────────────────
func _unhandled_input(event):
	if event is InputEventMouseMotion:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			cam_yaw -= event.relative.x * ORBIT_SPEED
			cam_pitch -= event.relative.y * ORBIT_SPEED
			cam_pitch = clamp(cam_pitch, PITCH_MIN, PITCH_MAX)
			_update_camera()

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = max(0.5, cam_dist - ZOOM_SPEED)
			_update_camera()
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = min(20.0, cam_dist + ZOOM_SPEED)
			_update_camera()

	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_R:
			_reset()

func _process(delta):
	var moved := false
	var cam_changed := false
	var dir := Vector3.ZERO

	var cam_forward = - camera.global_transform.basis.z
	var cam_right = camera.global_transform.basis.x
	cam_forward.y = 0
	cam_right.y = 0
	cam_forward = cam_forward.normalized()
	cam_right = cam_right.normalized()

	if Input.is_key_pressed(KEY_W):
		dir += cam_forward
		moved = true
	if Input.is_key_pressed(KEY_S):
		dir -= cam_forward
		moved = true
	if Input.is_key_pressed(KEY_A):
		dir -= cam_right
		moved = true
	if Input.is_key_pressed(KEY_D):
		dir += cam_right
		moved = true

	if move_vec.length() > STICK_DEADZONE:
		dir += cam_forward * (-move_vec.y)
		dir += cam_right * move_vec.x
		moved = true

	if orbit_vec.length() > STICK_DEADZONE:
		cam_yaw -= orbit_vec.x * ORBIT_TOUCH_SPEED * delta
		cam_pitch -= orbit_vec.y * ORBIT_TOUCH_SPEED * delta
		cam_pitch = clamp(cam_pitch, PITCH_MIN, PITCH_MAX)
		cam_changed = true

	if btn_zoom_in and btn_zoom_in.is_pressed():
		cam_dist = max(0.5, cam_dist - ZOOM_TOUCH_SPEED * delta)
		cam_changed = true
	if btn_zoom_out and btn_zoom_out.is_pressed():
		cam_dist = min(20.0, cam_dist + ZOOM_TOUCH_SPEED * delta)
		cam_changed = true

	if moved:
		target_pos += dir * MOVE_SPEED * delta
	if moved or cam_changed:
		_update_camera()

	if hd_loading:
		_poll_hd()
# ── Cámara orbital ───────────────────────────────
func _update_camera():
	var offset := Vector3(
		cam_dist * cos(cam_pitch) * sin(cam_yaw),
		cam_dist * sin(cam_pitch),
		cam_dist * cos(cam_pitch) * cos(cam_yaw)
	)
	camera.global_position = target_pos + offset
	camera.look_at(target_pos, Vector3.UP)

func _reset():
	cam_yaw = 0.0
	cam_pitch = 0.0
	cam_dist = CAM_DISTANCE
	target_pos = Vector3.ZERO
	_update_camera()

# ── Lazy load HD ─────────────────────────────────
func _check_hd_load():
	if hd_loaded or hd_loading:
		return
	if texture_front_hd and texture_back_hd:
		_apply_texture(front, texture_front_hd)
		_apply_texture(back, texture_back_hd)
		hd_loaded = true
		print("[PaperSprite] Texturas HD aplicadas desde Inspector.")
		return
	_load_hd_textures()

func _load_hd_textures():
	if hd_request_started:
		return
	hd_request_started = true
	hd_loading = true
	print("[PaperSprite] Cargando texturas HD...")

	# ResourceLoader.load_threaded_request carga sin bloquear el hilo principal
	ResourceLoader.load_threaded_request(hd_path_front)
	ResourceLoader.load_threaded_request(hd_path_back)

func _poll_hd():
	var status_f = ResourceLoader.load_threaded_get_status(hd_path_front)
	var status_b = ResourceLoader.load_threaded_get_status(hd_path_back)

	if status_f == ResourceLoader.THREAD_LOAD_LOADED and \
		status_b == ResourceLoader.THREAD_LOAD_LOADED:
		var hd_front = ResourceLoader.load_threaded_get(hd_path_front)
		var hd_back = ResourceLoader.load_threaded_get(hd_path_back)

		if hd_front:
			_apply_texture(front, hd_front)
		if hd_back:
			_apply_texture(back, hd_back)

		hd_loaded = true
		hd_loading = false
		print("[PaperSprite] Texturas HD aplicadas.")
		return

	if status_f == ResourceLoader.THREAD_LOAD_FAILED or status_b == ResourceLoader.THREAD_LOAD_FAILED:
		hd_loading = false
		push_error("[PaperSprite] Error cargando texturas HD.")

func _on_mobile_controls_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			if move_touch_id == -1 and _is_inside_pad(move_pad, event.position):
				move_touch_id = event.index
				_update_joystick_from_screen_pos(move_pad, move_knob, event.position, true)
				return
			if orbit_touch_id == -1 and _is_inside_pad(orbit_pad, event.position):
				orbit_touch_id = event.index
				_update_joystick_from_screen_pos(orbit_pad, orbit_knob, event.position, false)
				return
		else:
			if event.index == move_touch_id:
				move_touch_id = -1
				move_vec = Vector2.ZERO
				_reset_joystick_visual(move_pad, move_knob)
			if event.index == orbit_touch_id:
				orbit_touch_id = -1
				orbit_vec = Vector2.ZERO
				_reset_joystick_visual(orbit_pad, orbit_knob)

	if event is InputEventScreenDrag:
		if event.index == move_touch_id:
			_update_joystick_from_screen_pos(move_pad, move_knob, event.position, true)
		elif event.index == orbit_touch_id:
			_update_joystick_from_screen_pos(orbit_pad, orbit_knob, event.position, false)

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if move_touch_id == -1 and _is_inside_pad(move_pad, event.position):
				move_touch_id = MOUSE_MOVE_ID
				_update_joystick_from_screen_pos(move_pad, move_knob, event.position, true)
				get_viewport().set_input_as_handled()
				return
			if orbit_touch_id == -1 and _is_inside_pad(orbit_pad, event.position):
				orbit_touch_id = MOUSE_ORBIT_ID
				_update_joystick_from_screen_pos(orbit_pad, orbit_knob, event.position, false)
				get_viewport().set_input_as_handled()
				return
		else:
			if move_touch_id == MOUSE_MOVE_ID:
				move_touch_id = -1
				move_vec = Vector2.ZERO
				_reset_joystick_visual(move_pad, move_knob)
				get_viewport().set_input_as_handled()
			if orbit_touch_id == MOUSE_ORBIT_ID:
				orbit_touch_id = -1
				orbit_vec = Vector2.ZERO
				_reset_joystick_visual(orbit_pad, orbit_knob)
				get_viewport().set_input_as_handled()

	if event is InputEventMouseMotion:
		if move_touch_id == MOUSE_MOVE_ID:
			_update_joystick_from_screen_pos(move_pad, move_knob, event.position, true)
			get_viewport().set_input_as_handled()
		elif orbit_touch_id == MOUSE_ORBIT_ID:
			_update_joystick_from_screen_pos(orbit_pad, orbit_knob, event.position, false)
			get_viewport().set_input_as_handled()

func _is_inside_pad(pad: Control, screen_pos: Vector2) -> bool:
	if not pad:
		return false
	return pad.get_global_rect().has_point(screen_pos)

func _update_joystick_from_screen_pos(pad: Control, knob: Control, screen_pos: Vector2, is_move: bool) -> void:
	if not pad:
		return
	var rect := pad.get_global_rect()
	var center := rect.position + rect.size * 0.5
	var radius = min(rect.size.x, rect.size.y) * 0.34
	var delta := screen_pos - center
	var vec = delta / max(radius, 1.0)
	if vec.length() > 1.0:
		vec = vec.normalized()

	if is_move:
		move_vec = vec
	else:
		orbit_vec = vec

	if knob:
		var center_local := pad.size * 0.5
		var knob_offset = vec * radius
		knob.position = center_local + knob_offset - knob.size * 0.5

func _reset_joystick_visual(pad: Control, knob: Control) -> void:
	if not pad or not knob:
		return
	knob.position = pad.size * 0.5 - knob.size * 0.5

# ── QR click ─────────────────────────────────────
func _on_qr_clicked(camera_node, event, _position, _normal, _shape_idx):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		print("[PaperSprite] Abriendo URL: ", qr_url)
		OS.shell_open(qr_url)
	elif event is InputEventScreenTouch and event.pressed:
		print("[PaperSprite] Abriendo URL: ", qr_url)
		OS.shell_open(qr_url)
