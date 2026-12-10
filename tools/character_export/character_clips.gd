extends RefCounted

## The clips of the models of the project.
##
## The clips are made by the code and not by hand in the editor, so every
## model of the project moves in the same way and a change of a number shows
## up in every model at once.
##
## The clips move the bones of the skeleton and not the nodes of the model.
## The path of a track of a bone is "Skeleton3D:BoneName", and the name of the
## clip is the name that the client of the game looks for.

const SKELETON_NAME: String = "Skeleton3D"

const CLIP_IDLE: String = "Idle"
const CLIP_WALK: String = "Walk"
const CLIP_RUN: String = "Run"
const CLIP_ATTACK: String = "Attack"
const CLIP_DEATH: String = "Death"

const CLIP_NAMES: PackedStringArray = [
	CLIP_IDLE,
	CLIP_WALK,
	CLIP_RUN,
	CLIP_ATTACK,
	CLIP_DEATH,
]


## Builds the clips of a model.
##
## The bones are the bones of the model, named by what they do, so the same
## code makes the clips of the characters and of the mobs. A bone that the
## model does not have is simply left out.
##
## The style says the plan of the body: a character walks on two legs, a beast
## on four, a blob has no leg at all.
static func build_clips(bones: Dictionary, style: String) -> Dictionary:
	var clips: Dictionary = {}
	match style:
		"humanoid":
			clips[CLIP_IDLE] = _build_humanoid_idle(bones)
			clips[CLIP_WALK] = _build_humanoid_walk(bones)
			clips[CLIP_RUN] = _build_humanoid_run(bones)
			clips[CLIP_ATTACK] = _build_humanoid_attack(bones)
			clips[CLIP_DEATH] = _build_humanoid_death(bones)
		"quadruped":
			clips[CLIP_IDLE] = _build_quadruped_idle(bones)
			clips[CLIP_WALK] = _build_quadruped_walk(bones)
			clips[CLIP_RUN] = _build_quadruped_run(bones)
			clips[CLIP_ATTACK] = _build_quadruped_attack(bones)
			clips[CLIP_DEATH] = _build_quadruped_death(bones)
		"blob":
			clips[CLIP_IDLE] = _build_blob_idle(bones)
			clips[CLIP_WALK] = _build_blob_walk(bones)
			clips[CLIP_RUN] = _build_blob_run(bones)
			clips[CLIP_ATTACK] = _build_blob_attack(bones)
			clips[CLIP_DEATH] = _build_blob_death(bones)
		_:
			clips[CLIP_IDLE] = _build_humanoid_idle(bones)
			clips[CLIP_WALK] = _build_humanoid_walk(bones)
			clips[CLIP_RUN] = _build_humanoid_run(bones)
			clips[CLIP_ATTACK] = _build_humanoid_attack(bones)
			clips[CLIP_DEATH] = _build_humanoid_death(bones)
	return clips


## Builds the animation player with the clips of a model.
static func build_animation_player(clips: Dictionary) -> AnimationPlayer:
	var animation_player: AnimationPlayer = AnimationPlayer.new()
	animation_player.name = "AnimationPlayer"
	var library: AnimationLibrary = AnimationLibrary.new()
	for clip_name: String in CLIP_NAMES:
		if not clips.has(clip_name):
			continue
		library.add_animation(clip_name, clips[clip_name])
	animation_player.add_animation_library("", library)
	return animation_player


## Builds the idle clip of a character.
##
## The character breathes and looks around, so it does not stand like a
## statue while it waits.
static func _build_humanoid_idle(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 2.0
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_rotation(animation, bones, "chest", [
		[0.0, 0.0], [1.0, -1.5], [2.0, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "head", [
		[0.0, 0.0], [1.0, 4.0], [2.0, 0.0],
	], Vector3.UP)
	_add_rotation(animation, bones, "upper_arm_l", [
		[0.0, 2.0], [1.0, -2.0], [2.0, 2.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_r", [
		[0.0, -2.0], [1.0, 2.0], [2.0, -2.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "hips", [
		[0.0, 0.0], [1.0, -0.008], [2.0, 0.0],
	])
	return animation


## Builds the walk clip of a character.
##
## The legs walk in turn, the arms walk against the legs, and the hips rise
## and fall twice a cycle, which is the number of steps of a cycle.
static func _build_humanoid_walk(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 1.0
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_rotation(animation, bones, "upper_leg_l", [
		[0.0, 22.0], [0.5, -22.0], [1.0, 22.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_leg_r", [
		[0.0, -22.0], [0.5, 22.0], [1.0, -22.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_leg_l", [
		[0.0, 0.0], [0.25, 5.0], [0.5, 45.0], [0.75, 10.0], [1.0, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_leg_r", [
		[0.0, 45.0], [0.25, 10.0], [0.5, 0.0], [0.75, 5.0], [1.0, 45.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_l", [
		[0.0, -16.0], [0.5, 16.0], [1.0, -16.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_r", [
		[0.0, 16.0], [0.5, -16.0], [1.0, 16.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_arm_l", [
		[0.0, -8.0], [0.5, -14.0], [1.0, -8.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_arm_r", [
		[0.0, -14.0], [0.5, -8.0], [1.0, -14.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "hips", [
		[0.0, 0.0], [0.25, -0.03], [0.5, 0.0], [0.75, -0.03], [1.0, 0.0],
	])
	_add_rotation(animation, bones, "hips", [
		[0.0, 3.0], [0.5, -3.0], [1.0, 3.0],
	], Vector3.UP)
	_add_rotation(animation, bones, "chest", [
		[0.0, -3.0], [0.5, 3.0], [1.0, -3.0],
	], Vector3.UP)
	return animation


## Builds the run clip of a character.
##
## The run is the walk with longer steps, a higher knee, and a lean of the
## body forward.
static func _build_humanoid_run(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.6
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_rotation(animation, bones, "upper_leg_l", [
		[0.0, 38.0], [0.3, -38.0], [0.6, 38.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_leg_r", [
		[0.0, -38.0], [0.3, 38.0], [0.6, -38.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_leg_l", [
		[0.0, 0.0], [0.15, 10.0], [0.3, 65.0], [0.45, 15.0], [0.6, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_leg_r", [
		[0.0, 65.0], [0.15, 15.0], [0.3, 0.0], [0.45, 10.0], [0.6, 65.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_l", [
		[0.0, -30.0], [0.3, 30.0], [0.6, -30.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_r", [
		[0.0, 30.0], [0.3, -30.0], [0.6, 30.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_arm_l", [
		[0.0, -30.0], [0.3, -55.0], [0.6, -30.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_arm_r", [
		[0.0, -55.0], [0.3, -30.0], [0.6, -55.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "hips", [
		[0.0, 0.0], [0.15, -0.05], [0.3, 0.0], [0.45, -0.05], [0.6, 0.0],
	])
	_add_rotation(animation, bones, "spine", [
		[0.0, -10.0], [0.6, -10.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "chest", [
		[0.0, -12.0], [0.6, -12.0],
	], Vector3.RIGHT)
	return animation


## Builds the attack clip of a character.
##
## The right arm swings forward, the chest turns with it, and the body steps
## into the swing.
static func _build_humanoid_attack(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.9
	animation.loop_mode = Animation.LOOP_NONE
	_add_rotation(animation, bones, "upper_arm_r", [
		[0.0, 0.0], [0.3, -75.0], [0.45, -75.0], [0.9, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_arm_r", [
		[0.0, 0.0], [0.3, -60.0], [0.45, -60.0], [0.9, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_l", [
		[0.0, 0.0], [0.3, 20.0], [0.9, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "chest", [
		[0.0, 0.0], [0.3, 18.0], [0.45, 18.0], [0.9, 0.0],
	], Vector3.UP)
	_add_rotation(animation, bones, "hips", [
		[0.0, 0.0], [0.3, -12.0], [0.45, -12.0], [0.9, 0.0],
	], Vector3.UP)
	_add_position(animation, bones, "hips", [
		[0.0, 0.0], [0.3, -0.06], [0.45, -0.06], [0.9, 0.0],
	])
	return animation


## Builds the death clip of a character.
##
## The body falls forward and settles on the ground.
static func _build_humanoid_death(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 1.4
	animation.loop_mode = Animation.LOOP_NONE
	_add_rotation(animation, bones, "root", [
		[0.0, 0.0], [0.5, -20.0], [1.4, -75.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "hips", [
		[0.0, 0.0], [0.5, -0.05], [1.4, -0.15],
	])
	_add_rotation(animation, bones, "upper_leg_l", [
		[0.0, 0.0], [0.5, 25.0], [1.4, 10.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_leg_r", [
		[0.0, 0.0], [0.5, 18.0], [1.4, 8.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_leg_l", [
		[0.0, 0.0], [0.5, 50.0], [1.4, 30.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "lower_leg_r", [
		[0.0, 0.0], [0.5, 45.0], [1.4, 28.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_l", [
		[0.0, 0.0], [1.4, -40.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "upper_arm_r", [
		[0.0, 0.0], [1.4, -25.0],
	], Vector3.RIGHT)
	return animation


## Builds the idle clip of a beast.
static func _build_quadruped_idle(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 2.0
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_rotation(animation, bones, "body", [
		[0.0, 0.0], [1.0, -2.0], [2.0, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "head", [
		[0.0, 3.0], [1.0, -3.0], [2.0, 3.0],
	], Vector3.UP)
	_add_rotation(animation, bones, "tail", [
		[0.0, 8.0], [1.0, -8.0], [2.0, 8.0],
	], Vector3.UP)
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [1.0, -0.01], [2.0, 0.0],
	])
	return animation


## Builds the walk clip of a beast.
##
## The legs of the beast walk in pairs: the front left with the back right,
## and the front right with the back left.
static func _build_quadruped_walk(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.8
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_rotation(animation, bones, "leg_fl", [
		[0.0, 20.0], [0.4, -20.0], [0.8, 20.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_br", [
		[0.0, 20.0], [0.4, -20.0], [0.8, 20.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_fr", [
		[0.0, -20.0], [0.4, 20.0], [0.8, -20.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_bl", [
		[0.0, -20.0], [0.4, 20.0], [0.8, -20.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.2, -0.025], [0.4, 0.0], [0.6, -0.025], [0.8, 0.0],
	])
	_add_rotation(animation, bones, "head", [
		[0.0, 4.0], [0.4, -4.0], [0.8, 4.0],
	], Vector3.UP)
	return animation


## Builds the run clip of a beast.
static func _build_quadruped_run(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.5
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_rotation(animation, bones, "leg_fl", [
		[0.0, 38.0], [0.25, -38.0], [0.5, 38.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_br", [
		[0.0, 38.0], [0.25, -38.0], [0.5, 38.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_fr", [
		[0.0, -38.0], [0.25, 38.0], [0.5, -38.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_bl", [
		[0.0, -38.0], [0.25, 38.0], [0.5, -38.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.12, -0.05], [0.25, 0.0], [0.37, -0.05], [0.5, 0.0],
	])
	_add_rotation(animation, bones, "body", [
		[0.0, -8.0], [0.5, -8.0],
	], Vector3.RIGHT)
	return animation


## Builds the attack clip of a beast.
static func _build_quadruped_attack(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.9
	animation.loop_mode = Animation.LOOP_NONE
	_add_rotation(animation, bones, "head", [
		[0.0, 0.0], [0.3, -30.0], [0.45, -30.0], [0.9, 0.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "body", [
		[0.0, 0.0], [0.3, -12.0], [0.45, -12.0], [0.9, 0.0],
	], Vector3.RIGHT)
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.3, -0.08], [0.45, -0.08], [0.9, 0.0],
	])
	return animation


## Builds the death clip of a beast.
static func _build_quadruped_death(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 1.2
	animation.loop_mode = Animation.LOOP_NONE
	# The beast falls on its side, so the legs and the belly show on the
	# ground. The body of a dead beast is told apart from the body of a living
	# one and from the body of another kind of mob.
	_add_rotation(animation, bones, "root", [
		[0.0, 0.0], [0.5, -22.0], [1.2, -78.0],
	], Vector3(0.0, 0.0, 1.0))
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [1.2, -0.12],
	])
	_add_rotation(animation, bones, "leg_fl", [
		[0.0, 0.0], [1.2, 30.0],
	], Vector3.RIGHT)
	_add_rotation(animation, bones, "leg_fr", [
		[0.0, 0.0], [1.2, 25.0],
	], Vector3.RIGHT)
	return animation


## Builds the idle clip of a blob.
static func _build_blob_idle(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 2.0
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [1.0, -0.03], [2.0, 0.0],
	])
	_add_rotation(animation, bones, "body", [
		[0.0, 0.0], [1.0, 3.0], [2.0, 0.0],
	], Vector3.RIGHT)
	return animation


## Builds the walk clip of a blob.
static func _build_blob_walk(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.8
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.2, -0.04], [0.4, 0.0], [0.6, -0.04], [0.8, 0.0],
	])
	_add_rotation(animation, bones, "body", [
		[0.0, 5.0], [0.4, -5.0], [0.8, 5.0],
	], Vector3.RIGHT)
	return animation


## Builds the run clip of a blob.
static func _build_blob_run(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.55
	animation.loop_mode = Animation.LOOP_LINEAR
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.14, -0.07], [0.28, 0.0], [0.41, -0.07], [0.55, 0.0],
	])
	_add_rotation(animation, bones, "body", [
		[0.0, 9.0], [0.28, -9.0], [0.55, 9.0],
	], Vector3.RIGHT)
	return animation


## Builds the attack clip of a blob.
static func _build_blob_attack(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 0.9
	animation.loop_mode = Animation.LOOP_NONE
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.3, -0.12], [0.45, -0.12], [0.9, 0.0],
	])
	_add_rotation(animation, bones, "body", [
		[0.0, 0.0], [0.3, -18.0], [0.45, -18.0], [0.9, 0.0],
	], Vector3.RIGHT)
	return animation


## Builds the death clip of a blob.
static func _build_blob_death(bones: Dictionary) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = 1.2
	animation.loop_mode = Animation.LOOP_NONE
	_add_position(animation, bones, "body", [
		[0.0, 0.0], [0.6, -0.1], [1.2, -0.18],
	])
	# The blob tips over on its side and spreads out on the ground, so the
	# body of a dead blob is a flat lump and not the round body of a living
	# one.
	_add_rotation(animation, bones, "body", [
		[0.0, 0.0], [0.6, -20.0], [1.2, -42.0],
	], Vector3(0.0, 0.0, 1.0))
	_add_scale(animation, bones, "body", [
		[0.0, 1.0, 1.0, 1.0], [0.6, 1.1, 0.82, 1.05], [1.2, 1.25, 0.6, 1.15],
	])
	return animation


## Adds a track that turns one bone.
##
## The keys are the moments of the turn and the angle of the turn in
## degrees. A bone that the model does not have is left out, so the same
## code makes the clips of every model.
static func _add_rotation(
	animation: Animation,
	bones: Dictionary,
	bone_key: String,
	keys: Array,
	axis: Vector3,
) -> void:
	var bone_name: String = str(bones.get(bone_key, ""))
	if bone_name.is_empty():
		return
	var track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
	animation.track_set_path(track, NodePath("%s:%s" % [SKELETON_NAME, bone_name]))
	for key: Array in keys:
		animation.track_insert_key(
			track,
			float(key[0]),
			Quaternion(axis, deg_to_rad(float(key[1]))),
		)


## Adds a track that changes the size of one bone.
##
## The keys are the moment of the change and the size of the bone. The three
## numbers of a key are the size along the three axes of the bone. A bone that
## the model does not have is left out, so the same code makes the clips of
## every model.
static func _add_scale(
	animation: Animation,
	bones: Dictionary,
	bone_key: String,
	keys: Array,
) -> void:
	var bone_name: String = str(bones.get(bone_key, ""))
	if bone_name.is_empty():
		return
	var track: int = animation.add_track(Animation.TYPE_SCALE_3D)
	animation.track_set_path(track, NodePath("%s:%s" % [SKELETON_NAME, bone_name]))
	for key: Array in keys:
		var value: Vector3 = Vector3.ONE
		if key.size() >= 4:
			value = Vector3(float(key[1]), float(key[2]), float(key[3]))
		animation.track_insert_key(track, float(key[0]), value)


## Adds a track that moves one bone.
##
## The keys are the moment of the move and the move itself. The second
## number is the height, and the third is the depth along the walk.
static func _add_position(
	animation: Animation,
	bones: Dictionary,
	bone_key: String,
	keys: Array,
) -> void:
	var bone_name: String = str(bones.get(bone_key, ""))
	if bone_name.is_empty():
		return
	var track: int = animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(track, NodePath("%s:%s" % [SKELETON_NAME, bone_name]))
	for key: Array in keys:
		var value: Vector3 = Vector3.ZERO
		if key.size() >= 3:
			value = Vector3(float(key[1]), float(key[2]), float(key[3]))
		else:
			value = Vector3(0.0, float(key[1]), 0.0)
		animation.track_insert_key(track, float(key[0]), value)
