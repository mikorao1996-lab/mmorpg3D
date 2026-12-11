extends RefCounted

const CharacterMeshBuilderType: GDScript = preload(
	"res://client/scripts/character_mesh_builder.gd"
)


func run() -> bool:
	var parent: Node3D = Node3D.new()
	var low: Dictionary = CharacterMeshBuilderType.build_character(
		parent,
		Color.BLUE,
		false,
		CharacterMeshBuilderType.Quality.LOW,
	)
	var medium: Dictionary = CharacterMeshBuilderType.build_character(
		parent,
		Color.GREEN,
		false,
		CharacterMeshBuilderType.Quality.MEDIUM,
	)
	var high: Dictionary = CharacterMeshBuilderType.build_character(
		parent,
		Color.RED,
		false,
		CharacterMeshBuilderType.Quality.HIGH,
	)
	var boss: Dictionary = CharacterMeshBuilderType.build_character(
		parent,
		Color.RED,
		true,
		CharacterMeshBuilderType.Quality.LOW,
	)

	if not _has_expected_parts(low, 2):
		parent.free()
		return false
	if not _has_expected_parts(medium, 5):
		parent.free()
		return false
	if not _has_expected_parts(high, 7):
		parent.free()
		return false
	if not _has_expected_parts(boss, 2):
		parent.free()
		return false
	if not _check_grounded(low, "low") \
			or not _check_grounded(medium, "medium") \
			or not _check_grounded(high, "high") \
			or not _check_grounded(boss, "boss"):
		parent.free()
		return false
	var fallback: Dictionary = CharacterMeshBuilderType.build_glb_character(
		parent,
		"res://assets/characters/missing_test_model.glb",
		Color.BLUE,
		false,
		CharacterMeshBuilderType.Quality.LOW,
	)
	if not _has_expected_parts(fallback, 2):
		parent.free()
		return false
	if not _check_grounded(fallback, "procedural fallback"):
		parent.free()
		return false
	if fallback["skeleton"] != null or fallback["animation_player"] != null:
		push_error("A procedural GLB fallback returned animation resources")
		parent.free()
		return false
	var loaded: Dictionary = CharacterMeshBuilderType.build_glb_character(
		parent,
		"res://tests/fixtures/character_model_fixture.tscn",
		Color.BLUE,
		false,
		CharacterMeshBuilderType.Quality.MEDIUM,
	)
	if loaded["skeleton"] == null or loaded["animation_player"] == null:
		push_error("The GLB loader did not return the model's animation nodes")
		parent.free()
		return false
	var loaded_visual: MeshInstance3D = loaded["root"].get_node("Visual")
	if loaded_visual.material_override != loaded["material"]:
		push_error("The GLB loader did not apply the character material")
		parent.free()
		return false
	if not _check_grounded(loaded, "loaded model"):
		parent.free()
		return false
	if (boss["material"] as ShaderMaterial).shader \
			!= load("res://client/shaders/character_boss.gdshader"):
		push_error("A boss did not receive the boss shader")
		parent.free()
		return false

	parent.free()
	return true


func _check_grounded(character: Dictionary, label: String) -> bool:
	var minimum: float = CharacterMeshBuilderType.visual_min_y(character["root"])
	if absf(minimum) > 0.002:
		push_error(
			"The body of %s is not on the ground: min_y=%.4f" % [label, minimum]
		)
		return false
	return true


func _has_expected_parts(character: Dictionary, expected_count: int) -> bool:
	var root: Node3D = character["root"]
	var material: ShaderMaterial = character["material"]
	if root.get_child_count() != expected_count:
		push_error("Character mesh builder produced an unexpected number of parts")
		return false
	for part: Node in root.get_children():
		if not part is MeshInstance3D:
			push_error("A character part is not a mesh instance")
			return false
		if (part as MeshInstance3D).material_override != material:
			push_error("Character parts do not share their character material")
			return false
	return true
