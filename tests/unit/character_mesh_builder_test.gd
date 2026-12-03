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
	if (boss["material"] as ShaderMaterial).shader \
			!= load("res://client/shaders/character_boss.gdshader"):
		push_error("A boss did not receive the boss shader")
		parent.free()
		return false

	parent.free()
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
