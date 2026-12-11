extends RefCounted

## Checks the character models of the project.
##
## The models live in "assets/characters" and are built by the project itself
## with "tools/export_character.ps1". The test checks three things:
##
## - the model files are there and are valid glTF files with meshes and with
##   the animation clips that the client plays;
## - the client loads the models through its own loader, with its own shader,
##   and the models are found by the paths of the client;
## - the procedural body still works when a model file is not there.

const CharacterMeshBuilderType: GDScript = preload(
	"res://client/scripts/character_mesh_builder.gd"
)
const EntityViewManagerType: GDScript = preload(
	"res://client/scripts/entity_view_manager.gd"
)

const BASE_MODEL_PATH: String = "res://assets/characters/base_character.glb"
const BOSS_MODEL_PATH: String = "res://assets/characters/boss_character.glb"
const MISSING_MODEL_PATH: String = "res://assets/characters/missing_test_model.glb"

const REQUIRED_CLIPS: PackedStringArray = ["Idle", "Walk", "Run", "Attack"]
const MINIMUM_MESH_COUNT: int = 7


func run() -> bool:
	if not _check_model_file(BASE_MODEL_PATH):
		return false
	if not _check_model_file(BOSS_MODEL_PATH):
		return false
	if not _check_client_paths():
		return false
	if not _check_client_loader():
		return false
	if not _check_boss_view():
		return false
	if not _check_procedural_fallback():
		return false
	return true


## Checks that a model file is there and that it is a valid glTF file.
func _check_model_file(model_path: String) -> bool:
	if not FileAccess.file_exists(model_path):
		push_error("The character model %s is missing" % model_path)
		return false
	var gltf_document: GLTFDocument = GLTFDocument.new()
	var gltf_state: GLTFState = GLTFState.new()
	var error: int = gltf_document.append_from_file(model_path, gltf_state)
	if error != OK:
		push_error(
			"The character model %s is not a valid glTF file" % model_path
		)
		return false
	if gltf_state.get_meshes().is_empty():
		push_error("The character model %s has no meshes" % model_path)
		return false
	if not _has_required_clips(gltf_state.get_animations()):
		push_error(
			"The character model %s has not the animation clips of the client"
			% model_path
		)
		return false
	return true


## Checks that the animations of a model hold the clips of the client.
##
## The glTF exporter keeps the name of a clip in the "original_name" of the
## animation, because the name of the animation inside a glTF file is not
## always the name of the clip.
func _has_required_clips(animations: Array) -> bool:
	var names: PackedStringArray = PackedStringArray()
	for animation: GLTFAnimation in animations:
		names.append(str(animation.get("original_name")))
	for required_clip: String in REQUIRED_CLIPS:
		if not names.has(required_clip):
			return false
	return true


## Checks that the paths of the client point at the models of the project.
func _check_client_paths() -> bool:
	if str(EntityViewManagerType.CHARACTER_GLB_PATH) != BASE_MODEL_PATH:
		push_error("The client does not load the base character model")
		return false
	if str(EntityViewManagerType.BOSS_CHARACTER_GLB_PATH) != BOSS_MODEL_PATH:
		push_error("The client does not load the boss character model")
		return false
	return true


## Checks that the client loads the models with its own loader.
##
## The import cache of Godot holds the imported models. A fresh copy of the
## project has no cache yet, so the test only reports it and keeps the check
## of the files themselves.
func _check_client_loader() -> bool:
	var parent: Node3D = Node3D.new()
	var base_loaded: bool = _check_loaded_model(
		parent,
		BASE_MODEL_PATH,
		"res://client/shaders/character_toon.gdshader",
	)
	var boss_loaded: bool = _check_loaded_model(
		parent,
		BOSS_MODEL_PATH,
		"res://client/shaders/character_boss.gdshader",
	)
	parent.free()
	return base_loaded and boss_loaded


## Loads one model through the loader of the client and checks it.
func _check_loaded_model(
	parent: Node3D,
	model_path: String,
	expected_shader_path: String,
) -> bool:
	if not ResourceLoader.exists(model_path):
		print(
			"CHARACTER_MODEL_IMPORT_CACHE_MISSING: %s is not imported yet"
			% model_path
		)
		return true
	var built: Dictionary = CharacterMeshBuilderType.build_glb_character(
		parent,
		model_path,
		Color.BLUE,
		model_path == BOSS_MODEL_PATH,
		CharacterMeshBuilderType.Quality.MEDIUM,
	)
	var animation_player: AnimationPlayer = built["animation_player"]
	if animation_player == null:
		push_error("The client did not find the animation player of %s" % model_path)
		return false
	var clips: PackedStringArray = animation_player.get_animation_list()
	for required_clip: String in REQUIRED_CLIPS:
		if not clips.has(required_clip):
			push_error(
				"The model %s has not the clip %s" % [model_path, required_clip]
			)
			return false
	var material: ShaderMaterial = built["material"]
	if material.shader != load(expected_shader_path):
		push_error(
			"The model %s did not receive the shader %s"
			% [model_path, expected_shader_path]
		)
		return false
	var mesh_count: int = _count_meshes(built["root"])
	if mesh_count < MINIMUM_MESH_COUNT:
		push_error(
			"The model %s has too few meshes: %d" % [model_path, mesh_count]
		)
		return false
	var minimum: float = CharacterMeshBuilderType.visual_min_y(built["root"])
	if absf(minimum) > 0.002:
		push_error(
			"The model %s does not stand on the ground: min_y=%.4f"
			% [model_path, minimum]
		)
		return false
	return true


## Checks that the mini-boss of the client is drawn with the boss model.
##
## The view of a boss holds the root of the model, and the loader gives that
## root the name CharacterGLB. An ordinary mob keeps the procedural body,
## because its shape comes from the registry of the game.
func _check_boss_view() -> bool:
	var root: Node3D = Node3D.new()
	var manager: RefCounted = EntityViewManagerType.new()
	manager.call(
		"setup",
		root,
		{"player_visual_height": 1.6, "player_visual_radius": 0.4},
		{
			"mobs": {
				"training_guardian": {
					"is_boss": true,
					"level": 5,
					"name_key": "mob_training_guardian",
					"visual_height": 1.8,
					"visual_radius": 0.75,
				},
				"training_slime": {
					"is_boss": false,
					"level": 1,
					"name_key": "mob_training_slime",
					"visual_height": 1.1,
					"visual_radius": 0.55,
				},
			},
		},
	)
	manager.call("ensure_mob_view", "training_guardian")
	manager.call("ensure_mob_view", "training_slime")
	var boss_view: Node3D = root.get_node_or_null("Mob_training_guardian")
	if boss_view == null:
		push_error("The client did not build the view of the mini-boss")
		root.free()
		return false
	if boss_view.get_node_or_null("CharacterGLB") == null:
		push_error("The mini-boss is not drawn with the boss model")
		root.free()
		return false
	var mob_view: Node3D = root.get_node_or_null("Mob_training_slime")
	if mob_view == null:
		push_error("The client did not build the view of an ordinary mob")
		root.free()
		return false
	# An ordinary mob has a model of its own, so it is drawn with that model
	# and not with the model of the mini-boss. A kind of the mob without a
	# model file keeps the procedural body.
	var mob_model_path: String = str(
		EntityViewManagerType.mob_model_path("training_slime")
	)
	if ResourceLoader.exists(mob_model_path):
		if mob_view.get_node_or_null("CharacterGLB") == null:
			push_error("An ordinary mob is not drawn with the model of its kind")
			root.free()
			return false
		var mob_material: ShaderMaterial = mob_view.get_meta(
			"character_material",
			null,
		)
		if mob_material == null or mob_material.shader != load(
			"res://client/shaders/character_toon.gdshader"
		):
			push_error("An ordinary mob does not use the toon shader of the client")
			root.free()
			return false
	elif mob_view.get_node_or_null("CharacterGLB") != null:
		push_error("An ordinary mob is drawn with a model that is not there")
		root.free()
		return false
	root.free()
	return true

## Counts the meshes of a loaded model.
func _count_meshes(node: Node) -> int:
	var count: int = 0
	if node is MeshInstance3D:
		count += 1
	for child: Node in node.get_children():
		count += _count_meshes(child)
	return count


## Checks that the procedural body still works without a model file.
func _check_procedural_fallback() -> bool:
	var parent: Node3D = Node3D.new()
	var built: Dictionary = CharacterMeshBuilderType.build_glb_character(
		parent,
		MISSING_MODEL_PATH,
		Color.BLUE,
		false,
		CharacterMeshBuilderType.Quality.LOW,
	)
	var root: Node3D = built["root"]
	if root.get_child_count() != 2:
		push_error("The procedural fallback did not build the body")
		parent.free()
		return false
	if built["skeleton"] != null or built["animation_player"] != null:
		push_error("The procedural fallback returned animation resources")
		parent.free()
		return false
	parent.free()
	return true
