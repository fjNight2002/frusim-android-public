extends PanelContainer
## Draft editor for the original controls. Only Apply emits their real signals.

const ZH = preload("res://scenes/mobile/mobile_zh.gd")
const CN_PUG_STRATEGIES = {
	"p2_lr_strat": 4,   # MMW (hexagram, independent post-tower positions)
	"p3_ur_strat": 2,   # Grey-9
	"p3_sa_strat": 4,   # HangingRabbit
	"p4_dd_strat": 5,   # MMW
	"p4_ct_strat": 2,   # MMW
	"p5_pr_strat": PRPos.Strategy.MMW,
	"p4_dd_dance_strat": 1, # Darkest Dance MT solo
	"p4_dd_am_strat": 1, # 7-1 MT solo
	"p4_ct_am_strat": 2, # 7-1 ST solo
	"p4_y_knockback": true,
	"p3_t1_bait": true
}

const CATEGORIES = ["Mechanic", "Role & party", "Strategy", "Touch & display", "Waymarks", "Keyboard"]
const LABELS = {
	"SequenceSelectButton": "Practice module", "SequenceSelectButton2": "Practice module",
	"RoleSelectButton": "Player role", "P5SubSequenceSelectButton": "Starting point",
	"DebuffSelectButton": "Debuff assignment", "StratSelectButton": "Strategy / priority",
	"AMSelectButton": "Auto-marker strategy", "DDSelectButton": "Darklit stack",
	"SwapSelectButton": "Apocalypse swap"
}
const MOBILE_DEFAULTS = {"joystick_size": SavedVariables.JOYSTICK_SCALE_MIN, "joystick_inset": 0.0,
	"button_scale": 1.0, "touch_opacity": 0.85, "touch_sensitivity": 1.0, "invert_touch_y": false}
const ACTION_SCALE_MIN := 1.0
const ACTION_SCALE_MAX := 1.5
const ACTION_SCALE_STEP := 0.05

static func action_button_scale(value: float) -> float:
	return clampf(snappedf(value, ACTION_SCALE_STEP), ACTION_SCALE_MIN, ACTION_SCALE_MAX)

var hud
var sources: Dictionary = {}
var values: Dictionary = {}
var mobile_draft: Dictionary = {}
var graphics_draft: Dictionary = {}
var desktop_draft: Dictionary = {}
var diamond_dust_draft: Dictionary = {}
var key_draft: Dictionary = {}
var party_order: Array = []
var player_top := true
var active_category := 0
var content: VBoxContainer
var scroll: ScrollContainer
var tabs: Array[Button] = []
var key_wait := ""
var key_label: Button
var group_count := 0

func initialize() -> void:
	for child in hud.sequence.get_node("Buttons").get_children():
		if child is OptionButton or child is CheckButton:
			sources[String(child.name)] = child
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var heading := Label.new()
	heading.text = ZH.text("Practice settings") + " · Android " + str(ProjectSettings.get_setting("application/config/version"))
	heading.add_theme_font_size_override("font_size", 24)
	body.add_child(heading)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 12)
	body.add_child(columns)
	var nav := VBoxContainer.new()
	nav.custom_minimum_size.x = 166
	nav.add_theme_constant_override("separation", 4)
	columns.add_child(nav)
	var group := ButtonGroup.new()
	for i in range(CATEGORIES.size()):
		var tab: Button = hud.make_button(CATEGORIES[i], 48)
		tab.toggle_mode = true
		tab.button_group = group
		tab.pressed.connect(select_category.bind(i))
		tabs.append(tab)
		nav.add_child(tab)
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	columns.add_child(scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	scroll.add_child(content)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	body.add_child(footer)
	for pair in [["Cancel", false], ["Apply", false], ["Apply & restart", true]]:
		var button: Button = hud.make_button(pair[0], 50)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		footer.add_child(button)
		if pair[0] == "Cancel":
			button.pressed.connect(hud.close_settings)
		else:
			button.pressed.connect(apply.bind(pair[1]))
	hide()

func begin() -> void:
	values.clear()
	for key in sources:
		var source = sources[key]
		if key.begins_with("SequenceSelect"):
			values[key] = source.get_selected_id()
		else:
			values[key] = source.selected if source is OptionButton else source.button_pressed
	mobile_draft = SavedVariables.save_data["mobile"].duplicate(true)
	mobile_draft["button_scale"] = action_button_scale(float(mobile_draft["button_scale"]))
	graphics_draft = SavedVariables.save_data["graphics"].duplicate(true)
	desktop_draft = {}
	for key in ["mouse_sens", "x_sens", "y_sens", "invert_y"]:
		desktop_draft[key] = SavedVariables.save_data["settings"][key]
	diamond_dust_draft = {}
	if SavedVariables.get_data("settings", "selected_seq") == Global.DIAMOND_DUST_MODULE:
		for key in ["p2_diamond_dust_kick", "p2_diamond_dust_force_stone"]:
			diamond_dust_draft[key] = SavedVariables.get_data("settings", key)
	key_draft = SavedVariables.get_keybinds().duplicate()
	party_order = SavedVariables.save_data["settings"]["pt_list_order"].duplicate()
	player_top = SavedVariables.save_data["settings"]["pt_list_player_top"]
	key_wait = ""
	select_category(active_category)
	show()

func clear_content() -> void:
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	key_wait = ""
	key_label = null
	group_count = 0

func select_category(index: int) -> void:
	active_category = index
	tabs[index].set_pressed_no_signal(true)
	clear_content()
	scroll.scroll_vertical = 0
	match index:
		0:
			note("Choose a module. Switching modules always starts a new encounter. Use Auto in the main HUD for spectate mode.")
			for key in sources:
				if key.begins_with("SequenceSelect") or key == "P5SubSequenceSelectButton":
					source_row(key)
		1:
			note("Role changes take effect after restart. Party list order updates immediately.")
			source_row("RoleSelectButton")
			var top_group := setting_group("player_top", ZH.ui("Player first", "自己置顶"), ZH.ui("Show your own role first in the party list.", "将自己的角色显示在小队列表首位。"))
			var top: Button = hud.make_button(ZH.ui("Player first: ", "自己置顶: ") + ZH.state(player_top))
			top.pressed.connect(func():
				player_top = not player_top
				top.text = ZH.ui("Player first: ", "自己置顶: ") + ZH.state(player_top))
			top_group.add_child(top)
			party_rows()
		2:
			if not diamond_dust_draft.is_empty():
				diamond_dust_rows()
			note(ZH.ui("Apply a full strategy preset or edit this mechanic. Strategy and debuff assignments usually require a restart; Hide Bots updates immediately.", "可一键应用全套打法，也可以单独修改当前机制。打法和状态点名通常重开后生效，隐藏AI队友立即生效。"))
			var preset_group := setting_group("cn_pug", ZH.ui("Chinese PF preset", "国服鸟野一套"),
				ZH.ui("P2 MMW hexagram / P3 UR Grey-9 / P3 SA HangingRabbit, T1 bait / P4 DD MMW, dance T1 solo, 7-1 T1 solo / P4 CT MMW, 7-1 T2 solo, Y knockback / P5 MMW Towers. Saves the preset options and discards other unapplied edits.", "P2 MMW 六芒星 / P3 一运 灰9 / P3 二运 上吊兔子、MT引导 / P4 一运 MMW、真夜舞蹈MT单吃、死亡轮回7-1 MT单吃 / P4 二运 MMW、死亡轮回7-1 ST单吃、Y字击退 / P5 MMW 塔。应用预设并取消其他未应用编辑。"))
			if is_cn_pug_selected():
				note(ZH.ui("Chinese PF preset is active.", "当前已应用国服鸟野一套。"), preset_group)
			var preset_button: Button = hud.make_button(ZH.ui("Apply Chinese PF preset & restart", "一键应用国服鸟野一套并重开"), 52)
			preset_button.pressed.connect(apply_cn_pug)
			preset_group.add_child(preset_button)
			for key in sources:
				if not (key.begins_with("SequenceSelect") or key in ["RoleSelectButton", "SpectateButton", "P5SubSequenceSelectButton"]):
					source_row(key)
		3:
			graphics_rows()
			note("Touch controls use independent mobile settings. Tap − / + to adjust.")
			stepper(mobile_draft, "joystick_size", "Joystick size",
				SavedVariables.JOYSTICK_SCALE_MIN, SavedVariables.JOYSTICK_SCALE_MAX, 0.1)
			stepper(mobile_draft, "joystick_inset", "Joystick inward offset", 0.0, 48.0, 8.0)
			stepper(mobile_draft, "button_scale", "Action button size", ACTION_SCALE_MIN, ACTION_SCALE_MAX, ACTION_SCALE_STEP)
			stepper(mobile_draft, "touch_opacity", "Control opacity", 0.4, 1.0, 0.1)
			stepper(mobile_draft, "touch_sensitivity", "Camera sensitivity", 0.4, 2.5, 0.1)
			toggle_row(mobile_draft, "invert_touch_y", "Invert touch vertical axis")
			var defaults: Button = hud.make_button("Reset touch layout")
			defaults.pressed.connect(func():
				mobile_draft = MOBILE_DEFAULTS.duplicate()
				select_category(3))
			setting_group("reset_touch", ZH.ui("Reset defaults", "恢复默认")).add_child(defaults)
		4:
			waymark_rows()
		5:
			note("External keyboard / controller options. Tap a key binding and press a physical key.")
			for key in key_draft:
				var binding_group := setting_group(key, ZH.text(key))
				var button: Button = hud.make_button(OS.get_keycode_string(key_draft[key]))
				button.pressed.connect(wait_for_key.bind(key, button))
				binding_group.add_child(button)
			stepper(desktop_draft, "mouse_sens", "Mouse sensitivity", 0.4, 2.5, 0.01)
			stepper(desktop_draft, "x_sens", "Controller horizontal", 0.5, 1.5, 0.01)
			stepper(desktop_draft, "y_sens", "Controller vertical", 0.5, 1.5, 0.01)
			toggle_row(desktop_draft, "invert_y", "Invert controller vertical axis")

func note(message: String, parent: VBoxContainer = null) -> void:
	var label := Label.new()
	label.text = ZH.text(message)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.72, 0.83, 0.89))
	(content if parent == null else parent).add_child(label)

func setting_group(id: String, title: String, description: String = "") -> VBoxContainer:
	# Every setting is a distinct block. Titles and explanatory text always
	# precede controls; a visible separator isolates adjacent blocks.
	if group_count > 0:
		var separator := HSeparator.new()
		separator.custom_minimum_size.y = 10
		var line_style := StyleBoxLine.new()
		line_style.color = Color(0.32, 0.49, 0.58, 0.95)
		line_style.thickness = 2
		separator.add_theme_stylebox_override("separator", line_style)
		content.add_child(separator)
	group_count += 1
	var block := VBoxContainer.new()
	block.set_meta("setting_id", id)
	block.add_theme_constant_override("separation", 6)
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(block)
	var heading := Label.new()
	heading.text = ZH.text(title)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.add_theme_font_size_override("font_size", 19)
	block.add_child(heading)
	if not description.is_empty():
		note(description, block)
	return block

func source_row(key: String) -> void:
	if not sources.has(key):
		return
	var source = sources[key]
	if source is OptionButton:
		var title: String = LABELS.get(key, key)
		var label_node = source.get_node_or_null("Label")
		if label_node is Label and not label_node.text.strip_edges().is_empty():
			title = label_node.text.strip_edges()
		var description: String = ""
		if key == "StratSelectButton":
			description = ZH.ui("Choose the strategy and priorities for this mechanic. Applies after restart.", "选择本机制的跑法和优先级，重开后生效。")
		elif key == "P5PRStratSelectButton":
			description = ZH.ui("In MMW Towers, H1/H2 take the first tower, M1/M2 go left, and R1/R2 go right. Applies after restart.", "MMW 塔以一塔为 6 点。H1/H2 踩一塔，D1/D2 左，D3/D4 右。重开后生效。")
		elif key == "AMSelectButton":
			description = ZH.ui("Choose the Akh Morn stack strategy.", "选择死亡轮回的分摊方式。")
		elif key == "SwapSelectButton":
			description = ZH.ui("Choose the Apocalypse spread and swap strategy.", "选择天启的分散站位与换位方案。")
		elif key == "DebuffSelectButton":
			description = ZH.ui("Choose your practice debuff or use a random assignment.", "选择自己练习的状态点名，或使用随机点名。")
		var block := setting_group(key, title, description)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		block.add_child(grid)
		var group := ButtonGroup.new()
		for i in range(source.item_count):
			var title_text: String = source.get_item_text(i)
			var value: int = source.get_item_id(i) if key.begins_with("SequenceSelect") else i
			if key.begins_with("SequenceSelect") and value < ZH.MODULE_NAMES.size():
				title_text = ZH.module_name(value)
			var button: Button = hud.make_button(title_text, 50)
			button.toggle_mode = true
			button.button_group = group
			button.button_pressed = values[key] == value
			button.disabled = source.disabled or source.is_item_disabled(i)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.pressed.connect(set_source_value.bind(key, value))
			grid.add_child(button)
	else:
		var description: String = ""
		if key == "YKnockbackButton":
			description = ZH.ui("Use Y-shaped knockback positions. Applies after restart.", "使用 Y 字击退站位，重开后生效。")
		elif not source.tooltip_text.is_empty():
			description = source.tooltip_text
		var button: Button = toggle_row(values, key, source.text, description)
		button.disabled = source.disabled

func set_source_value(key: String, value: Variant) -> void:
	values[key] = value

func diamond_dust_rows() -> void:
	var key := "p2_diamond_dust_kick"
	var block := setting_group(key, ZH.ui("Diamond Dust kick", "钻石星尘回旋踢"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	block.add_child(row)
	var group := ButtonGroup.new()
	var choices := [ZH.ui("Random", "随机"), ZH.ui("Always Axe Kick", "必定出钢铁"),
		ZH.ui("Always Scythe Kick", "必定出月环")]
	for index in range(choices.size()):
		var button: Button = hud.make_button(choices[index], 50)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = diamond_dust_draft[key] == index
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): diamond_dust_draft[key] = index)
		row.add_child(button)
	toggle_row(diamond_dust_draft, "p2_diamond_dust_force_stone",
		ZH.ui("Always bait Frigid Stone", "必定放冰花"),
		ZH.ui("Your role group always receives the four ice markers.", "每次由自己所在的职能组四人放冰花。"))

func toggle_row(draft: Dictionary, key: String, title: String, description: String = "") -> Button:
	var localized_title := ZH.text(title)
	var block := setting_group(key, localized_title, description)
	var button: Button = hud.make_button(localized_title + "  ·  " + ZH.state(bool(draft[key])))
	button.pressed.connect(func():
		draft[key] = not draft[key]
		button.text = localized_title + "  ·  " + ZH.state(bool(draft[key])))
	block.add_child(button)
	return button

func graphics_rows() -> void:
	var block := setting_group("graphics_quality", ZH.ui("Graphics quality", "画质"), ZH.ui("Original: 100% resolution and original detail. High: 90%, lighter party and P2 arena geometry. Medium: 80%, stronger party LOD. Low: 65%, simplified party with role labels and facing. Low also simplifies bosses and hourglass frames. Mechanic cues and judgement stay unchanged.", "原始：100% 渲染和原始画质。高：90% 渲染、适度人物 LOD 和轻量 P2 场地。中：80% 渲染、更积极的人物 LOD。低：65% 渲染、简化小队外观（保留角色标识和朝向）。低画质另简化 Boss 和沙漏灯框，保留机制提示与判定。"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	block.add_child(row)
	var group := ButtonGroup.new()
	for index in range(4):
		var button: Button = hud.make_button([ZH.ui("Original", "原始"), ZH.ui("High", "高"), ZH.ui("Medium", "中（推荐）"), ZH.ui("Low", "低")][index], 52)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = int(graphics_draft["quality"]) == index
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(set_graphics_quality.bind(index))
		row.add_child(button)
	toggle_row(graphics_draft, "performance_panel", ZH.ui("Developer performance panel", "开发者性能面板"), ZH.ui("Show FPS, frame times, draw calls, processing/render times and 3D scale. Samples are recorded every second only when enabled.", "开关 FPS、滚动帧时间、Draw Calls、Process / Physics、渲染耗时和 3D 渲染比例。开启时按秒记录诊断样本；关闭不采样。"))
	var copy_block := setting_group("performance_report", ZH.ui("Performance diagnostics", "性能诊断"), ZH.ui("Play or watch Auto for 30 seconds, then reopen settings to copy device data and the latest 30 samples. Send the report to the developer for comparison.", "在练习或 Auto 演示中观察约 30 秒，再打开设置复制本机设备信息和最近 30 个每秒样本。可以直接发给开发者进行设备对比。"))
	var copy_button: Button = hud.make_button(ZH.ui("Copy performance report", "复制性能报告"))
	copy_button.pressed.connect(func():
		DisplayServer.clipboard_set(hud.performance_panel.report())
		copy_button.text = ZH.ui("Performance report copied", "已复制性能报告"))
	copy_block.add_child(copy_button)

func set_graphics_quality(value: int) -> void:
	graphics_draft["quality"] = value

func stepper(draft: Dictionary, key: String, title: String, low: float, high: float, step: float) -> void:
	var block := setting_group(key, title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	block.add_child(row)
	var minus: Button = hud.make_button("−")
	minus.custom_minimum_size.x = 54
	row.add_child(minus)
	var value := Label.new()
	value.custom_minimum_size.x = 62
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.text = "%.2f" % float(draft[key])
	row.add_child(value)
	var plus: Button = hud.make_button("+")
	plus.custom_minimum_size.x = 54
	row.add_child(plus)
	minus.pressed.connect(adjust.bind(draft, key, -step, low, high, value))
	plus.pressed.connect(adjust.bind(draft, key, step, low, high, value))

func adjust(draft: Dictionary, key: String, delta: float, low: float, high: float, label: Label) -> void:
	draft[key] = clampf(float(draft[key]) + delta, low, high)
	label.text = "%.2f" % float(draft[key])

func party_rows() -> void:
	var block := setting_group("party_order", "Party list order")
	for i in range(party_order.size()):
		var row := HBoxContainer.new()
		block.add_child(row)
		var label := Label.new()
		label.text = "%d. %s" % [i + 1, ZH.role(party_order[i])]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		for delta in [-1, 1]:
			var button: Button = hud.make_button("Up" if delta < 0 else "Down")
			button.custom_minimum_size.x = 72
			button.disabled = i + delta < 0 or i + delta >= party_order.size()
			button.pressed.connect(move_role.bind(i, delta))
			row.add_child(button)
	var reset: Button = hud.make_button("Default party order")
	reset.pressed.connect(func():
		party_order = ["t1", "t2", "h1", "h2", "m1", "m2", "r1", "r2"]
		player_top = true
		select_category(1))
	block.add_child(reset)

func move_role(index: int, delta: int) -> void:
	var role = party_order.pop_at(index)
	party_order.insert(index + delta, role)
	var old_scroll := scroll.scroll_vertical
	select_category(1)
	scroll.set_deferred("scroll_vertical", old_scroll)

func wait_for_key(key: String, button: Button) -> void:
	if key_wait != "":
		return
	key_wait = key
	key_label = button
	button.text = ZH.text("Press physical key…")

func capture_key(event: InputEventKey) -> bool:
	if key_wait == "" or not event.pressed or event.echo:
		return false
	var code := event.get_keycode_with_modifiers()
	if code in [KEY_SHIFT, KEY_CTRL, KEY_ALT] and key_wait != "move_ui":
		return true
	key_draft[key_wait] = code
	key_label.text = OS.get_keycode_string(code)
	key_wait = ""
	return true

func waymark_rows() -> void:
	note("Waymark commands act immediately. Place closes this menu and discards unapplied settings; tap the ground after choosing a marker.")
	var controller = hud.waymark_controller
	var loads := setting_group("waymark_load", ZH.ui("Load waymarks", "加载场地标点"))
	for i in range(5):
		var button: Button = hud.make_button(ZH.ui("Load preset ", "加载预设 ") + str(i + 1) if i < 3 else ZH.ui("Load custom ", "加载自定义 ") + str(i - 2))
		button.pressed.connect(controller.set_preset_markers.bind(i))
		loads.add_child(button)
	var saves := setting_group("waymark_save", ZH.ui("Save custom waymarks", "保存自定义标点"))
	for i in [3, 4]:
		var button: Button = hud.make_button(ZH.ui("Save custom ", "保存自定义 ") + str(i - 2))
		button.pressed.connect(controller.save_custom_preset.bind(i))
		saves.add_child(button)
	var clear_all: Button = hud.make_button("Clear all waymarks")
	clear_all.pressed.connect(controller.clear_all_wm)
	setting_group("waymark_clear", ZH.ui("Clear waymarks", "清除标点")).add_child(clear_all)
	for mark in ["A", "B", "C", "D", "1", "2", "3", "4"]:
		var row := HBoxContainer.new()
		setting_group("waymark_" + String(mark), ZH.ui("Waymark ", "标点 ") + String(mark)).add_child(row)
		var key: String = "wm_" + String(mark).to_lower()
		var place: Button = hud.make_button(ZH.ui("Place ", "放置 ") + mark)
		place.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		place.pressed.connect(hud.begin_placement.bind(key))
		row.add_child(place)
		var clear: Button = hud.make_button(ZH.ui("Clear ", "清除 ") + mark)
		clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		clear.pressed.connect(controller.clear_wm.bind(key))
		row.add_child(clear)

func save_draft(section: String, draft: Dictionary) -> void:
	for key in draft:
		if SavedVariables.save_data[section].get(key) != draft[key]:
			GameEvents.emit_variable_saved(section, key, draft[key])

func is_cn_pug_selected() -> bool:
	for key in CN_PUG_STRATEGIES:
		if SavedVariables.save_data["settings"].get(key) != CN_PUG_STRATEGIES[key]:
			return false
	return true

func apply_cn_pug() -> void:
	# This is an explicit one-click preset action, not an edit of the
	# current module alone. Leave role, forced debuffs and P5 checkpoint alone.
	save_draft("settings", CN_PUG_STRATEGIES)
	hud.close_settings()
	hud.restart()

func apply(restart: bool) -> void:
	key_wait = ""
	var selector: OptionButton
	for key in sources:
		var source = sources[key]
		if key.begins_with("SequenceSelect"):
			selector = source
			continue
		if source is OptionButton and source.selected != values[key]:
			source.select(values[key])
			source.item_selected.emit(values[key])
		elif source is CheckButton and source.button_pressed != values[key]:
			source.set_pressed_no_signal(values[key])
			source.pressed.emit()
	save_draft("mobile", mobile_draft)
	save_draft("graphics", graphics_draft)
	save_draft("settings", desktop_draft)
	save_draft("settings", diamond_dust_draft)
	save_draft("keybinds", key_draft)
	var order_menu = hud.sequence.get_node("ControlMenu").party_order_margin_container
	if order_menu.party_keys != party_order or order_menu.player_top != player_top:
		order_menu.party_keys = party_order.duplicate()
		order_menu.player_top = player_top
		order_menu.player_top_button.set_pressed_no_signal(player_top)
		order_menu.order_containers()
		order_menu.save_lineup()
		GameEvents.emit_variable_saved("settings", "pt_list_player_top", player_top)
	var change_module: bool = is_instance_valid(selector) and selector.get_selected_id() != int(values[String(selector.name)])
	hud.close_settings()
	hud.apply_graphics_settings()
	hud.layout()
	if change_module:
		get_tree().paused = false
		selector.select(selector.get_item_index(values[String(selector.name)]))
		# A module change removes the controls that are still handling this tap.
		selector.call_deferred("emit_signal", "item_selected", selector.selected)
	elif restart:
		hud.restart()
