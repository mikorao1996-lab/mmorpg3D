extends SceneTree

## Builds the models of the mobs of the project and writes them as glTF binary
## files into "res://assets/mobs".
##
## The models are the work of the project itself: the exporter builds the
## rig of every kind of the mob ("tools/character_export/mob_rig.gd"), binds
## the parts of its body to the bones of the rig with weights, and writes the
## clips of the animation ("tools/character_export/character_clips.gd").
## Nothing is downloaded and no external model is used, so the files carry no
## license questions.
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
const CharacterRigType: GDScript = preload(
	"res://tools/character_export/character_rig.gd"
)
const CharacterClipsType: GDScript = preload(
	"res://tools/character_export/character_clips.gd"
)
const MobRigType: GDScript = preload("res://tools/character_export/mob_rig.gd")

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
	var root: Node3D = _build_mob_root(plan, body_height, body_radius)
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
##
## The scene holds the skeleton, the parts of the body bound to the bones,
## and the clips of the animation.
func _build_mob_root(
	plan: String,
	body_height: float,
	body_radius: float,
) -> Node3D:
	var rig: Dictionary = MobRigType.build_rig(plan, body_height, body_radius)
	var bones: Array = rig["bones"]
	var parts: Array = rig["parts"]
	var root: Node3D = Node3D.new()
	root.name = "Mob"

	var skeleton: Skeleton3D = CharacterRigType.build_skeleton(bones)
	root.add_child(skeleton)
	var skin: Skin = CharacterRigType.build_skin(bones)
	var material: StandardMaterial3D = _make_plain_material()
	for part: Dictionary in parts:
		root.add_child(_build_part(part, bones, skin, material))

	var clip_bones: Dictionary = rig["clip_bones"]
	var clips: Dictionary = CharacterClipsType.build_clips(
		clip_bones,
		str(rig["style"]),
	)
	root.add_child(CharacterClipsType.build_animation_player(clips))
	return root


## Builds one part of the body of a mob and binds it to the bones.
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


## Makes the plain material of the exported parts.
##
## The shader of the client cannot travel inside a glTF file, so the parts
## get a plain material here. The client replaces the material of every mesh
## with its own toon shader when it loads the model.
func _make_plain_material() -> StandardMaterial3D:
	var plain_material: StandardMaterial3D = StandardMaterial3D.new()
	plain_material.albedo_color = Color(0.78, 0.78, 0.82)
	plain_material.roughness = 0.7
	return plain_material
