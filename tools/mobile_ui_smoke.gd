extends SceneTree
## Run only with -- --mobile-ui --mobile-ui-smoke. No user config writes.

const SCENES = [
	"res://scenes/p2/p2_lr_main.tscn",
	"res://scenes/p3/p3_ur_main.tscn",
	"res://scenes/p3/p3_apoc_main.tscn",
	"res://scenes/p4/p4_dd_main.tscn",
	"res://scenes/p4/p4_ct_main.tscn",
	"res://scenes/p5/p5_main.tscn"
]
const PUG_KEYS = ["p2_lr_strat", "p3_ur_strat", "p3_sa_strat", "p4_dd_strat", "p4_ct_strat"]
const PUG_VALUES = [4, 2, 4, 5, 2]
const PUG_EXTRA = {"p4_dd_dance_strat": 1, "p4_dd_am_strat": 1, "p4_ct_am_strat": 2, "p4_y_knockback": true, "p3_t1_bait": true, "p5_pr_strat": 1}
const PUG_SEQUENCE_NODES = ["LightRampSeq", "UltRelativitySeq", "ApocSeq", "DarklitSeq", "CrystalTimeSeq"]
const ZH = preload("res://scenes/mobile/mobile_zh.gd")
var failures := 0
var saved
var globals

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, description: String) -> void:
	if not condition:
		push_error("MOBILE_SMOKE_FAIL: " + description)
		failures += 1
	else:
		print("PASS: ", description)

func frames(count: int) -> void:
	for i in range(count):
		await process_frame

func load_module(index: int) -> void:
	paused = false
	globals.spectate_mode = false
	saved.save_data["settings"]["selected_seq"] = index
	check(change_scene_to_file(SCENES[index]) == OK, "load module " + str(index))
	await frames(5)

func center(control: Control) -> Vector2:
	return control.get_global_transform_with_canvas() * (control.size * 0.5)

func check_bounds(control: Control, hud, description: String) -> void:
	var transform := control.get_global_transform_with_canvas()
	var a := transform * Vector2.ZERO
	var b := transform * control.size
	check(hud.safe_rect.grow(2.0).encloses(Rect2(a, b - a)), description)

func run() -> void:
	if not OS.get_cmdline_user_args().has("--mobile-ui-smoke"):
		push_error("Missing --mobile-ui-smoke")
		quit(2)
		return
	await process_frame
	saved = root.get_node("SavedVariables")
	globals = root.get_node("Global")
	saved.save_data["settings"]["player_role"] = 0
	saved.save_data["graphics"]["quality"] = 2
	saved.save_data["graphics"]["performance_panel"] = false
	globals.p5_selected_seq = 0
	for key in PUG_KEYS:
		saved.save_data["settings"][key] = 0
	saved.save_data["settings"]["p4_dd_am_strat"] = 0
	saved.save_data["settings"]["p4_dd_dance_strat"] = 0
	saved.save_data["settings"]["p4_ct_am_strat"] = 0
	saved.save_data["settings"]["p4_y_knockback"] = false
	saved.save_data["settings"]["p3_t1_bait"] = false
	saved.save_data["settings"]["p5_pr_strat"] = 0
	globals.p3_t1_bait = false
	# Reuse the existing regression functions for routine small changes;
	# leave the full cross-module strategy flow for explicit release tests.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--focus="):
			await run_focused(arg.trim_prefix("--focus="))
			print("MOBILE_UI_SMOKE_OK" if failures == 0 else "MOBILE_UI_SMOKE_FAILED: " + str(failures))
			quit(0 if failures == 0 else 1)
			return
	check(ZH.text("7-1 (T1)") == ZH.ui("7-1 (T1)", "7-1(MT单吃)") and ZH.text("Mami (EU)") == ZH.ui("Mami (EU)", "Mami(欧服)"), "localized strategy labels")
	check(ZH.safe_punctuation("（ＡＢＣ）：１２！") == "(ABC):12!", "full-width ASCII block normalized")
	for i in range(SCENES.size()):
		await load_module(i)
		var hud = current_scene.get_node_or_null("MobileHUD")
		check(is_instance_valid(hud), "mobile HUD " + str(i))
		if not is_instance_valid(hud):
			continue
		check(hud.settings.sources.size() >= 4, "settings mapped " + str(i))
		check(hud.settings_button.text == ZH.ui("Settings", "设置") and hud.reset_button.text == ZH.ui("Restart", "重开"), "localized mobile utility text")
		check(hud.status.text.begins_with(ZH.module_name(i)), "localized mechanism title")
		check_language_text(hud.status.text)
		check(hud.settings.tabs[2].text == ZH.ui("Strategy", "打法配置"), "localized strategy tab")
		if ZH.enabled():
			var font := ZH.bundled_font()
			check(font != null and not font.allow_system_fallback and hud.root.theme.default_font == font, "Chinese UI uses packaged font without system fallback")
		for key in hud.settings.sources:
			if key.begins_with("SequenceSelect"):
				var selector: OptionButton = hud.settings.sources[key]
				var ids: Array[int] = []
				for index in range(selector.item_count):
					ids.append(selector.get_item_id(index))
				check(ids == [6, 0, 1, 2, 3, 4, 5] and selector.get_selected_id() == i,
					"Diamond Dust is first and all seven saved module IDs match their entries")
		for child in current_scene.get_node("Buttons").get_children():
			if child is OptionButton or child is CheckButton:
				check(hud.settings.sources.has(String(child.name)) and not child.visible, "source preserved and mapped: " + String(child.name))
		hud.open_settings()
		await frames(2)
		check(paused and hud.menu_open and not hud.joystick.visible, "settings pauses and hides controls")
		for category in range(hud.settings.CATEGORIES.size()):
			hud.settings.select_category(category)
			await frames(2)
			check(hud.settings.content.get_child_count() > 0, "category " + str(category))
			check_setting_groups(hud.settings.content)
		hud.handle_back()
		check(not paused and not hud.menu_open, "back cancels and resumes")
		await test_graphics(hud)
		test_boss_target(hud, i)
		if i == 0:
			var cast_bar = current_scene.get_node("CastBar")
			cast_bar.cast("Light Rampant", 0.1)
			check(cast_bar.label.text == ZH.ui("Light Rampant", "光之失控"), "localized cast bar text")
			check_language_text(cast_bar.label.text)
			if ZH.enabled():
				check(cast_bar.label.get_theme_font("font") == ZH.bundled_font(), "cast bar uses bundled Chinese font")
				check(cast_bar.label.label_settings == null or cast_bar.label.label_settings.font == ZH.bundled_font(), "cast bar LabelSettings cannot override bundled font")
			await frames(10)
			var fail_list = current_scene.get_node("FailList")
			fail_list.add_fail("Too many players soaked tower.")
			check(fail_list.v_box_container.get_child(-1).text == ZH.ui("Too many players soaked tower.", "踩塔人数过多。"), "localized mechanic failure text")
			check_language_text(fail_list.v_box_container.get_child(-1).text)
			if ZH.enabled():
				check(fail_list.v_box_container.get_child(-1).get_theme_font("font") == ZH.bundled_font(), "failure message uses bundled Chinese font")
				var failure_label: Label = fail_list.v_box_container.get_child(-1)
				check(failure_label.label_settings == null or failure_label.label_settings.font == ZH.bundled_font(), "failure LabelSettings cannot override bundled font")
			fail_list.clear_list()
			await test_input(hud)
			await test_layout(hud)
			var old_sensitivity: float = saved.save_data["mobile"]["touch_sensitivity"]
			hud.open_settings()
			hud.settings.mobile_draft["touch_sensitivity"] = 1.6
			hud.close_settings()
			check(saved.save_data["mobile"]["touch_sensitivity"] == old_sensitivity, "touch setting cancel")
			hud.open_settings()
			hud.settings.mobile_draft["touch_sensitivity"] = 1.6
			hud.settings.apply(false)
			check(saved.config_file.get_value("mobile", "touch_sensitivity") == 1.6, "touch setting uses persisted config plumbing")
			# One click persists the preset across all six modules.
			var old_swap: int = saved.save_data["settings"]["p3_sa_swap"]
			globals.p5_selected_seq = 2
			hud.open_settings()
			hud.settings.select_category(2)
			hud.settings.apply_cn_pug()
			await frames(6)
			hud = current_scene.get_node("MobileHUD")
			for j in range(PUG_KEYS.size()):
				check(saved.config_file.get_value("settings", PUG_KEYS[j]) == PUG_VALUES[j], "野一套 saved " + PUG_KEYS[j])
			for key in PUG_EXTRA:
				check(saved.config_file.get_value("settings", key) == PUG_EXTRA[key], "国服鸟野一套 saved " + key)
			check(hud.settings.is_cn_pug_selected(), "国服鸟野一套 active selection")
			check(globals.p3_t1_bait, "presets update MT bait global immediately")
			check(saved.save_data["settings"]["p3_sa_swap"] == old_swap and globals.p5_selected_seq == 2, "国服鸟野一套 preserves unrelated options and P5 starting point")
			globals.p5_selected_seq = 0
		if i < PUG_KEYS.size():
			var seq = current_scene.get_node("EncounterController/" + PUG_SEQUENCE_NODES[i])
			var actual_strategy: int = seq.selected_strat if i == 1 else seq.strat
			check(actual_strategy == PUG_VALUES[i] and hud.settings.sources["StratSelectButton"].selected == PUG_VALUES[i], "野一套 applied to original mechanism " + str(i))
			if i == 0:
				test_mmw(seq)
			elif i == 2:
				check(hud.settings.sources["TankBaitButton"].button_pressed and globals.p3_t1_bait, "P3.2 MT bait selected")
				hud.open_settings()
				hud.settings.values["TankBaitButton"] = false
				hud.settings.apply(false)
				check(not globals.p3_t1_bait and not saved.config_file.get_value("settings", "p3_t1_bait"), "manual MT bait off persists")
				hud.open_settings()
				hud.settings.values["TankBaitButton"] = true
				hud.settings.apply(false)
				check(globals.p3_t1_bait and saved.config_file.get_value("settings", "p3_t1_bait"), "manual MT bait on persists")
			elif i == 3 or i == 4:
				check_p4_preset_routes(hud, i)
		if i == 1:
			hud.open_settings()
			hud.settings.values["RoleSelectButton"] = 1
			hud.settings.player_top = false
			hud.settings.party_order = ["t2", "t1", "h1", "h2", "m1", "m2", "r1", "r2"]
			hud.settings.apply(true)
			await frames(6)
			hud = current_scene.get_node("MobileHUD")
			check(hud.player.get_role() == "t2", "role applied to original party on restart")
			check(current_scene.get_node("PartyList").party_order[0] == "t2", "party order applied")
		if i == 4:
			var old: bool = saved.save_data["settings"]["p4_y_knockback"]
			hud.open_settings()
			hud.settings.values["YKnockbackButton"] = not old
			hud.close_settings()
			check(saved.save_data["settings"]["p4_y_knockback"] == old, "Y Knockback cancel")
			hud.open_settings()
			hud.settings.values["YKnockbackButton"] = not old
			hud.settings.apply(true)
			await frames(6)
			check(saved.save_data["settings"]["p4_y_knockback"] != old, "Y Knockback saved by original signal")
			var ct = current_scene.get_node("EncounterController/CrystalTimeSeq")
			check(ct.y_knockback == (not old), "Y Knockback consumed by restarted mechanism")
			await test_ct_debuff_choices()
		if i == 5:
			for checkpoint in [1, 2, 0]:
				hud = current_scene.get_node("MobileHUD")
				hud.open_settings()
				hud.settings.values["P5SubSequenceSelectButton"] = checkpoint
				hud.settings.apply(true)
				await frames(6)
				hud = current_scene.get_node("MobileHUD")
				check(globals.p5_selected_seq == checkpoint, "P5 starting point " + str(checkpoint))
				check(hud.settings.sources["HideBotsCheckButton"].disabled == (checkpoint != 0), "P5 Hide Bots original applicability")
				if checkpoint == 1:
					await test_p5_towers(hud)
		# The standalone Auto button drives the original spectate signal.
		hud = current_scene.get_node("MobileHUD")
		hud.auto_button.button_pressed = true
		check(globals.spectate_mode and hud.auto_button.button_pressed and not hud.joystick.visible, "Auto enables original spectate and hides movement")
		check(hud.settings.sources["SpectateButton"].button_pressed, "Auto updates original Spectate control")
		check(hud.auto_button.get_theme_stylebox("pressed") != hud.auto_button.get_theme_stylebox("normal"), "Auto has distinct active style")
		await frames(30)
		hud.auto_button.button_pressed = false
		check(not globals.spectate_mode and not hud.auto_button.button_pressed and hud.joystick.visible, "Auto off restores practice controls")
		check(not hud.settings.sources["SpectateButton"].button_pressed, "Auto off updates original Spectate control")
		await frames(5)
		if i == 0:
			# Apply calls layout(), which uses the actual headless DisplayServer
			# viewport. Restore the simulated landscape geometry used by the
			# earlier touch tests before exercising another screen position.
			print("Dash pre-test viewport: ", hud.safe_rect, ", player frozen: ",
				hud.player.is_player_frozen(), ", source disabled: ",
				hud.action_sources["dash"].disabled)
			hud.layout_for_rect(Rect2(0, 0, 1600, 900))
			await frames(2)
			var dash := center(hud.action_controls["dash"])
			check(hud.hit(hud.action_controls["dash"], dash) and not hud.is_top_control(dash), "dash hit target")
			check(hud.touch.begin(8, dash) and hud.touch.owners.get(8) == "dash", "dash finger ownership after spectate")
			check(hud.action_sources["dash"].disabled and hud.action_sources["dash"].cooldown_timer.time_left > 0, "original Dash triggered")
			hud.touch.end(8, dash)
	# Scene selector changes through the original main loader, not a second map.
	var hud = current_scene.get_node("MobileHUD")
	hud.open_settings()
	hud.settings.values["SequenceSelectButton"] = 1
	hud.settings.apply(false)
	await frames(12)
	check(current_scene.scene_file_path == SCENES[1], "module switch through original selector")
	print("MOBILE_UI_SMOKE_OK" if failures == 0 else "MOBILE_UI_SMOKE_FAILED: " + str(failures))
	quit(0 if failures == 0 else 1)

func run_focused(scope: String) -> void:
	var modules: Array[int] = []
	match scope:
		"p2", "ui":
			modules.assign([0])
		"p4-ring", "p4":
			modules.assign([3, 4])
		"graphics":
			for index in range(SCENES.size()):
				modules.append(index)
		_:
			check(false, "unknown focused test: " + scope)
			return
	print("FOCUSED_SMOKE_SCOPE: ", scope)
	for index in modules:
		await load_module(index)
		var hud = current_scene.get_node_or_null("MobileHUD")
		check(is_instance_valid(hud), "focused mobile HUD " + str(index))
		if not is_instance_valid(hud):
			continue
		match scope:
			"p2", "graphics":
				await test_graphics(hud)
			"p4-ring":
				test_boss_target(hud, index)
			"p4":
				hud.open_settings()
				hud.settings.apply_cn_pug()
				await frames(6)
				hud = current_scene.get_node_or_null("MobileHUD")
				check(is_instance_valid(hud), "preset restarts P4 module")
				if not is_instance_valid(hud):
					continue
				for key in PUG_EXTRA:
					check(saved.config_file.get_value("settings", key) == PUG_EXTRA[key], "P4 preset saved " + key)
				check(hud.settings.is_cn_pug_selected(), "P4 preset active")
				check_p4_preset_routes(hud, index)
				test_boss_target(hud, index)
			"ui":
				await test_input(hud)
				await test_layout(hud)
func check_p4_preset_routes(hud, module: int) -> void:
	var seq = current_scene.get_node("EncounterController/" + PUG_SEQUENCE_NODES[module])
	var old_auto: bool = hud.auto_button.button_pressed
	hud.auto_button.button_pressed = true
	if module == 3:
		check(hud.settings.sources["DDSelectButton"].selected == 1, "P4.1 MT solo dance selected")
		seq.move_tank_1_inter_bait()
		check(seq.dance_strat == 1 and seq.bait_tank == seq.party["t1"], "P4.1 dance assigns MT as solo bait")
		check(hud.settings.sources["AMSelectButton"].selected == 1, "P4.1 7-1 MT solo selected")
		seq.move_party_am()
		check_targets(seq.party, DDPos.AM_7_1_PARTY_T1, "P4.1 7-1 MT solo route")
	else:
		check(hud.settings.sources["AMSelectButton"].selected == 2 and seq.y_knockback, "P4.2 7-1 ST solo and Y knockback selected")
		seq.move_akh_morn()
		check_targets(seq.party, CTPos.AKH_MORN_7_1_T2, "P4.2 7-1 ST solo route")
	hud.auto_button.button_pressed = old_auto

func test_boss_target(hud, module: int) -> void:
	var dual := module == 3 or module == 4
	check(hud.boss_target.supported == dual, "target ring switch only in P4 dual-boss modules")
	if not dual or not hud.boss_target.supported:
		return
	var target = hud.boss_target
	var light: Node3D = target.bosses[0]
	var dark: Node3D = target.bosses[1]
	var old_light := light.visible
	var old_dark := dark.visible
	var original: Array[bool] = []
	for trace in target.original_traces:
		original.append(trace.visible)
	# Simulate the dual-visible interval without advancing or altering the
	# actual encounter timeline, then restore the exact original state.
	light.visible = true
	dark.visible = true
	hud.refresh_boss_target()
	check(hud.boss_target_button.visible and target.mode == 0, "dual bosses expose automatic display switch")
	var switch_button: Button = hud.boss_target_button
	check(switch_button.text == ZH.ui("Switch target", "切换目标"), "short fixed target switch label")
	check(target.manual_visual.mesh == target.original_traces[0].mesh, "manual ring shares the optimized geometry")
	for resolution in [Vector2(800, 360), Vector2(1600, 900), Vector2(2340, 1080), Vector2(2400, 1080)]:
		hud.layout_for_rect(Rect2(Vector2(36, 12), resolution - Vector2(72, 24)))
		check_bounds(hud.boss_target_button, hud, "boss target button inside safe area " + str(resolution))
		var right_edge := 0.0
		for control in hud.action_controls.values():
			var skill: Button = control
			check(switch_button.position.y + switch_button.size.y < skill.position.y, "target switch above skill grid")
			right_edge = maxf(right_edge, skill.position.x + skill.size.x)
		check(is_equal_approx(switch_button.position.x + switch_button.size.x, right_edge), "target switch aligned to right skill edge")
		check(not hud.touch.begin(91, center(hud.boss_target_button)), "target switch touch belongs to its GUI button")
	var automatic: int = target.automatic_target()
	var expected := 2 if automatic == 1 else 1
	hud.switch_boss_target()
	check(target.mode == expected and target.manual_visual.visible, "first press switches away from current automatic target")
	check(target.manual_visual.global_transform.is_equal_approx(target.pose(target.pose_nodes[expected-1]) * target.relative_poses[expected-1]), "first manual ring follows selected boss pose")
	var rush_ring: Transform3D = target.active_ring_pose()
	check(rush_ring.is_equal_approx(target.manual_visual.global_transform), "Intervene uses the selected P4 target ring")
	for trace in target.original_traces:
		check(not trace.visible, "manual ring hides only original trace visual")
	for press in range(3):
		expected = 3 - expected
		hud.switch_boss_target()
		check(target.mode == expected and target.manual_visual.visible, "repeated press directly toggles between the two bosses")
		check(target.manual_visual.global_transform.is_equal_approx(target.pose(target.pose_nodes[expected-1]) * target.relative_poses[expected-1]), "switched ring follows selected boss pose")
		check(switch_button.text == ZH.ui("Switch target", "切换目标"), "target switch label remains unchanged")
	dark.visible = false
	hud.refresh_boss_target()
	check(target.mode == 0 and not target.manual_visual.visible and not hud.boss_target_button.visible, "disappearing boss automatically releases manual display")
	for index in range(original.size()):
		check(target.original_traces[index].visible == original[index], "automatic restores original trace state")
	light.visible = old_light
	dark.visible = old_dark
	hud.refresh_boss_target()

func protected_visuals(scene: Node) -> Array:
	var result: Array = []
	for path in ["Enemies", "GroundMarkers", "Arena/DeathWall", "Waymarks"]:
		var ancestor := scene.get_node_or_null(path)
		if ancestor == null:
			continue
		for child in ancestor.find_children("*", "MeshInstance3D", true, false):
			var mesh := child as MeshInstance3D
			# Only the extra presentation nodes and the frame visibility
			# toggle may differ. Every original mesh and material stays put.
			if mesh.name == &"LowFrame" or mesh.find_parent("LowBoss"):
				continue
			var shown := mesh.visible
			if mesh.name == &"n4gc_2-LVD_gimmick_02_04" and mesh.get_parent().has_node("LowFrame"):
				shown = shown or mesh.get_node("../LowFrame").visible
			result.append([mesh, mesh.mesh, mesh.material_override, shown, mesh.lod_bias, mesh.cast_shadow])
	return result

func test_graphics(hud) -> void:
	# Animation hosts and mechanic anchors survive visual tier changes.
	var old_quality: int = hud.graphics.quality
	check(hud.graphics.characters.size() == 8 and hud.graphics.original_mesh_count == 411, "graphics sees original eight-character visual meshes")
	var player_model: Node3D = hud.player.model
	var player_rig: AnimationTree = hud.player.anim_tree
	var player_rig_active: bool = player_rig.active
	var player_collision: CollisionShape3D = hud.player.get_node("CollisionShape3D")
	var player_lockon: Node3D = hud.player.get_node("Lockon")
	var player_pos: Vector3 = hud.player.position
	var player_rotation: Vector3 = player_model.rotation
	var unchanged := protected_visuals(hud.sequence)
	var arena_collision: CollisionShape3D = hud.sequence.get_node_or_null("Arena/FloorMesh/StaticBody3D/CollisionShape3D")
	var arena_shape = arena_collision.shape if arena_collision else null
	var is_p2: bool = hud.sequence.scene_file_path == SCENES[0]
	check(hud.graphics.arena_meshes.size() == (1 if is_p2 else 0), "only P2 has an opt-in lightweight arena mesh")
	hud.open_settings()
	hud.settings.graphics_draft["quality"] = 3
	hud.settings.apply(false)
	check(saved.config_file.get_value("graphics", "quality") == 3, "low graphics persists through Apply")
	check(is_equal_approx(hud.get_viewport().scaling_3d_scale, 0.65), "low 3D scale applied")
	check(hud.graphics.proxy_mesh_count == 16, "low graphics uses two mesh instances per character")
	for info in hud.graphics.characters:
		check(info["proxy"].visible and info["proxy"].get_parent() == info["character"].model, "low proxy follows original model")
		var proxy: Node3D = info["proxy"]
		var body: MeshInstance3D = proxy.get_node("Body")
		var facing: MeshInstance3D = proxy.get_node("Facing")
		var role_label: Label3D = proxy.get_node("RoleLabel")
		check(proxy.get_child_count() == 3 and role_label.text == ZH.role(info["character"].get_role()), "low proxy has body, facing cone and role label")
		check(body.position.y > 0.0 and facing.position.z < 0.0 and is_equal_approx(facing.rotation.x, -PI * 0.5), "low proxy body and facing transforms")
		if DisplayServer.get_name().to_lower() == "headless":
			check(body.mesh == null and facing.mesh == null, "headless skips unsupported procedural mesh submission")
		else:
			check(body.mesh is CapsuleMesh and facing.mesh is CylinderMesh, "rendered proxy has real procedural meshes")
		for entry in info["meshes"]:
			if entry["node"].visible:
				check(false, "low graphics original mesh remains visible")
				break
	check(hud.player.model == player_model and hud.player.anim_tree == player_rig and player_rig.active == player_rig_active, "quality retains original model and animation tree")
	check(hud.player.get_node("CollisionShape3D") == player_collision and hud.player.get_node("Lockon") == player_lockon, "quality retains collision and mechanic anchors")
	check(hud.player.position.is_equal_approx(player_pos) and player_model.rotation.is_equal_approx(player_rotation), "quality retains player position and facing")
	check(protected_visuals(hud.sequence) == unchanged, "low retains source meshes and mechanic visuals")
	if DisplayServer.get_name() != "headless":
		var art = hud.graphics.encounter
		var expected_lamps := 8 if hud.sequence.scene_file_path == SCENES[1] else (6 if hud.sequence.scene_file_path == SCENES[4] else 0)
		var expected_bosses := 2 if hud.sequence.scene_file_path in [SCENES[3], SCENES[4]] else 1
		check(art.lamps.size() == expected_lamps, "low uses one frame per hourglass")
		check(art.visuals.size() == expected_bosses + expected_lamps, "low has exactly the expected render proxies")
		for visual in art.visuals:
			check(not visual.src.visible and visual.dst.visible == visual.visible, "only the low visual is enabled")
	for entry in hud.graphics.arena_meshes:
		check(entry["node"].mesh == entry["lightweight"], "low uses lightweight arena")
	hud.graphics.apply_quality(1)
	check(is_equal_approx(hud.get_viewport().scaling_3d_scale, 0.9) and hud.graphics.proxy_mesh_count == 0, "high graphics uses 90% and original party models")
	for entry in hud.graphics.arena_meshes:
		check(entry["node"].mesh == entry["lightweight"], "high uses lightweight arena")
	check(protected_visuals(hud.sequence) == unchanged, "high retains Boss and mechanic visuals")
	if hud.graphics.encounter:
		for visual in hud.graphics.encounter.visuals:
			check(visual.src.visible == visual.visible and not visual.dst.visible, "high restores encounter meshes")
	hud.graphics.apply_quality(0)
	check(is_equal_approx(hud.get_viewport().scaling_3d_scale, 1.0) and hud.graphics.proxy_mesh_count == 0, "original graphics restores full resolution")
	for entry in hud.graphics.arena_meshes:
		check(entry["node"].mesh == entry["original"], "original restores original arena geometry")
	if arena_collision:
		check(arena_collision.shape == arena_shape, "quality retains original arena collision shape")
	check(protected_visuals(hud.sequence) == unchanged, "original keeps protected visuals")
	for info in hud.graphics.characters:
		check(not info["proxy"].visible, "high graphics hides proxy")
		for entry in info["meshes"]:
			if entry["node"].visible != entry["visible"] or not is_equal_approx(entry["node"].lod_bias, entry["lod_bias"]):
				check(false, "high graphics original geometry restored")
				break
	hud.open_settings()
	hud.settings.graphics_draft["quality"] = 0
	hud.close_settings()
	check(saved.save_data["graphics"]["quality"] == 3, "graphics Cancel does not persist draft")
	hud.open_settings()
	hud.settings.graphics_draft["quality"] = old_quality
	hud.settings.graphics_draft["performance_panel"] = true
	hud.settings.apply(false)
	check(is_equal_approx(hud.get_viewport().scaling_3d_scale, 0.8), "medium graphics 80% scale restored")
	check(hud.performance_panel.enabled and hud.performance_panel.visible, "developer performance panel enabled")
	# A headless display has no physical screen (0, 0). Use the same realistic
	# synthetic safe rectangles as the rest of the mobile layout tests, and
	# exercise both the initial short label and the long metrics readout.
	for resolution in [Vector2(800, 360), Vector2(1600, 900), Vector2(2340, 1080), Vector2(2400, 1080)]:
		hud.layout_for_rect(Rect2(Vector2(36, 12), resolution - Vector2(72, 24)))
		hud.performance_panel.label.text = ZH.ui("Waiting for performance samples…", "性能统计等待采样…")
		await frames(2)
		check_bounds(hud.performance_panel, hud, "performance initial panel inside safe area " + str(resolution))
		hud.performance_panel.label.text = ZH.ui("FPS 120 | Frame 100.0 ms\nP95 120.0 ms | Max 999.0 ms\nDraw Calls 99999 | 3D 100%\nProcess 100.00 ms | Physics 100.00 ms\nRender CPU 100.00 ms | GPU 100.00 ms", "FPS 120 | 帧 100.0 ms\nP95 120.0 ms | 最大 999.0 ms\nDraw Calls 99999 | 3D 100%\nProcess 100.00 ms | Physics 100.00 ms\nRender CPU 100.00 ms | GPU 100.00 ms")
		check_language_text(hud.performance_panel.label.text)
		await frames(2)
		check_bounds(hud.performance_panel, hud, "performance populated panel inside safe area " + str(resolution))
		var panel_extent: Vector2 = hud.performance_panel.size * hud.performance_panel.scale
		check(hud.performance_panel.position.y + panel_extent.y <= hud.camera_bar.position.y, "performance panel above camera controls " + str(resolution))
	check(hud.performance_panel.device.has("renderer") and hud.performance_panel.device.has("model") and hud.performance_panel.device.has("gpu"), "performance device data available")
	hud.open_settings()
	check(not hud.performance_panel.visible, "performance overlay hidden by settings")
	hud.settings.graphics_draft["performance_panel"] = false
	hud.settings.apply(false)
	check(not hud.performance_panel.enabled and not hud.performance_panel.visible, "performance measurement disabled")

func check_setting_groups(content: VBoxContainer) -> void:
	var seen_groups := 0
	var separator_seen := false
	for child in content.get_children():
		if child is HSeparator:
			separator_seen = true
		elif child.has_meta("setting_id"):
			check(seen_groups == 0 or separator_seen, "setting group separated: " + str(child.get_meta("setting_id")))
			seen_groups += 1
			separator_seen = false
			var seen_control := false
			for part in child.get_children():
				if part is Label:
					check(not seen_control, "setting description precedes its controls")
				else:
					seen_control = true
	check(seen_groups > 0, "category contains structured settings")
	check_ui_punctuation(content)

func check_ui_punctuation(node: Node) -> void:
	if node is Label:
		check(ZH.safe_punctuation(node.text) == node.text, "no unsupported full-width UI punctuation")
		check_language_text(node.text)
	elif node is Button:
		check(ZH.safe_punctuation(node.text) == node.text, "no unsupported full-width UI punctuation")
		check_language_text(node.text)
	for child in node.get_children():
		check_ui_punctuation(child)

func check_language_text(message: String) -> void:
	var font := ZH.bundled_font()
	for i in range(message.length()):
		var code := message.unicode_at(i)
		if ZH.enabled():
			if code >= 32 and (font == null or not font.has_char(code)):
				check(false, "bundled font missing U+%04X in %s" % [code, message])
				return
		elif code >= 0x3400 and code <= 0x9FFF:
			check(false, "Chinese character in English UI: " + message)
			return

func check_targets(actors: Dictionary, positions: Dictionary, description: String) -> void:
	for key in positions:
		var pos: Vector2 = positions[key]
		check(actors[key].target.is_equal_approx(Vector3(pos.x, 0, pos.y)), description + " " + String(key))

func test_ct_debuff_choices() -> void:
	var original: int = globals.p4_ct_selected_debuff
	var red := ["r_aero_se", "r_aero_sw", "r_ice_e", "r_ice_w"]
	var blue := ["b_erupt", "b_ice", "b_ud", "b_water"]
	var choices := [[7, "Random Red", "随机红", red], [8, "Random Blue", "随机蓝", blue]]
	for choice in choices:
		var hud = current_scene.get_node("MobileHUD")
		var selector: OptionButton = hud.settings.sources["DebuffSelectButton"]
		check(ZH.text(selector.get_item_text(choice[0])) == ZH.ui(choice[1], choice[2]), "P4 CT localized " + choice[1])
		hud.open_settings()
		hud.settings.values["DebuffSelectButton"] = choice[0]
		hud.settings.apply(true)
		await frames(6)
		var ct = current_scene.get_node("EncounterController/CrystalTimeSeq")
		var player_role: String = current_scene.get_node("MobileHUD").player.get_role()
		check(globals.p4_ct_selected_debuff == choice[0] and ct.party_ct.find_key(player_role) in choice[3],
			"P4 CT menu applies " + choice[1] + " on restart")
		var observed := {}
		seed(32)
		for roll in range(64):
			ct.na_mur_party_setup()
			observed[ct.party_ct.find_key(player_role)] = true
		var slots := observed.keys()
		slots.sort()
		check(slots == choice[3], "P4 CT " + choice[1] + " reaches all and only matching slots")
	globals.p4_ct_selected_debuff = original

func test_p5_towers(hud) -> void:
	var seq = current_scene.get_node("EncounterController/P5PRSeq")
	var button: OptionButton = hud.settings.sources["P5PRStratSelectButton"]
	check(button.item_count == 2 and button.selected == 1 and seq.strat == 1, "P5 preset selects MMW Towers")
	check(ZH.text(button.get_item_text(1)) == ZH.ui("MMW Towers", "MMW 塔"), "P5 MMW Towers localized label")
	seq.arena_rotation_deg = 0.0
	for dark_first in [false, true]:
		seq.dark_first = dark_first
		seq.move_pos_1()
		var first_mt: Vector3 = seq.party["t1"].target
		var first_st: Vector3 = seq.party["t2"].target
		check(first_mt.x > 0.0 and is_zero_approx(first_mt.z), "P5 MMW MT takes first cleave at 12 o'clock")
		check(first_st.z < 0.0 if dark_first else first_st.z > 0.0, "P5 MMW ST starts on the safe side")
		seq.move_pos_2()
		var second_mt: Vector3 = seq.party["t1"].target
		var second_st: Vector3 = seq.party["t2"].target
		check(first_mt.normalized().is_equal_approx(second_mt.normalized()) and first_st.normalized().is_equal_approx(second_st.normalized()), "P5 MMW tanks keep their directions during swap")
		check(second_mt.length() > second_st.length() if dark_first else second_mt.length() < second_st.length(), "P5 MMW MT baits the second near or far buster")
	# From the user's clears, not the implementation: relative to the first
	# tower at south, D1/D2 take NW for light and NE for dark. Tower 2 may
	# appear on either side, and the entire arena may be rotated.
	for rotation in [0.0, 120.0, 240.0]:
		seq.arena_rotation_deg = rotation
		for dark_first in [false, true]:
			seq.dark_first = dark_first
			for second_is_ne in [false, true]:
				seq.ne_tower = second_is_ne
				seq.move_pos_2()
				for role in ["m1", "m2", "r1", "r2"]:
					var takes_right: bool = dark_first == (role in ["m1", "m2"])
					var correct_tower := Vector2(8.3, 14.38 if takes_right else -14.38)
					var destination: Vector3 = seq.party[role].target
					var relative := Vector2(destination.x, destination.z).rotated(-deg_to_rad(rotation))
					check(relative.distance_to(correct_tower) < 8.7,
						"P5 clear towers role=%s dark=%s rotation=%s secondNE=%s" % [role, dark_first, rotation, second_is_ne])

	hud.open_settings()
	hud.settings.values["P5PRStratSelectButton"] = 0
	hud.settings.apply(true)
	await frames(6)
	seq = current_scene.get_node("EncounterController/P5PRSeq")
	check(saved.config_file.get_value("settings", "p5_pr_strat") == 0 and seq.strat == 0, "P5 original strategy selectable and saved")
	seq.arena_rotation_deg = 0.0
	seq.dark_first = true
	seq.move_pos_2()
	check(seq.party["m1"].target.z < 0.0 and seq.party["r1"].target.z < 0.0
		and seq.party["m2"].target.z > 0.0 and seq.party["r2"].target.z > 0.0, "P5 original light parties retained")
	hud = current_scene.get_node("MobileHUD")
	hud.open_settings()
	hud.settings.values["P5PRStratSelectButton"] = 1
	hud.settings.apply(false)

func test_mmw(seq) -> void:
	var swap := {"t1": "h1", "h1": "t1", "t2": "h2", "h2": "t2"}
	var canonical: Dictionary = current_scene.get_node("PartyController").party
	check(seq.strat == 4 and seq.route_strat == 3, "MMW is separate option reusing Mana routes")
	var strategy_button: OptionButton = current_scene.get_node("Buttons/StratSelectButton")
	check(strategy_button.item_count == 5, "Mana preserved and MMW appended")
	check(ZH.text(strategy_button.get_item_text(4)) == ZH.ui("MMW (Hexagram)", "mmw(六芒星)"), "MMW localized option label")
	for slot in globals.ROLE_KEYS:
		var role: String = swap.get(slot, slot)
		check(seq.party[slot] == canonical[role] and canonical[role].get_role() == role, "MMW strategy slot " + slot + " -> " + role)
		check(seq.map_mmw_role(role) == slot, "MMW inverse mapping for forced puddle")
	# Equal RNG seed: the Mana algorithm assigns identical abstract slots,
	# with only the four occupants exchanged. No need to mutate real roles.
	var fixture: Dictionary = {}
	for key in globals.ROLE_KEYS:
		fixture[key] = key
	var mana = seq.get_script().new()
	var mmw = seq.get_script().new()
	var forced: bool = globals.p2_force_puddles
	globals.p2_force_puddles = false
	mana.strat = 3
	mmw.strat = 4
	for trial in range(8):
		# New instances per seed because the original lineup arrays are consumed.
		if trial > 0:
			mana.free()
			mmw.free()
			mana = seq.get_script().new()
			mmw = seq.get_script().new()
			mana.strat = 3
			mmw.strat = 4
		seed(918302 + trial)
		mana.instantiate_party(fixture)
		seed(918302 + trial)
		mmw.instantiate_party(fixture)
		check(mana.lr_party == mmw.lr_party and mana.orb_keys == mmw.orb_keys and mana.lightsteeped_keys == mmw.lightsteeped_keys, "MMW matches seeded Mana abstract assignments")
	mana.free()
	mmw.free()
	globals.p2_force_puddles = forced
	# Early real character targets still use the permuted Mana slots.
	seq.move_pre_pos()
	check_targets(seq.party, LRPosNA.pre_pos_44_ele, "MMW Mana pre-positions")
	var assigned: Dictionary = {}
	for key in seq.lr_party:
		assigned[key] = seq.party[seq.lr_party[key]]
	seq.move_tower_lineup()
	check_targets(assigned, LRPosJP.tower_lineup, "MMW Mana tower lineup")
	seq.move_tower_soak()
	check_targets(assigned, LRPosJP.tower_soak, "MMW Mana tower soak")
	# After the central tower, expected positions are independently specified
	# in real-role keys. Do not derive them from the MMW code being tested.
	var expected_spread := {
		"t1": Vector2(18, 0), "t2": Vector2(0, 18),
		"h2": Vector2(-18, 0), "h1": Vector2(0, -18),
		"r1": Vector2(12, -12), "r2": Vector2(12, 12),
		"m2": Vector2(-12, 12), "m1": Vector2(-12, -12)
	}
	var expected_pairs := {
		"t1": Vector2(18, 0), "r1": Vector2(18, 0),
		"t2": Vector2(0, 18), "r2": Vector2(0, 18),
		"h2": Vector2(-18, 0), "m2": Vector2(-18, 0),
		"h1": Vector2(0, -18), "m1": Vector2(0, -18)
	}
	seq.halo_spread_pattern = true
	seq.move_spread_pairs()
	check_targets(canonical, expected_spread, "MMW true-role spread after middle tower")
	seq.halo_spread_pattern = false
	seq.move_spread_pairs()
	check_targets(canonical, expected_pairs, "MMW DPS pairs on TH cardinal")
	seq.move_to_clock_pos()
	check_targets(canonical, expected_spread, "MMW final true-role clock positions")
	for slot in globals.ROLE_KEYS:
		var role: String = swap.get(slot, slot)
		check(seq.party[slot] == canonical[role] and seq.actual_party[slot] == canonical[slot], "MMW early and actual role dictionaries stay separate")

func test_input(hud) -> void:
	hud.layout_for_rect(Rect2(0, 0, 1600, 900))
	await frames(3)
	var joy := center(hud.joystick)
	var scale: float = hud.ui_scale
	var camera: Vector2 = hud.safe_rect.get_center() + Vector2(200, 0) * scale
	var arms := center(hud.action_controls["arms"])
	var sprint := center(hud.action_controls["sprint"])
	var old_yaw: float = hud.movement.twist_pivot.rotation.y
	var near_joy: Vector2 = joy + Vector2(hud.joystick.size.x * 0.5 + 12.0, 0) * scale
	check(not hud.hit(hud.joystick, near_joy), "test thumb starts beyond the joystick outline")
	check(hud.touch.begin(1, near_joy) and hud.touch.joystick_id == 1, "nearby thumb owns movement")
	check(hud.touch.camera_id == -1, "nearby thumb leaves camera free")
	hud.touch.drag(1, joy + Vector2(48, -48) * scale, Vector2(48, -48) * scale)
	check(is_equal_approx(hud.movement.touch_move.length(), 1.0) and hud.movement.touch_move.x > 0 and hud.movement.touch_move.y < 0, "normalized diagonal")
	var held_move: Vector2 = hud.movement.touch_move
	check(hud.touch.begin(3, near_joy), "spare joystick touch is captured")
	hud.touch.drag(3, camera, camera - near_joy)
	check(hud.touch.camera_id == -1 and hud.movement.touch_move == held_move
		and hud.movement.touch_camera_delta == Vector2.ZERO, "spare touch cannot move or turn")
	hud.touch.end(3, camera)
	check(hud.touch.begin(2, camera), "camera owns 2")
	hud.touch.drag(2, near_joy, near_joy - camera)
	check(hud.movement.touch_camera_delta.length() > 0, "camera rotation queued")
	check(hud.movement.touch_move == held_move and hud.touch.camera_id == 2, "camera finger stays independent when it crosses the stick")
	check(hud.touch.begin(4, arms), "skill owns 4 while moving")
	check(hud.action_sources["arms"].disabled and hud.player.kb_resist, "original Arm's Length triggered and cooldown active")
	check(hud.touch.begin(7, sprint) and hud.movement.sprinting, "original Sprint triggered")
	hud.touch.end(7, sprint)
	check(hud.movement.touch_move.length() > 0, "releasing skills leaves joystick input active")
	hud.touch.end(4, arms)
	hud.touch.end(2, camera + Vector2(40, 25) * scale)
	hud.touch.end(1, joy)
	check(hud.movement.touch_move == Vector2.ZERO and hud.touch.owners.is_empty(), "all released")
	await frames(30)
	check(hud.action_controls["arms"].text.is_empty() and hud.action_cooldowns["arms"].visible and not hud.action_cooldowns["arms"].text.is_empty(), "icon-only action retains numeric cooldown")
	check(not is_equal_approx(hud.movement.twist_pivot.rotation.y, old_yaw), "actual camera pivot rotates")
	var initial: Vector3 = hud.player.global_position
	hud.touch.begin(5, joy)
	hud.touch.drag(5, joy + Vector2(0, -50) * scale, Vector2(0, -50) * scale)
	await frames(18)
	var moved: Vector3 = hud.player.global_position - initial
	check(Vector2(moved.x, moved.z).length() > 0.05, "actual player movement")
	hud.open_settings()
	check(hud.movement.touch_move == Vector2.ZERO and hud.touch.owners.is_empty(), "opening menu releases")
	hud.close_settings()
	hud.toggle_pause()
	hud.open_settings()
	hud.close_settings()
	check(paused, "menu restores pre-existing pause")
	hud.toggle_pause()
	hud.touch.begin(6, joy)
	hud.touch.drag(6, joy + Vector2(50, 0) * scale, Vector2(50, 0) * scale)
	hud.touch._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(hud.movement.touch_move == Vector2.ZERO and hud.touch.owners.is_empty(), "focus loss releases")
	await test_action_statuses(hud)
	await test_intervene(hud)
	test_action_scale(hud)
	test_joystick_scale(hud)

func test_action_statuses(hud) -> void:
	var row: BoxContainer = current_scene.get_node("PartyList").member_containers[hud.player.get_role()].aura_container
	var personal: BoxContainer = get_first_node_in_group("player_debuff_container")
	for info in [["sprint", 10], ["arms_length", 6]]:
		var timers: Array[Timer] = []
		for container in [row, personal]:
			for aura in container.get_children():
				if aura is Debuff and aura.debuff_name == info[0]:
					timers.append(aura.timer)
					check(aura.remaining_duration <= info[1] and aura.remaining_duration >= info[1] - 1,
						"action status displays the expected countdown: " + info[0])
		check(timers.size() == 2, "action status appears in both HUD areas: " + info[0])
		for tick in range(info[1]):
			for timer in timers:
				if is_instance_valid(timer) and not timer.get_parent().is_queued_for_deletion():
					timer.timeout.emit()
	await frames(2)
	check(not hud.player.has_debuff("sprint") and not hud.movement.sprinting, "Sprint countdown clears the movement effect")
	check(not hud.player.has_debuff("arms_length") and not hud.player.kb_resist, "Arm's Length countdown clears knockback immunity")
	for aura in personal.get_children():
		check(not aura is Debuff or aura.debuff_name not in ["sprint", "arms_length"], "expired action status leaves the personal bar")

func test_intervene(hud) -> void:
	var target = hud.boss_target
	var ring: Transform3D = target.active_ring_pose()
	var ring_center: Vector3 = ring * target.TRACE_CENTER
	var radius: float = target.TRACE_RADIUS * ring.basis.z.length()
	var landing := Vector3(ring_center.x + radius, 0, ring_center.z)
	var start: Vector3 = hud.player.global_position
	var rush := center(hud.action_controls["intervene"])
	var trace: MeshInstance3D = target.practice_traces[0]
	trace.hide()
	check(hud.touch.begin(8, rush) and hud.action_sources["intervene"].cooldown_timer.is_stopped(), "Intervene without a target does not spend cooldown")
	hud.touch.end(8, rush)
	trace.show()
	hud.player.global_position = Vector3(ring_center.x, 0, ring_center.z)
	check(hud.touch.begin(8, rush) and hud.action_sources["intervene"].cooldown_timer.is_stopped(), "Intervene inside the ring does not spend cooldown")
	hud.touch.end(8, rush)
	hud.player.global_position = landing + Vector3.RIGHT * 9.0
	hud.player.velocity = Vector3.ZERO
	check(hud.touch.begin(8, rush) and hud.movement.is_intervening(), "bottom-right button activates Intervene")
	hud.touch.end(8, rush)
	hud.movement.touch_move = Vector2.RIGHT
	await frames(22)
	check(hud.player.global_position.distance_to(landing) < 0.35, "Intervene reaches the nearest ring edge")
	check(hud.movement.is_intervening(), "ordinary movement is locked briefly after landing")
	await frames(14)
	check(not hud.movement.is_intervening() and hud.player.global_position.distance_to(landing) > 0.2, "held movement resumes after the landing pause")
	hud.movement.clear_touch_input()
	hud.player.global_position = start
	hud.player.velocity = Vector3.ZERO

func test_action_scale(hud) -> void:
	var old_scale: float = saved.save_data["mobile"]["button_scale"]
	saved.save_data["mobile"]["button_scale"] = 0.85
	hud.open_settings()
	hud.settings.select_category(3)
	for block in hud.settings.content.get_children():
		if block.get_meta("setting_id", "") != "button_scale":
			continue
		var row: HBoxContainer = block.get_child(1)
		row.get_child(0).pressed.emit()
		check(is_equal_approx(hud.settings.mobile_draft["button_scale"], 1.0), "action scale clamps to 1.00")
		row.get_child(2).pressed.emit()
		check(is_equal_approx(hud.settings.mobile_draft["button_scale"], 1.05), "action scale increments by 0.05")
		for step in range(12):
			row.get_child(2).pressed.emit()
		check(is_equal_approx(hud.settings.mobile_draft["button_scale"], 1.5), "action scale clamps to 1.50")
	hud.settings.apply(false)
	check(is_equal_approx(hud.action_controls["intervene"].size.x, 75.6), "new size applies to the HUD")
	hud.layout_for_rect(Rect2(36, 12, 728, 336))
	for button in hud.action_controls.values():
		check_bounds(button, hud, "maximum size skill inside compact safe area")
	saved.save_data["mobile"]["button_scale"] = old_scale

func test_joystick_scale(hud) -> void:
	var mobile: Dictionary = saved.save_data["mobile"]
	var old_scale: float = mobile["joystick_size"]
	var old_inset: float = mobile["joystick_inset"]
	mobile["joystick_size"] = 1.0
	mobile["joystick_inset"] = 48.0
	var compact := Rect2(32, 6, 608, 360)
	hud.layout_for_rect(compact)
	var base_size: Vector2 = hud.joystick.size
	hud.open_settings()
	hud.settings.select_category(3)
	for block in hud.settings.content.get_children():
		if block.get_meta("setting_id", "") != "joystick_size":
			continue
		var row: HBoxContainer = block.get_child(1)
		row.get_child(0).pressed.emit()
		check(is_equal_approx(hud.settings.mobile_draft["joystick_size"], 1.0), "joystick minimum is 1.0")
		row.get_child(2).pressed.emit()
		check(is_equal_approx(hud.settings.mobile_draft["joystick_size"], 1.1), "joystick size increases by 0.1")
		for step in range(12):
			row.get_child(2).pressed.emit()
		check(is_equal_approx(hud.settings.mobile_draft["joystick_size"], 2.0), "joystick maximum is 2.0")
	hud.settings.apply(false)
	hud.layout_for_rect(compact)
	check(is_equal_approx(mobile["joystick_size"], 2.0), "maximum joystick size is saved")
	check(hud.joystick.size.is_equal_approx(base_size * 2.0), "compact HUD doubles the joystick diameter")
	check_bounds(hud.joystick, hud, "maximum size joystick inside compact safe area")
	check(hud.joystick.position.x + hud.joystick.size.x < hud.camera_bar.position.x,
		"maximum size joystick leaves room for the camera bar at full requested inset")
	mobile["joystick_size"] = old_scale
	mobile["joystick_inset"] = old_inset
	hud.layout()

func test_layout(hud) -> void:
	# Exercise the real party aura row, which extends past the HP/background
	# width and was previously clipped when the list was right-aligned.
	var party = current_scene.get_node("PartyList")
	var member = party.member_containers["t2"]
	var aura: HBoxContainer = member.aura_container
	var original_icons := aura.get_children()
	for icon_path in [
		"res://scenes/ui/auras/debuff_icons/p2/lightsteeped.tscn",
		"res://scenes/ui/auras/debuff_icons/p2/chains.tscn",
		"res://scenes/ui/auras/debuff_icons/p2/weight_of_light.tscn"
	]:
		party.add_debuff("t2", load(icon_path), 30.0)
	for resolution in [Vector2(1600, 900), Vector2(2340, 1080), Vector2(2400, 1080)]:
		hud.layout_for_rect(Rect2(Vector2(36, 12), resolution - Vector2(72, 24)))
		await frames(2)
		check_bounds(hud.header, hud, "title inside safe area: " + str(resolution))
		check(is_equal_approx(hud.header.scale.x, 0.5), "half-scale title")
		check(center(hud.header).x < hud.safe_rect.get_center().x, "title on left")
		check_bounds(hud.control_stack, hud, "utility stack inside safe area")
		var auto_center := center(hud.auto_button)
		var settings_center := center(hud.settings_button)
		var pause_center := center(hud.pause_button)
		var restart_center := center(hud.reset_button)
		check(auto_center.x < settings_center.x and absf(auto_center.y - settings_center.y) <= 2.0, "Auto left of Settings")
		check(pause_center.y > auto_center.y and absf(pause_center.x - auto_center.x) <= 2.0, "Pause below Auto")
		check(restart_center.y > settings_center.y and absf(restart_center.x - settings_center.x) <= 2.0, "Restart below Settings")
		for button in [hud.auto_button, hud.settings_button, hud.pause_button, hud.reset_button]:
			var point := center(button)
			check(point.x > hud.safe_rect.get_center().x, "right-side utility: " + button.text)
			check(hud.hit(button, point) and hud.is_top_control(point), "utility target: " + button.text)
			check(button.size.y >= 35.5 and button.size.y <= 38.5 and button.size.x >= 71.5 and button.size.x <= 80.0, "compact utility size: " + button.text)
		var party_box: Control = hud.hud_layers["PartyList"]
		check_bounds(party_box, hud, "party list inside safe area")
		check(center(party_box).x < hud.safe_rect.get_center().x, "party list on left")
		check(party_box.get_global_transform_with_canvas().origin.y >= center(hud.header).y, "party list below title")
		for icon in aura.get_children():
			if not original_icons.has(icon):
				check_bounds(icon, hud, "party debuff inside safe area")
		check_bounds(hud.joystick, hud, "joystick inside safe area")
		var expected_skill_size: float = 50.4 * clampf(snappedf(float(hud.mobile_value("button_scale")), 0.05), 1.0, 1.5)
		for button in hud.action_controls.values():
			check_bounds(button, hud, "skill inside safe area")
			check(button.text.is_empty() and button.icon != null and button.expand_icon, "icon-only skill")
			check(absf(button.size.x - expected_skill_size) <= 1 and absf(button.size.y - expected_skill_size) <= 1, "70% action button size")
			check(button.get_theme_stylebox("normal").content_margin_left <= 2.0, "skill icon fills button")
			var point := center(button)
			check(not hud.is_top_control(point) and not hud.hit(hud.joystick, point), "skill center not captured by other HUD controls")
			for other in hud.action_controls.values():
				if other != button:
					check(not hud.hit(other, point), "skill center uniquely owned")
		check_bounds(hud.camera_bar, hud, "camera bar inside safe area")
		check(absf(center(hud.camera_bar).x - hud.safe_rect.get_center().x) <= 2.0, "camera bar centered")
		for camera_button in hud.camera_bar.get_children():
			check(camera_button.size.x >= 39 and camera_button.size.x <= 43 and camera_button.size.y >= 32 and camera_button.size.y <= 35, "70% camera button size: " + camera_button.text)
		hud.open_settings()
		await frames(2)
		check_bounds(hud.settings, hud, "settings inside safe area")
		hud.close_settings()
	for icon in aura.get_children():
		if not original_icons.has(icon):
			icon.queue_free()
