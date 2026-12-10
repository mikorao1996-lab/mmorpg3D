extends SceneTree

## Builds the character models of the project and writes them as glTF binary
## files into "assets/characters".
##
## The models are the work of the project itself: the body comes from the rig
## of the project ("tools/character_export/humanoid_rig.gd"), which builds
## the bones of a humanoid and the parts of its body, and binds every part to
## the bones with weights. Nothing is downloaded and no external model is
## used, so the files carry no license questions.
##
## The clips of the animation are made by the code as well
## ("tools/character_export/character_clips.gd"), so they are the same for
## every model and can be changed in one place.
##
## The client loads the models at runtime and keeps the procedural body as the
## fallback, so a missing model is never a fatal error.

const CharacterRigType: GDScript = preload(
	"res://tools/character_export/character_rig.gd"
)
const CharacterClipsType: GDScript = preload(
	"res://tools/character_export/character_clips.gd"
)
const HumanoidRigType: GDScript = preload(
	"res://tools/character_export/humanoid_rig.gd"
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


## Builds the scene of one character: the skeleton, the body, and the clips.
##
## The parts of the body stand next to the skeleton and are bound to its
## bones, so the clips move the body without the parts falling apart.
func _build_character_root(
	is_boss: bool,
	body_height: float,
	body_radius: float,
) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Character"

	# The bones of the character and the skin that binds the body to them.
	var bones: Array = HumanoidRigType.build_bones(body_height, body_radius)
	var skeleton: Skeleton3D = CharacterRigType.build_skeleton(bones)
	root.add_child(skeleton)
	var skin: Skin = CharacterRigType.build_skin(bones)

	# The parts of the body, bound to the bones.
	var material: StandardMaterial3D = _make_plain_material()
	var parts: Array = HumanoidRigType.build_parts(body_height, body_radius, is_boss)
	for part: Dictionary in parts:
		root.add_child(_build_part(part, bones, skin, material))

	# The clips move the bones of the skeleton.
	var clip_bones: Dictionary = _clip_bones(bones)
	var clips: Dictionary = CharacterClipsType.build_clips(clip_bones, "humanoid")
	root.add_child(CharacterClipsType.build_animation_player(clips))
	return root


## Builds one part of the body and binds it to the bones.
func _build_part(
	part: Dictionary,
	bones: Array,
	skin: Skin,
	material: StandardMaterial3D,
) -> MeshInstance3D:
	return CharacterRigType.skinned_part(
		str(part["name"]),
		part["mesh"],
		part["xform"],
		bones,
		part["bones"],
		float(part["radius"]),
		skin,
		NodePath("../Skeleton3D"),
		material,
	)


## Returns the names of the bones that the clips move.
##
## The clips are written for the parts of a body and not for the names of the
## bones of the model, so the same clips work for every model.
func _clip_bones(bones: Array) -> Dictionary:
	var names: Dictionary = {}
	for definition: Dictionary in bones:
		names[str(definition["name"])] = str(definition["name"])
	return {
		"root": names.get("Root", ""),
		"hips": names.get("Hips", ""),
		"spine": names.get("Spine", ""),
		"chest": names.get("Chest", ""),
		"neck": names.get("Neck", ""),
		"head": names.get("Head", ""),
		"upper_arm_l": names.get("UpperArm.L", ""),
		"lower_arm_l": names.get("LowerArm.L", ""),
		"hand_l": names.get("Hand.L", ""),
		"upper_arm_r": names.get("UpperArm.R", ""),
		"lower_arm_r": names.get("LowerArm.R", ""),
		"hand_r": names.get("Hand.R", ""),
		"upper_leg_l": names.get("UpperLeg.L", ""),
		"lower_leg_l": names.get("LowerLeg.L", ""),
		"foot_l": names.get("Foot.L", ""),
		"upper_leg_r": names.get("UpperLeg.R", ""),
		"lower_leg_r": names.get("LowerLeg.R", ""),
		"foot_r": names.get("Foot.R", ""),
	}


## Makes the plain material of the exported parts.
##
## The shader of the client cannot travel inside a glTF file, so the parts
## get a plain material here. The client replaces the material of every
## mesh with its own toon or boss shader when it loads the model.
func _make_plain_material() -> StandardMaterial3D:
	var plain_material: StandardMaterial3D = StandardMaterial3D.new()
	plain_material.albedo_color = Color(0.82, 0.82, 0.86)
	plain_material.roughness = 0.65
	return plain_material
