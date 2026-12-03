class_name MouseNavigation
extends RefCounted

## The geometry behind the mouse controls of the client.
##
## The module turns the ray of the camera into a point of the terrain or into
## the entity under the pointer, and it steers the character towards a point of
## the world. The functions carry no state: the scene keeps the destination and
## the target, so every rule can be checked by the unit tests.

const GROUND_STEP_METERS: float = 0.75
const GROUND_REFINE_ITERATIONS: int = 16
const MIN_DIRECTION_SQUARED: float = 0.000001


## Returns the point where the ray meets the terrain.
##
## The ray is marched in short steps and the hit is refined by bisection, so the
## point follows the height of the ground instead of cutting through a hill. A
## ray that never goes below the ground reports no hit.
static func ray_ground_point(
	origin: Vector3,
	direction: Vector3,
	ground_height: Callable,
	max_distance: float = 200.0,
) -> Dictionary:
	var result: Dictionary = {"hit": false, "point": Vector3.ZERO}
	if direction.length_squared() <= MIN_DIRECTION_SQUARED:
		return result
	if not ground_height.is_valid():
		return result
	var ray_direction: Vector3 = direction.normalized()
	if origin.y <= float(ground_height.call(origin.x, origin.z)):
		return result
	var distance: float = 0.0
	var previous_distance: float = 0.0
	while distance < max_distance:
		distance = minf(distance + GROUND_STEP_METERS, max_distance)
		var point: Vector3 = origin + ray_direction * distance
		if point.y - float(ground_height.call(point.x, point.z)) > 0.0:
			previous_distance = distance
			continue
		var lower: float = previous_distance
		var upper: float = distance
		for iteration: int in range(GROUND_REFINE_ITERATIONS):
			var middle: float = (lower + upper) * 0.5
			var middle_point: Vector3 = origin + ray_direction * middle
			if middle_point.y - float(ground_height.call(middle_point.x, middle_point.z)) > 0.0:
				lower = middle
			else:
				upper = middle
		result["hit"] = true
		result["point"] = origin + ray_direction * upper
		return result
	return result


## Returns the nearest entity the ray goes through.
##
## Every candidate is a dictionary with a kind, an id, a center, and a radius.
## The result carries the kind, the id, and the distance of the hit, or it is
## empty when the ray misses every candidate.
static func pick_entity(
	origin: Vector3,
	direction: Vector3,
	candidates: Array,
) -> Dictionary:
	var nearest: Dictionary = {}
	if direction.length_squared() <= MIN_DIRECTION_SQUARED:
		return nearest
	var ray_direction: Vector3 = direction.normalized()
	for candidate: Variant in candidates:
		if not candidate is Dictionary:
			continue
		var entry: Dictionary = candidate
		var hit_distance: float = ray_sphere_distance(
			origin,
			ray_direction,
			entry.get("center", Vector3.ZERO),
			float(entry.get("radius", 0.0)),
		)
		if hit_distance < 0.0:
			continue
		if not nearest.is_empty() and hit_distance >= float(nearest["distance"]):
			continue
		nearest = {
			"kind": str(entry.get("kind", "")),
			"id": str(entry.get("id", "")),
			"distance": hit_distance,
			"candidate": entry,
		}
	return nearest


## Returns the distance to the sphere the ray goes through, or -1 on a miss.
##
## The distance is zero when the origin of the ray is already inside the
## sphere, so an entity around the camera still answers the pointer.
static func ray_sphere_distance(
	origin: Vector3,
	direction: Vector3,
	center: Vector3,
	radius: float,
) -> float:
	if radius <= 0.0:
		return -1.0
	var offset: Vector3 = origin - center
	var projection: float = offset.dot(direction)
	var discriminant: float = projection * projection - (offset.length_squared() - radius * radius)
	if discriminant < 0.0:
		return -1.0
	var root: float = sqrt(discriminant)
	var near_distance: float = -projection - root
	if near_distance >= 0.0:
		return near_distance
	if -projection + root >= 0.0:
		return 0.0
	return -1.0


## Returns the direction of the walk from one point of the ground to another.
##
## The height is dropped, so the character follows the terrain instead of
## climbing the air towards the spawn height of the entity.
static func steering_direction(
	from: Vector3,
	to: Vector3,
	stop_distance: float = 0.0,
) -> Vector2:
	var delta: Vector3 = to - from
	delta.y = 0.0
	var length: float = delta.length()
	if length <= maxf(stop_distance, 0.0):
		return Vector2.ZERO
	if length <= MIN_DIRECTION_SQUARED:
		return Vector2.ZERO
	return Vector2(delta.x / length, delta.z / length)


## Keeps a destination inside the simulated square of the world.
static func clamp_to_bounds(point: Vector3, half_extent: float) -> Vector3:
	var extent: float = maxf(half_extent, 0.0)
	return Vector3(
		clampf(point.x, -extent, extent),
		point.y,
		clampf(point.z, -extent, extent),
	)
