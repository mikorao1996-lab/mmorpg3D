extends RefCounted

## The rig of the models of the project.
##
## The models of the characters and of the mobs are built by the code of the
## project itself, so the skeleton is built here as well: the bones, the skin
## that binds the meshes to the bones, and the weights of the vertices.
##
## The geometry of a part keeps the shape it had before: the weights only tell
## the bones how far a vertex may follow them. A vertex of a limb follows the
## bone of that limb, and the vertices close to a joint follow the bone of the
## neighbour as well, so the limb bends without tearing the body apart.

const MAX_INFLUENCES: int = 4


## Builds the skeleton of a model.
##
## The definitions of the bones come in the order of the chain: a bone is
## always after the bone it hangs on, so the rest of the bone can be read
## from the head of the parent.
##
## A definition holds the name of the bone, the name of its parent (empty for
## the root), the head of the bone, and the tail of the bone. The tail is
## the end of the bone in the model, and it is used to bind the vertices.
static func build_skeleton(bone_definitions: Array) -> Skeleton3D:
	var skeleton: Skeleton3D = Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	for definition: Dictionary in bone_definitions:
		skeleton.add_bone(str(definition["name"]))
	for index: int in range(bone_definitions.size()):
		var definition: Dictionary = bone_definitions[index]
		var head: Vector3 = definition["head"]
		var parent_name: String = str(definition.get("parent", ""))
		if parent_name.is_empty():
			skeleton.set_bone_parent(index, -1)
			skeleton.set_bone_rest(index, Transform3D(Basis(), head))
			continue
		var parent_index: int = _find_bone_index(bone_definitions, parent_name)
		skeleton.set_bone_parent(index, parent_index)
		var parent_head: Vector3 = bone_definitions[parent_index]["head"]
		skeleton.set_bone_rest(index, Transform3D(Basis(), head - parent_head))
	skeleton.reset_bone_poses()
	return skeleton


## Builds the skin that binds the meshes to the bones of a skeleton.
##
## Every bone gets a bind, and the bind holds the inverse of the rest of the
## bone, so a vertex that was modelled at the rest of the bone keeps its
## place while the bone does not move.
static func build_skin(bone_definitions: Array) -> Skin:
	var skin: Skin = Skin.new()
	for index: int in range(bone_definitions.size()):
		var definition: Dictionary = bone_definitions[index]
		var rest: Transform3D = _global_rest(bone_definitions, index)
		skin.add_bind(index, rest.affine_inverse())
		skin.set_bind_name(index, str(definition["name"]))
	return skin


## Makes the skinned mesh of one part of a model.
##
## The part keeps the geometry of the primitive it was made of, and the
## vertices gain the weights of the bones of the candidates. The candidates
## are the bones of the part: only they may pull the vertices, so a leg is
## never bent by the arm.
##
## The radius is the distance in which a bone still pulls the vertices. The
## falloff is the sharpness of the pull: a high value keeps the part rigid,
## a low value spreads the pull over the whole part.
##
## The transform moves the primitive into the place of the part, so every
## part of the model stands in the same space as the bones.
static func make_skinned_mesh(
	primitive: Mesh,
	bone_definitions: Array,
	candidates: Array,
	radius: float,
	xform: Transform3D = Transform3D.IDENTITY,
	falloff: float = 2.0,
) -> ArrayMesh:
	var segments: Array = _candidate_segments(bone_definitions, candidates)
	var mesh: ArrayMesh = ArrayMesh.new()
	for surface_index: int in range(primitive.get_surface_count()):
		var arrays: Array = (primitive.surface_get_arrays(surface_index) as Array).duplicate()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var count: int = vertices.size()
		var bones: PackedInt32Array = PackedInt32Array()
		bones.resize(count * MAX_INFLUENCES)
		var weights: PackedFloat32Array = PackedFloat32Array()
		weights.resize(count * MAX_INFLUENCES)
		for vertex_index: int in range(count):
			var point: Vector3 = xform * vertices[vertex_index]
			var influences: Array = _influences_for(point, segments, radius, falloff)
			for slot: int in range(MAX_INFLUENCES):
				var bone_id: int = 0
				var weight: float = 0.0
				if slot < influences.size():
					bone_id = int(influences[slot][0])
					weight = float(influences[slot][1])
				bones[vertex_index * MAX_INFLUENCES + slot] = bone_id
				weights[vertex_index * MAX_INFLUENCES + slot] = weight
			vertices[vertex_index] = point
			if vertex_index < normals.size():
				normals[vertex_index] = _transform_normal(xform, normals[vertex_index])
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Makes the instance of one skinned part of a model.
##
## The instance points at the skeleton and wears the skin, so the vertices
## follow the bones while the clips move them.
static func make_skinned_instance(
	part_name: String,
	mesh: Mesh,
	skin: Skin,
	skeleton_path: NodePath,
) -> MeshInstance3D:
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = part_name
	instance.mesh = mesh
	instance.skin = skin
	instance.skeleton = skeleton_path
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return instance


## Makes the skinned part of a model: the mesh and the instance of it.
##
## The material is the plain material of the export, because the shader of
## the client cannot travel inside a glTF file. The client gives the part its
## own shader when it loads the model.
static func skinned_part(
	part_name: String,
	primitive: Mesh,
	xform: Transform3D,
	bone_definitions: Array,
	candidates: Array,
	radius: float,
	skin: Skin,
	skeleton_path: NodePath,
	material: Material,
	falloff: float = 2.0,
) -> MeshInstance3D:
	var mesh: ArrayMesh = make_skinned_mesh(
		primitive,
		bone_definitions,
		candidates,
		radius,
		xform,
		falloff,
	)
	for surface_index: int in range(mesh.get_surface_count()):
		mesh.surface_set_material(surface_index, material)
	return make_skinned_instance(part_name, mesh, skin, skeleton_path)


## Returns the bones that a part of the model may follow.
static func _candidate_segments(
	bone_definitions: Array,
	candidates: Array,
) -> Array:
	var segments: Array = []
	for candidate: Variant in candidates:
		var bone_name: String = str(candidate)
		var index: int = _find_bone_index(bone_definitions, bone_name)
		if index < 0:
			continue
		var definition: Dictionary = bone_definitions[index]
		segments.append({
			"index": index,
			"head": definition["head"],
			"tail": definition.get("tail", definition["head"]),
		})
	return segments


## Returns the influences of one vertex over the bones of a part.
##
## The bone that is the nearest to the vertex pulls it the most, and the
## bones that are further away pull it a little, so the part stays whole
## when a joint bends.
static func _influences_for(
	point: Vector3,
	segments: Array,
	radius: float,
	falloff: float,
) -> Array:
	if segments.is_empty():
		return []
	var scored: Array = []
	var nearest_index: int = int(segments[0]["index"])
	var nearest_distance: float = INF
	for segment: Dictionary in segments:
		var distance: float = _distance_to_segment(
			point,
			segment["head"],
			segment["tail"],
		)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_index = int(segment["index"])
		if distance >= radius:
			continue
		var influence: float = pow(1.0 - distance / radius, falloff)
		if influence <= 0.0:
			continue
		scored.append({"index": int(segment["index"]), "weight": influence})
	if scored.is_empty():
		return [[nearest_index, 1.0]]
	scored.sort_custom(
		func(left: Dictionary, right: Dictionary) -> bool:
			return float(left["weight"]) > float(right["weight"])
	)
	var taken: Array = scored.slice(0, MAX_INFLUENCES)
	var total: float = 0.0
	for entry: Dictionary in taken:
		total += float(entry["weight"])
	var result: Array = []
	for entry: Dictionary in taken:
		result.append([
			int(entry["index"]),
			float(entry["weight"]) / total,
		])
	return result


## Returns the distance of a point to a segment of a bone.
static func _distance_to_segment(
	point: Vector3,
	head: Vector3,
	tail: Vector3,
) -> float:
	var axis: Vector3 = tail - head
	var length_squared: float = axis.length_squared()
	if length_squared < 0.000001:
		return point.distance_to(head)
	var ratio: float = clampf(
		(point - head).dot(axis) / length_squared,
		0.0,
		1.0,
	)
	return point.distance_to(head + axis * ratio)


## Turns a normal of a part along with the part.
static func _transform_normal(xform: Transform3D, normal: Vector3) -> Vector3:
	var basis: Basis = xform.basis
	if basis.determinant() == 0.0:
		return normal
	var inverse_transpose: Basis = basis.inverse().transposed()
	var result: Vector3 = inverse_transpose * normal
	if result.length_squared() < 0.000001:
		return normal
	return result.normalized()


## Returns the rest of a bone in the model.
static func _global_rest(bone_definitions: Array, index: int) -> Transform3D:
	var definition: Dictionary = bone_definitions[index]
	var head: Vector3 = definition["head"]
	var parent_name: String = str(definition.get("parent", ""))
	if parent_name.is_empty():
		return Transform3D(Basis(), head)
	var parent_index: int = _find_bone_index(bone_definitions, parent_name)
	if parent_index < 0:
		return Transform3D(Basis(), head)
	var parent_head: Vector3 = bone_definitions[parent_index]["head"]
	return _global_rest(bone_definitions, parent_index) * Transform3D(
		Basis(),
		head - parent_head,
	)


## Returns the position of a bone in the list of the definitions.
static func _find_bone_index(
	bone_definitions: Array,
	name: String,
) -> int:
	for index: int in range(bone_definitions.size()):
		if str(bone_definitions[index]["name"]) == name:
			return index
	return -1
