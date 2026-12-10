extends RefCounted

## The rig of the models of the mobs.
##
## The rig of a mob is simpler than the rig of a character: a mob has the
## bones it needs to move and no more. A slime has a body and a head, a
## beast has a body, a head, a tail, and four legs, and a brute has the
## bones of a small humanoid.
##
## Every part of the body carries the bones it may follow, so the legs of a
## beast follow the bones of the legs and never the bones of the body.
##
## The limbs of the mobs stand outside the body and reach the ground, so
## the clips of the walk and of the run can be seen.

## Builds the bones and the parts of one kind of the mob.
##
## The plan is the silhouette of the mob. The height and the radius come
## from the registry of the mobs, so the model matches the nameplate and the
## collision shape of the client.
static func build_rig(
	plan: String,
	body_height: float,
	body_radius: float,
) -> Dictionary:
	match plan:
		"slime":
			return _build_slime(body_height, body_radius)
		"beast":
			return _build_beast(body_height, body_radius)
		"rodent":
			return _build_beast(body_height, body_radius)
		"brute":
			return _build_biped(body_height, body_radius)
		"sentinel":
			return _build_biped(body_height, body_radius)
		"spider":
			return _build_spider(body_height, body_radius)
		_:
			return _build_slime(body_height, body_radius)


## Builds the rig of the slime.
##
## The slime is a blob of jelly: it has a body and a head, and it moves by
## hopping.
static func _build_slime(body_height: float, body_radius: float) -> Dictionary:
	var height: float = body_height
	var radius: float = body_radius
	var bones: Array = [
		_bone("Root", "", Vector3.ZERO, Vector3(0.0, height * 0.1, 0.0)),
		_bone("Body", "Root", Vector3(0.0, height * 0.2, 0.0), Vector3(0.0, height * 0.5, 0.0)),
		_bone("Head", "Body", Vector3(0.0, height * 0.5, 0.0), Vector3(0.0, height * 0.72, 0.0)),
	]
	var parts: Array = [
		{
			"name": "Blob",
			"mesh": _sphere(radius),
			"xform": Transform3D(
				Basis().scaled(Vector3(1.0, 0.72, 1.0)),
				Vector3(0.0, height * 0.3, 0.0),
			),
			"bones": ["Body"],
			"radius": height * 0.3,
		},
		{
			"name": "Dome",
			"mesh": _sphere(radius * 0.62),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.55, 0.0)),
			"bones": ["Body", "Head"],
			"radius": height * 0.25,
		},
		{
			"name": "EyeL",
			"mesh": _sphere(radius * 0.13),
			"xform": Transform3D(
				Basis(),
				Vector3(-radius * 0.26, height * 0.42, radius * 0.52),
			),
			"bones": ["Head"],
			"radius": height * 0.15,
		},
		{
			"name": "EyeR",
			"mesh": _sphere(radius * 0.13),
			"xform": Transform3D(
				Basis(),
				Vector3(radius * 0.26, height * 0.42, radius * 0.52),
			),
			"bones": ["Head"],
			"radius": height * 0.15,
		},
		{
			"name": "Puddle",
			"mesh": _cylinder(radius * 1.25, height * 0.04),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.02, 0.0)),
			"bones": ["Root"],
			"radius": height * 0.1,
		},
	]
	return {
		"bones": bones,
		"parts": parts,
		"style": "blob",
		"clip_bones": {
			"root": "Root",
			"body": "Body",
			"head": "Head",
		},
	}


## Builds the rig of a beast on four legs.
##
## The wolf and the rat share the plan: a body on four legs with a head and
## a tail. The legs reach the ground and stand outside the body, so the walk
## of the beast can be seen.
static func _build_beast(body_height: float, body_radius: float) -> Dictionary:
	var height: float = body_height
	var radius: float = body_radius
	var body_length: float = radius * 2.4
	var hip_height: float = height * 0.52
	var leg_length: float = hip_height - height * 0.02
	var bones: Array = [
		_bone("Root", "", Vector3.ZERO, Vector3(0.0, hip_height, 0.0)),
		_bone(
			"Body",
			"Root",
			Vector3(0.0, hip_height, 0.0),
			Vector3(0.0, hip_height, body_length * 0.4),
		),
		_bone(
			"Head",
			"Body",
			Vector3(0.0, hip_height + height * 0.14, body_length * 0.5),
			Vector3(0.0, hip_height + height * 0.26, body_length * 0.8),
		),
		_bone(
			"Tail",
			"Body",
			Vector3(0.0, hip_height + height * 0.12, -body_length * 0.5),
			Vector3(0.0, hip_height + height * 0.28, -body_length * 1.0),
		),
	]
	var leg_names: PackedStringArray = ["LegFL", "LegFR", "LegBL", "LegBR"]
	var joints: Dictionary = {}
	for leg_name: String in leg_names:
		var front: bool = leg_name.begins_with("LegF")
		var left: bool = leg_name.ends_with("L")
		var joint: Vector3 = Vector3(
			(radius * 0.45) * (-1.0 if left else 1.0),
			hip_height,
			body_length * 0.38 if front else -body_length * 0.38,
		)
		joints[leg_name] = joint
		bones.append(_bone(
			leg_name,
			"Body",
			joint,
			Vector3(joint.x, 0.0, joint.z),
		))
	var parts: Array = [
		{
			"name": "Torso",
			"mesh": _cylinder(radius * 0.55, body_length),
			"xform": Transform3D(
				Basis.from_euler(Vector3(deg_to_rad(90.0), 0.0, 0.0)).scaled(
					Vector3(1.0, 0.78, 1.0)
				),
				Vector3(0.0, hip_height + height * 0.04, 0.0),
			),
			"bones": ["Body"],
			"radius": height * 0.3,
		},
		{
			"name": "Head",
			"mesh": _sphere(radius * 0.46),
			"xform": Transform3D(
				Basis(),
				Vector3(0.0, hip_height + height * 0.14, body_length * 0.5),
			),
			"bones": ["Head"],
			"radius": height * 0.25,
		},
		{
			"name": "Snout",
			"mesh": _box(Vector3(radius * 0.34, radius * 0.3, radius * 0.62)),
			"xform": Transform3D(
				Basis(),
				Vector3(0.0, hip_height + height * 0.08, body_length * 0.76),
			),
			"bones": ["Head"],
			"radius": height * 0.2,
		},
		{
			"name": "EarL",
			"mesh": _cone(radius * 0.14, radius * 0.36),
			"xform": Transform3D(
				Basis(),
				Vector3(-radius * 0.22, hip_height + height * 0.32, body_length * 0.46),
			),
			"bones": ["Head"],
			"radius": height * 0.18,
		},
		{
			"name": "EarR",
			"mesh": _cone(radius * 0.14, radius * 0.36),
			"xform": Transform3D(
				Basis(),
				Vector3(radius * 0.22, hip_height + height * 0.32, body_length * 0.46),
			),
			"bones": ["Head"],
			"radius": height * 0.18,
		},
		{
			"name": "Tail",
			"mesh": _cylinder(radius * 0.11, radius * 1.0),
			"xform": Transform3D(
				Basis.from_euler(Vector3(deg_to_rad(60.0), 0.0, 0.0)),
				Vector3(0.0, hip_height + height * 0.12, -body_length * 0.5),
			),
			"bones": ["Tail"],
			"radius": height * 0.2,
		},
	]
	for leg_name: String in leg_names:
		var joint: Vector3 = joints[leg_name]
		parts.append({
			"name": leg_name,
			"mesh": _cylinder(radius * 0.13, leg_length),
			"xform": Transform3D(
				Basis(),
				Vector3(joint.x, joint.y - leg_length * 0.5, joint.z),
			),
			"bones": [leg_name],
			"radius": height * 0.22,
		})
	return {
		"bones": bones,
		"parts": parts,
		"style": "quadruped",
		"clip_bones": {
			"root": "Root",
			"body": "Body",
			"head": "Head",
			"tail": "Tail",
			"leg_fl": "LegFL",
			"leg_fr": "LegFR",
			"leg_bl": "LegBL",
			"leg_br": "LegBR",
		},
	}


## Builds the rig of a mob that walks on two legs.
##
## The brute and the sentinel are upright figures: they have the bones of a
## small humanoid, with heavy arms. The legs reach the ground and the arms
## hang outside the body.
static func _build_biped(
	body_height: float,
	body_radius: float,
) -> Dictionary:
	var height: float = body_height
	var radius: float = body_radius
	var hip_height: float = height * 0.45
	var shoulder_height: float = height * 0.7
	var arm_offset: float = radius * 0.85
	var leg_offset: float = radius * 0.3
	var bones: Array = [
		_bone("Root", "", Vector3.ZERO, Vector3(0.0, height * 0.12, 0.0)),
		_bone("Hips", "Root", Vector3(0.0, hip_height, 0.0), Vector3(0.0, height * 0.56, 0.0)),
		_bone("Spine", "Hips", Vector3(0.0, height * 0.56, 0.0), Vector3(0.0, height * 0.64, 0.0)),
		_bone("Chest", "Spine", Vector3(0.0, height * 0.64, 0.0), Vector3(0.0, shoulder_height, 0.0)),
		_bone(
			"Head",
			"Chest",
			Vector3(0.0, height * 0.82, radius * 0.2),
			Vector3(0.0, height * 0.94, radius * 0.2),
		),
	]
	for side: int in range(2):
		var sign_value: float = -1.0 if side == 0 else 1.0
		var suffix: String = ".L" if side == 0 else ".R"
		bones.append_array([
			_bone(
				"Shoulder" + suffix,
				"Chest",
				Vector3(arm_offset * 0.5, shoulder_height, 0.0),
				Vector3(arm_offset, shoulder_height, 0.0),
			),
			_bone(
				"UpperArm" + suffix,
				"Shoulder" + suffix,
				Vector3(arm_offset, shoulder_height, 0.0),
				Vector3(arm_offset, height * 0.5, 0.0),
			),
			_bone(
				"LowerArm" + suffix,
				"UpperArm" + suffix,
				Vector3(arm_offset, height * 0.5, 0.0),
				Vector3(arm_offset, height * 0.34, 0.0),
			),
			_bone(
				"UpperLeg" + suffix,
				"Hips",
				Vector3(leg_offset * sign_value, hip_height, 0.0),
				Vector3(leg_offset * sign_value, height * 0.24, 0.0),
			),
			_bone(
				"LowerLeg" + suffix,
				"UpperLeg" + suffix,
				Vector3(leg_offset * sign_value, height * 0.24, 0.0),
				Vector3(leg_offset * sign_value, 0.0, 0.0),
			),
		])
	var parts: Array = [
		{
			"name": "Torso",
			"mesh": _tapered_cylinder(radius * 0.78, radius * 0.68, height * 0.34),
			"xform": Transform3D(Basis(), Vector3(0.0, height * 0.58, 0.0)),
			"bones": ["Hips", "Spine", "Chest"],
			"radius": height * 0.2,
		},
		{
			"name": "Head",
			"mesh": _sphere(radius * 0.42),
			"xform": Transform3D(
				Basis(),
				Vector3(0.0, height * 0.82, radius * 0.2),
			),
			"bones": ["Head"],
			"radius": height * 0.2,
		},
	]
	for side: int in range(2):
		var sign_value: float = -1.0 if side == 0 else 1.0
		var suffix: String = ".L" if side == 0 else ".R"
		var arm_x: float = arm_offset * sign_value
		var leg_x: float = leg_offset * sign_value
		parts.append({
			"name": "Shoulder" + suffix,
			"mesh": _sphere(radius * 0.4),
			"xform": Transform3D(Basis(), Vector3(arm_x, shoulder_height, 0.0)),
			"bones": ["Shoulder" + suffix, "UpperArm" + suffix],
			"radius": height * 0.18,
		})
		parts.append({
			"name": "UpperArm" + suffix,
			"mesh": _tapered_cylinder(radius * 0.3, radius * 0.24, height * 0.22),
			"xform": Transform3D(
				Basis(),
				Vector3(arm_x, height * 0.6, 0.0),
			),
			"bones": ["UpperArm" + suffix, "LowerArm" + suffix],
			"radius": height * 0.2,
		})
		parts.append({
			"name": "LowerArm" + suffix,
			"mesh": _tapered_cylinder(radius * 0.24, radius * 0.2, height * 0.18),
			"xform": Transform3D(
				Basis(),
				Vector3(arm_x, height * 0.42, 0.0),
			),
			"bones": ["LowerArm" + suffix, "UpperArm" + suffix],
			"radius": height * 0.2,
		})
		parts.append({
			"name": "UpperLeg" + suffix,
			"mesh": _tapered_cylinder(radius * 0.3, radius * 0.24, height * 0.22),
			"xform": Transform3D(
				Basis(),
				Vector3(leg_x, height * 0.34, 0.0),
			),
			"bones": ["UpperLeg" + suffix, "LowerLeg" + suffix],
			"radius": height * 0.2,
		})
		parts.append({
			"name": "LowerLeg" + suffix,
			"mesh": _tapered_cylinder(radius * 0.24, radius * 0.2, height * 0.24),
			"xform": Transform3D(
				Basis(),
				Vector3(leg_x, height * 0.12, 0.0),
			),
			"bones": ["LowerLeg" + suffix, "UpperLeg" + suffix],
			"radius": height * 0.2,
		})
	return {
		"bones": bones,
		"parts": parts,
		"style": "humanoid",
		"clip_bones": {
			"root": "Root",
			"hips": "Hips",
			"spine": "Spine",
			"chest": "Chest",
			"head": "Head",
			"upper_arm_l": "UpperArm.L",
			"lower_arm_l": "LowerArm.L",
			"upper_arm_r": "UpperArm.R",
			"lower_arm_r": "LowerArm.R",
			"upper_leg_l": "UpperLeg.L",
			"lower_leg_l": "LowerLeg.L",
			"upper_leg_r": "UpperLeg.R",
			"lower_leg_r": "LowerLeg.R",
		},
	}


## Builds the rig of the spider.
##
## The spider has a body, a head, and four legs. The legs reach the ground
## and stand outside the body, so the walk of the spider can be seen.
static func _build_spider(body_height: float, body_radius: float) -> Dictionary:
	var height: float = body_height
	var radius: float = body_radius
	var leg_height: float = height * 0.52
	var leg_length: float = leg_height - height * 0.02
	var bones: Array = [
		_bone("Root", "", Vector3.ZERO, Vector3(0.0, leg_height, 0.0)),
		_bone(
			"Body",
			"Root",
			Vector3(0.0, leg_height, -radius * 0.42),
			Vector3(0.0, leg_height, radius * 0.5),
		),
		_bone(
			"Head",
			"Body",
			Vector3(0.0, leg_height, radius * 0.5),
			Vector3(0.0, leg_height, radius * 0.95),
		),
	]
	var leg_names: PackedStringArray = ["Leg0", "Leg1", "Leg2", "Leg3"]
	var joints: Dictionary = {}
	for index: int in range(leg_names.size()):
		var side: float = -1.0 if index < 2 else 1.0
		var row: float = float(index % 2)
		var joint: Vector3 = Vector3(
			side * radius * 0.72,
			leg_height,
			radius * 0.5 - row * radius * 0.85,
		)
		joints[leg_names[index]] = joint
		bones.append(_bone(
			leg_names[index],
			"Body",
			joint,
			Vector3(joint.x, 0.0, joint.z),
		))
	var parts: Array = [
		{
			"name": "Abdomen",
			"mesh": _sphere(radius * 0.7),
			"xform": Transform3D(
				Basis().scaled(Vector3(1.0, 0.82, 1.15)),
				Vector3(0.0, leg_height, -radius * 0.42),
			),
			"bones": ["Body"],
			"radius": height * 0.3,
		},
		{
			"name": "Head",
			"mesh": _sphere(radius * 0.4),
			"xform": Transform3D(Basis(), Vector3(0.0, leg_height, radius * 0.5)),
			"bones": ["Head"],
			"radius": height * 0.25,
		},
		{
			"name": "EyeL",
			"mesh": _sphere(radius * 0.08),
			"xform": Transform3D(
				Basis(),
				Vector3(-radius * 0.15, leg_height + radius * 0.16, radius * 0.78),
			),
			"bones": ["Head"],
			"radius": height * 0.15,
		},
		{
			"name": "EyeR",
			"mesh": _sphere(radius * 0.08),
			"xform": Transform3D(
				Basis(),
				Vector3(radius * 0.15, leg_height + radius * 0.16, radius * 0.78),
			),
			"bones": ["Head"],
			"radius": height * 0.15,
		},
	]
	for leg_name: String in leg_names:
		var joint: Vector3 = joints[leg_name]
		parts.append({
			"name": leg_name,
			"mesh": _cylinder(radius * 0.09, leg_length),
			"xform": Transform3D(
				Basis(),
				Vector3(joint.x, joint.y - leg_length * 0.5, joint.z),
			),
			"bones": [leg_name],
			"radius": height * 0.22,
		})
	return {
		"bones": bones,
		"parts": parts,
		"style": "quadruped",
		"clip_bones": {
			"root": "Root",
			"body": "Body",
			"head": "Head",
			"leg_fl": "Leg0",
			"leg_fr": "Leg1",
			"leg_bl": "Leg2",
			"leg_br": "Leg3",
		},
	}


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
