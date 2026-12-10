class_name MobBehaviorSystem
extends RefCounted

## The behavior of the mobs of a zone.
##
## The mobs live in the state of their zone, and this module owns the rules
## that decide what a mob does with that state: it patrols the route of its
## home, it notices a player inside of its aggro range, it chases and attacks
## that player, and it returns to its route when the player is gone.
##
## The module never changes the health of a player: it reports the attack, and
## the zone applies the damage with the rules of the combat of the zone. The
## behavior therefore builds on the combat, the loot, and the quests of the
## zone instead of replacing them.

## The behaviors a mob can be in.
const BEHAVIOR_IDLE: String = "idle"
const BEHAVIOR_PATROL: String = "patrol"
const BEHAVIOR_CHASE: String = "chase"
const BEHAVIOR_ATTACK: String = "attack"
const BEHAVIOR_DEAD: String = "dead"

## The share of the speed of the mob that the patrol uses.
##
## A patrolling mob walks slower than a mob that chases, so the difference
## between a walk and a run stays visible.
const PATROL_SPEED_FACTOR: float = 0.45
## The time a mob rests on a point of its route before it walks on.
const PATROL_REST_SECONDS: float = 2.0
## The distance at which a mob counts as arrived at a point of its route.
const ARRIVE_RADIUS: float = 0.35
## The share of the aggro range that a mob may leave its home by.
##
## The leash keeps a mob near the place it was spawned, so a mob that chases a
## player comes back when the player escapes.
const LEASH_FACTOR: float = 1.75
## The most points a route of a mob holds.
const MAX_ROUTE_POINTS: int = 3


## Builds the route of the patrol of a mob.
##
## The route starts at the home of the mob and walks through the other places
## of the kind of the mob, so the mobs of a kind share their area without
## standing on the same spot. The positions come from the registry of the
## kind, so the route follows the layout of the data and not a second copy of
## it.
static func build_patrol_route(positions: Array, home_index: int) -> Array:
	var route: Array = []
	if positions.is_empty():
		return route
	var count: int = mini(positions.size(), MAX_ROUTE_POINTS)
	for offset: int in range(count):
		var index: int = posmod(home_index + offset, positions.size())
		route.append(_to_vector3(positions[index]))
	return route


## Measures how far the route of a patrol reaches from the home of a mob.
##
## The leash of a mob holds this distance, so a mob defends the area of its
## route and not only the place it stands on.
static func measure_route_radius(route: Array, home: Vector3) -> float:
	var radius: float = 0.0
	for point: Variant in route:
		radius = maxf(radius, _horizontal_distance(home, _to_vector3(point)))
	return radius


## Advances the behavior of one mob by one step of the simulation.
##
## The function changes the position, the target, and the timers of the state
## of the mob. The result carries the behavior of the mob and the peer that
## the mob hits, so the zone applies the damage of the attack.
static func advance_mob(
	mob_state: Dictionary,
	definition: Dictionary,
	players: Dictionary,
	step_seconds: float,
) -> Dictionary:
	var result: Dictionary = {
		"behavior": BEHAVIOR_IDLE,
		"attacked": false,
		"target_peer_id": 0,
	}
	if float(mob_state.get("health", 0.0)) <= 0.0:
		mob_state["behavior"] = BEHAVIOR_DEAD
		mob_state["target_peer_id"] = 0
		result["behavior"] = BEHAVIOR_DEAD
		return result

	var home_position: Vector3 = mob_state.get(
		"home_position",
		mob_state.get("position", Vector3.ZERO),
	)
	var aggro_range: float = float(definition.get("aggro_range", 0.0))
	var target_peer_id: int = _find_target(
		mob_state,
		players,
		aggro_range,
		home_position,
	)
	if target_peer_id != 0:
		return _advance_combat(
			mob_state,
			definition,
			players,
			target_peer_id,
			step_seconds,
		)
	return _advance_patrol(mob_state, definition, step_seconds)


## Returns the distance a mob may leave its home by.
##
## The leash holds the area of the route of the mob and the aggro range on
## top of it, so a mob that was pulled away comes home.
static func _leash_radius(mob_state: Dictionary, aggro_range: float) -> float:
	return (
		aggro_range * LEASH_FACTOR
		+ float(mob_state.get("patrol_radius", 0.0))
	)


## Finds the player a mob watches.
##
## The mob keeps the player it already chases as long as the player stays
## inside of the leash and stays alive. Without a target the mob looks for the
## nearest living player inside of the aggro range.
static func _find_target(
	mob_state: Dictionary,
	players: Dictionary,
	aggro_range: float,
	home_position: Vector3,
) -> int:
	var current: int = int(mob_state.get("target_peer_id", 0))
	if current != 0:
		if not players.has(current):
			current = 0
		elif float(players[current].get("health", 0.0)) <= 0.0:
			current = 0
		else:
			var leash: float = _leash_radius(mob_state, aggro_range)
			var player_position: Vector3 = players[current].get("position", Vector3.ZERO)
			if leash > 0.0 and _horizontal_distance(home_position, player_position) > leash:
				current = 0
	if current != 0:
		return current
	if aggro_range <= 0.0:
		return 0

	var mob_position: Vector3 = mob_state.get("position", Vector3.ZERO)
	var leash: float = _leash_radius(mob_state, aggro_range)
	var nearest_peer_id: int = 0
	var nearest_distance: float = INF
	for peer_id: Variant in players:
		var player_state: Dictionary = players[peer_id]
		if float(player_state.get("health", 0.0)) <= 0.0:
			continue
		var player_position: Vector3 = player_state.get("position", Vector3.ZERO)
		if leash > 0.0 and _horizontal_distance(home_position, player_position) > leash:
			continue
		var distance: float = _horizontal_distance(mob_position, player_position)
		if distance > aggro_range:
			continue
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_peer_id = int(peer_id)
	return nearest_peer_id


## Chases the target of a mob and hits it when it is in reach.
static func _advance_combat(
	mob_state: Dictionary,
	definition: Dictionary,
	players: Dictionary,
	target_peer_id: int,
	step_seconds: float,
) -> Dictionary:
	var result: Dictionary = {
		"behavior": BEHAVIOR_CHASE,
		"attacked": false,
		"target_peer_id": target_peer_id,
	}
	var target_state: Dictionary = players[target_peer_id]
	var mob_position: Vector3 = mob_state.get("position", Vector3.ZERO)
	var target_position: Vector3 = target_state.get("position", Vector3.ZERO)
	var distance: float = _horizontal_distance(mob_position, target_position)
	var attack_range: float = float(definition.get("attack_range", 1.5))
	var attack_remaining: float = maxf(
		0.0,
		float(mob_state.get("attack_remaining_seconds", 0.0)) - step_seconds,
	)
	mob_state["target_peer_id"] = target_peer_id
	mob_state["attack_remaining_seconds"] = attack_remaining

	if distance > attack_range:
		var move_speed: float = float(definition.get("move_speed", 1.0))
		var step: float = minf(
			distance - attack_range,
			move_speed * step_seconds,
		)
		if step > 0.0:
			mob_state["position"] = mob_position + _horizontal_direction(
				mob_position,
				target_position,
			) * step
		mob_state["behavior"] = BEHAVIOR_CHASE
		result["behavior"] = BEHAVIOR_CHASE
		return result

	# The target is in reach, so the mob stops and strikes it.
	mob_state["behavior"] = BEHAVIOR_ATTACK
	result["behavior"] = BEHAVIOR_ATTACK
	if attack_remaining <= 0.0:
		result["attacked"] = true
		mob_state["attack_remaining_seconds"] = float(
			definition.get("attack_interval_seconds", 1.5)
		)
	return result


## Walks the route of the patrol of a mob.
##
## The mob rests on a point of its route before it walks on, so the mobs of a
## zone stand and walk instead of sliding around their home.
static func _advance_patrol(
	mob_state: Dictionary,
	definition: Dictionary,
	step_seconds: float,
) -> Dictionary:
	var result: Dictionary = {
		"behavior": BEHAVIOR_IDLE,
		"attacked": false,
		"target_peer_id": 0,
	}
	mob_state["target_peer_id"] = 0
	var route: Array = mob_state.get("patrol_route", [])
	if route.size() < 2:
		mob_state["behavior"] = BEHAVIOR_IDLE
		result["behavior"] = BEHAVIOR_IDLE
		return result

	var rest: float = maxf(
		0.0,
		float(mob_state.get("patrol_rest_seconds", 0.0)) - step_seconds,
	)
	mob_state["patrol_rest_seconds"] = rest
	if rest > 0.0:
		mob_state["behavior"] = BEHAVIOR_IDLE
		result["behavior"] = BEHAVIOR_IDLE
		return result

	var mob_position: Vector3 = mob_state.get("position", Vector3.ZERO)
	var home_position: Vector3 = mob_state.get("home_position", mob_position)
	var index: int = int(mob_state.get("patrol_index", 0)) % route.size()
	var point: Vector3 = route[index]
	var next_index: int = (index + 1) % route.size()
	var leash: float = _leash_radius(mob_state, float(definition.get("aggro_range", 0.0)))
	if leash > 0.0 and _horizontal_distance(home_position, mob_position) > leash:
		# The mob left its area, so it comes home before it patrols again.
		point = home_position
		next_index = 1 % route.size()

	var offset: Vector3 = point - mob_position
	offset.y = 0.0
	var distance: float = offset.length()
	if distance <= ARRIVE_RADIUS:
		mob_state["patrol_index"] = next_index
		mob_state["patrol_rest_seconds"] = PATROL_REST_SECONDS
		mob_state["behavior"] = BEHAVIOR_IDLE
		result["behavior"] = BEHAVIOR_IDLE
		return result

	var speed: float = float(definition.get("move_speed", 1.0)) * PATROL_SPEED_FACTOR
	var step: float = minf(distance, speed * step_seconds)
	mob_state["position"] = mob_position + offset / distance * step
	mob_state["behavior"] = BEHAVIOR_PATROL
	result["behavior"] = BEHAVIOR_PATROL
	return result


## Returns the distance between two places along the ground.
static func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x - to.x, from.z - to.z).length()


## Returns the direction from one place to another along the ground.
static func _horizontal_direction(from: Vector3, to: Vector3) -> Vector3:
	var direction: Vector3 = to - from
	direction.y = 0.0
	if direction.length_squared() <= 0.0:
		return Vector3.ZERO
	return direction.normalized()


## Converts a position of the registry into a place of the world.
static func _to_vector3(position: Variant) -> Vector3:
	if position is Vector3:
		return position
	if position is Array and (position as Array).size() >= 3:
		var values: Array = position
		return Vector3(
			float(values[0]),
			float(values[1]),
			float(values[2]),
		)
	return Vector3.ZERO
