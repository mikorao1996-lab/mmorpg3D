extends SceneTree

## Builds the models of the mobs of the project and writes them as glTF binary
## files into "res://assets/mobs".
##
## The models are the work of the project itself: the exporter builds the
## geometry of every kind of the mob, adds the details of that kind, and
## writes the clips of the animation. Nothing is downloaded and no external
## model is used, so the files carry no license questions.
##
## The pipeline is the same as the pipeline of the character models
## ("tools/character_export/export_character.gd"): the same glTF writer, the
## same plain materials, and the same clips that the client plays.
##
## The size of a model comes from the registry of the mobs
## ("resources/data/mobs.json"): the height and the radius of the mob decide
## the size of the model, so the model matches the nameplate and the
## collision shape of the client.
##
## The mini-boss is not built here: its model belongs to the pipeline of the
## character models ("assets/characters/boss_character.glb"), and that
## pipeline stays untouched.

const GameDataRegistryType: GDScript = preload("res://shared/data/game_data_registry.gd")

const OUTPUT_DIRECTORY: String = "res://assets/mobs"
const EXPORT_MARKER: String = "MOB_EXPORT_OK"

# The body plan of every kind of the mob.
#
# The plan is the silhouette of the model. Every kind of the mob has its own
# plan, so the mobs of the world are told apart by their shape and not only
# by their nameplate. The mini-boss has no plan here, because its model comes
# from the pipeline of the character models.
const BODY_PLANS: Dictionary = {
	"training_slime": "slime",
	"training_wolf": "beast",
	"cave_rat": "rodent",
	"bog_lurker": "brute",
	"venom_spider": "spider",
	"ruin_sentinel": "sentinel",
}

# The clips of the model. The names are the ones that
# "client/scripts/character_animator.gd" looks for.
const CLIP_IDLE: String = "Idle"
const CLIP_WALK: String = "Walk"
const CLIP_RUN: String = "Run"
const CLIP_ATTACK: String = "Attack"

# The pivots of the body are the nodes that the clips swing, and every pivot
# of the exporter carries this prefix.
const PIVOT_PREFIX: String = "Pivot_"


func _initialize() -> void:
	var registries: Dictionary = GameDataRegistryType.load_all()
	if registries.is_empty():
		push_error("The registries of the game are not valid")
		quit(1)
		return
	var mobs: Dictionary = registries.get("mobs", {})
	if not DirAccess.dir_exists_absolute(OUTPUT_DIRECTORY):
		DirAccess.make_dir_recursive_absolute(OUTPUT_DIRECTORY)
	for mob_id: String in BODY_PLANS:
		var definition: Dictionary = mobs.get(mob_id, {})
		if definition.is_empty():
			push_error("The mob %s is not in the registry" % mob_id)
			quit(1)
			return
		if not _export_mob(mob_id, definition):
			quit(1)
			return
	print(EXPORT_MARKER)
	quit(0)


## Exports the model of one kind of the mob.
func _export_mob(mob_id: String, definition: Dictionary) -> bool:
	var body_height: float = float(definition.get("visual_height", 1.0))
	var body_radius: float = float(definition.get("visual_radius", 0.5))
	var plan: String = str(BODY_PLANS[mob_id])
	var built: Dictionary = _build_mob_root(plan, body_height, body_radius)
	var root: Node3D = built["root"]
	get_root().add_child(root)
	var gltf_document: GLTFDocument = GLTFDocument.new()
	var gltf_state: GLTFState = GLTFState.new()
	var error: int = gltf_document.append_from_scene(root, gltf_state)
	if error != OK:
		push_error("The glTF export of %s failed with the code %d" % [mob_id, error])
		_drop_root(root)
		return false
	var output_path: String = "%s/%s.glb" % [OUTPUT_DIRECTORY, mob_id]
	error = gltf_document.write_to_filesystem(gltf_state, output_path)
	_drop_root(root)
	if error != OK:
		push_error("The file %s was not written with the code %d" % [output_path, error])
		return false
	print(
		"Mob model written: %s (height %.2f, radius %.2f, plan %s)"
		% [output_path, body_height, body_radius, plan]
	)
	return true


## Removes the exported scene from the tree and frees it.
func _drop_root(root: Node3D) -> void:
	get_root().remove_child(root)
	root.free()


## Builds the scene of one kind of the mob.
func _build_mob_root(
	plan: String,
	body_height: float,
	body_radius: float,
) -> Dictionary:
	var body: Node3D = Node3D.new()
	body.name = "Body"
	match plan:
		"slime":
			_build_slime(body, body_height, body_radius)
		"beast":
			_build_beast(body, body_height, body_radius)
		"rodent":
			_build_rodent(body, body_height, body_radius)
		"brute":
			_build_brute(body, body_height, body_radius)
		"spider":
			_build_spider(body, body_height, body_radius)
		"sentinel":
			_build_sentinel(body, body_height, body_radius)
		_:
			push_error("Unknown body plan: %s" % plan)
	var root: Node3D = Node3D.new()
	root.name = "Mob"
	root.add_child(body)
	root.add_child(_build_animation_player(body))
	return {"root": root}


## Builds the model of the slime: a low blob of jelly with a dome and eyes.
func _build_slime(body: Node3D, body_height: float, body_radius: float) -> void:
	body.add_child(_make_sphere(
		"Blob",
		body_radius,
		Vector3(0.0, body_height * 0.3, 0.0),
		Vector3(1.0, 0.72, 1.0),
	))
	body.add_child(_make_sphere(
		"Dome",
		body_radius * 0.62,
		Vector3(0.0, body_height * 0.55, 0.0),
	))
	body.add_child(_make_sphere(
		"EyeL",
		body_radius * 0.13,
		Vector3(-body_radius * 0.26, body_height * 0.42, body_radius * 0.52),
	))
	body.add_child(_make_sphere(
		"EyeR",
		body_radius * 0.13,
		Vector3(body_radius * 0.26, body_height * 0.42, body_radius * 0.52),
	))
	body.add_child(_make_cylinder(
		"Puddle",
		body_radius * 1.25,
		body_height * 0.04,
		Vector3(0.0, body_height * 0.02, 0.0),
	))


## Builds the model of the wolf: a body on four legs with a head and a tail.
func _build_beast(body: Node3D, body_height: float, body_radius: float) -> void:
	var body_length: float = body_radius * 2.6
	var hip_height: float = body_height * 0.5
	body.add_child(_make_cylinder(
		"Torso",
		body_radius * 0.62,
		body_length,
		Vector3(0.0, hip_height, 0.0),
		Vector3(90.0, 0.0, 0.0),
	))
	body.add_child(_make_sphere(
		"Head",
		body_radius * 0.52,
		Vector3(0.0, hip_height + body_height * 0.16, body_length * 0.46),
	))
	body.add_child(_make_box(
		"Snout",
		Vector3(body_radius * 0.42, body_radius * 0.34, body_radius * 0.7),
		Vector3(0.0, hip_height + body_height * 0.08, body_length * 0.72),
	))
	body.add_child(_make_cone(
		"EarL",
		body_radius * 0.16,
		body_radius * 0.4,
		Vector3(-body_radius * 0.24, hip_height + body_height * 0.34, body_length * 0.42),
	))
	body.add_child(_make_cone(
		"EarR",
		body_radius * 0.16,
		body_radius * 0.4,
		Vector3(body_radius * 0.24, hip_height + body_height * 0.34, body_length * 0.42),
	))
	body.add_child(_make_cylinder(
		"Tail",
		body_radius * 0.12,
		body_radius * 1.1,
		Vector3(0.0, hip_height + body_height * 0.14, -body_length * 0.6),
		Vector3(60.0, 0.0, 0.0),
	))
	_add_leg(body, "LegFL", Vector3(-body_radius * 0.42, hip_height, body_length * 0.36), body_radius, body_height)
	_add_leg(body, "LegFR", Vector3(body_radius * 0.42, hip_height, body_length * 0.36), body_radius, body_height)
	_add_leg(body, "LegBL", Vector3(-body_radius * 0.42, hip_height, -body_length * 0.36), body_radius, body_height)
	_add_leg(body, "LegBR", Vector3(body_radius * 0.42, hip_height, -body_length * 0.36), body_radius, body_height)


## Builds the model of the rat: a small body with big ears and a long tail.
func _build_rodent(body: Node3D, body_height: float, body_radius: float) -> void:
	var body_length: float = body_radius * 2.2
	var hip_height: float = body_height * 0.42
	body.add_child(_make_cylinder(
		"Torso",
		body_radius * 0.66,
		body_length,
		Vector3(0.0, hip_height, 0.0),
		Vector3(90.0, 0.0, 0.0),
	))
	body.add_child(_make_sphere(
		"Head",
		body_radius * 0.5,
		Vector3(0.0, hip_height + body_height * 0.18, body_length * 0.44),
	))
	body.add_child(_make_sphere(
		"EarL",
		body_radius * 0.34,
		Vector3(-body_radius * 0.3, hip_height + body_height * 0.38, body_length * 0.4),
		Vector3(1.0, 1.0, 0.35),
	))
	body.add_child(_make_sphere(
		"EarR",
		body_radius * 0.34,
		Vector3(body_radius * 0.3, hip_height + body_height * 0.38, body_length * 0.4),
		Vector3(1.0, 1.0, 0.35),
	))
	body.add_child(_make_cylinder(
		"Tail",
		body_radius * 0.07,
		body_radius * 2.2,
		Vector3(0.0, hip_height + body_height * 0.08, -body_length * 0.78),
		Vector3(75.0, 0.0, 0.0),
	))
	_add_leg(body, "LegFL", Vector3(-body_radius * 0.4, hip_height, body_length * 0.3), body_radius, body_height)
	_add_leg(body, "LegFR", Vector3(body_radius * 0.4, hip_height, body_length * 0.3), body_radius, body_height)
	_add_leg(body, "LegBL", Vector3(-body_radius * 0.4, hip_height, -body_length * 0.3), body_radius, body_height)
	_add_leg(body, "LegBR", Vector3(body_radius * 0.4, hip_height, -body_length * 0.3), body_radius, body_height)


## Builds the model of the lurker: a hunched brute with heavy arms.
func _build_brute(body: Node3D, body_height: float, body_radius: float) -> void:
	var shoulder_height: float = body_height * 0.66
	body.add_child(_make_cylinder(
		"Torso",
		body_radius * 0.86,
		body_height * 0.44,
		Vector3(0.0, body_height * 0.44, 0.0),
		Vector3(14.0, 0.0, 0.0),
	))
	body.add_child(_make_sphere(
		"ShoulderL",
		body_radius * 0.42,
		Vector3(-body_radius * 0.78, shoulder_height, 0.0),
	))
	body.add_child(_make_sphere(
		"ShoulderR",
		body_radius * 0.42,
		Vector3(body_radius * 0.78, shoulder_height, 0.0),
	))
	body.add_child(_make_sphere(
		"Head",
		body_radius * 0.44,
		Vector3(0.0, body_height * 0.78, body_radius * 0.36),
	))
	body.add_child(_make_cone(
		"TuskL",
		body_radius * 0.1,
		body_radius * 0.4,
		Vector3(-body_radius * 0.2, body_height * 0.72, body_radius * 0.62),
		Vector3(-70.0, 0.0, 0.0),
	))
	body.add_child(_make_cone(
		"TuskR",
		body_radius * 0.1,
		body_radius * 0.4,
		Vector3(body_radius * 0.2, body_height * 0.72, body_radius * 0.62),
		Vector3(-70.0, 0.0, 0.0),
	))
	_add_leg(body, "ArmL", Vector3(-body_radius * 0.86, shoulder_height, 0.0), body_radius * 0.34, body_height, 0.42)
	_add_leg(body, "ArmR", Vector3(body_radius * 0.86, shoulder_height, 0.0), body_radius * 0.34, body_height, 0.42)
	_add_leg(body, "LegBL", Vector3(-body_radius * 0.34, body_height * 0.22, 0.0), body_radius * 0.3, body_height, 0.3)
	_add_leg(body, "LegBR", Vector3(body_radius * 0.34, body_height * 0.22, 0.0), body_radius * 0.3, body_height, 0.3)


## Builds the model of the spider: a round body with eight long legs.
func _build_spider(body: Node3D, body_height: float, body_radius: float) -> void:
	var leg_height: float = body_height * 0.46
	body.add_child(_make_sphere(
		"Abdomen",
		body_radius * 0.78,
		Vector3(0.0, leg_height, -body_radius * 0.42),
		Vector3(1.0, 0.86, 1.15),
	))
	body.add_child(_make_sphere(
		"Head",
		body_radius * 0.44,
		Vector3(0.0, leg_height, body_radius * 0.5),
	))
	for index: int in range(4):
		var side: float = -1.0 if index < 2 else 1.0
		var row: float = float(index % 2)
		var leg_name: String = "Leg%d" % index
		var joint: Vector3 = Vector3(
			side * body_radius * 0.5,
			leg_height,
			body_radius * 0.4 - row * body_radius * 0.9,
		)
		_add_leg(body, leg_name, joint, body_radius * 0.1, body_height)
	body.add_child(_make_sphere(
		"EyeL",
		body_radius * 0.09,
		Vector3(-body_radius * 0.16, leg_height + body_radius * 0.14, body_radius * 0.78),
	))
	body.add_child(_make_sphere(
		"EyeR",
		body_radius * 0.09,
		Vector3(body_radius * 0.16, leg_height + body_radius * 0.14, body_radius * 0.78),
	))


## Builds the model of the sentinel: an armored figure with plates and horns.
func _build_sentinel(body: Node3D, body_height: float, body_radius: float) -> void:
	var shoulder_height: float = body_height * 0.7
	body.add_child(_make_cylinder(
		"Torso",
		body_radius * 0.8,
		body_height * 0.4,
		Vector3(0.0, body_height * 0.5, 0.0),
	))
	body.add_child(_make_box(
		"ChestPlate",
		Vector3(body_radius * 1.5, body_height * 0.2, body_radius * 0.7),
		Vector3(0.0, body_height * 0.54, body_radius * 0.32),
	))
	body.add_child(_make_sphere(
		"ShoulderL",
		body_radius * 0.46,
		Vector3(-body_radius * 0.86, shoulder_height, 0.0),
	))
	body.add_child(_make_sphere(
		"ShoulderR",
		body_radius * 0.46,
		Vector3(body_radius * 0.86, shoulder_height, 0.0),
	))
	body.add_child(_make_box(
		"Head",
		Vector3(body_radius * 0.72, body_radius * 0.62, body_radius * 0.66),
		Vector3(0.0, body_height * 0.84, 0.0),
	))
	body.add_child(_make_cone(
		"HornL",
		body_radius * 0.14,
		body_radius * 0.5,
		Vector3(-body_radius * 0.32, body_height * 0.98, 0.0),
		Vector3(0.0, 0.0, 22.0),
	))
	body.add_child(_make_cone(
		"HornR",
		body_radius * 0.14,
		body_radius * 0.5,
		Vector3(body_radius * 0.32, body_height * 0.98, 0.0),
		Vector3(0.0, 0.0, -22.0),
	))
	body.add_child(_make_box(
		"Shield",
		Vector3(body_radius * 0.2, body_height * 0.34, body_radius * 0.9),
		Vector3(-body_radius * 1.1, body_height * 0.5, body_radius * 0.2),
	))
	_add_leg(body, "ArmL", Vector3(-body_radius * 0.92, shoulder_height, 0.0), body_radius * 0.3, body_height, 0.38)
	_add_leg(body, "ArmR", Vector3(body_radius * 0.92, shoulder_height, 0.0), body_radius * 0.3, body_height, 0.38)
	_add_leg(body, "LegBL", Vector3(-body_radius * 0.34, body_height * 0.26, 0.0), body_radius * 0.32, body_height, 0.32)
	_add_leg(body, "LegBR", Vector3(body_radius * 0.34, body_height * 0.26, 0.0), body_radius * 0.32, body_height, 0.32)


## Adds one limb of a mob under a pivot, so the clips can swing it.
func _add_leg(
	body: Node3D,
	part_name: String,
	joint: Vector3,
	thickness: float,
	body_height: float,
	length_ratio: float = 0.34,
) -> void:
	var limb: MeshInstance3D = _make_cylinder(
		part_name,
		thickness,
		body_height * length_ratio,
		Vector3(joint.x, joint.y - body_height * length_ratio * 0.5, joint.z),
	)
	body.add_child(limb)
	_attach_to_pivot(body, part_name, "Pivot_" + part_name, joint.y)


## Moves a limb under a pivot at the height of its joint.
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
	rotation_degrees: Vector3 = Vector3.ZERO,
) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	var instance: MeshInstance3D = _make_instance(part_name, mesh, position)
	instance.rotation_degrees = rotation_degrees
	return instance


## Makes a sphere part of the model.
func _make_sphere(
	part_name: String,
	radius: float,
	position: Vector3,
	scale: Vector3 = Vector3.ONE,
) -> MeshInstance3D:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var instance: MeshInstance3D = _make_instance(part_name, mesh, position)
	instance.scale = scale
	return instance


## Makes a cone part of the model.
func _make_cone(
	part_name: String,
	radius: float,
	height: float,
	position: Vector3,
	rotation_degrees: Vector3 = Vector3.ZERO,
) -> MeshInstance3D:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	var instance: MeshInstance3D = _make_instance(part_name, mesh, position)
	instance.rotation_degrees = rotation_degrees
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


## Makes the plain material of the exported parts.
##
## The shader of the client cannot travel inside a glTF file, so the parts get
## a plain material here. The client replaces the material of every mesh with
## its own toon shader when it loads the model.
func _make_plain_material() -> StandardMaterial3D:
	var plain_material: StandardMaterial3D = StandardMaterial3D.new()
	plain_material.albedo_color = Color(0.78, 0.78, 0.82)
	plain_material.roughness = 0.7
	return plain_material


## Builds the animation player with the clips of the mob.
##
## The clips animate the pivots of the body, so they need no skeleton: the
## model stays a small file that the client can load and shade by itself.
func _build_animation_player(body: Node3D) -> AnimationPlayer:
	var animation_player: AnimationPlayer = AnimationPlayer.new()
	animation_player.name = "AnimationPlayer"
	var pivots: PackedStringArray = _collect_pivots(body)
	var library: AnimationLibrary = AnimationLibrary.new()
	library.add_animation(CLIP_IDLE, _build_idle_clip())
	library.add_animation(CLIP_WALK, _build_locomotion_clip(pivots, 1.0, 0.03, 24.0))
	library.add_animation(CLIP_RUN, _build_locomotion_clip(pivots, 0.6, 0.06, 36.0))
	library.add_animation(CLIP_ATTACK, _build_attack_clip(pivots))
	animation_player.add_animation_library("", library)
	return animation_player


## Builds the idle clip: the body breathes and bobs over the ground.
func _build_idle_clip() -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 2.0
	animation.loop_mode = Animation.LOOP_LINEAR
	var body_track: int = animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(body_track, NodePath("Body:position"))
	animation.track_insert_key(body_track, 0.0, Vector3.ZERO)
	animation.track_insert_key(body_track, 1.0, Vector3(0.0, 0.02, 0.0))
	animation.track_insert_key(body_track, 2.0, Vector3.ZERO)
	return animation


## Builds the locomotion clip: the body bobs and the limbs swing.
func _build_locomotion_clip(
	pivots: PackedStringArray,
	length: float,
	bob: float,
	swing_degrees: float,
) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_LINEAR
	var body_track: int = animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(body_track, NodePath("Body:position"))
	animation.track_insert_key(body_track, 0.0, Vector3.ZERO)
	animation.track_insert_key(body_track, length * 0.25, Vector3(0.0, -bob, 0.0))
	animation.track_insert_key(body_track, length * 0.5, Vector3.ZERO)
	animation.track_insert_key(body_track, length * 0.75, Vector3(0.0, -bob, 0.0))
	animation.track_insert_key(body_track, length, Vector3.ZERO)
	for index: int in range(pivots.size()):
		var phase: float = 0.0 if index % 2 == 0 else 0.5
		_add_swing_track(
			animation,
			pivots[index],
			swing_degrees,
			length,
			phase,
		)
	return animation


## Builds the attack clip: the first limb swings forward and back.
func _build_attack_clip(pivots: PackedStringArray) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.9
	animation.loop_mode = Animation.LOOP_NONE
	if pivots.is_empty():
		# A kind of the mob without a limb has no pivot to swing, so the clip
		# moves the body itself: the mob lunges forward and comes back. An empty
		# clip would be dropped by the glTF writer, so the model of such a kind
		# would lose its attack.
		var body_track: int = animation.add_track(Animation.TYPE_POSITION_3D)
		animation.track_set_path(body_track, NodePath("Body:position"))
		animation.track_insert_key(body_track, 0.0, Vector3.ZERO)
		animation.track_insert_key(body_track, 0.3, Vector3(0.0, 0.0, 0.14))
		animation.track_insert_key(body_track, 0.9, Vector3.ZERO)
		return animation
	var arm_track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
	animation.track_set_path(arm_track, NodePath("Body/%s:rotation" % pivots[0]))
	animation.track_insert_key(arm_track, 0.0, Quaternion(Vector3.RIGHT, 0.0))
	animation.track_insert_key(
		arm_track,
		0.3,
		Quaternion(Vector3.RIGHT, deg_to_rad(-75.0)),
	)
	animation.track_insert_key(arm_track, 0.9, Quaternion(Vector3.RIGHT, 0.0))
	return animation


## Adds a track that swings one limb back and forth.
func _add_swing_track(
	animation: Animation,
	pivot_path: String,
	swing_degrees: float,
	length: float,
	phase: float,
) -> void:
	var track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
	animation.track_set_path(track, NodePath("Body/%s:rotation" % pivot_path))
	var angle: float = deg_to_rad(swing_degrees)
	animation.track_insert_key(track, 0.0, Quaternion(Vector3.RIGHT, angle))
	animation.track_insert_key(
		track,
		length * (0.5 + phase * 0.5),
		Quaternion(Vector3.RIGHT, -angle),
	)
	animation.track_insert_key(track, length, Quaternion(Vector3.RIGHT, angle))


## Collects the pivots of the body of the model.
##
## The clips swing the pivots that the body really has, so a kind of the mob
## without a limb gets no track for it and the model stays a valid glTF file.
func _collect_pivots(body: Node3D) -> PackedStringArray:
	var pivots: PackedStringArray = PackedStringArray()
	for child: Node in body.get_children():
		if not child is Node3D:
			continue
		if not str(child.name).begins_with(PIVOT_PREFIX):
			continue
		pivots.append(str(child.name))
	return pivots
