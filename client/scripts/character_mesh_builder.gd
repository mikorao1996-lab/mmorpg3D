class_name CharacterMeshBuilder
extends RefCounted

const ToonShaderType: Shader = preload("res://client/shaders/character_toon.gdshader")
const BossShaderType: Shader = preload("res://client/shaders/character_boss.gdshader")

enum Quality { LOW, MEDIUM, HIGH }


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

	if parent != null:
		parent.add_child(root)
	return {"root": root, "material": material}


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
