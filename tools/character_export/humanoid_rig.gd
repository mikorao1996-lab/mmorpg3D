extends RefCounted

## The rig of the characters of the project.
##
## The rig is a body of bones and a body of parts. Every part knows the bones
## it may follow, so the arms follow the arms and the legs follow the legs.
## The parts are plain cylinders, boxes, and spheres, so the model keeps the
## simple look of the project and gets a real skeleton at the same time.
##
## The measures are shares of the height of the body, so one rig fits the
## player and the mini-boss.

const CharacterRigType: GDScript = preload(
	"res://tools/character_export/character_rig.gd"
)


## Builds the bones of a humanoid.
##
## The bones are the ones a human body has: the pelvis, the spine, the
## chest, the neck, the head, the shoulders, the arms, the legs, and the
## feet. Every bone hangs on the bone above it, so the body moves as one.
##
## The head of a bone is the joint, and the tail is the end of the bone. The
## tail tells the binder how far a vertex may follow the bone, so a joint
## bends in the right place.
static func build_bones(body_height: float, body_radius: float) -> Array:
	var height: float = body_height
	var arm_offset: float = body_radius * 0.94 + 0.04
	var leg_offset: float = body_radius * 0.32
	var bones: Array = [
		_bone("Root", "", Vector3.ZERO, Vector3(0.0, height * 0.12, 0.0)),
		_bone("Hips", "Root", Vector3(0.0, height * 0.5, 0.0), Vector3(0.0, height * 0.56, 0.0)),
		_bone("Spine", "Hips", Vector3(0.0, height * 0.56, 0.0), Vector3(0.0, height * 0.64, 0.0)),
		_bone("Chest", "Spine", Vector3(0.0, height * 0.64, 0.0), Vector3(0.0, height * 0.74, 0.0)),
		_bone("Neck", "Chest", Vector3(0.0, height * 0.74, 0.0), Vector3(0.0, height * 0.8, 0.0)),
		_bone("Head", "Neck", Vector3(0.0, height * 0.8, 0.0), Vector3(0.0, height * 0.98, 0.0)),
	]
	for side: int in range(2):
		var sign_value: float = -1.0 if side == 0 else 1.0
		var suffix: String = ".L" if side == 0 else ".R"
		var arm_x: float = arm_offset * sign_value
		var leg_x: float = leg_offset * sign_value
		bones.append_array([
			_bone(
				"Shoulder" + suffix,
				"Chest",
				Vector3(arm_x * 0.5, height * 0.72, 0.0),
				Vector3(arm_x, height * 0.72, 0.0),
			),
			_bone(
				"UpperArm" + suffix,
				"Shoulder" + suffix,
				Vector3(arm_x, height * 0.72, 0.0),
				Vector3(arm_x, height * 0.51, 0.0),
			),
			_bone(
				"LowerArm" + suffix,
				"UpperArm" + suffix,
				Vector3(arm_x, height * 0.51, 0.0),
				Vector3(arm_x, height * 0.31, 0.0),
			),
			_bone(
				"Hand" + suffix,
				"LowerArm" + suffix,
				Vector3(arm_x, height * 0.31, 0.0),
				Vector3(arm_x, height * 0.24, 0.0),
			),
			_bone(
				"UpperLeg" + suffix,
				"Hips",
				Vector3(leg_x, height * 0.5, 0.0),
				Vector3(leg_x, height * 0.26, 0.0),
			),
			_bone(
				"LowerLeg" + suffix,
				"UpperLeg" + suffix,
				Vector3(leg_x, height * 0.26, 0.0),
				Vector3(leg_x, height * 0.06, 0.0),
			),
			_bone(
				"Foot" + suffix,
				"LowerLeg" + suffix,
				Vector3(leg_x, height * 0.06, 0.0),
				Vector3(leg_x, height * 0.02, -height * 0.07),
			),
		])
	return bones


## Makes one definition of a bone.
static func _bone(
	name: String,
	parent: String,
	head: Vector3,
	tail: Vector3,
) -> Dictionary:
	return {
		"name": name,
		"parent": parent,
		"head": head,
		"tail": tail,
	}


## Builds the parts of the body of a humanoid.
##
## Every part carries the bones it may follow and the distance in which a
## bone pulls its vertices. The parts near a joint share the bones of the
## joint, so the body bends without tearing apart.
static func build_parts(
	body_height: float,
	body_radius: float,
	is_boss: bool,
) -> Array:
	var height: float = body_height
	var radius: float = body_radius
	var arm_offset: float = radius * 0.94 + 0.04
	var leg_offset: float = radius * 0.32
	var parts: Array = []
	parts.append({
		"name": "Pelvis",
		"mesh": _cylinder(radius * 0.62, height * 0.16),
		"xform": Transform3D(Basis(), Vector3(0.0, height * 0.5, 0.0)),
		"bones": ["Hips"],
		"radius": height * 0.1,
	})
	parts.append({
		"name": "Torso",
		"mesh": _tapered_cylinder(radius * 0.72, radius * 0.6, height * 0.28),
		"xform": Transform3D(Basis(), Vector3(0.0, height * 0.62, 0.0)),
		"bones": ["Hips", "Spine", "Chest"],
		"radius": height * 0.13,
	})
	parts.append({
		"name": "Head",
		"mesh": _sphere(radius * 0.6),
		"xform": Transform3D(Basis(), Vector3(0.0, height * 0.86, 0.0)),
		"bones": ["Neck", "Head"],
		"radius": height * 0.11,
	})
	for side: int in range(2):
		var sign_value: float = -1.0 if side == 0 else 1.0
		var suffix: String = ".L" if side == 0 else ".R"
		var arm_x: float = arm_offset * sign_value
		var leg_x: float = leg_offset * sign_value
		parts.append({
			"name": "UpperArm" + suffix,
			"mesh": _tapered_cylinder(radius * 0.21, radius * 0.17, height * 0.22),
			"xform": Transform3D(Basis(), Vector3(arm_x, height * 0.615, 0.0)),
			"bones": ["Shoulder" + suffix, "UpperArm" + suffix],
			"radius": height * 0.12,
		})
		parts.append({
			"name": "LowerArm" + suffix,
			"mesh": _tapered_cylinder(radius * 0.17, radius * 0.14, height * 0.2),
			"xform": Transform3D(Basis(), Vector3(arm_x, height * 0.41, 0.0)),
			"bones": ["UpperArm" + suffix, "LowerArm" + suffix],
			"radius": height * 0.12,
		})
		parts.append({
			"name": "Hand" + suffix,
			"mesh": _sphere(radius * 0.18),
			"xform": Transform3D(Basis(), Vector3(arm_x, height * 0.29, 0.0)),
			"bones": ["LowerArm" + suffix, "Hand" + suffix],
			"radius": height * 0.1,
		})
		parts.append({
			"name": "UpperLeg" + suffix,
			"mesh": _tapered_cylinder(radius * 0.3, radius * 0.25, height * 0.25),
			"xform": Transform3D(Basis(), Vector3(leg_x, height * 0.38, 0.0)),
			"bones": ["Hips", "UpperLeg" + suffix],
			"radius": height * 0.14,
		})
		parts.append({
			"name": "LowerLeg" + suffix,
			"mesh": _tapered_cylinder(radius * 0.25, radius * 0.2, height * 0.23),
			"xform": Transform3D(Basis(), Vector3(leg_x, height * 0.145, 0.0)),
			"bones": ["UpperLeg" + suffix, "LowerLeg" + suffix],
			"radius": height * 0.14,
		})
		parts.append({
			"name": "Foot" + suffix,
			"mesh": _box(Vector3(radius * 0.55, height * 0.06, radius * 0.9)),
			"xform": Transform3D(Basis(), Vector3(leg_x, height * 0.03, -radius * 0.16)),
			"bones": ["LowerLeg" + suffix, "Foot" + suffix],
			"radius": height * 0.12,
		})
	parts.append_array(_build_details(height, radius, arm_offset, leg_offset, is_boss))
	return parts


## Builds the details of a humanoid.
##
## The details are the marks of the rank of the character: a chest plate, a
## belt, shoulder pads, boots, and a hood. The mini-boss wears horns, spikes,
## and a cape as well.
static func _build_details(
	height: float,
	radius: float,
	arm_offset: float,
	leg_offset: float,
	is_boss: bool,
) -> Array:
	var details: Array = [
		{
			"name": "ChestPlate",
			"mesh": _box(Vector3(radius * 1.4, height * 0.2, radius * 0.7)),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.66, radius * 0.36)),
			"bones": ["Chest", "Spine"],
			"radius": height * 0.12,
		},
		{
			"name": "Belt",
			"mesh": _cylinder(radius * 0.66, height * 0.05),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.47, 0.0)),
			"bones": ["Hips"],
			"radius": height * 0.08,
		},
		{
			"name": "Hood",
			"mesh": _sphere(radius * 0.64),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.87, 0.0)),
			"bones": ["Head"],
			"radius": height * 0.1,
		},
	]
	for side: int in range(2):
		var sign_value: float = -1.0 if side == 0 else 1.0
		var suffix: String = ".L" if side == 0 else ".R"
		var arm_x: float = arm_offset * sign_value
		var leg_x: float = leg_offset * sign_value
		details.append({
			"name": "ShoulderPad" + suffix,
			"mesh": _sphere(radius * 0.3),
			"xform": Transform3D(Basis(), Vector3(arm_x, height * 0.73, 0.0)),
			"bones": ["Shoulder" + suffix, "UpperArm" + suffix],
			"radius": height * 0.1,
		})
		details.append({
			"name": "Boot" + suffix,
			"mesh": _box(Vector3(radius * 0.58, height * 0.07, radius * 0.95)),
			"xform": Transform3D(Basis(), Vector3(leg_x, height * 0.035, -radius * 0.16)),
			"bones": ["Foot" + suffix, "LowerLeg" + suffix],
			"radius": height * 0.11,
		})
	if not is_boss:
		return details
	details.append_array([
		{
			"name": "HornL",
			"mesh": _cone(radius * 0.14, radius * 0.5),
			"xform": Transform3D(
				Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(22.0))),
				Vector3(-radius * 0.34, height * 0.97, 0.0),
			),
			"bones": ["Head"],
			"radius": height * 0.08,
		},
		{
			"name": "HornR",
			"mesh": _cone(radius * 0.14, radius * 0.5),
			"xform": Transform3D(
				Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(-22.0))),
				Vector3(radius * 0.34, height * 0.97, 0.0),
			),
			"bones": ["Head"],
			"radius": height * 0.08,
		},
		{
			"name": "SpikeL",
			"mesh": _cone(radius * 0.16, radius * 0.55),
			"xform": Transform3D(
				Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(-18.0))),
				Vector3(-arm_offset, height * 0.83, 0.0),
			),
			"bones": ["Shoulder.L", "UpperArm.L"],
			"radius": height * 0.09,
		},
		{
			"name": "SpikeR",
			"mesh": _cone(radius * 0.16, radius * 0.55),
			"xform": Transform3D(
				Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(18.0))),
				Vector3(arm_offset, height * 0.83, 0.0),
			),
			"bones": ["Shoulder.R", "UpperArm.R"],
			"radius": height * 0.09,
		},
		{
			"name": "Cape",
			"mesh": _box(Vector3(radius * 1.15, height * 0.5, radius * 0.08)),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.55, -radius * 0.62)),
			"bones": ["Spine", "Chest", "Hips"],
			"radius": height * 0.13,
		},
	])
	return details


## Makes a cylinder of a part of the model.
static func _cylinder(radius: float, height: float) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	return mesh


## Makes a cylinder that is wider at the top than at the bottom.
static func _tapered_cylinder(
	top_radius: float,
	bottom_radius: float,
	height: float,
) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	return mesh


## Makes a sphere of a part of the model.
static func _sphere(radius: float) -> SphereMesh:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh


## Makes a box of a part of the model.
static func _box(size: Vector3) -> BoxMesh:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return mesh


## Makes a cone of a part of the model.
static func _cone(radius: float, height: float) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 2
	return mesh
