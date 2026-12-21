extends Node
## Target rings for mobile practice. P4's manual selection also controls
## which boss's ring is displayed, independently of the encounter timeline.

enum Mode { AUTOMATIC, LIGHT, DARK }

# Center and midline radius of the circle in the shared Trace mesh's YZ plane.
const TRACE_CENTER := Vector3(0.006, -0.66, -0.109)
const TRACE_RADIUS := 1.84

var mode: int = Mode.AUTOMATIC
var supported := false
var bosses: Array[Node3D] = []
var pose_nodes: Array[Node3D] = []
var original_traces: Array[MeshInstance3D] = []
var relative_poses: Array[Transform3D] = []
var trace_visibility: Array[bool] = []
var override_active := false
var manual_visual: MeshInstance3D
var practice_traces: Array[MeshInstance3D] = []

func initialize(sequence: Node) -> void:
	var enemies := sequence.get_node_or_null("Enemies")
	if enemies:
		for ring in enemies.find_children("*HitboxRing", "Node3D", true, false):
			var trace := ring.get_node_or_null("Trace") as MeshInstance3D
			if trace:
				practice_traces.append(trace)
	var light: Node3D
	var dark: Node3D
	var light_pose: Node3D
	var dark_pose: Node3D
	var light_trace: MeshInstance3D
	var dark_trace: MeshInstance3D
	if sequence.scene_file_path.ends_with("/p4_dd_main.tscn"):
		light = sequence.get_node_or_null("Enemies/OracleBoss/Oracle") as Node3D
		dark = sequence.get_node_or_null("Enemies/UsurperBoss/Usurper") as Node3D
		light_pose = sequence.get_node_or_null("Enemies/OracleBoss") as Node3D
		dark_pose = sequence.get_node_or_null("Enemies/UsurperBoss") as Node3D
		light_trace = sequence.get_node_or_null("Enemies/OracleBoss/OracleHitboxRing/Trace") as MeshInstance3D
		dark_trace = sequence.get_node_or_null("Enemies/UsurperBoss/UsurperHitboxRing/Trace") as MeshInstance3D
	elif sequence.scene_file_path.ends_with("/p4_ct_main.tscn"):
		light = sequence.get_node_or_null("Enemies/Boss1/Oracle") as Node3D
		dark = sequence.get_node_or_null("Enemies/Boss2/Usurper") as Node3D
		# The CT bosses move their own model roots, not their wrappers.
		light_pose = light
		dark_pose = dark
		light_trace = sequence.get_node_or_null("Enemies/Boss1/HitboxRing/Trace") as MeshInstance3D
	else:
		return
	if not is_instance_valid(light) or not is_instance_valid(dark) or not is_instance_valid(light_trace):
		return
	if light_trace.mesh == null or not (light_trace.material_override is StandardMaterial3D):
		return
	bosses.assign([light, dark])
	pose_nodes.assign([light_pose, dark_pose])
	original_traces.append(light_trace)
	if is_instance_valid(dark_trace):
		original_traces.append(dark_trace)
	# Save the original resting transforms, including the ring's deliberate
	# rotation and offset. A normalized boss pose preserves the ring size
	# even when a model root is scaled. CT originally has only a light ring;
	# reuse the same display size and relative facing for its dark boss.
	var light_relative := pose(light_pose).affine_inverse() * light_trace.global_transform
	var dark_relative := pose(dark_pose).affine_inverse() * dark_trace.global_transform if is_instance_valid(dark_trace) else light_relative
	relative_poses.assign([light_relative, dark_relative])
	manual_visual = MeshInstance3D.new()
	manual_visual.name = "ManualBossTargetRing"
	manual_visual.visible = false
	manual_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A single shared mesh; a private material so the auto animation's
	# animated alpha never leaks into the manual display or vice versa.
	manual_visual.mesh = light_trace.mesh
	var material := light_trace.material_override.duplicate() as StandardMaterial3D
	material.albedo_color.a = 1.0
	manual_visual.material_override = material
	add_child(manual_visual)
	supported = true

func pose(node: Node3D) -> Transform3D:
	return Transform3D(node.global_transform.basis.orthonormalized(), node.global_position)

func available() -> bool:
	return supported and is_instance_valid(bosses[0]) and is_instance_valid(bosses[1]) and bosses[0].is_visible_in_tree() and bosses[1].is_visible_in_tree()

func automatic_target() -> int:
	# During a crossfade, prefer the currently visible ring with the larger
	# alpha. If neither is displayed, the first manual selection is Light.
	var active: int = Mode.AUTOMATIC
	var best_alpha := 0.01
	for i in range(original_traces.size()):
		var trace := original_traces[i]
		if not trace.is_visible_in_tree():
			continue
		var material := trace.material_override as StandardMaterial3D
		var alpha: float = material.albedo_color.a if material else 1.0
		if alpha > best_alpha:
			active = i + 1
			best_alpha = alpha
	return active

func switch_target() -> void:
	if not available():
		return
	var current: int = automatic_target() if mode == Mode.AUTOMATIC else mode
	mode = Mode.DARK if current == Mode.LIGHT else Mode.LIGHT
	tick()

func select_at(camera: Camera3D, screen_point: Vector2) -> bool:
	if not available():
		return false
	var best_distance := INF
	var picked: int = Mode.AUTOMATIC
	for i in range(pose_nodes.size()):
		var trace_pose := pose(pose_nodes[i]) * relative_poses[i]
		var center := trace_pose * TRACE_CENTER
		var ground_point: Variant = Plane(Vector3.UP, center.y).intersects_ray(
			camera.project_ray_origin(screen_point), camera.project_ray_normal(screen_point))
		if ground_point == null:
			continue
		var point: Vector3 = ground_point
		var distance := center.distance_to(point) / (TRACE_RADIUS * trace_pose.basis.z.length())
		if distance <= 1.0 and distance < best_distance:
			best_distance = distance
			picked = i + 1
	if picked == Mode.AUTOMATIC:
		return false
	mode = picked
	tick()
	return true

func intervene_destination(player_position: Vector3) -> Variant:
	var ring: Variant = active_ring_pose()
	if ring == null:
		return null
	var trace_pose: Transform3D = ring
	var world_center := trace_pose * TRACE_CENTER
	var center := Vector2(world_center.x, world_center.z)
	var outward := Vector2(player_position.x, player_position.z) - center
	var radius := TRACE_RADIUS * trace_pose.basis.z.length()
	if outward.length() <= radius + 0.05:
		return null
	return center + outward.normalized() * radius

func active_ring_pose() -> Variant:
	if supported:
		var selected := mode if available() and mode != Mode.AUTOMATIC else automatic_target()
		if selected != Mode.AUTOMATIC and bosses[selected - 1].is_visible_in_tree():
			return pose(pose_nodes[selected - 1]) * relative_poses[selected - 1]
		return null
	for trace in practice_traces:
		if trace.is_visible_in_tree():
			return trace.global_transform
	return null

func tick() -> void:
	if not supported:
		return
	# Never resurrect a disappeared boss or expose an out-of-phase ring.
	# Resume the original timeline automatically when either boss vanishes.
	if not available():
		mode = Mode.AUTOMATIC
	var manual := mode != Mode.AUTOMATIC
	if manual and not override_active:
		trace_visibility.clear()
		for trace in original_traces:
			trace_visibility.append(trace.visible)
			trace.visible = false
	elif not manual and override_active:
		for i in range(original_traces.size()):
			original_traces[i].visible = trace_visibility[i]
	override_active = manual
	manual_visual.visible = manual
	if manual_visual.visible:
		var index := mode - 1
		manual_visual.global_transform = pose(pose_nodes[index]) * relative_poses[index]
