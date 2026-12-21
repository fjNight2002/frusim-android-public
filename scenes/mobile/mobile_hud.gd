extends CanvasLayer
## Android-only presentation layer. All combat actions still belong to the
## original Player, ActionBar, encounter and Sequence.

const SETTINGS = preload("res://scenes/mobile/mobile_settings.gd")
const JOYSTICK = preload("res://scenes/mobile/mobile_joystick.gd")
const TOUCH = preload("res://scenes/mobile/mobile_touch.gd")
const INTERVENE_ICON = preload("res://scenes/mobile/intervene_icon.svg")
const ACTION_BUTTON = preload("res://scenes/ui/action_button.tscn")
const ZH = preload("res://scenes/mobile/mobile_zh.gd")
const GRAPHICS = preload("res://scenes/mobile/mobile_graphics.gd")
const PERFORMANCE = preload("res://scenes/mobile/mobile_performance.gd")
const BOSS_TARGET = preload("res://scenes/mobile/mobile_boss_target.gd")
const UI_HEIGHT := 460.0
const EDGE := 12.0
const TITLE_SCALE := 0.5
const UTILITY_WIDTH := 72.0
const UTILITY_HEIGHT := 36.4
const UTILITY_GAP := 4.0
const COMBAT_SIZE := 50.4
const COMBAT_GAP := 5.6
const CAMERA_WIDTH := 39.9
const CAMERA_HEIGHT := 33.6
const JOYSTICK_DIAMETER := 134.0

var sequence
var player
var movement
var waymark_controller
var touch
var settings
var graphics
var performance_panel
var boss_target
var boss_target_button: Button
var root: Control
var header: PanelContainer
var control_stack: GridContainer
var status: Label
var pause_button: Button
var reset_button: Button
var settings_button: Button
var auto_button: Button
var camera_bar: HBoxContainer
var joystick
var action_controls: Dictionary = {}
var action_sources: Dictionary = {}
var action_cooldowns: Dictionary = {}
var action_titles := {"sprint": "Sprint", "arms": "Anti-KB", "dash": "Dash", "intervene": "Intervene"}
var menu_open := false
var paused_before_menu := false
var placement_key := ""
var ui_scale := 1.0
var safe_rect := Rect2()
var logical_size := Vector2.ZERO
var hud_layers: Dictionary = {}
var old_touch_emulation := false
var old_mouse_emulation := true
var last_settings_tap := Vector4i()
var last_auto_tap := Vector4i()

func _ready() -> void:
	# Choose the packaged UI language; Chinese never depends on OEM fonts.
	TranslationServer.set_locale("zh_CN" if ZH.enabled() else "en")
	sequence = get_parent()
	player = get_tree().get_first_node_in_group("player")
	movement = player.player_movement_controller
	waymark_controller = sequence.get_node("WaymarkMenu").waymark_controller
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	# GUI uses Godot's touch-to-mouse emulation; combat uses raw touch events.
	old_touch_emulation = Input.emulate_touch_from_mouse
	old_mouse_emulation = Input.emulate_mouse_from_touch
	Input.emulate_mouse_from_touch = true
	if OS.get_name() != "Android":
		Input.emulate_touch_from_mouse = true
	for child in sequence.get_node("Buttons").get_children():
		if child is Control and child.name != "WatchHPLabel":
			child.hide()
	sequence.get_node("PauseMenu").hide()
	sequence.get_node("PauseMenu").set_process_input(false)
	sequence.get_node("ControlMenu").hide()
	sequence.get_node("ControlMenu").set_process_unhandled_input(false)
	var move_ui = sequence.get_node_or_null("Buttons/MoveUIResetButton")
	if move_ui:
		move_ui.set_process_unhandled_input(false)
	sequence.get_node("WaymarkMenu").hide()
	sequence.get_node("WaymarkMenu").set_process(false)
	var action_bar = sequence.get_node("ActionBar")
	action_bar.hide()
	var intervene := ACTION_BUTTON.instantiate() as ActionButton
	intervene.texture_normal = INTERVENE_ICON
	intervene.cooldown = 1.0
	intervene.try_activate = try_intervene
	intervene.hide()
	add_child(intervene)
	action_sources = {"sprint": action_bar.sprint_action_button,
		"arms": action_bar.arms_action_button, "dash": action_bar.dash_action_button,
		"intervene": intervene}
	for key in ["PartyList", "PlayerDebuffs", "CastBar", "EnmityCastBar", "FailList"]:
		var existing = sequence.get_node_or_null(key)
		if existing and existing.get_node_or_null("MarginContainer"):
			hud_layers[key] = existing.get_node("MarginContainer")
			hud_layers[key].minimum_size_changed.connect(layout_existing_hud, CONNECT_DEFERRED)
	for key in hud_layers:
		if hud_layers.has(key):
			localize_labels(hud_layers[key])
	var watch_label = sequence.get_node_or_null("Buttons/WatchHPLabel")
	if watch_label:
		watch_label.text = ZH.text(watch_label.text)
		ZH.use_font(watch_label)
	build_ui()
	get_viewport().size_changed.connect(layout)
	get_viewport().focus_exited.connect(touch.release_all)
	GameEvents.spectate_mode_changed.connect(on_mode_changed)
	layout()
	layout.call_deferred()
	on_mode_changed()

func style(color: Color, outline: Color, radius: int = 10, padding: int = 8) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = outline
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.content_margin_left = padding
	box.content_margin_right = padding
	box.content_margin_top = padding
	box.content_margin_bottom = padding
	return box

func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 18
	var font := ZH.bundled_font()
	if font != null:
		t.default_font = font
	t.set_stylebox("normal", "Button", style(Color(0.075, 0.14, 0.20, 0.96), Color(0.28, 0.43, 0.51)))
	t.set_stylebox("hover", "Button", style(Color(0.13, 0.26, 0.33), Color(0.44, 0.75, 0.87)))
	t.set_stylebox("pressed", "Button", style(Color(0.09, 0.37, 0.46), Color(0.42, 0.88, 0.98)))
	t.set_stylebox("disabled", "Button", style(Color(0.06, 0.10, 0.13, 0.85), Color(0.19, 0.24, 0.27)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PanelContainer", style(Color(0.035, 0.07, 0.11, 0.985), Color(0.23, 0.46, 0.58), 12, 12))
	t.set_color("font_color", "Button", Color(0.90, 0.97, 1.0))
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.56, 0.64, 0.68))
	t.set_color("font_color", "Label", Color(0.91, 0.96, 1.0))
	return t

func make_button(title: String, height: float = 52.0) -> Button:
	var button := Button.new()
	button.text = ZH.text(title)
	button.custom_minimum_size = Vector2(0, height)
	button.focus_mode = Control.FOCUS_NONE
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return button

func localize_labels(node: Node) -> void:
	# Only existing visual labels; no character/role names or encounter data.
	if node is Label:
		node.text = ZH.text(node.text)
		ZH.use_font(node)
	for child in node.get_children():
		localize_labels(child)

func make_utility_button(title: String) -> Button:
	var button := make_button(title, UTILITY_HEIGHT)
	button.custom_minimum_size.x = UTILITY_WIDTH
	# Keep almost the old font size in a 70%-sized control. Reduced padding
	# makes the whole label readable rather than shrinking it with the button.
	button.add_theme_font_size_override("font_size", 17)
	button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	compact_button_style(button, 3, 7)
	return button

func compact_button_style(button: Button, padding: int, radius: int) -> void:
	for state in ["normal", "hover", "pressed", "disabled"]:
		var box: StyleBoxFlat = root.theme.get_stylebox(state, "Button").duplicate()
		box.set_corner_radius_all(radius)
		box.content_margin_left = padding
		box.content_margin_right = padding
		box.content_margin_top = padding
		box.content_margin_bottom = padding
		button.add_theme_stylebox_override(state, box)

func make_action_icon(key: String) -> Button:
	var button := make_button("", 0.0)
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.tooltip_text = ZH.text(action_titles[key])
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	button.expand_icon = true
	button.icon = action_sources[key].texture_normal
	compact_button_style(button, 2, 6)
	if action_sources.has(key):
		# Preserve cooldown feedback without any permanent action-name text.
		var timer_label := Label.new()
		timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		timer_label.add_theme_font_size_override("font_size", 18)
		timer_label.add_theme_color_override("font_color", Color.WHITE)
		timer_label.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.08))
		timer_label.add_theme_constant_override("outline_size", 5)
		button.add_child(timer_label)
		timer_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		timer_label.hide()
		action_cooldowns[key] = timer_label
	return button

func build_ui() -> void:
	root = Control.new()
	root.name = "SafeArea"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = make_theme()
	add_child(root)
	header = PanelContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.scale = Vector2.ONE * TITLE_SCALE
	root.add_child(header)
	status = Label.new()
	status.clip_text = false
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_theme_font_size_override("font_size", 19)
	header.add_child(status)
	control_stack = GridContainer.new()
	control_stack.columns = 2
	control_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control_stack.add_theme_constant_override("h_separation", int(UTILITY_GAP))
	control_stack.add_theme_constant_override("v_separation", int(UTILITY_GAP))
	root.add_child(control_stack)
	auto_button = make_utility_button("Auto")
	auto_button.toggle_mode = true
	auto_button.tooltip_text = ZH.text("Spectate / AI-controlled practice")
	var active_style := style(Color(0.12, 0.48, 0.28, 0.97), Color(0.45, 0.96, 0.62), 7, 3)
	auto_button.add_theme_stylebox_override("pressed", active_style)
	auto_button.add_theme_stylebox_override("hover_pressed", active_style)
	auto_button.toggled.connect(on_auto_toggled)
	control_stack.add_child(auto_button)
	settings_button = make_utility_button("Settings")
	settings_button.pressed.connect(open_settings)
	control_stack.add_child(settings_button)
	pause_button = make_utility_button("Pause")
	pause_button.pressed.connect(toggle_pause)
	control_stack.add_child(pause_button)
	reset_button = make_utility_button("Restart")
	reset_button.pressed.connect(restart)
	control_stack.add_child(reset_button)
	header.minimum_size_changed.connect(layout_top_controls, CONNECT_DEFERRED)
	control_stack.minimum_size_changed.connect(layout_top_controls, CONNECT_DEFERRED)
	joystick = JOYSTICK.new()
	root.add_child(joystick)
	for key in action_titles:
		var button := make_action_icon(key)
		root.add_child(button)
		action_controls[key] = button
	camera_bar = HBoxContainer.new()
	camera_bar.add_theme_constant_override("separation", 4)
	camera_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(camera_bar)
	for entry in ["−", "+", "View"]:
		var button := make_button(entry, CAMERA_HEIGHT)
		button.custom_minimum_size.x = CAMERA_WIDTH
		button.add_theme_font_size_override("font_size", 15)
		button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		compact_button_style(button, 2, 7)
		camera_bar.add_child(button)
		if entry == "View":
			button.pressed.connect(movement.reset_camera)
		else:
			button.pressed.connect(movement.touch_zoom.bind(2.0 if entry == "−" else -2.0))
	boss_target = BOSS_TARGET.new()
	add_child(boss_target)
	boss_target.initialize(sequence)
	if boss_target.supported:
		boss_target_button = make_utility_button(ZH.ui("Switch target", "切换目标"))
		boss_target_button.tooltip_text = ZH.ui("Switch the displayed Boss target ring only", "切换显示的 Boss 目标环（仅显示）")
		boss_target_button.pressed.connect(switch_boss_target)
		boss_target_button.hide()
		root.add_child(boss_target_button)
	settings = SETTINGS.new()
	settings.hud = self
	root.add_child(settings)
	settings.initialize()
	graphics = GRAPHICS.new()
	add_child(graphics)
	graphics.initialize(sequence.party_controller.party, get_viewport(), sequence)
	performance_panel = PERFORMANCE.new()
	root.add_child(performance_panel)
	performance_panel.initialize(self, graphics)
	performance_panel.minimum_size_changed.connect(layout_performance, CONNECT_DEFERRED)
	apply_graphics_settings()
	touch = TOUCH.new()
	touch.hud = self
	add_child(touch)

func apply_graphics_settings() -> void:
	var config: Dictionary = SavedVariables.save_data["graphics"]
	var old_quality: int = graphics.quality
	graphics.apply_quality(int(config.get("quality", 2)))
	if old_quality != graphics.quality:
		performance_panel.reset_window()
	performance_panel.set_enabled(bool(config.get("performance_panel", false)))

func layout_performance() -> void:
	if not is_instance_valid(performance_panel) or not is_instance_valid(camera_bar):
		return
	# Container minimum size changes when the first metrics arrive or a long
	# measurement appears. Fit the full panel into the safe rectangle, with
	# room for the camera controls, rather than clipping its text.
	var panel_size: Vector2 = performance_panel.get_combined_minimum_size()
	panel_size.x = maxf(panel_size.x, 1.0)
	panel_size.y = maxf(panel_size.y, 1.0)
	performance_panel.size = panel_size
	var available := Vector2(maxf(1.0, logical_size.x - EDGE * 2.0),
		maxf(1.0, camera_bar.position.y - EDGE - 6.0))
	var factor := minf(1.0, minf(available.x / panel_size.x, available.y / panel_size.y))
	performance_panel.scale = Vector2.ONE * factor
	var extent := panel_size * factor
	performance_panel.position = Vector2((logical_size.x - extent.x) * 0.5,
		maxf(EDGE, camera_bar.position.y - extent.y - 6.0))

func mobile_value(key: String) -> Variant:
	return SavedVariables.save_data["mobile"][key]

func layout() -> void:
	if not is_instance_valid(root):
		return
	touch.release_all()
	var viewport_size := get_viewport().get_visible_rect().size
	safe_rect = Rect2(Vector2.ZERO, viewport_size)
	if OS.get_name() == "Android":
		var safe := DisplayServer.get_display_safe_area()
		var screen := Vector2(DisplayServer.screen_get_size())
		if safe.size.x > 0 and safe.size.y > 0 and screen.x > 0 and screen.y > 0:
			var ratio := viewport_size / screen
			var candidate := Rect2(Vector2(safe.position) * ratio, Vector2(safe.size) * ratio)
			safe_rect = safe_rect.intersection(candidate)
	if safe_rect.size.x < 300 or safe_rect.size.y < 200:
		safe_rect = Rect2(Vector2.ZERO, viewport_size)
	layout_for_rect(safe_rect)

func layout_for_rect(rect: Rect2) -> void:
	safe_rect = rect
	ui_scale = maxf(0.5, minf(safe_rect.size.y / UI_HEIGHT, safe_rect.size.x / 760.0))
	logical_size = safe_rect.size / ui_scale
	root.position = safe_rect.position
	root.scale = Vector2.ONE * ui_scale
	root.size = logical_size
	layout_top_controls()
	settings.position = Vector2(EDGE, EDGE)
	settings.size = logical_size - Vector2.ONE * EDGE * 2.0
	camera_bar.size = camera_bar.get_combined_minimum_size()
	camera_bar.position = Vector2((logical_size.x - camera_bar.size.x) * 0.5, logical_size.y - EDGE - camera_bar.size.y)
	layout_joystick()
	var button_size := action_button_size()
	for i in range(action_titles.size()):
		var key = action_titles.keys()[i]
		var button: Button = action_controls[key]
		button.size = Vector2.ONE * button_size
		button.position = Vector2(logical_size.x - EDGE - 2 * button_size - COMBAT_GAP + (i % 2) * (button_size + COMBAT_GAP),
			logical_size.y - EDGE - 2 * button_size - COMBAT_GAP + int(i / 2.0) * (button_size + COMBAT_GAP))
		button.modulate.a = clampf(float(mobile_value("touch_opacity")), 0.4, 1.0)
	layout_boss_target()
	joystick.modulate.a = clampf(float(mobile_value("touch_opacity")), 0.4, 1.0)
	layout_performance()
	layout_existing_hud()
	var watch = sequence.get_node_or_null("Buttons/WatchHPLabel")
	if watch:
		watch.set_anchors_preset(Control.PRESET_TOP_LEFT)
		watch.scale = Vector2.ONE * ui_scale
		watch.position = Vector2(safe_rect.get_center().x - watch.size.x * ui_scale * 0.5,
			safe_rect.position.y + 118 * ui_scale)

func layout_joystick() -> void:
	var left := EDGE + 16.0
	var bottom := logical_size.y - EDGE - 12.0
	var available_width := camera_bar.position.x - left - 8.0
	var diameter := JOYSTICK_DIAMETER * clampf(float(mobile_value("joystick_size")),
		SavedVariables.JOYSTICK_SCALE_MIN, SavedVariables.JOYSTICK_SCALE_MAX)
	diameter = maxf(1.0, minf(diameter, minf(available_width, bottom - EDGE)))
	# Reduce the inward offset first when the larger dial approaches the view buttons.
	var max_inset := maxf(0.0, minf(48.0, available_width - diameter))
	var inset := clampf(float(mobile_value("joystick_inset")), 0.0, max_inset)
	joystick.size = Vector2.ONE * diameter
	joystick.position = Vector2(left + inset, bottom - diameter)

func layout_top_controls() -> void:
	if not is_instance_valid(control_stack):
		return
	header.position = Vector2(EDGE, EDGE)
	header.size = header.get_combined_minimum_size()
	control_stack.size = control_stack.get_combined_minimum_size()
	control_stack.position = Vector2(logical_size.x - EDGE - control_stack.size.x, EDGE)
	layout_existing_hud.call_deferred()
	if OS.get_name() == "Android":
		publish_settings_tap.call_deferred()

func publish_settings_tap() -> void:
	# Debug/test automation can tap the real button center even with a
	# different display cutout or viewport scale.
	if not settings_button.is_visible_in_tree():
		return
	var geometry := button_tap_geometry(settings_button)
	if geometry != last_settings_tap:
		last_settings_tap = geometry
		print("FRU_MOBILE_SETTINGS_TAP ", geometry.x, " ", geometry.y, " ", geometry.z, " ", geometry.w)
	var auto_geometry := button_tap_geometry(auto_button)
	if auto_geometry != last_auto_tap:
		last_auto_tap = auto_geometry
		print("FRU_MOBILE_AUTO_TAP ", auto_geometry.x, " ", auto_geometry.y, " ", auto_geometry.z, " ", auto_geometry.w)

func button_tap_geometry(button: Button) -> Vector4i:
	var point := button.get_global_transform_with_canvas() * (button.size * 0.5)
	var viewport_size := get_viewport().get_visible_rect().size
	return Vector4i(roundi(point.x), roundi(point.y), roundi(viewport_size.x), roundi(viewport_size.y))

func layout_existing_hud() -> void:
	# No SavedVariables.ui_positions / ui_scales writes: desktop custom HUD stays intact.
	if safe_rect.size == Vector2.ZERO:
		return
	for key in hud_layers:
		var container: Control = hud_layers[key]
		if not is_instance_valid(container):
			continue
		var native_size := container.get_combined_minimum_size()
		if native_size.x <= 0 or native_size.y <= 0:
			native_size = container.size
		var factor := ui_scale * (0.64 if key == "PartyList" else 0.72)
		if key == "PlayerDebuffs":
			factor = ui_scale * 1.05
		if key == "PartyList":
			# Keep the original aura rows intact, extending toward the arena.
			# Even a user's enlarged joystick must not cover the last row.
			var party_top := header.position.y + header.size.y * TITLE_SCALE + 8.0
			var available_height: float = maxf(1.0, joystick.position.y - party_top - 8.0)
			factor = minf(factor, available_height * ui_scale / maxf(native_size.y, 1.0))
		var extent := native_size * factor
		var point := safe_rect.position + Vector2(EDGE, 72) * ui_scale
		match key:
			"PartyList":
				point = safe_rect.position + Vector2(EDGE, header.position.y + header.size.y * TITLE_SCALE + 8.0) * ui_scale
			"PlayerDebuffs":
				point = safe_rect.position + Vector2(EDGE, 72) * ui_scale
				point.x = safe_rect.get_center().x - extent.x * 0.5
			"CastBar":
				point = Vector2(safe_rect.get_center().x - extent.x * 0.5, safe_rect.end.y - 108.0 * ui_scale - extent.y)
			"EnmityCastBar":
				point = Vector2(safe_rect.get_center().x - extent.x * 0.5, safe_rect.end.y - 154.0 * ui_scale - extent.y)
			"FailList":
				point = Vector2(safe_rect.end.x - EDGE * ui_scale - extent.x,
					safe_rect.position.y + (control_stack.position.y + control_stack.size.y + 10.0) * ui_scale)
		container.set_anchors_preset(Control.PRESET_TOP_LEFT)
		if key == "PartyList" or key == "FailList":
			# These positions are expressed as the visible top-left corner.
			container.pivot_offset = Vector2.ZERO
		container.size = native_size
		container.position = point
		container.scale = Vector2.ONE * factor

func hit(control: Control, pos: Vector2, margin: float = 0.0) -> bool:
	var bounds := Rect2(Vector2.ZERO, control.size).grow(margin)
	return control.is_visible_in_tree() and bounds.has_point(control.get_global_transform_with_canvas().affine_inverse() * pos)

func safe_contains(pos: Vector2) -> bool:
	return safe_rect.has_point(pos)

func is_top_control(pos: Vector2) -> bool:
	return hit(header, pos) or hit(control_stack, pos) or hit(camera_bar, pos) or (is_instance_valid(boss_target_button) and hit(boss_target_button, pos))

func layout_boss_target() -> void:
	if not is_instance_valid(boss_target_button):
		return
	var minimum := boss_target_button.get_combined_minimum_size()
	var button_size := action_button_size()
	var grid_width := 2.0 * button_size + COMBAT_GAP
	boss_target_button.size = Vector2(maxf(grid_width, minimum.x), maxf(UTILITY_HEIGHT, minimum.y))
	# Align with the right edge of the two-by-two skill grid, just above it.
	# Keep this position stable when Auto temporarily hides the skill buttons.
	var y := logical_size.y - EDGE - grid_width - COMBAT_GAP - boss_target_button.size.y
	boss_target_button.position = Vector2(logical_size.x - EDGE - boss_target_button.size.x, maxf(EDGE, y))

func switch_boss_target() -> void:
	boss_target.switch_target()
	refresh_boss_target()

func refresh_boss_target() -> void:
	if not is_instance_valid(boss_target_button):
		return
	boss_target.tick()
	var show_button: bool = boss_target.available() and not menu_open and placement_key == ""
	if boss_target_button.visible != show_button:
		boss_target_button.visible = show_button
		layout_boss_target()
		layout_existing_hud()

func activate_skill(key: String) -> void:
	if action_sources.has(key) and is_instance_valid(player) and not get_tree().paused:
		action_sources[key]._on_pressed()

func action_button_size() -> float:
	return COMBAT_SIZE * SETTINGS.action_button_scale(float(mobile_value("button_scale")))

func try_intervene() -> bool:
	var destination: Variant = boss_target.intervene_destination(player.global_position)
	return destination != null and movement.intervene(destination)

func on_auto_toggled(enabled: bool) -> void:
	# Reuse the original scene's spectate control and gameplay signal.
	var source: CheckButton = sequence.get_node("Buttons/SpectateButton")
	if source.button_pressed != enabled:
		source.set_pressed_no_signal(enabled)
		source.pressed.emit()
		if OS.get_name() == "Android":
			print("FRU_MOBILE_AUTO_MODE ", "on" if Global.spectate_mode else "off")

func on_mode_changed() -> void:
	touch.release_all()
	auto_button.set_pressed_no_signal(Global.spectate_mode)
	var show_combat := not Global.spectate_mode and not menu_open and placement_key == ""
	joystick.visible = show_combat
	for button in action_controls.values():
		button.visible = show_combat
	refresh_boss_target()
	layout_boss_target()
	layout_existing_hud()
	update_status()

func update_status() -> void:
	if not status:
		return
	var index: int = SavedVariables.save_data["settings"]["selected_seq"]
	var name_text: String = ZH.module_name(clampi(index, 0, ZH.MODULE_NAMES.size() - 1))
	var next_status: String
	if placement_key != "":
		next_status = ZH.ui("Place ", "放置 ") + placement_key.trim_prefix("wm_").to_upper() + ZH.ui(": tap arena", ": 点击场地")
	else:
		next_status = name_text + "  ·  " + (ZH.ui("Auto", "自动演示") if Global.spectate_mode else ZH.ui("Practice ", "练习 ") + ZH.role(player.get_role()))
		if get_tree().paused:
			next_status += "  ·  " + ZH.text("Pause")
	if status.text != next_status:
		status.text = next_status
	var next_pause := ZH.text("Cancel") if placement_key != "" else (ZH.text("Resume") if get_tree().paused else ZH.text("Pause"))
	if pause_button.text != next_pause:
		pause_button.text = next_pause

func _process(_delta: float) -> void:
	refresh_boss_target()
	for key in action_sources:
		var source = action_sources[key]
		var button: Button = action_controls[key]
		var remaining: float = source.cooldown_timer.time_left
		var timer_label: Label = action_cooldowns[key]
		var timer_text := str(ceili(remaining)) if remaining > 0.0 else ""
		if timer_label.visible != (remaining > 0.0):
			timer_label.visible = remaining > 0.0
		if timer_label.text != timer_text:
			timer_label.text = timer_text
		var disabled: bool = source.disabled or get_tree().paused
		if button.disabled != disabled:
			button.disabled = disabled
	update_status()

func toggle_pause() -> void:
	if placement_key != "":
		cancel_placement()
		return
	if menu_open:
		return
	touch.release_all()
	get_tree().paused = not get_tree().paused

func open_settings() -> void:
	if menu_open:
		return
	cancel_placement()
	touch.release_all()
	paused_before_menu = get_tree().paused
	get_tree().paused = true
	menu_open = true
	performance_panel.update_visibility()
	settings.begin()
	header.hide()
	control_stack.hide()
	joystick.hide()
	camera_bar.hide()
	refresh_boss_target()
	for button in action_controls.values():
		button.hide()

func close_settings() -> void:
	if not menu_open:
		return
	settings.hide()
	menu_open = false
	performance_panel.update_visibility()
	get_tree().paused = paused_before_menu
	header.show()
	control_stack.show()
	camera_bar.show()
	on_mode_changed()

func restart() -> void:
	touch.release_all()
	placement_key = ""
	get_tree().paused = false
	# Let the viewport finish dispatching the touch before removing the scene.
	sequence.call_deferred("_on_reset_button_pressed")

func begin_placement(key: String) -> void:
	close_settings()
	touch.release_all()
	placement_key = key
	on_mode_changed()

func cancel_placement() -> void:
	placement_key = ""
	if is_instance_valid(touch):
		touch.release_all()
		if not menu_open:
			on_mode_changed()

func ground_tap(pos: Vector2) -> void:
	if not is_instance_valid(player):
		return
	if placement_key != "":
		var ray: Dictionary = player.get_camera().get_first_ray_collision_with_floor(pos)
		if not ray.is_empty():
			waymark_controller.move_waymark(placement_key, Vector2(ray["position"].x, ray["position"].z))
			cancel_placement()
	elif not get_tree().paused:
		if not boss_target.select_at(player.get_camera(), pos):
			player.handle_left_click(pos)

func handle_back() -> void:
	if menu_open:
		close_settings()
	elif placement_key != "":
		cancel_placement()
	else:
		open_settings()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and menu_open and settings.capture_key(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		handle_back()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause") and not menu_open:
		toggle_pause()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_instance_valid(settings):
		handle_back()

func _exit_tree() -> void:
	if is_instance_valid(touch):
		touch.release_all()
	if OS.get_name() != "Android":
		Input.emulate_touch_from_mouse = old_touch_emulation
	Input.emulate_mouse_from_touch = old_mouse_emulation
