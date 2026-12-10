extends RefCounted

const CharacterAnimatorType: GDScript = preload(
	"res://client/scripts/character_animator.gd"
)

var _root: Node


func _init(root: Node) -> void:
	_root = root


func run() -> bool:
	if not _check_clips_follow_the_state():
		return false
	if not _check_actions_return_to_the_movement():
		return false
	return true


## Checks that the animator picks the clip of the state of the character.
##
## The state of the character is the rest, the walk, the run, and the
## attack. Every state must have its own clip, and the animator must play
## the clip of the state that it is given.
func _check_clips_follow_the_state() -> bool:
	var player: AnimationPlayer = AnimationPlayer.new()
	_root.add_child(player)
	var library: AnimationLibrary = AnimationLibrary.new()
	for animation_name: String in ["Idle", "Walking", "Running", "Attack", "Death"]:
		var animation: Animation = Animation.new()
		animation.length = 1.0
		if library.add_animation(animation_name, animation) != OK:
			push_error("Could not add an animation for the animator test")
			player.free()
			return false
	if player.add_animation_library("", library) != OK:
		push_error("Could not add the animation library for the animator test")
		player.free()
		return false

	var animator: RefCounted = CharacterAnimatorType.new()
	if not bool(animator.call("setup", player)):
		push_error("The animator did not find the supplied animation clips")
		player.free()
		return false

	# Every state of the character must have a clip of its own.
	var expected_clips: Dictionary = {
		"idle": "Idle",
		"walk": "Walking",
		"run": "Running",
		"attack": "Attack",
		"death": "Death",
	}
	for state: String in expected_clips:
		var clip_name: String = str(animator.call("clip_for_state", state))
		if clip_name != str(expected_clips[state]):
			push_error(
				"The state %s does not have the clip %s" % [state, clip_name]
			)
			player.free()
			return false

	# The speed of the character must pick the same clips.
	animator.call("update_movement", 0.0)
	if str(player.current_animation) != "Idle":
		push_error("The animator did not select the rest clip")
		player.free()
		return false
	animator.call("update_movement", 1.0)
	if str(player.current_animation) != "Walking":
		push_error("The animator did not select the walk clip")
		player.free()
		return false
	animator.call("update_movement", 5.0)
	if str(player.current_animation) != "Running":
		push_error("The animator did not select the run clip")
		player.free()
		return false

	# The animator must play the clip of the state it is given. The death
	# comes last, because the character is dead after it.
	for state: String in expected_clips:
		animator.call("set_state", state)
		if str(player.current_animation) != str(expected_clips[state]):
			push_error(
				"The animator did not play the clip of the state %s" % state
			)
			player.free()
			return false
		if str(animator.call("current_state")) != state:
			push_error("The animator did not keep the state %s" % state)
			player.free()
			return false

	player.free()
	return true


## Checks that a character goes back to its movement after an action.
##
## A character that walks and attacks keeps walking after the attack, so the
## change of the clip is predictable and the character never jumps.
func _check_actions_return_to_the_movement() -> bool:
	var player: AnimationPlayer = AnimationPlayer.new()
	_root.add_child(player)
	var library: AnimationLibrary = AnimationLibrary.new()
	for animation_name: String in ["Idle", "Walk", "Run", "Attack"]:
		var animation: Animation = Animation.new()
		animation.length = 1.0
		if library.add_animation(animation_name, animation) != OK:
			push_error("Could not add an animation for the animator test")
			player.free()
			return false
	if player.add_animation_library("", library) != OK:
		push_error("Could not add the animation library for the animator test")
		player.free()
		return false

	var animator: RefCounted = CharacterAnimatorType.new()
	if not bool(animator.call("setup", player)):
		push_error("The animator did not find the supplied animation clips")
		player.free()
		return false

	animator.call("update_movement", 5.0)
	if str(player.current_animation) != "Run":
		push_error("The animator did not select the run clip")
		player.free()
		return false
	animator.call("play_attack")
	if str(player.current_animation) != "Attack":
		push_error("The animator did not select the attack clip")
		player.free()
		return false
	# The action ends, so the character goes back to the movement it had.
	player.advance(2.0)
	if str(player.current_animation) != "Run":
		push_error("The character did not go back to the run after the attack")
		player.free()
		return false

	# A character that stands still and attacks stands still again.
	animator.call("update_movement", 0.0)
	animator.call("play_attack")
	if str(player.current_animation) != "Attack":
		push_error("The animator did not select the attack clip")
		player.free()
		return false
	player.advance(2.0)
	if str(player.current_animation) != "Idle":
		push_error("The character did not go back to the rest after the attack")
		player.free()
		return false

	player.free()
	return true
