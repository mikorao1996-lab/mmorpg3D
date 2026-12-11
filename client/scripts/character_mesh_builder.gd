class_name CharacterMeshBuilder
extends RefCounted

const ToonShaderType: Shader = preload("res://client/shaders/character_toon.gdshader")
const BossShaderType: Shader = preload("res://client/shaders/character_boss.gdshader")

enum Quality { LOW, MEDIUM, HIGH }

# The clips of a character model that repeat while the character is alive.
const AMBIENT_CLIP_NAMES: PackedStringArray = ["idle", "walk", "run"]

## A body is placed on the ground when its lowest mesh vertex sits at the
## height of the view. The tolerance keeps tiny floating point noise from
## moving a model that is already grounded.
const GROUND_EPSILON: float = 0.0005


static func build_character(
	parent: Node3D,
	body_color: Color,
	is_boss: bool = false,
	quality: int = Quality.MEDIUM,
	body_height: float = 1.6,
	body_radius: float = 0.4,
) -> Dictionary:
	var root: Node3D = Node3D.new()
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = BossShaderType if is_boss else ToonShaderType
	material.set_shader_parameter(
		"body_color",
		Vector3(body_color.r, body_color.g, body_color.b),
	)
	# The damage tween reads the current value of the uniform when it starts, so
	# the uniform has to exist in the material from the very beginning. Without
	# it the tween is rejected and the hit flash never plays.
	material.set_shader_parameter("flash", 0.0)

	var torso: MeshInstance3D = _make_cylinder(
		body_radius * 0.72,
		body_height * 0.38,
		material,
	)
	torso.name = "Torso"
	torso.position.y = body_height * 0.42
	root.add_child(torso)

	var head: MeshInstance3D = _make_sphere(body_radius * 0.62, material)
	head.name = "Head"
	head.position.y = body_height * 0.84
	root.add_child(head)

	if quality >= Quality.MEDIUM:
		var hip: MeshInstance3D = _make_cylinder(
			body_radius * 0.65,
			body_height * 0.16,
			material,
		)
		hip.name = "Hip"
		hip.position.y = body_height * 0.22
		root.add_child(hip)

		var leg_l: MeshInstance3D = _make_cylinder(
			body_radius * 0.28,
			body_height * 0.36,
			material,
		)
		leg_l.name = "LegL"
		leg_l.position = Vector3(-body_radius * 0.32, body_height * 0.04, 0.0)
		root.add_child(leg_l)

		var leg_r: MeshInstance3D = _make_cylinder(
			body_radius * 0.28,
			body_height * 0.36,
			material,
		)
		leg_r.name = "LegR"
		leg_r.position = Vector3(body_radius * 0.32, body_height * 0.04, 0.0)
		root.add_child(leg_r)

	if quality >= Quality.HIGH:
		var arm_l: MeshInstance3D = _make_cylinder(
			body_radius * 0.22,
			body_height * 0.32,
			material,
		)
		arm_l.name = "ArmL"
		arm_l.position = Vector3(
			-(body_radius * 0.72 + body_radius * 0.22 + 0.04),
			body_height * 0.55,
			0.0,
		)
		arm_l.rotation_degrees.z = 18.0
		root.add_child(arm_l)

		var arm_r: MeshInstance3D = _make_cylinder(
			body_radius * 0.22,
			body_height * 0.32,
			material,
		)
		arm_r.name = "ArmR"
		arm_r.position = Vector3(
			body_radius * 0.72 + body_radius * 0.22 + 0.04,
			body_height * 0.55,
			0.0,
		)
		arm_r.rotation_degrees.z = -18.0
		root.add_child(arm_r)

	_ground_visual_root(root)
	if parent != null:
		parent.add_child(root)
	return {"root": root, "material": material}


static func build_glb_character(
	parent: Node3D,
	glb_path: String,
	body_color: Color,
	is_boss: bool = false,
	quality: int = Quality.MEDIUM,
	body_height: float = 1.6,
	body_radius: float = 0.4,
) -> Dictionary:
	if not ResourceLoader.exists(glb_path):
		push_warning("Character model not found at %s; using procedural mesh" % glb_path)
		return _build_glb_fallback(
			parent,
			body_color,
			is_boss,
			quality,
			body_height,
			body_radius,
		)

	var packed_scene: PackedScene = ResourceLoader.load(glb_path) as PackedScene
	if packed_scene == null:
		push_warning("Could not load character model at %s; using procedural mesh" % glb_path)
		return _build_glb_fallback(
			parent,
			body_color,
			is_boss,
			quality,
			body_height,
			body_radius,
		)

	var instance: Node = packed_scene.instantiate()
	if not instance is Node3D:
		push_warning("Character model root at %s is not Node3D; using procedural mesh" % glb_path)
		instance.free()
		return _build_glb_fallback(
			parent,
			body_color,
			is_boss,
			quality,
			body_height,
			body_radius,
		)

	var root: Node3D = instance
	root.name = "CharacterGLB"
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = BossShaderType if is_boss else ToonShaderType
	material.set_shader_parameter(
		"body_color",
		Vector3(body_color.r, body_color.g, body_color.b),
	)
	# The damage tween reads the current value of the uniform when it starts, so
	# the uniform has to exist in the material from the very beginning. Without
	# it the tween is rejected and the hit flash never plays.
	material.set_shader_parameter("flash", 0.0)

	var skeleton: Skeleton3D = null
	var animation_player: AnimationPlayer = null
	for child: Node in _collect_descendants(root):
		if child is MeshInstance3D:
			var mesh_instance: MeshInstance3D = child
			mesh_instance.material_override = material
			mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		elif child is Skeleton3D and skeleton == null:
			skeleton = child
		elif child is AnimationPlayer and animation_player == null:
			animation_player = child

	# The glTF format has no flag for a repeating clip, so the clips of the
	# model come back as single passes. The ambient clips are turned into
	# loops here, so the character keeps breathing and walking on its own.
	_enable_ambient_looping(animation_player)

	_ground_visual_root(root)
	if parent != null:
		parent.add_child(root)
	return {
		"root": root,
		"material": material,
		"skeleton": skeleton,
		"animation_player": animation_player,
	}


## Turns the ambient clips of a model into loops.
static func _enable_ambient_looping(animation_player: AnimationPlayer) -> void:
	if animation_player == null:
		return
	for clip_name: StringName in animation_player.get_animation_list():
		if not AMBIENT_CLIP_NAMES.has(str(clip_name).to_lower()):
			continue
		var animation: Animation = animation_player.get_animation(clip_name)
		if animation == null:
			continue
		animation.loop_mode = Animation.LOOP_LINEAR


## Returns the lowest vertex of the body in the space of its parent.
##
## The view of an entity stands on the terrain, so this value is the distance
## from the feet of the body to the ground. A positive number means the body
## floats, a negative one means it is buried. Skinned meshes are measured in
## their bind pose: the clips of a model move the bones around that pose.
static func visual_min_y(root: Node3D) -> float:
	var minimum: float = INF
	for node: Node in _collect_descendants(root):
		if not node is MeshInstance3D:
			continue
		var mesh_instance: MeshInstance3D = node
		if mesh_instance.mesh == null:
			continue
		var relative: Transform3D = _transform_to_parent(mesh_instance, root)
		for corner: Vector3 in _aabb_corners(mesh_instance.mesh.get_aabb()):
			minimum = minf(minimum, (relative * corner).y)
	return minimum


## Moves the body so its feet touch the ground of the view.
static func _ground_visual_root(root: Node3D) -> void:
	var minimum: float = visual_min_y(root)
	if not is_finite(minimum) or absf(minimum) <= GROUND_EPSILON:
		return
	root.position.y -= minimum


## Returns the transform of a node in the space of the parent of the root.
static func _transform_to_parent(node: Node, root: Node3D) -> Transform3D:
	var chain: Array[Transform3D] = []
	var current: Node = node
	while current != null:
		if current is Node3D:
			chain.append((current as Node3D).transform)
		if current == root:
			break
		current = current.get_parent()
	var result: Transform3D = Transform3D.IDENTITY
	for index: int in range(chain.size() - 1, -1, -1):
		result = result * chain[index]
	return result


static func _aabb_corners(aabb: AABB) -> PackedVector3Array:
	var result: PackedVector3Array = PackedVector3Array()
	for x: float in [aabb.position.x, aabb.end.x]:
		for y: float in [aabb.position.y, aabb.end.y]:
			for z: float in [aabb.position.z, aabb.end.z]:
				result.append(Vector3(x, y, z))
	return result


static func _build_glb_fallback(
	parent: Node3D,
	body_color: Color,
	is_boss: bool,
	quality: int,
	body_height: float,
	body_radius: float,
) -> Dictionary:
	var fallback: Dictionary = build_character(
		parent,
		body_color,
		is_boss,
		quality,
		body_height,
		body_radius,
	)
	fallback["skeleton"] = null
	fallback["animation_player"] = null
	return fallback


static func _collect_descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = [node]
	for child: Node in node.get_children():
		result.append_array(_collect_descendants(child))
	return result


static func _make_cylinder(
	radius: float,
	height: float,
	material: ShaderMaterial,
) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius * 1.08
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return instance


static func _make_sphere(radius: float, material: ShaderMaterial) -> MeshInstance3D:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return instance
