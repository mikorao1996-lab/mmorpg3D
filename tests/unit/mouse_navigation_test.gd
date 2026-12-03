extends RefCounted

const MouseNavigationType: GDScript = preload("res://client/scripts/mouse_navigation.gd")


## Checks the geometry that turns the pointer into the actions of the character.
##
## The ray of the camera must land on the terrain, the pointer must find the
## entity in front of the ground, and the walk must stop at the destination.
func run() -> bool:
	return (
		_check_ground_hit()
		and _check_ground_hill()
		and _check_ground_miss()
		and _check_entity_pick()
		and _check_steering()
		and _check_bounds()
	)


## Returns a flat ground for the ray tests.
func _flat_height(_x: float, _z: float) -> float:
	return 0.0


## Returns a plateau, so the ray has to follow the height of the terrain.
func _hill_height(x: float, z: float) -> float:
	return 3.0 if absf(x) < 6.0 and z > -4.0 else 0.0


## Checks that a ray towards the ground reports the point under it.
func _check_ground_hit() -> bool:
	var hit: Dictionary = MouseNavigationType.ray_ground_point(
		Vector3(0.0, 10.0, 10.0),
		Vector3(0.0, -1.0, -1.0),
		Callable(self, "_flat_height"),
	)
	if not bool(hit.get("hit", false)):
		push_error("A ray towards the flat ground reported no hit")
		return false
	var point: Vector3 = hit["point"]
	if absf(point.y) > 0.05 or absf(point.x) > 0.05 or absf(point.z) > 0.05:
		push_error("The ray missed the point of the ground: %s" % point)
		return false
	return true


## Checks that a ray stops on the top of a hill instead of cutting through it.
func _check_ground_hill() -> bool:
	var hit: Dictionary = MouseNavigationType.ray_ground_point(
		Vector3(0.0, 20.0, 20.0),
		Vector3(0.0, -1.0, -0.6),
		Callable(self, "_hill_height"),
	)
	if not bool(hit.get("hit", false)):
		push_error("A ray towards the hill reported no hit")
		return false
	var point: Vector3 = hit["point"]
	if absf(point.y - _hill_height(point.x, point.z)) > 0.05:
		push_error("The ray left the surface of the hill: %s" % point)
		return false
	if point.y < 2.5:
		push_error("The ray went through the top of the hill: %s" % point)
		return false
	return true


## Checks that a ray that goes up never hits the ground.
func _check_ground_miss() -> bool:
	var hit: Dictionary = MouseNavigationType.ray_ground_point(
		Vector3(0.0, 5.0, 0.0),
		Vector3(0.0, 1.0, 0.0),
		Callable(self, "_flat_height"),
	)
	if bool(hit.get("hit", false)):
		push_error("A ray towards the sky reported a hit of the ground")
		return false
	return true


## Checks that the pointer picks the nearest entity it goes through.
func _check_entity_pick() -> bool:
	var candidates: Array = [
		{"kind": "mob", "id": "far", "center": Vector3(0.0, 0.0, -8.0), "radius": 1.0},
		{"kind": "mob", "id": "near", "center": Vector3(0.0, 0.0, -4.0), "radius": 1.0},
		{"kind": "npc", "id": "aside", "center": Vector3(5.0, 0.0, -4.0), "radius": 1.0},
	]
	var hit: Dictionary = MouseNavigationType.pick_entity(
		Vector3.ZERO,
		Vector3(0.0, 0.0, -1.0),
		candidates,
	)
	if str(hit.get("id", "")) != "near":
		push_error("The pointer did not pick the nearest entity: %s" % hit)
		return false
	if str(hit.get("kind", "")) != "mob":
		push_error("The pointer lost the kind of the entity")
		return false
	if not is_equal_approx(float(hit.get("distance", -1.0)), 3.0):
		push_error("The pointer reported a wrong distance: %s" % hit)
		return false
	var miss: Dictionary = MouseNavigationType.pick_entity(
		Vector3.ZERO,
		Vector3(0.0, 0.0, -1.0),
		[{"kind": "mob", "id": "aside", "center": Vector3(5.0, 0.0, -4.0), "radius": 1.0}],
	)
	if not miss.is_empty():
		push_error("The pointer picked an entity beside the ray: %s" % miss)
		return false
	return true


## Checks the direction and the stop distance of the walk.
func _check_steering() -> bool:
	var direction: Vector2 = MouseNavigationType.steering_direction(
		Vector3.ZERO,
		Vector3(3.0, 9.0, 4.0),
	)
	if not direction.is_equal_approx(Vector2(0.6, 0.8)):
		push_error("The walk ignored the height or lost the direction: %s" % direction)
		return false
	var stopped: Vector2 = MouseNavigationType.steering_direction(
		Vector3.ZERO,
		Vector3(0.2, 0.0, 0.0),
		0.5,
	)
	if stopped != Vector2.ZERO:
		push_error("The walk did not stop at the destination")
		return false
	return true


## Checks that a click outside the zone stays inside the simulated square.
func _check_bounds() -> bool:
	var clamped: Vector3 = MouseNavigationType.clamp_to_bounds(
		Vector3(40.0, 2.0, -40.0),
		28.0,
	)
	if not clamped.is_equal_approx(Vector3(28.0, 2.0, -28.0)):
		push_error("The destination left the world: %s" % clamped)
		return false
	return true
