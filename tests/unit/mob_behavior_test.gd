extends RefCounted

## Checks the behavior of the mobs.
##
## The test walks a mob through every behavior of the system: it patrols its
## route, it rests on a point of the route, it notices a player inside of its
## aggro range, it chases and attacks that player, it comes back when the
## player escapes, and it stays still when it is dead.

const MobBehaviorSystemType: GDScript = preload(
	"res://server/systems/mob_behavior_system.gd"
)

const STEP_SECONDS: float = 0.05
const POSITIONS: Array = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(4.0, 0.0, 0.0),
	Vector3(8.0, 0.0, 0.0),
]


func run() -> bool:
	if not _check_route():
		return false
	if not _check_patrol():
		return false
	if not _check_rest():
		return false
	if not _check_aggro():
		return false
	if not _check_attack():
		return false
	if not _check_leash():
		return false
	if not _check_dead():
		return false
	return true


## Checks that the route of a mob starts at its home and holds the other
## places of the kind of the mob.
func _check_route() -> bool:
	var route: Array = MobBehaviorSystemType.build_patrol_route(POSITIONS, 0)
	if route.size() != MobBehaviorSystemType.MAX_ROUTE_POINTS:
		push_error("The route of a mob held %d points" % route.size())
		return false
	if route[0] != POSITIONS[0]:
		push_error("The route of a mob does not start at its home")
		return false
	if route[1] != POSITIONS[1]:
		push_error("The route of a mob does not continue with the next place")
		return false
	var second_route: Array = MobBehaviorSystemType.build_patrol_route(POSITIONS, 1)
	if second_route[0] != POSITIONS[1]:
		push_error("The route of the second mob does not start at its home")
		return false
	return true


## Checks that a mob without a player walks its route.
func _check_patrol() -> bool:
	var mob_state: Dictionary = _mob_state()
	var definition: Dictionary = _definition()
	# The mob rests on the point of its route first, so the walk of the patrol
	# starts after the rest is over.
	var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		{},
		STEP_SECONDS,
	)
	for _step: int in range(80):
		behavior = MobBehaviorSystemType.advance_mob(
			mob_state,
			definition,
			{},
			STEP_SECONDS,
		)
		if str(behavior["behavior"]) == MobBehaviorSystemType.BEHAVIOR_PATROL:
			break
	if str(behavior["behavior"]) != MobBehaviorSystemType.BEHAVIOR_PATROL:
		push_error("A mob without a player did not start its patrol")
		return false
	var start_position: Vector3 = mob_state["position"]
	for _step: int in range(20):
		MobBehaviorSystemType.advance_mob(
			mob_state,
			definition,
			{},
			STEP_SECONDS,
		)
	if mob_state["position"].distance_to(start_position) < 0.5:
		push_error("A patrolling mob did not walk")
		return false
	return true


## Checks that a mob rests on a point of its route before it walks on.
func _check_rest() -> bool:
	var mob_state: Dictionary = _mob_state()
	var definition: Dictionary = _definition()
	# The mob starts on the first point of its route, so it reaches the point
	# at once and rests on it.
	var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		{},
		STEP_SECONDS,
	)
	if str(behavior["behavior"]) != MobBehaviorSystemType.BEHAVIOR_IDLE:
		push_error("A mob did not rest on the point of its route")
		return false
	if float(mob_state["patrol_rest_seconds"]) <= 0.0:
		push_error("A resting mob has no rest time")
		return false
	return true


## Checks that a mob notices a player inside of its aggro range and chases it.
func _check_aggro() -> bool:
	var mob_state: Dictionary = _mob_state()
	var definition: Dictionary = _definition()
	var players: Dictionary = {
		1: {"position": Vector3(3.0, 0.0, 0.0), "health": 100.0},
	}
	var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		players,
		STEP_SECONDS,
	)
	if str(behavior["behavior"]) != MobBehaviorSystemType.BEHAVIOR_CHASE:
		push_error("A mob did not chase a player inside of its aggro range")
		return false
	if int(mob_state["target_peer_id"]) != 1:
		push_error("A mob did not take the player as its target")
		return false
	var distance_before: float = _horizontal_distance(
		mob_state["position"],
		players[1]["position"],
	)
	for _step: int in range(10):
		MobBehaviorSystemType.advance_mob(
			mob_state,
			definition,
			players,
			STEP_SECONDS,
		)
	var distance_after: float = _horizontal_distance(
		mob_state["position"],
		players[1]["position"],
	)
	if distance_after >= distance_before:
		push_error("A chasing mob did not come closer to its target")
		return false
	return true


## Checks that a mob hits a player in reach and keeps the interval of the
## attack.
func _check_attack() -> bool:
	var mob_state: Dictionary = _mob_state()
	var definition: Dictionary = _definition()
	var players: Dictionary = {
		1: {"position": Vector3(0.5, 0.0, 0.0), "health": 100.0},
	}
	var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		players,
		STEP_SECONDS,
	)
	if str(behavior["behavior"]) != MobBehaviorSystemType.BEHAVIOR_ATTACK:
		push_error("A mob in reach did not attack")
		return false
	if not bool(behavior["attacked"]):
		push_error("A mob in reach did not report its attack")
		return false
	var second: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		players,
		STEP_SECONDS,
	)
	if bool(second["attacked"]):
		push_error("A mob attacked again before its interval was over")
		return false
	var attacks: int = 0
	for _step: int in range(80):
		var step_result: Dictionary = MobBehaviorSystemType.advance_mob(
			mob_state,
			definition,
			players,
			STEP_SECONDS,
		)
		if bool(step_result["attacked"]):
			attacks += 1
	if attacks < 2:
		push_error("A mob did not keep attacking: %d attacks" % attacks)
		return false
	return true


## Checks that a mob lets a player go when the player escapes the leash.
func _check_leash() -> bool:
	var mob_state: Dictionary = _mob_state()
	# The mob was pulled far away from its home by a player.
	mob_state["position"] = Vector3(20.0, 0.0, 0.0)
	var definition: Dictionary = _definition()
	var players: Dictionary = {
		1: {"position": Vector3(21.0, 0.0, 0.0), "health": 100.0},
	}
	var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		players,
		STEP_SECONDS,
	)
	if int(mob_state["target_peer_id"]) != 0:
		push_error("A mob kept a player that escaped its leash")
		return false
	if str(behavior["behavior"]) == MobBehaviorSystemType.BEHAVIOR_CHASE:
		push_error("A mob kept chasing a player that escaped its leash")
		return false
	# The mob walks home and leaves the walk of the chase behind.
	for _step: int in range(600):
		MobBehaviorSystemType.advance_mob(
			mob_state,
			definition,
			players,
			STEP_SECONDS,
		)
		if _horizontal_distance(mob_state["position"], Vector3.ZERO) <= 0.5:
			break
	if _horizontal_distance(mob_state["position"], Vector3.ZERO) > 0.5:
		push_error("A mob did not come home after the leash pulled it back")
		return false
	return true


## Checks that a dead mob stays still.
func _check_dead() -> bool:
	var mob_state: Dictionary = _mob_state()
	mob_state["health"] = 0.0
	var definition: Dictionary = _definition()
	var behavior: Dictionary = MobBehaviorSystemType.advance_mob(
		mob_state,
		definition,
		{
			1: {"position": Vector3(1.0, 0.0, 0.0), "health": 100.0},
		},
		STEP_SECONDS,
	)
	if str(behavior["behavior"]) != MobBehaviorSystemType.BEHAVIOR_DEAD:
		push_error("A dead mob did not report the dead behavior")
		return false
	if mob_state["position"] != Vector3(0.0, 0.0, 0.0):
		push_error("A dead mob moved")
		return false
	return true


## Builds the state of a mob at its home.
func _mob_state() -> Dictionary:
	return {
		"position": Vector3(0.0, 0.0, 0.0),
		"home_position": Vector3(0.0, 0.0, 0.0),
		"health": 30.0,
		"attack_remaining_seconds": 0.0,
		"patrol_route": MobBehaviorSystemType.build_patrol_route(POSITIONS, 0),
		"patrol_index": 0,
		"patrol_rest_seconds": 0.0,
		"target_peer_id": 0,
	}


## Builds the definition of a mob.
func _definition() -> Dictionary:
	return {
		"health": 30.0,
		"attack": 3.0,
		"defense": 0.0,
		"move_speed": 2.0,
		"aggro_range": 6.0,
		"attack_range": 1.25,
		"attack_interval_seconds": 1.5,
		"respawn_seconds": 8.0,
	}


## Returns the distance between two places along the ground.
func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x - to.x, from.z - to.z).length()
