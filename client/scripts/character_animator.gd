class_name CharacterAnimator
extends RefCounted

const ANIMATION_CANDIDATES: Dictionary = {
	"idle": ["CharacterArmature|Idle", "Armature|Idle", "Idle", "idle"],
	"walk": ["CharacterArmature|Walk", "Armature|Walk", "Walk", "Walking"],
	"run": ["CharacterArmature|Run", "Armature|Run", "Run", "Running"],
	"attack": ["CharacterArmature|Attack", "Armature|Attack", "Attack"],
	"death": ["CharacterArmature|Death", "Armature|Death", "Death"],
	"hit": ["CharacterArmature|HitReact", "Armature|HitReact", "HitReact", "Hit_React"],
}

const WALK_SPEED_THRESHOLD: float = 0.3
const RUN_SPEED_THRESHOLD: float = 3.5
const BLEND_TIME: float = 0.18

var _player: AnimationPlayer = null
var _animations: Dictionary = {}
var _current_state: String = ""
var _action_locked: bool = false
var _is_dead: bool = false


func setup(animation_player: AnimationPlayer) -> bool:
	_player = animation_player
	if _player == null:
		return false
	for state: String in ANIMATION_CANDIDATES:
		var animation_name: String = _find_animation(ANIMATION_CANDIDATES[state])
		if not animation_name.is_empty():
			_animations[state] = animation_name
	if not _player.animation_finished.is_connected(_on_animation_finished):
		_player.animation_finished.connect(_on_animation_finished)
	play_idle()
	return not _animations.is_empty()


func update_movement(speed: float) -> void:
	if _player == null or _is_dead or _action_locked:
		return
	if speed > RUN_SPEED_THRESHOLD:
		_play_state("run")
	elif speed > WALK_SPEED_THRESHOLD:
		_play_state("walk")
	else:
		_play_state("idle")


func play_idle() -> void:
	_play_state("idle")


func play_attack() -> void:
	if not _is_dead:
		_play_action("attack")


func play_hit() -> void:
	if not _is_dead:
		_play_action("hit")


func play_death() -> void:
	_is_dead = true
	_action_locked = true
	_play_state("death")


func reset_alive() -> void:
	_is_dead = false
	_action_locked = false
	_current_state = ""
	play_idle()


func _play_action(state: String) -> void:
	if not _animations.has(state):
		return
	_action_locked = true
	_play_state(state)


func _play_state(state: String) -> void:
	if _player == null:
		return
	var animation_name: String = str(_animations.get(state, ""))
	if animation_name.is_empty():
		return
	if _current_state == state and _player.is_playing():
		return
	_current_state = state
	_player.play(animation_name, BLEND_TIME)


func _find_animation(candidates: Array) -> String:
	var available: PackedStringArray = _player.get_animation_list()
	for candidate: Variant in candidates:
		for animation_name: String in available:
			if animation_name.to_lower() == str(candidate).to_lower():
				return animation_name
	return ""


func _on_animation_finished(animation_name: StringName) -> void:
	if _is_dead or not _action_locked:
		return
	var state: String = _current_state
	if state != "attack" and state != "hit":
		return
	if str(_animations.get(state, "")) != str(animation_name):
		return
	_action_locked = false
	_current_state = ""
	play_idle()
