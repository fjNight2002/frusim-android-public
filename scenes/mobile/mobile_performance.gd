extends PanelContainer
## Optional developer overlay and offline diagnostics. Frame intervals are
## wall-clock measurements, not simulated delta or the encounter's clock.

const WINDOW_FRAMES := 180
const ZH = preload("res://scenes/mobile/mobile_zh.gd")
const DEVICE_FILE := "user://performance-device.json"
const SAMPLE_FILE := "user://performance-samples.jsonl"

var hud
var graphics
var label: Label
var enabled := false
var frame_times: Array[float] = []
var last_tick := 0
var last_update := 0
var last_record := 0
var warmup_until := 0
var device: Dictionary = {}
var latest: Dictionary = {}
var recent_samples: Array[Dictionary] = []

func initialize(owner_hud, quality_controller) -> void:
	hud = owner_hud
	graphics = quality_controller
	name = "DeveloperPerformance"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.x = 250
	add_theme_stylebox_override("panel", hud.style(Color(0.025, 0.045, 0.07, 0.88), Color(0.29, 0.48, 0.57), 6, 5))
	label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 13)
	label.text = ZH.ui("Waiting for performance samples…", "性能统计等待采样…")
	add_child(label)
	device = device_info()
	print("FRU_PERF_DEVICE ", JSON.stringify(device))
	if not is_smoke():
		var file := FileAccess.open(DEVICE_FILE, FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(device, "\t"))
	set_process(false)
	hide()

func is_smoke() -> bool:
	return OS.get_cmdline_user_args().has("--mobile-ui-smoke")

func renderer_info() -> Dictionary:
	# Godot 4.3 has adapter APIs, but not get_current_rendering_method().
	# Detect newer versions dynamically; on 4.3 distinguish an actual RD
	# backend from OpenGL using the rendering device and record build intent.
	var requested: String = String(ProjectSettings.get_setting_with_override("rendering/renderer/rendering_method"))
	var args := OS.get_cmdline_args()
	var arg_index := args.find("--rendering-method")
	if arg_index >= 0 and arg_index + 1 < args.size():
		requested = args[arg_index + 1]
	elif OS.has_feature("fru_gl_compatibility"):
		requested = "gl_compatibility"
	elif OS.has_feature("fru_mobile_renderer"):
		requested = "mobile"
	elif OS.has_feature("fru_forward_plus"):
		requested = "forward_plus"
	var gpu_name := RenderingServer.get_video_adapter_name()
	var rd := not gpu_name.is_empty() and RenderingServer.get_rendering_device() != null
	var method := "unavailable (headless)" if gpu_name.is_empty() else (
		requested + " (inferred; RenderingDevice active)" if rd else "gl_compatibility (inferred; no RenderingDevice)")
	if RenderingServer.has_method("get_current_rendering_method"):
		method = String(RenderingServer.call("get_current_rendering_method"))
	return {"renderer": method, "renderer_requested": requested,
		"gpu": gpu_name,
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"graphics_api_version": RenderingServer.get_video_adapter_api_version(),
		"rendering_device_active": rd}

func device_info() -> Dictionary:
	var result := renderer_info()
	result.merge({"model": OS.get_model_name(), "os": OS.get_name(),
		"os_version": OS.get_version(), "godot": Engine.get_version_info().get("string", "4.3"),
		"display": str(DisplayServer.screen_get_size()),
		"cpu_threads": OS.get_processor_count(), "date": Time.get_datetime_string_from_system(),
		"session": "%s-%d" % [Time.get_datetime_string_from_system(), Time.get_ticks_msec()]})
	return result

func set_enabled(value: bool) -> void:
	if enabled != value:
		enabled = value
		reset_window()
		if not String(device.get("gpu", "")).is_empty():
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), enabled)
	set_process(enabled)
	update_visibility()

func reset_window() -> void:
	frame_times.clear()
	last_tick = 0
	last_update = 0
	last_record = 0
	warmup_until = Time.get_ticks_msec() + 1000
	latest.clear()
	recent_samples.clear()
	label.text = ZH.ui("Waiting for performance samples…", "性能统计等待采样…")

func update_visibility() -> void:
	visible = enabled and not hud.menu_open

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if hud.menu_open or get_tree().paused or now < warmup_until:
		last_tick = 0
		return
	var tick := Time.get_ticks_usec()
	if last_tick > 0:
		var elapsed := float(tick - last_tick) / 1000.0
		# App backgrounding or a pause is not part of a gameplay sample.
		if elapsed < 2000.0:
			frame_times.append(elapsed)
			if frame_times.size() > WINDOW_FRAMES:
				frame_times.pop_front()
	last_tick = tick
	if frame_times.is_empty() or now - last_update < 500:
		return
	last_update = now
	latest = snapshot()
	label.text = ZH.ui("FPS %.0f | Frame %.1f ms\nP95 %.1f ms | Max %.1f ms\nDraw Calls %d | 3D %.0f%%\nProcess %.2f ms | Physics %.2f ms\nRender CPU %s | GPU %s", "FPS %.0f | 帧 %.1f ms\nP95 %.1f ms | 最大 %.1f ms\nDraw Calls %d | 3D %.0f%%\nProcess %.2f ms | Physics %.2f ms\nRender CPU %s | GPU %s") % [
		latest["fps"], latest["frame_mean_ms"], latest["frame_p95_ms"], latest["frame_max_ms"],
		latest["draw_calls"], latest["render_scale"] * 100.0,
		latest["process_ms"], latest["physics_ms"], format_render_ms(latest["render_cpu_ms"]), format_render_ms(latest["render_gpu_ms"])]
	hud.layout_performance()
	if now - last_record >= 1000:
		last_record = now
		recent_samples.append(latest.duplicate())
		if recent_samples.size() > 30:
			recent_samples.pop_front()
		record_sample(latest)

func format_render_ms(value: float) -> String:
	return "%.2f ms" % value if value > 0.0 else "N/A"

func snapshot() -> Dictionary:
	var ordered: Array[float] = frame_times.duplicate()
	ordered.sort()
	var total := 0.0
	for interval in ordered:
		total += interval
	var viewport_rid := get_viewport().get_viewport_rid()
	var render_cpu_ms := 0.0
	var render_gpu_ms := 0.0
	if not String(device.get("gpu", "")).is_empty():
		render_cpu_ms = RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid)
		if render_cpu_ms > 0.0:
			render_cpu_ms += RenderingServer.get_frame_setup_time_cpu()
		render_gpu_ms = RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid)
	return {"session": device["session"], "model": device["model"], "renderer_requested": device["renderer_requested"],
		"seconds": Time.get_ticks_msec() / 1000.0, "scene": hud.sequence.scene_file_path,
		"role": hud.player.get_role(),
		"spectate": Global.spectate_mode, "quality": graphics.quality,
		"quality_schema": 2, "lightweight_arena": not graphics.arena_meshes.is_empty() and graphics.quality != 0,
		"render_scale": get_viewport().scaling_3d_scale,
		"viewport": str(get_viewport().get_visible_rect().size),
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"frame_samples": ordered.size(), "frame_mean_ms": total / ordered.size(),
		"frame_p95_ms": ordered[clampi(ceili(ordered.size() * 0.95) - 1, 0, ordered.size() - 1)],
		"frame_max_ms": ordered[-1],
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"render_objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"render_cpu_ms": render_cpu_ms,
		"render_gpu_ms": render_gpu_ms,
		"original_character_meshes": graphics.original_mesh_count, "proxy_meshes": graphics.proxy_mesh_count}

func record_sample(sample: Dictionary) -> void:
	if is_smoke():
		return
	print("FRU_PERF_SAMPLE ", JSON.stringify(sample))
	# Append one sample per second only while the panel is enabled. Limit
	# the on-device log to the newest 2 MiB session rather than grow forever.
	var file := FileAccess.open(SAMPLE_FILE, FileAccess.READ_WRITE) if FileAccess.file_exists(SAMPLE_FILE) else FileAccess.open(SAMPLE_FILE, FileAccess.WRITE)
	if file:
		if file.get_length() > 2 * 1024 * 1024:
			file = FileAccess.open(SAMPLE_FILE, FileAccess.WRITE)
		else:
			file.seek_end()
		if file:
			file.store_line(JSON.stringify(sample))

func report() -> String:
	return JSON.stringify({"device": device, "latest_sample": latest, "recent_samples": recent_samples}, "\t")

func _exit_tree() -> void:
	if enabled and not String(device.get("gpu", "")).is_empty():
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)
