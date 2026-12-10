class_name CharacterAnimator
extends RefCounted

## The animation of a character.
##
## The animator holds the animation player of a model and picks the clip that
## belongs to the state of the character: the rest, the walk, the run, and
## the attack. The state comes from the movement of the character, so the
## clip of the character always tells what the character is doing.
##
## The clips of the model are made by the art pipeline of the project and
## carry a skeleton, so the character moves with its bones and does not
## slide over the ground.
##
## The change of a clip is always blended, so the character never jumps from
## one pose into the other.

const ANIMATION_CANDIDATES: Dictionary = {
	"idle": ["CharacterArmature|Idle", "Armature|Idle", "Idle", "idle"],
	"walk": ["CharacterArmature|Walk", "Armature|Walk", "Walk", "Walking"],
	"run": ["CharacterArmature|Run", "Armature|Run", "Run", "Running"],
	"attack": ["CharacterArmature|Attack", "Armature|Attack", "Attack", "attack"],
	"death": ["CharacterArmature|Death", "Armature|Death", "Death", "death"],
	"hit": ["CharacterArmature|HitReact", "Armature|HitReact", "HitReact", "Hit_React"],
}

## The states of a character that the animator knows.
const STATE_IDLE: String = "idle"
const STATE_WALK: String = "walk"
const STATE_RUN: String = "run"
const STATE_ATTACK: String = "attack"
const STATE_DEATH: String = "death"
const STATE_HIT: String = "hit"

## The states of the movement of a character. The attack and the hit are
## actions, so they do not belong here.
const MOVEMENT_STATES: PackedStringArray = [STATE_IDLE, STATE_WALK, STATE_RUN]

const WALK_SPEED_THRESHOLD: float = 0.3
const RUN_SPEED_THRESHOLD: float = 3.5
const BLEND_TIME: float = 0.18

var _player: AnimationPlayer = null
var _animations: Dictionary = {}
var _current_state: String = ""
var _movement_state: String = STATE_IDLE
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


## Picks the clip of the state of the character.
##
## The state is one of the states the animator knows. A state that the model
## does not have keeps the clip that is already playing, so a model without
## an attack clip still walks.
func set_state(state: String) -> void:
	if _player == null or _is_dead:
		return
	if state == STATE_ATTACK or state == STATE_HIT:
		_play_action(state)
		return
	if state == STATE_DEATH:
		play_death()
		return
	if not MOVEMENT_STATES.has(state):
		return
	_movement_state = state
	if _action_locked:
		return
	_play_state(state)


## Returns the state of the character at the moment.
func current_state() -> String:
	return _current_state


## Returns the state of the movement of the character.
##
## The state of the movement is the state the character goes back to when an
## action ends, so a character that walks and attacks keeps walking after the
## attack.
func movement_state() -> String:
	return _movement_state


## Returns the name of the clip of a state, or an empty name when the model
## has no clip of that state.
func clip_for_state(state: String) -> String:
	return str(_animations.get(state, ""))


## Moves the character with the given speed.
##
## The speed of the character tells the state of the character: it rests when
## it stands still, it walks when it moves slowly, and it runs when it moves
## fast. The thresholds are far apart, so the state does not jump back and
## forth while the character walks.
##
## The state of the movement is remembered even while an action plays, so the
## character goes back to the movement it has when the action ends.
func update_movement(speed: float) -> void:
	if _player == null or _is_dead:
		return
	if speed > RUN_SPEED_THRESHOLD:
		set_state(STATE_RUN)
	elif speed > WALK_SPEED_THRESHOLD:
		set_state(STATE_WALK)
	else:
		set_state(STATE_IDLE)


func play_idle() -> void:
	_movement_state = STATE_IDLE
	_play_state(STATE_IDLE)


func play_attack() -> void:
	if not _is_dead:
		_play_action(STATE_ATTACK)


func play_hit() -> void:
	if not _is_dead:
		_play_action(STATE_HIT)


func play_death() -> void:
	_is_dead = true
	_action_locked = true
	_play_state(STATE_DEATH)


func reset_alive() -> void:
	_is_dead = false
	_action_locked = false
	_current_state = ""
	_movement_state = STATE_IDLE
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


## Brings the character back to its movement when an action ends.
##
## The character goes back to the state it had before the action, so a
## character that walks and attacks keeps walking, and a character that
## stands still and attacks stands still again.
func _on_animation_finished(animation_name: StringName) -> void:
	if _is_dead or not _action_locked:
		return
	var state: String = _current_state
	if state != STATE_ATTACK and state != STATE_HIT:
		return
	if str(_animations.get(state, "")) != str(animation_name):
		return
	_action_locked = false
	_current_state = ""
	_play_state(_movement_state)
