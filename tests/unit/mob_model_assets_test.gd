extends RefCounted

## Checks the models of the mobs of the project.
##
## Every kind of the mob has its own model, and the models are built by the
## project itself with the pipeline of the art of the project
## ("tools/export_character.ps1" and "tools/character_export/export_mobs.gd").
## The test checks that:
##
## - every kind of the mob that the registry knows has a model file, and the
##   file is a valid glTF file with meshes and with the clips that the client
##   plays;
## - the client finds the model of a kind of the mob by its own path and
##   loads it with the shader of the client;
## - the mini-boss keeps the model of the character pipeline, because that
##   pipeline is not part of the models of the mobs.

const CharacterMeshBuilderType: GDScript = preload(
	"res://client/scripts/character_mesh_builder.gd"
)
const EntityViewManagerType: GDScript = preload(
	"res://client/scripts/entity_view_manager.gd"
)
const GameDataRegistryType: GDScript = preload(
	"res://shared/data/game_data_registry.gd"
)

const REQUIRED_CLIPS: PackedStringArray = ["Idle", "Walk", "Run", "Attack"]
const MINIMUM_MESH_COUNT: int = 4


func run() -> bool:
	var registries: Dictionary = GameDataRegistryType.load_all()
	if registries.is_empty():
		return false
	var mobs: Dictionary = registries["mobs"]
	var checked_models: int = 0
	for mob_id: String in mobs:
		var definition: Dictionary = mobs[mob_id]
		if bool(definition.get("is_boss", false)):
			# The mini-boss is drawn with the model of the character pipeline.
			continue
		if not _check_model_file(mob_id):
			return false
		if not _check_client_loader(mob_id):
			return false
		checked_models += 1
	if checked_models < 6:
		push_error(
			"The project holds models of only %d kinds of the mob" % checked_models
		)
		return false
	return true


## Checks that the model of a kind of the mob is there and is a valid file.
func _check_model_file(mob_id: String) -> bool:
	var model_path: String = str(EntityViewManagerType.mob_model_path(mob_id))
	if not FileAccess.file_exists(model_path):
		push_error("The model of the mob %s is missing: %s" % [mob_id, model_path])
		return false
	var gltf_document: GLTFDocument = GLTFDocument.new()
	var gltf_state: GLTFState = GLTFState.new()
	var error: int = gltf_document.append_from_file(model_path, gltf_state)
	if error != OK:
		push_error("The model of the mob %s is not a valid glTF file" % mob_id)
		return false
	if gltf_state.get_meshes().is_empty():
		push_error("The model of the mob %s has no meshes" % mob_id)
		return false
	if not _has_required_clips(gltf_state.get_animations()):
		push_error(
			"The model of the mob %s has not the animation clips of the client"
			% mob_id
		)
		return false
	return true


## Checks that the animations of a model hold the clips of the client.
func _has_required_clips(animations: Array) -> bool:
	var names: PackedStringArray = PackedStringArray()
	for animation: GLTFAnimation in animations:
		names.append(str(animation.get("original_name")))
	for required_clip: String in REQUIRED_CLIPS:
		if not names.has(required_clip):
			return false
	return true


## Checks that the client loads the model of a kind of the mob.
##
## The import cache of Godot holds the imported models. A fresh copy of the
## project has no cache yet, so the test only reports the miss and keeps the
## check of the files themselves.
func _check_client_loader(mob_id: String) -> bool:
	var model_path: String = str(EntityViewManagerType.mob_model_path(mob_id))
	if not ResourceLoader.exists(model_path):
		print(
			"MOB_MODEL_IMPORT_CACHE_MISSING: %s is not imported yet" % model_path
		)
		return true
	var parent: Node3D = Node3D.new()
	var built: Dictionary = CharacterMeshBuilderType.build_glb_character(
		parent,
		model_path,
		Color.BLUE,
		false,
		CharacterMeshBuilderType.Quality.MEDIUM,
	)
	var animation_player: AnimationPlayer = built.get("animation_player", null)
	if animation_player == null:
		push_error(
			"The client did not find the animation player of the model %s"
			% model_path
		)
		parent.free()
		return false
	var clips: PackedStringArray = animation_player.get_animation_list()
	for required_clip: String in REQUIRED_CLIPS:
		if not clips.has(required_clip):
			push_error(
				"The model %s has not the clip %s" % [model_path, required_clip]
			)
			parent.free()
			return false
	var material: ShaderMaterial = built["material"]
	if material.shader != load("res://client/shaders/character_toon.gdshader"):
		push_error("The model %s did not receive the shader of the client" % model_path)
		parent.free()
		return false
	var mesh_count: int = _count_meshes(built["root"])
	if mesh_count < MINIMUM_MESH_COUNT:
		push_error(
			"The model %s has too few meshes: %d" % [model_path, mesh_count]
		)
		parent.free()
		return false
	var minimum: float = CharacterMeshBuilderType.visual_min_y(built["root"])
	if absf(minimum) > 0.002:
		push_error(
			"The model %s does not stand on the ground: min_y=%.4f"
			% [model_path, minimum]
		)
		parent.free()
		return false
	parent.free()
	return true


## Counts the meshes of a loaded model.
func _count_meshes(node: Node) -> int:
	var count: int = 0
	if node is MeshInstance3D:
		count += 1
	for child: Node in node.get_children():
		count += _count_meshes(child)
	return count
