extends SceneTree

## Builds the character models of the project and writes them as glTF binary
## files into "assets/characters".
##
## The models are the work of the project itself: the body comes from the same
## builder that draws the procedural character of the client
## ("client/scripts/character_mesh_builder.gd"), and the exporter only adds the
## details and the animation clips. Nothing is downloaded and no external
## model is used, so the files carry no license questions.
##
## The client loads the models at runtime and keeps the procedural body as the
## fallback, so a missing model is never a fatal error.

const CharacterMeshBuilderType: GDScript = preload(
	"res://client/scripts/character_mesh_builder.gd"
)

const OUTPUT_DIRECTORY: String = "res://assets/characters"
const BASE_MODEL_FILE: String = "base_character.glb"
const BOSS_MODEL_FILE: String = "boss_character.glb"

# The dimensions come from the registries of the game: the player from
# "resources/data/simulation.json" and the mini-boss from
# "resources/data/mobs.json", so the models match the collision shapes and the
# nameplates of the client.
const PLAYER_BODY_HEIGHT: float = 1.6
const PLAYER_BODY_RADIUS: float = 0.4
const BOSS_BODY_HEIGHT: float = 1.8
const BOSS_BODY_RADIUS: float = 0.75

const EXPORT_MARKER: String = "CHARACTER_EXPORT_OK"

# The clips of the model. The names are the ones that
# "client/scripts/character_animator.gd" looks for.
const CLIP_IDLE: String = "Idle"
const CLIP_WALK: String = "Walk"
const CLIP_RUN: String = "Run"
const CLIP_ATTACK: String = "Attack"


func _initialize() -> void:
	if not DirAccess.dir_exists_absolute(OUTPUT_DIRECTORY):
		DirAccess.make_dir_recursive_absolute(OUTPUT_DIRECTORY)
	if not _export_model(
		BASE_MODEL_FILE,
		false,
		PLAYER_BODY_HEIGHT,
		PLAYER_BODY_RADIUS,
	):
		push_error("The base character model was not exported")
		quit(1)
		return
	if not _export_model(
		BOSS_MODEL_FILE,
		true,
		BOSS_BODY_HEIGHT,
		BOSS_BODY_RADIUS,
	):
		push_error("The boss character model was not exported")
		quit(1)
		return
	print(EXPORT_MARKER)
	quit(0)


## Exports one model into the output directory.
func _export_model(
	file_name: String,
	is_boss: bool,
	body_height: float,
	body_radius: float,
) -> bool:
	var root: Node3D = _build_character_root(is_boss, body_height, body_radius)
	get_root().add_child(root)
	var gltf_document: GLTFDocument = GLTFDocument.new()
	var gltf_state: GLTFState = GLTFState.new()
	var error: int = gltf_document.append_from_scene(root, gltf_state)
	if error != OK:
		push_error(
			"The glTF export of %s failed with the code %d" % [file_name, error]
		)
		_drop_root(root)
		return false
	var output_path: String = "%s/%s" % [OUTPUT_DIRECTORY, file_name]
	error = gltf_document.write_to_filesystem(gltf_state, output_path)
	_drop_root(root)
	if error != OK:
		push_error(
			"The file %s was not written with the code %d" % [output_path, error]
		)
		return false
	print("Character model written: %s" % output_path)
	return true


## Removes the exported scene from the tree and frees it.
func _drop_root(root: Node3D) -> void:
	get_root().remove_child(root)
	root.free()


## Builds the scene of one character: the body, the details, and the clips.
func _build_character_root(
	is_boss: bool,
	body_height: float,
	body_radius: float,
) -> Node3D:
	var built: Dictionary = CharacterMeshBuilderType.build_character(
		null,
		Color.WHITE,
		is_boss,
		CharacterMeshBuilderType.Quality.HIGH,
		body_height,
		body_radius,
	)
	var body: Node3D = built["root"]
	body.name = "Body"
	var root: Node3D = Node3D.new()
	root.name = "Character"
	root.add_child(body)

	# The shader of the client cannot travel inside a glTF file, so the parts
	# get a plain material here. The client replaces the material of every
	# mesh with its own toon or boss shader when it loads the model.
	_prepare_materials(body)
	_build_pivots(body)
	_add_details(body, is_boss, body_height, body_radius)
	root.add_child(_build_animation_player(body))
	return root


## Replaces the shader material of the parts with a plain one.
func _prepare_materials(body: Node3D) -> void:
	for child: Node in body.get_children():
		if not child is MeshInstance3D:
			continue
		var mesh_instance: MeshInstance3D = child
		mesh_instance.material_override = null
		var mesh: Mesh = mesh_instance.mesh
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		mesh.surface_set_material(0, _make_plain_material())


## Makes the plain material of the exported parts.
func _make_plain_material() -> StandardMaterial3D:
	var plain_material: StandardMaterial3D = StandardMaterial3D.new()
	plain_material.albedo_color = Color(0.82, 0.82, 0.86)
	plain_material.roughness = 0.65
	return plain_material


## Moves the limbs under pivots, so the clips can swing them.
##
## The pivots sit at the joints: the shoulder of an arm, the hip of a leg, and
## the neck of the head. The clips rotate the pivots, and the limbs follow.
func _build_pivots(body: Node3D) -> void:
	_attach_to_pivot(body, "ArmL", "ArmL_Pivot", _joint_height(body, "ArmL"))
	_attach_to_pivot(body, "ArmR", "ArmR_Pivot", _joint_height(body, "ArmR"))
	_attach_to_pivot(body, "LegL", "LegL_Pivot", _joint_height(body, "LegL"))
	_attach_to_pivot(body, "LegR", "LegR_Pivot", _joint_height(body, "LegR"))
	_attach_to_pivot(body, "Head", "Head_Pivot", _neck_height(body, "Head"))


## Returns the height of the joint of a limb: the top of its mesh.
func _joint_height(body: Node3D, part_name: String) -> float:
	var part: Node3D = body.get_node_or_null(part_name)
	if part == null:
		return 0.0
	var half_height: float = 0.0
	var mesh: Mesh = (part as MeshInstance3D).mesh
	if mesh is CylinderMesh:
		half_height = (mesh as CylinderMesh).height * 0.5
	return part.position.y + half_height


## Returns the height of the neck of the head: the bottom of its mesh.
func _neck_height(body: Node3D, part_name: String) -> float:
	var part: Node3D = body.get_node_or_null(part_name)
	if part == null:
		return 0.0
	var radius: float = 0.0
	var mesh: Mesh = (part as MeshInstance3D).mesh
	if mesh is SphereMesh:
		radius = (mesh as SphereMesh).radius
	return part.position.y - radius


## Moves a part under a new pivot at the given height.
func _attach_to_pivot(
	body: Node3D,
	part_name: String,
	pivot_name: String,
	pivot_height: float,
) -> void:
	var part: Node3D = body.get_node_or_null(part_name)
	if part == null:
		return
	var pivot: Node3D = Node3D.new()
	pivot.name = pivot_name
	pivot.position = Vector3(part.position.x, pivot_height, part.position.z)
	body.add_child(pivot)
	body.remove_child(part)
	part.position = Vector3(0.0, part.position.y - pivot_height, 0.0)
	pivot.add_child(part)


## Adds the details that make the model different from the plain procedural
## body: a chest plate, a belt, shoulder pads, boots, and a hood.
func _add_details(
	body: Node3D,
	is_boss: bool,
	body_height: float,
	body_radius: float,
) -> void:
	var arm_offset: float = body_radius * 0.72 + body_radius * 0.22 + 0.04
	body.add_child(_make_box(
		"ChestPlate",
		Vector3(body_radius * 1.5, body_height * 0.22, body_radius * 0.85),
		Vector3(0.0, body_height * 0.5, 0.0),
	))
	body.add_child(_make_cylinder(
		"Belt",
		body_radius * 0.78,
		body_height * 0.05,
		Vector3(0.0, body_height * 0.29, 0.0),
	))
	body.add_child(_make_sphere(
		"ShoulderL",
		body_radius * 0.34,
		Vector3(-arm_offset, body_height * 0.62, 0.0),
	))
	body.add_child(_make_sphere(
		"ShoulderR",
		body_radius * 0.34,
		Vector3(arm_offset, body_height * 0.62, 0.0),
	))
	body.add_child(_make_sphere(
		"Hood",
		body_radius * 0.66,
		Vector3(0.0, body_height * 0.85, 0.0),
	))
	body.add_child(_make_box(
		"BootL",
		Vector3(body_radius * 0.5, body_height * 0.07, body_radius * 0.8),
		Vector3(-body_radius * 0.32, body_height * 0.035, 0.0),
	))
	body.add_child(_make_box(
		"BootR",
		Vector3(body_radius * 0.5, body_height * 0.07, body_radius * 0.8),
		Vector3(body_radius * 0.32, body_height * 0.035, 0.0),
	))
	if not is_boss:
		return
	# The mini-boss is bigger and wears the marks of its rank: horns on the
	# head, spikes on the shoulders, and a cape behind the body.
	body.add_child(_make_cone(
		"HornL",
		body_radius * 0.16,
		body_radius * 0.55,
		Vector3(-body_radius * 0.4, body_height * 0.95, 0.0),
		Vector3(0.0, 0.0, 24.0),
	))
	body.add_child(_make_cone(
		"HornR",
		body_radius * 0.16,
		body_radius * 0.55,
		Vector3(body_radius * 0.4, body_height * 0.95, 0.0),
		Vector3(0.0, 0.0, -24.0),
	))
	body.add_child(_make_cone(
		"SpikeL",
		body_radius * 0.18,
		body_radius * 0.6,
		Vector3(-arm_offset, body_height * 0.72, 0.0),
		Vector3(0.0, 0.0, -20.0),
	))
	body.add_child(_make_cone(
		"SpikeR",
		body_radius * 0.18,
		body_radius * 0.6,
		Vector3(arm_offset, body_height * 0.72, 0.0),
		Vector3(0.0, 0.0, 20.0),
	))
	body.add_child(_make_box(
		"Cape",
		Vector3(body_radius * 1.1, body_height * 0.55, body_radius * 0.08),
		Vector3(0.0, body_height * 0.5, -body_radius * 0.7),
	))


## Makes a box part of the model.
func _make_box(
	part_name: String,
	size: Vector3,
	position: Vector3,
) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return _make_instance(part_name, mesh, position)


## Makes a cylinder part of the model.
func _make_cylinder(
	part_name: String,
	radius: float,
	height: float,
	position: Vector3,
) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	return _make_instance(part_name, mesh, position)


## Makes a sphere part of the model.
func _make_sphere(
	part_name: String,
	radius: float,
	position: Vector3,
) -> MeshInstance3D:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return _make_instance(part_name, mesh, position)


## Makes a cone part of the model.
func _make_cone(
	part_name: String,
	radius: float,
	height: float,
	position: Vector3,
	tilt: Vector3,
) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	var instance: MeshInstance3D = _make_instance(part_name, mesh, position)
	instance.rotation_degrees = tilt
	return instance


## Makes a mesh part of the model with the plain material of the export.
func _make_instance(
	part_name: String,
	mesh: Mesh,
	position: Vector3,
) -> MeshInstance3D:
	mesh.surface_set_material(0, _make_plain_material())
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = part_name
	instance.mesh = mesh
	instance.position = position
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return instance


## Builds the animation player with the clips of the character.
##
## The clips animate the pivots of the body, so they need no skeleton: the
## model stays a small file that the client can load and shade by itself.
func _build_animation_player(body: Node3D) -> AnimationPlayer:
	var animation_player: AnimationPlayer = AnimationPlayer.new()
	animation_player.name = "AnimationPlayer"
	var library: AnimationLibrary = AnimationLibrary.new()
	library.add_animation(CLIP_IDLE, _build_idle_clip())
	library.add_animation(CLIP_WALK, _build_walk_clip())
	library.add_animation(CLIP_RUN, _build_run_clip())
	library.add_animation(CLIP_ATTACK, _build_attack_clip())
	animation_player.add_animation_library("", library)
	return animation_player


## Builds the idle clip: the body breathes and the head looks around.
func _build_idle_clip() -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 2.0
	animation.loop_mode = Animation.LOOP_LINEAR
	var body_track: int = animation.add_track(
		Animation.TYPE_POSITION_3D
	)
	animation.track_set_path(body_track, NodePath("Body:position"))
	animation.track_insert_key(body_track, 0.0, Vector3.ZERO)
	animation.track_insert_key(body_track, 1.0, Vector3(0.0, 0.02, 0.0))
	animation.track_insert_key(body_track, 2.0, Vector3.ZERO)
	var head_track: int = animation.add_track(
		Animation.TYPE_ROTATION_3D
	)
	animation.track_set_path(head_track, NodePath("Body/Head_Pivot:rotation"))
	animation.track_insert_key(
		head_track,
		0.0,
		Quaternion(Vector3.FORWARD, 0.0),
	)
	animation.track_insert_key(
		head_track,
		1.0,
		Quaternion(Vector3.FORWARD, 0.08),
	)
	animation.track_insert_key(
		head_track,
		2.0,
		Quaternion(Vector3.FORWARD, 0.0),
	)
	return animation


## Builds the walk clip: the body bobs and the limbs swing.
func _build_walk_clip() -> Animation:
	return _build_locomotion_clip(1.0, 0.03, 26.0)


## Builds the run clip: the same motion, but faster and wider.
func _build_run_clip() -> Animation:
	return _build_locomotion_clip(0.6, 0.06, 38.0)


## Builds a locomotion clip with the given length and amplitudes.
func _build_locomotion_clip(
	length: float,
	bob: float,
	swing_degrees: float,
) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_LINEAR
	var body_track: int = animation.add_track(
		Animation.TYPE_POSITION_3D
	)
	animation.track_set_path(body_track, NodePath("Body:position"))
	animation.track_insert_key(body_track, 0.0, Vector3.ZERO)
	animation.track_insert_key(
		body_track,
		length * 0.25,
		Vector3(0.0, -bob, 0.0),
	)
	animation.track_insert_key(body_track, length * 0.5, Vector3.ZERO)
	animation.track_insert_key(
		body_track,
		length * 0.75,
		Vector3(0.0, -bob, 0.0),
	)
	animation.track_insert_key(body_track, length, Vector3.ZERO)
	_add_swing_track(animation, "Body/ArmL_Pivot", swing_degrees, length, true)
	_add_swing_track(animation, "Body/ArmR_Pivot", swing_degrees, length, false)
	_add_swing_track(animation, "Body/LegL_Pivot", swing_degrees, length, false)
	_add_swing_track(animation, "Body/LegR_Pivot", swing_degrees, length, true)
	return animation


## Adds a track that swings one limb back and forth.
func _add_swing_track(
	animation: Animation,
	node_path: String,
	swing_degrees: float,
	length: float,
	forward_first: bool,
) -> void:
	var track: int = animation.add_track(
		Animation.TYPE_ROTATION_3D
	)
	animation.track_set_path(track, NodePath("%s:rotation" % node_path))
	var first_angle: float = swing_degrees if forward_first else -swing_degrees
	animation.track_insert_key(
		track,
		0.0,
		Quaternion(Vector3.RIGHT, deg_to_rad(first_angle)),
	)
	animation.track_insert_key(
		track,
		length * 0.5,
		Quaternion(Vector3.RIGHT, deg_to_rad(-first_angle)),
	)
	animation.track_insert_key(
		track,
		length,
		Quaternion(Vector3.RIGHT, deg_to_rad(first_angle)),
	)


## Builds the attack clip: the right arm swings forward and the body leans.
func _build_attack_clip() -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.9
	animation.loop_mode = Animation.LOOP_NONE
	var arm_track: int = animation.add_track(
		Animation.TYPE_ROTATION_3D
	)
	animation.track_set_path(arm_track, NodePath("Body/ArmR_Pivot:rotation"))
	animation.track_insert_key(
		arm_track,
		0.0,
		Quaternion(Vector3.RIGHT, 0.0),
	)
	animation.track_insert_key(
		arm_track,
		0.3,
		Quaternion(Vector3.RIGHT, deg_to_rad(-85.0)),
	)
	animation.track_insert_key(
		arm_track,
		0.9,
		Quaternion(Vector3.RIGHT, 0.0),
	)
	var body_track: int = animation.add_track(
		Animation.TYPE_ROTATION_3D
	)
	animation.track_set_path(body_track, NodePath("Body:rotation"))
	animation.track_insert_key(
		body_track,
		0.0,
		Quaternion(Vector3.FORWARD, 0.0),
	)
	animation.track_insert_key(
		body_track,
		0.3,
		Quaternion(Vector3.FORWARD, deg_to_rad(12.0)),
	)
	animation.track_insert_key(
		body_track,
		0.9,
		Quaternion(Vector3.FORWARD, 0.0),
	)
	return animation
