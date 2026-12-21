extends Node
## One owner per touch index. No synthetic keyboard or mouse actions.

const JOYSTICK_TOUCH_MARGIN := 24.0

var hud
var owners: Dictionary = {}
var joystick_id := -1
var camera_id := -1
var camera_start := Vector2.ZERO
var camera_dragged := false
var pending_tap := false
var tap_pos := Vector2.ZERO

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if begin(event.index, event.position):
				get_viewport().set_input_as_handled()
		elif owners.has(event.index):
			end(event.index, event.position, event.canceled)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and owners.has(event.index):
		drag(event.index, event.position, event.relative)
		get_viewport().set_input_as_handled()

func begin(index: int, pos: Vector2) -> bool:
	if hud.menu_open or hud.is_top_control(pos) or owners.has(index):
		return false
	if not hud.safe_contains(pos):
		return false
	if hud.placement_key != "":
		owners[index] = "place"
		return true
	if get_tree().paused:
		return false
	if not Global.spectate_mode:
		if hud.hit(hud.joystick, pos, JOYSTICK_TOUCH_MARGIN):
			# Keep spare touches near the stick away from the camera until release.
			owners[index] = "ignored"
			if joystick_id == -1:
				joystick_id = index
				owners[index] = "move"
				update_joystick(pos)
			return true
		for key in hud.action_controls:
			if hud.hit(hud.action_controls[key], pos):
				owners[index] = key
				hud.activate_skill(key)
				return true
	if camera_id == -1:
		camera_id = index
		camera_start = pos
		camera_dragged = false
		owners[index] = "camera"
		return true
	return false

func drag(index: int, pos: Vector2, relative: Vector2) -> void:
	match owners.get(index, ""):
		"move":
			update_joystick(pos)
		"camera":
			if pos.distance_to(camera_start) / hud.ui_scale > 8.0:
				camera_dragged = true
			if camera_dragged:
				hud.movement.apply_touch_camera(relative / hud.ui_scale,
					float(hud.mobile_value("touch_sensitivity")), bool(hud.mobile_value("invert_touch_y")))

func end(index: int, pos: Vector2, canceled: bool = false) -> void:
	match owners.get(index, ""):
		"move":
			joystick_id = -1
			hud.joystick.set_direction(Vector2.ZERO)
			hud.movement.touch_move = Vector2.ZERO
		"camera":
			camera_id = -1
			if not canceled and not camera_dragged and pos.distance_to(camera_start) / hud.ui_scale <= 8.0:
				queue_tap(pos)
		"place":
			if not canceled:
				queue_tap(pos)
	owners.erase(index)

func update_joystick(pos: Vector2) -> void:
	var local: Vector2 = hud.joystick.get_global_transform_with_canvas().affine_inverse() * pos
	var raw: Vector2 = (local - hud.joystick.size * 0.5) / (hud.joystick.size.x * 0.5)
	hud.joystick.set_direction(raw.limit_length())
	# Original animation and movement expect the normalized eight directions.
	var result := Vector2.ZERO
	if raw.length() >= 0.20:
		var sector := roundf(raw.angle() / (PI / 4.0)) * (PI / 4.0)
		result = Vector2(roundf(cos(sector)), roundf(sin(sector))).normalized()
	hud.movement.touch_move = result

func queue_tap(pos: Vector2) -> void:
	tap_pos = pos
	pending_tap = true

func _physics_process(_delta: float) -> void:
	# Physics ray queries belong in the physics step (including paused placement).
	if pending_tap:
		pending_tap = false
		if not hud.menu_open:
			hud.ground_tap(tap_pos)

func release_all() -> void:
	owners.clear()
	joystick_id = -1
	camera_id = -1
	pending_tap = false
	if is_instance_valid(hud):
		if is_instance_valid(hud.joystick):
			hud.joystick.set_direction(Vector2.ZERO)
		if is_instance_valid(hud.movement):
			hud.movement.clear_touch_input()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		release_all()

func _exit_tree() -> void:
	release_all()
