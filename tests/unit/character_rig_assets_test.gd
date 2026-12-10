extends RefCounted

## Checks the skeleton, the weights, and the clips of the models that are on
## the disk.
##
## The models of the characters and of the mobs are built by the art pipeline
## of the project ("tools/export_character.ps1"). The test opens every model
## file as a glTF file and checks that:
##
## - the file carries a skin with the joints of a body;
## - the meshes of the file carry the weights of the bones, and the weights
##   of every vertex add up to one;
## - the file carries the clips the client plays: the idle, the walk, the
##   run, and the attack.
##
## The check is the same for every model, so a model that loses its skeleton
## fails the test.

const CharacterModelAssetsTestType: GDScript = preload(
	"res://tests/unit/character_model_assets_test.gd"
)
const EntityViewManagerType: GDScript = preload(
	"res://client/scripts/entity_view_manager.gd"
)

const REQUIRED_CLIPS: PackedStringArray = ["Idle", "Walk", "Run", "Attack"]

## The distance a sum of weights may be away from one. The weights are
## stored as floats, so the sum is not always exactly one.
const WEIGHT_TOLERANCE: float = 0.001


func run() -> bool:
	if not _check_model(BASE_MODEL_PATH):
		return false
	if not _check_model(BOSS_MODEL_PATH):
		return false
	for mob_id: String in _mob_ids():
		if not _check_model(EntityViewManagerType.mob_model_path(mob_id)):
			return false
	return true


## The models of the characters of the project.
const BASE_MODEL_PATH: String = "res://assets/characters/base_character.glb"
const BOSS_MODEL_PATH: String = "res://assets/characters/boss_character.glb"


## Returns the kinds of the mobs that have a model.
func _mob_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	var directory: String = "res://assets/mobs"
	var handles: PackedStringArray = PackedStringArray()
	var directory_access: DirAccess = DirAccess.open(directory)
	if directory_access == null:
		return ids
	directory_access.list_dir_begin()
	var entry: String = directory_access.get_next()
	while not entry.is_empty():
		if entry.ends_with(".glb"):
			ids.append(entry.trim_suffix(".glb"))
		entry = directory_access.get_next()
	directory_access.list_dir_end()
	ids.sort()
	return ids


## Opens one model file and checks the skin, the weights, and the clips.
func _check_model(model_path: String) -> bool:
	if not FileAccess.file_exists(model_path):
		push_error("The model %s is missing" % model_path)
		return false
	var gltf_document: GLTFDocument = GLTFDocument.new()
	var gltf_state: GLTFState = GLTFState.new()
	var error: int = gltf_document.append_from_file(model_path, gltf_state)
	if error != OK:
		push_error("The model %s is not a valid glTF file" % model_path)
		return false
	if not _check_skin(model_path, gltf_state):
		return false
	if not _check_weights(model_path, gltf_state):
		return false
	if not _check_clips(model_path, gltf_state):
		return false
	return true


## Checks that the model carries a skin with the joints of a body.
func _check_skin(model_path: String, gltf_state: GLTFState) -> bool:
	var skins: Array = gltf_state.get_skins()
	if skins.is_empty():
		push_error("The model %s has no skin" % model_path)
		return false
	for skin: GLTFSkin in skins:
		var joints: PackedInt32Array = skin.get("joints")
		if joints.is_empty():
			push_error("The skin of the model %s has no joint" % model_path)
			return false
		var inverse_binds: Array = skin.get("inverse_binds")
		if inverse_binds.size() != joints.size():
			push_error(
				"The skin of the model %s binds %d bones for %d joints"
				% [model_path, inverse_binds.size(), joints.size()]
			)
			return false
	return true


## Checks that the meshes of the model carry the weights of the bones.
##
## Every vertex must be bound to at least one bone, and the weights of the
## vertex must add up to one, so the vertex follows the bones exactly.
func _check_weights(model_path: String, gltf_state: GLTFState) -> bool:
	var meshes: Array = gltf_state.get_meshes()
	if meshes.is_empty():
		push_error("The model %s has no mesh" % model_path)
		return false
	var checked_meshes: int = 0
	for mesh: GLTFMesh in meshes:
		var importer_mesh: ImporterMesh = mesh.get("mesh") as ImporterMesh
		if importer_mesh == null:
			continue
		for surface_index: int in range(importer_mesh.get_surface_count()):
			var arrays: Array = importer_mesh.get_surface_arrays(surface_index)
			if arrays.is_empty():
				continue
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			if bones.is_empty() or weights.is_empty():
				push_error(
					"The mesh of the model %s carries no weight of the bones"
					% model_path
				)
				return false
			if bones.size() != weights.size():
				push_error(
					"The mesh of the model %s has %d bones for %d weights"
					% [model_path, bones.size(), weights.size()]
				)
				return false
			if not _weights_add_up(weights):
				push_error(
					"The weights of the mesh of the model %s do not add up to one"
					% model_path
				)
				return false
			checked_meshes += 1
	if checked_meshes <= 0:
		push_error("The model %s has no mesh with weights" % model_path)
		return false
	return true


## Checks that the weights of every vertex add up to one.
func _weights_add_up(weights: PackedFloat32Array) -> bool:
	var count: int = weights.size() / 4
	for vertex_index: int in range(count):
		var total: float = 0.0
		for slot: int in range(4):
			total += weights[vertex_index * 4 + slot]
		if absf(total - 1.0) > WEIGHT_TOLERANCE:
			return false
	return true


## Checks that the model carries the clips the client plays.
func _check_clips(model_path: String, gltf_state: GLTFState) -> bool:
	var names: PackedStringArray = PackedStringArray()
	for animation: GLTFAnimation in gltf_state.get_animations():
		names.append(str(animation.get("original_name")))
	for required_clip: String in REQUIRED_CLIPS:
		if not names.has(required_clip):
			push_error(
				"The model %s has not the clip %s" % [model_path, required_clip]
			)
			return false
	return true
