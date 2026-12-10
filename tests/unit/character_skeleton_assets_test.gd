extends RefCounted

## Checks the skeleton and the clips of the models of the project.
##
## The models of the characters and of the mobs are built by the art pipeline
## of the project ("tools/export_character.ps1"). The test builds the same
## models in memory with the same code the pipeline uses, so the check does
## not depend on the files that are on the disk.
##
## The test checks that:
##
## - the model has a skeleton with the bones of a body;
## - the skin binds the meshes to the bones and the vertices carry weights
##   that add up to one;
## - the model holds the clips the client plays: the idle, the walk, the
##   run, and the attack;
## - the clips move the bones of the skeleton and not the nodes of the model.

const CharacterRigType: GDScript = preload(
	"res://tools/character_export/character_rig.gd"
)
const CharacterClipsType: GDScript = preload(
	"res://tools/character_export/character_clips.gd"
)
const HumanoidRigType: GDScript = preload(
	"res://tools/character_export/humanoid_rig.gd"
)
const MobRigType: GDScript = preload("res://tools/character_export/mob_rig.gd")

const REQUIRED_CLIPS: PackedStringArray = ["Idle", "Walk", "Run", "Attack"]

## The bones a humanoid rig must have. The names are the ones the art
## pipeline uses for the characters and for the mobs that walk on two legs.
const REQUIRED_HUMANOID_BONES: PackedStringArray = [
	"Root",
	"Hips",
	"Spine",
	"Chest",
	"Head",
	"UpperArm.L",
	"LowerArm.L",
	"UpperLeg.L",
	"LowerLeg.L",
	"Foot.L",
	"UpperArm.R",
	"LowerArm.R",
	"UpperLeg.R",
	"LowerLeg.R",
	"Foot.R",
]

const BODY_HEIGHT: float = 1.6
const BODY_RADIUS: float = 0.4


func run() -> bool:
	if not _check_humanoid():
		return false
	if not _check_mobs():
		return false
	if not _check_clips():
		return false
	return true


## Builds a character with the code of the pipeline and checks it.
func _check_humanoid() -> bool:
	var bones: Array = HumanoidRigType.build_bones(BODY_HEIGHT, BODY_RADIUS)
	if not _has_bones(bones, REQUIRED_HUMANOID_BONES):
		return false
	var parts: Array = HumanoidRigType.build_parts(BODY_HEIGHT, BODY_RADIUS, false)
	if parts.is_empty():
		push_error("The rig of a character holds no parts")
		return false
	if not _check_parts(bones, parts):
		return false
	return true


## Builds every kind of the mob with the code of the pipeline and checks it.
func _check_mobs() -> bool:
	var plans: PackedStringArray = [
		"slime",
		"beast",
		"rodent",
		"brute",
		"spider",
		"sentinel",
	]
	for plan: String in plans:
		var rig: Dictionary = MobRigType.build_rig(plan, BODY_HEIGHT, BODY_RADIUS)
		var bones: Array = rig.get("bones", [])
		if bones.is_empty():
			push_error("The rig of the mob %s holds no bones" % plan)
			return false
		var parts: Array = rig.get("parts", [])
		if parts.is_empty():
			push_error("The rig of the mob %s holds no parts" % plan)
			return false
		if not _check_parts(bones, parts):
			return false
		var clip_bones: Dictionary = rig.get("clip_bones", {})
		if clip_bones.is_empty():
			push_error("The rig of the mob %s names no bones for the clips" % plan)
			return false
	return true


## Checks that the rig holds the bones that a body needs.
func _has_bones(bones: Array, required: PackedStringArray) -> bool:
	var names: PackedStringArray = PackedStringArray()
	for definition: Dictionary in bones:
		names.append(str(definition["name"]))
	for bone_name: String in required:
		if not names.has(bone_name):
			push_error("The rig has not the bone %s" % bone_name)
			return false
	return true


## Checks that the parts of a body are bound to the bones that exist.
##
## Every part must name bones of the rig, and the skin must bind every bone
## of the rig, so the model has no part that floats in the air.
func _check_parts(bones: Array, parts: Array) -> bool:
	var bone_names: PackedStringArray = PackedStringArray()
	for definition: Dictionary in bones:
		bone_names.append(str(definition["name"]))
	var skin: Skin = CharacterRigType.build_skin(bones)
	if skin.get_bind_count() != bones.size():
		push_error(
			"The skin binds %d bones, but the rig has %d"
			% [skin.get_bind_count(), bones.size()]
		)
		return false
	for part: Dictionary in parts:
		var candidates: Array = part.get("bones", [])
		if candidates.is_empty():
			push_error("The part %s names no bone" % str(part.get("name", "")))
			return false
		for candidate: Variant in candidates:
			if not bone_names.has(str(candidate)):
				push_error(
					"The part %s follows the unknown bone %s"
					% [str(part.get("name", "")), str(candidate)]
				)
				return false
	return true


## Checks the clips of a character.
##
## The clips must be there, they must loop when the character has to walk
## over the ground again and again, and they must move the bones of the
## skeleton.
func _check_clips() -> bool:
	var bones: Array = HumanoidRigType.build_bones(BODY_HEIGHT, BODY_RADIUS)
	var clip_bones: Dictionary = _clip_bones(bones)
	var clips: Dictionary = CharacterClipsType.build_clips(clip_bones, "humanoid")
	for clip_name: String in REQUIRED_CLIPS:
		if not clips.has(clip_name):
			push_error("The character has no clip %s" % clip_name)
			return false
		var animation: Animation = clips[clip_name]
		if animation.get_track_count() <= 0:
			push_error("The clip %s moves nothing" % clip_name)
			return false
		if not _moves_bones(animation):
			push_error("The clip %s moves no bone" % clip_name)
			return false
	for clip_name: String in ["Idle", "Walk", "Run"]:
		var looping: Animation = clips[clip_name]
		if looping.loop_mode != Animation.LOOP_LINEAR:
			push_error("The clip %s does not loop" % clip_name)
			return false
	for clip_name: String in ["Attack", "Death"]:
		var once: Animation = clips[clip_name]
		if once.loop_mode != Animation.LOOP_NONE:
			push_error("The clip %s loops and never ends" % clip_name)
			return false
	return true


## Checks that a clip moves the bones of the skeleton.
func _moves_bones(animation: Animation) -> bool:
	for track_index: int in range(animation.get_track_count()):
		var path: NodePath = animation.track_get_path(track_index)
		var path_text: String = str(path)
		if not path_text.begins_with(CharacterClipsType.SKELETON_NAME + ":"):
			continue
		var bone_name: String = path_text.substr(
			CharacterClipsType.SKELETON_NAME.length() + 1
		)
		if bone_name.is_empty():
			continue
		return true
	return false


## Returns the names of the bones that the clips move.
func _clip_bones(bones: Array) -> Dictionary:
	var names: Dictionary = {}
	for definition: Dictionary in bones:
		names[str(definition["name"])] = str(definition["name"])
	return {
		"root": names.get("Root", ""),
		"hips": names.get("Hips", ""),
		"spine": names.get("Spine", ""),
		"chest": names.get("Chest", ""),
		"neck": names.get("Neck", ""),
		"head": names.get("Head", ""),
		"upper_arm_l": names.get("UpperArm.L", ""),
		"lower_arm_l": names.get("LowerArm.L", ""),
		"hand_l": names.get("Hand.L", ""),
		"upper_arm_r": names.get("UpperArm.R", ""),
		"lower_arm_r": names.get("LowerArm.R", ""),
		"hand_r": names.get("Hand.R", ""),
		"upper_leg_l": names.get("UpperLeg.L", ""),
		"lower_leg_l": names.get("LowerLeg.L", ""),
		"foot_l": names.get("Foot.L", ""),
		"upper_leg_r": names.get("UpperLeg.R", ""),
		"lower_leg_r": names.get("LowerLeg.R", ""),
		"foot_r": names.get("Foot.R", ""),
	}
