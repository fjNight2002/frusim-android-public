extends Node
## Presentation-only quality controls. The original character bodies, model
## transforms, AnimationTrees, collision shapes, lock-ons and encounter
## objects remain the same. Never attach gameplay logic to a visual proxy.

enum Quality { ORIGINAL, HIGH, MEDIUM, LOW }
const QUALITY_NAMES := ["原始", "高", "中", "低"]
const RENDER_SCALES := [1.0, 0.9, 0.8, 0.65]
const CHARACTER_LOD_MULTIPLIERS := [1.0, 0.65, 0.3, 0.3]
const ZH = preload("res://scenes/mobile/mobile_zh.gd")

const EncounterArt = preload("res://scenes/mobile/low/low.gd")
var encounter: EncounterArt
var stage: Node
var viewport: Viewport
var characters: Array = []
var arena_meshes: Array[Dictionary] = []
var quality: int = Quality.MEDIUM
var quality_applied := false
var original_mesh_count := 0
var proxy_mesh_count := 0

func initialize(party: Dictionary, target_viewport: Viewport, sequence: Node) -> void:
	stage = sequence
	viewport = target_viewport
	for key in party:
		var character: PlayableCharacter = party[key]
		var meshes: Array[Dictionary] = []
		collect_meshes(character.model, meshes)
		original_mesh_count += meshes.size()
		characters.append({"character": character, "meshes": meshes, "proxy": null})
	# Arena LOD only visits the opt-in visual subtree. Encounter art uses
	# a separate allowlist of exact boss rigs and hourglass shells.
	var visual := sequence.get_node_or_null("Arena/Visual")
	if visual:
		collect_arena_meshes(visual)

func collect_arena_meshes(node: Node) -> void:
	if node is MeshInstance3D and node.has_meta("arena_lightweight_mesh"):
		var alternative := node.get_meta("arena_lightweight_mesh") as Mesh
		if alternative != null:
			arena_meshes.append({"node": node, "original": node.mesh, "lightweight": alternative})
	for child in node.get_children():
		collect_arena_meshes(child)

func collect_meshes(node: Node, meshes: Array[Dictionary]) -> void:
	if node is MeshInstance3D:
		meshes.append({"node": node, "visible": node.visible, "lod_bias": node.lod_bias,
			"cast_shadow": node.cast_shadow})
	for child in node.get_children():
		collect_meshes(child, meshes)

func apply_quality(value: int) -> void:
	var next_quality := clampi(value, 0, QUALITY_NAMES.size() - 1)
	if quality_applied and quality == next_quality:
		return
	var was_low := quality_applied and quality == Quality.LOW
	quality = next_quality
	if DisplayServer.get_name() != "headless" and was_low != (quality == Quality.LOW):
		if not encounter:
			encounter = EncounterArt.new()
			add_child(encounter)
			encounter.prepare(stage)
		encounter.switch_low(quality == Quality.LOW)
	quality_applied = true
	# Only the 3D buffer is scaled. Canvas/UI and input coordinates stay native.
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = RENDER_SCALES[quality]
	for arena in arena_meshes:
		arena["node"].mesh = arena["original"] if quality == Quality.ORIGINAL else arena["lightweight"]
	proxy_mesh_count = 0
	for info in characters:
		for entry in info["meshes"]:
			var mesh: MeshInstance3D = entry["node"]
			mesh.visible = entry["visible"] and quality != Quality.LOW
			# Lower values choose less detailed LODs when the mesh has them.
			mesh.lod_bias = float(entry["lod_bias"]) * CHARACTER_LOD_MULTIPLIERS[quality]
			mesh.cast_shadow = entry["cast_shadow"] if quality <= Quality.HIGH else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if quality == Quality.LOW and not is_instance_valid(info["proxy"]):
			info["proxy"] = create_proxy(info["character"])
		if is_instance_valid(info["proxy"]):
			info["proxy"].visible = quality == Quality.LOW
			if quality == Quality.LOW:
				proxy_mesh_count += 2

func create_proxy(character: PlayableCharacter) -> Node3D:
	# Child of the original model: follows facing, scale, position and the
	# existing hide-bots mechanism. The real skeleton can still be animated.
	var proxy := Node3D.new()
	proxy.name = "LowDetailVisual"
	character.model.add_child(proxy)
	var role := character.get_role()
	var color := Color(0.31, 0.68, 1.0) if role.begins_with("t") else (
		Color(0.36, 0.91, 0.50) if role.begins_with("h") else Color(1.0, 0.46, 0.38))
	# Capsule + facing cone: only two mesh instances per character, without
	# textures, skeletal skinning or shadow passes. The cone points to -Z,
	# the same forward direction used by the original character model.
	var body_instance := MeshInstance3D.new()
	body_instance.name = "Body"
	body_instance.position.y = 0.825
	body_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	proxy.add_child(body_instance)
	var arrow_instance := MeshInstance3D.new()
	arrow_instance.name = "Facing"
	arrow_instance.rotation.x = -PI * 0.5
	arrow_instance.position = Vector3(0, 1.05, -0.43)
	arrow_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	proxy.add_child(arrow_instance)
	# The headless dummy renderer has no real procedural mesh RID; assigning
	# PrimitiveMesh with a material caused null-RID errors when each scene
	# was freed. Keep the identical node hierarchy and transforms for headless
	# regression tests, but submit real geometry only to an actual renderer.
	if DisplayServer.get_name().to_lower() != "headless":
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		var body := CapsuleMesh.new()
		body.radius = 0.31
		body.height = 1.65
		body.radial_segments = 8
		body.rings = 2
		body.material = material
		body_instance.mesh = body
		var arrow_material := StandardMaterial3D.new()
		arrow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		arrow_material.albedo_color = Color(1.0, 0.92, 0.65) if character.is_player() else Color.WHITE
		var arrow := CylinderMesh.new()
		arrow.top_radius = 0.0
		arrow.bottom_radius = 0.18
		arrow.height = 0.46
		arrow.radial_segments = 6
		arrow.rings = 1
		arrow.material = arrow_material
		arrow_instance.mesh = arrow
	var label := Label3D.new()
	label.name = "RoleLabel"
	label.text = ZH.role(role)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 36
	label.pixel_size = 0.012
	label.modulate = color
	label.outline_modulate = Color(0.05, 0.05, 0.07)
	label.outline_size = 8
	label.position.y = 1.95
	proxy.add_child(label)
	return proxy
