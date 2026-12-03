class_name CameraRig
extends Node3D

## The camera that follows the character.
##
## The rig owns the orbit of the camera, its distance, and the way it eases
## after the character. The scene only places the rig: the camera lives inside
## it, so the rest of the client asks the rig where the view points instead of
## keeping the angle and the distance itself.

const DEFAULT_FOV: float = 70.0
const GROUND_CLEARANCE: float = 1.2
const MIN_PITCH: float = 0.18
const MAX_PITCH: float = 1.15

@export var min_distance: float = 5.0
@export var max_distance: float = 26.0
@export var zoom_step: float = 1.2
@export var orbit_sensitivity: float = 0.006
@export var follow_response: float = 14.0

## The angle of the view around the character, in radians.
var yaw: float = 0.0

## The angle of the view above the character, in radians.
var pitch: float = 0.588

## The distance between the camera and the character, in meters.
var distance: float = 14.4

## The height of the point the camera looks at, above the feet of the character.
var look_height: float = 1.4

var _camera: Camera3D = null
var _follow: Vector3 = Vector3.ZERO
var _follow_ready: bool = false
var _placed: bool = false
var _ground_height: Callable = Callable()


func _ready() -> void:
	_camera = Camera3D.new()
	_camera.name = "FollowCamera"
	_camera.fov = DEFAULT_FOV
	_camera.current = true
	add_child(_camera)
	_update_camera_offset(1.0)


## Returns the camera the rig drives.
func get_camera() -> Camera3D:
	return _camera


## Places the view at the angle and the distance of the simulation config.
##
## The old camera looked at the character from a fixed offset; the orbit keeps
## the same point of view until the player turns the camera.
func configure(height: float, camera_distance: float, camera_look_height: float) -> void:
	pitch = clampf(
		atan2(height, maxf(camera_distance, 0.1)),
		MIN_PITCH,
		MAX_PITCH,
	)
	distance = clampf(
		Vector2(camera_distance, height).length(),
		min_distance,
		max_distance,
	)
	look_height = camera_look_height
	_follow_ready = false
	_update_camera_offset(1.0)


## Puts the camera at the character at once, without the easing.
##
## The view snaps when the client takes control of another character, so the
## camera never flies across the zone.
func snap_to(target_position: Vector3) -> void:
	_follow = target_position
	_follow_ready = true
	_update_camera_offset(1.0)


## Tells the rig how high the ground is, so the camera never goes under it.
func set_ground_height(ground_height: Callable) -> void:
	_ground_height = ground_height


## Turns the drag of the mouse into a turn of the camera.
func orbit(relative: Vector2) -> void:
	yaw = wrapf(yaw - relative.x * orbit_sensitivity, -PI, PI)
	pitch = clampf(
		pitch - relative.y * orbit_sensitivity,
		MIN_PITCH,
		MAX_PITCH,
	)
	_update_camera_offset(1.0)


## Moves the camera closer or farther by a number of steps of the wheel.
func zoom(steps: float) -> void:
	distance = clampf(distance + steps * zoom_step, min_distance, max_distance)
	_update_camera_offset(1.0)


## Eases the camera after the character.
##
## The weight of the easing comes from the elapsed time, so the view moves the
## same way at 30 and at 144 frames per second.
func follow_target(target_position: Vector3, delta: float) -> void:
	if _camera == null:
		return
	if not _follow_ready:
		_follow = target_position
		_follow_ready = true
		_update_camera_offset(1.0)
		return
	if delta <= 0.0 or not is_finite(delta):
		return
	var weight: float = 1.0 - exp(-follow_response * delta)
	_follow = _follow.lerp(target_position, weight)
	_update_camera_offset(weight)


## Places the camera at its angle around the followed point.
##
## The ground is a hard limit: the camera rises above the terrain whenever the
## orbit would put it under a hill. The weight is the share of the move of this
## frame, so the camera keeps its own easing when the player turns the view.
func _update_camera_offset(weight: float) -> void:
	if _camera == null:
		return
	var offset: Vector3 = Vector3(
		sin(yaw) * cos(pitch),
		sin(pitch),
		cos(yaw) * cos(pitch),
	) * distance
	var desired: Vector3 = _follow + offset
	desired.y = maxf(desired.y, _ground_clearance(desired))
	if _placed:
		_camera.global_position = _camera.global_position.lerp(
			desired,
			clampf(weight, 0.0, 1.0),
		)
	else:
		_camera.global_position = desired
		_placed = true
	_camera.look_at(
		_follow + Vector3(0.0, look_height, 0.0),
		Vector3.UP,
	)


## Returns the height the camera has to stay above at the given position.
func _ground_clearance(position: Vector3) -> float:
	if not _ground_height.is_valid():
		return GROUND_CLEARANCE
	return float(_ground_height.call(position.x, position.z)) + GROUND_CLEARANCE
