extends RefCounted

const CharacterAnimatorType: GDScript = preload(
	"res://client/scripts/character_animator.gd"
)

var _root: Node


func _init(root: Node) -> void:
	_root = root


func run() -> bool:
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
	animator.call("update_movement", 4.0)
	if str(player.current_animation) != "Running":
		push_error("The animator did not select the run clip")
		player.free()
		return false
	animator.call("play_attack")
	if str(player.current_animation) != "Attack":
		push_error("The animator did not select the attack clip")
		player.free()
		return false
	animator.call("play_death")
	if str(player.current_animation) != "Death":
		push_error("The animator did not select the death clip")
		player.free()
		return false
	animator.call("reset_alive")
	if str(player.current_animation) != "Idle":
		push_error("The animator did not return to idle after respawn")
		player.free()
		return false

	player.free()
	return true
