class_name EntityViewManager
extends RefCounted

## The bodies of the entities in the world.
##
## The manager owns the views of the players, the mobs, the NPCs, and the drops,
## the nameplates above them, the ring that marks the current target, and the
## flash and the floating numbers that show that an entity was hit. The client
## scene keeps the dictionaries of the views, so the rest of the client can
## reach them without knowing where the views are built.

const PlayerBodyAdapterType: GDScript = preload("res://client/scripts/player_body_adapter.gd")
const EntityVisualEffectsType: GDScript = preload("res://client/scripts/entity_visual_effects.gd")
const CharacterMeshBuilderType: GDScript = preload("res://client/scripts/character_mesh_builder.gd")
const CharacterAnimatorType: GDScript = preload("res://client/scripts/character_animator.gd")
const GraphicsQualityType: GDScript = preload("res://client/scripts/graphics_quality.gd")

const CHARACTER_GLB_PATH: String = "res://assets/characters/base_character.glb"
const BOSS_CHARACTER_GLB_PATH: String = "res://assets/characters/boss_character.glb"
## The directory of the models of the mobs. Every kind of the mob has its own
## model, and the exporter of the project writes it into this directory.
const MOB_MODEL_DIRECTORY: String = "res://assets/mobs/"

const NAMEPLATE_WIDTH: float = 1.1
const NAMEPLATE_HEIGHT: float = 0.11
const NAMEPLATE_BAR_OFFSET: float = 0.2
const NAMEPLATE_LABEL_OFFSET: float = 0.14

## The share of the way to the target that a view walks in a second.
##
## The snapshots arrive ten times a second, and the views ease towards the
## poses they carry, so the world moves without a stutter whatever the rate of
## the packets and the frames is.
const INTERPOLATION_SMOOTHNESS: float = 14.0
const TELEPORT_DISTANCE_SQUARED: float = 64.0
const FACING_MOVE_EPSILON_SQUARED: float = 0.0004
## The extra distance that the reaction to an attack may have.
##
## The view of a mob walks towards the place of the last snapshot, so the
## distance between the view and the place of the server is a little larger
## than the distance of the server.
const ATTACK_REACTION_TOLERANCE: float = 0.9
## The time a dead body stays in the world before it is taken away.
##
## The body of a dead mob lies on the ground and plays the clip of the death.
## The body is taken away when the clip is over, so the world does not fill
## up with the corpses of the mobs that were defeated.
const CORPSE_SECONDS: float = 2.6
## The color of a dead body.
##
## A dead body is dark red, so the player tells it apart from a living mob.
## The toon shader of the client lights the body of a mob strongly, so the
## color of the shader is much darker than the color of the body on the
## screen: a dark red of the shader is a dark red of the screen, and it is
## told apart from the peach of a living slime and from the cream of a rat.
const CORPSE_COLOR: Color = Color(0.15, 0.01, 0.006)

## The light lean of a body that fell on the ground.
##
## Every body falls a little to the side, so the corpses of the mobs do not
## stand in a row in the same pose.
const CORPSE_LEAN_DEGREES: float = 14.0
## The distance at which the name of a mob or of an NPC is shown.
##
## The names of the entities that stand close to each other cover each
## other, so the name is only shown for the entities that are near the player
## and for the entity the player aims at.
const NAMEPLATE_NAME_RANGE: float = 7.0
## The distance between two names on the screen that is too small to read
## them both.
const NAMEPLATE_SCREEN_GAP: float = 90.0

const NAME_COLOR_PLAYER: Color = Color(0.55, 0.85, 1.0)
const NAME_COLOR_PARTY: Color = Color(0.35, 0.95, 0.45)
const NAME_COLOR_NPC: Color = Color(1.0, 0.86, 0.38)
const NAME_COLOR_MOB: Color = Color(1.0, 0.38, 0.34)
const QUEST_MARKER_READY: String = "!"
const QUEST_MARKER_AVAILABLE: String = "?"

var player_views: Dictionary = {}
var mob_views: Dictionary = {}
var npc_views: Dictionary = {}
var drop_views: Dictionary = {}
var mob_types_by_instance: Dictionary = {}
## The camera of the client, so the names of the mobs can be placed on the screen.
var _camera: Camera3D = null

var _root: Node3D = null
var _quality: int = GraphicsQualityType.Quality.MEDIUM
var _config: Dictionary = {}
var _registry: Dictionary = {}
var _target_ring: MeshInstance3D = null
var _hover_ring: MeshInstance3D = null
var _hover_view: Node3D = null
var _target_view: Node3D = null
var _previous_health: Dictionary = {}
var _player_names: Dictionary = {}
var _party_members: Dictionary = {}
var _mob_nameplates: Dictionary = {}
var _npc_nameplates: Dictionary = {}
var _target_poses: Dictionary = {}
var _animation_positions: Dictionary = {}
var _character_animators: Dictionary = {}
## The mobs that are dead, so their bodies are told apart from the living.
var _dead_mobs: Dictionary = {}
## The time every dead body stays in the world.
var _corpse_timers: Dictionary = {}
## The tweens of the flash of the bodies that were hit.
var _flash_tweens: Dictionary = {}
## The color of the body of every mob, so a dead body gets its color back.
var _mob_body_colors: Dictionary = {}


## Connects the manager to the scene and to the game data.
func setup(root: Node3D, config: Dictionary, registry: Dictionary) -> void:
	_root = root
	_config = config
	_registry = registry
	_quality = GraphicsQualityType.detect()
	if _root == null:
		return
	_target_ring = EntityVisualEffectsType.create_target_ring(1.0, Color(1.0, 1.0, 1.0))
	_root.add_child(_target_ring)
	_hover_ring = EntityVisualEffectsType.create_target_ring(
		0.8,
		Color(1.0, 0.95, 0.72),
	)
	_hover_ring.name = "HoverRing"
	_root.add_child(_hover_ring)


## Remembers the pose the view of an entity has to reach.
##
## The snapshot says where the entity is; the view walks there over the frames.
## The facing is taken from the direction of the walk, so a body that moves
## turns towards its movement instead of sliding sideways. A pose that jumps
## farther than a teleport snaps at once, because a walk would be wrong.
func set_entity_target(
	entity_key: String,
	view: Node3D,
	target_position: Vector3,
	yaw: float = NAN,
) -> void:
	if view == null:
		return
	var target: Dictionary = _target_poses.get(entity_key, {})
	var is_new: bool = target.is_empty()
	var target_yaw: float = yaw
	if is_nan(target_yaw):
		var previous: Vector3 = target.get("position", target_position)
		var step: Vector3 = target_position - previous
		step.y = 0.0
		if step.length_squared() > FACING_MOVE_EPSILON_SQUARED:
			target_yaw = atan2(step.x, step.z)
		else:
			target_yaw = float(target.get("yaw", 0.0))
	_target_poses[entity_key] = {
		"view": view,
		"position": target_position,
		"yaw": target_yaw,
	}
	# The first pose of a view places it at once: a body that just appeared has
	# no previous point to walk from.
	if is_new:
		view.position = target_position
		view.rotation.y = target_yaw


## Forgets the pose of an entity, so a removed view leaves no work behind.
func clear_entity_target(entity_key: String) -> void:
	_target_poses.erase(entity_key)


## Moves the views towards the poses of the last snapshot.
##
## The weight of the step comes from the elapsed time, so the motion stays the
## same at 30 and at 144 frames per second.
func interpolate_entities(
	delta: float,
	smoothing_speed: float = INTERPOLATION_SMOOTHNESS,
) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	var weight: float = 1.0 - exp(-smoothing_speed * delta)
	for entity_key: String in _target_poses.keys():
		var target: Dictionary = _target_poses[entity_key]
		var view: Node3D = target["view"]
		if view == null or not is_instance_valid(view):
			_target_poses.erase(entity_key)
			continue
		var target_position: Vector3 = target["position"]
		var target_yaw: float = float(target["yaw"])
		if view.position.distance_squared_to(target_position) > TELEPORT_DISTANCE_SQUARED:
			view.position = target_position
			view.rotation.y = target_yaw
			continue
		view.position = view.position.lerp(target_position, weight)
		view.rotation.y = lerp_angle(view.rotation.y, target_yaw, weight)


## Returns the definition of a mob.
##
## A mob type can have several instances in the zone, so the definition is
## looked up by the type of the instance.
func mob_definition(mob_id: String) -> Dictionary:
	var mob_type: String = str(mob_types_by_instance.get(mob_id, mob_id))
	return _registry.get("mobs", {}).get(mob_type, {})


## Builds the view of a player.
func ensure_player_view(peer_id: int) -> void:
	if player_views.has(peer_id) or _root == null:
		return
	var player_view: PlayerBodyAdapter = PlayerBodyAdapterType.new()
	player_view.name = "Player_%d" % peer_id
	player_view.collision_layer = 0
	player_view.collision_mask = 0
	var body_height: float = float(_config["player_visual_height"])
	var body_radius: float = float(_config["player_visual_radius"])
	var built: Dictionary
	var animation_player: AnimationPlayer = null
	var use_glb: bool = (
		_quality >= CharacterMeshBuilderType.Quality.MEDIUM
		and ResourceLoader.exists(CHARACTER_GLB_PATH)
	)
	if use_glb:
		built = CharacterMeshBuilderType.build_glb_character(
			player_view,
			CHARACTER_GLB_PATH,
			Color(0.25, 0.52, 0.88),
			false,
			_quality,
			body_height,
			body_radius,
		)
		animation_player = built["animation_player"]
	else:
		built = CharacterMeshBuilderType.build_character(
			player_view,
			Color(0.25, 0.52, 0.88),
			false,
			_quality,
			body_height,
			body_radius,
		)
	player_view.set_meta("character_material", built["material"])
	var collision_shape: CollisionShape3D = CollisionShape3D.new()
	var capsule_shape: CapsuleShape3D = CapsuleShape3D.new()
	capsule_shape.radius = body_radius
	capsule_shape.height = body_height
	collision_shape.shape = capsule_shape
	collision_shape.position.y = body_height / 2.0
	player_view.add_child(collision_shape)
	player_view.build_facing_marker(body_radius, body_height)
	player_view.build_nameplate(body_height + 0.45)
	_root.add_child(player_view)
	player_views[peer_id] = player_view
	if use_glb and animation_player != null:
		var animator: RefCounted = CharacterAnimatorType.new()
		if bool(animator.call("setup", animation_player)):
			_character_animators["player_%d" % peer_id] = animator
		else:
			push_warning(
				"Character model has no recognized animation clips: %s"
				% CHARACTER_GLB_PATH
			)
	elif use_glb:
		push_warning("Character model has no AnimationPlayer: %s" % CHARACTER_GLB_PATH)
	set_player_color(peer_id, Color(0.25, 0.7, 0.95))


## Returns the path of the model of a kind of the mob.
##
## Every kind of the mob has its own model, and the exporter of the project
## writes it into the directory of the models of the mobs. A kind without a
## model file keeps the procedural body of the client.
static func mob_model_path(mob_type_id: String) -> String:
	return "%s%s.glb" % [MOB_MODEL_DIRECTORY, mob_type_id]


## Builds the view of a mob.
func ensure_mob_view(mob_id: String) -> void:
	if mob_views.has(mob_id) or _root == null:
		return
	var mob_def: Dictionary = mob_definition(mob_id)
	var mob_view: Node3D = Node3D.new()
	mob_view.name = "Mob_%s" % mob_id
	var is_boss: bool = bool(mob_def.get("is_boss", false))
	var body_height: float = float(mob_def.get("visual_height", 1.0))
	var body_radius: float = float(mob_def.get("visual_radius", 0.5))
	var mob_type_id: String = str(mob_def.get("id", mob_id))
	var mob_color: Color = _mob_body_color(mob_def, is_boss)
	# The mini-boss has its own model, and every ordinary kind of the mob has
	# a model of its own, so the client tells the kinds apart by their shape
	# and not only by the color of the shader. The procedural body stays the
	# fallback when the model file is not there.
	var model_path: String = (
		BOSS_CHARACTER_GLB_PATH
		if is_boss
		else mob_model_path(mob_type_id)
	)
	var use_glb: bool = (
		_quality >= CharacterMeshBuilderType.Quality.MEDIUM
		and ResourceLoader.exists(model_path)
	)
	var built: Dictionary
	if use_glb:
		built = CharacterMeshBuilderType.build_glb_character(
			mob_view,
			model_path,
			mob_color,
			is_boss,
			_quality,
			body_height,
			body_radius,
		)
	else:
		built = CharacterMeshBuilderType.build_character(
			mob_view,
			mob_color,
			is_boss,
			_quality,
			body_height,
			body_radius,
		)
	mob_view.set_meta("character_material", built["material"])
	_root.add_child(mob_view)
	mob_views[mob_id] = mob_view
	_mob_body_colors[mob_id] = mob_color
	var animation_player: AnimationPlayer = built.get("animation_player", null)
	if use_glb and animation_player != null:
		# The model of the mob carries the clips of the animation, so the mob
		# walks and breathes on its own.
		var animator: RefCounted = CharacterAnimatorType.new()
		if bool(animator.call("setup", animation_player)):
			_character_animators["mob_%s" % mob_id] = animator
		else:
			push_warning(
				"Mob model has no recognized animation clips: %s" % model_path
			)
	var name_label: Dictionary = _build_nameplate(
		mob_view,
		body_height + 0.4,
		NAME_COLOR_MOB,
	)
	name_label["label"].text = tr("nameplate_mob_name") % [
		tr(str(mob_def.get("name_key", mob_id))),
		int(mob_def.get("level", 1)),
	]
	_mob_nameplates[mob_id] = name_label


## Builds the view of an NPC.
##
## An NPC uses the model of the character of the project, so it carries a
## skeleton and stands in the world as a living body instead of a shape.
func ensure_npc_view(npc_id: String) -> void:
	if npc_views.has(npc_id) or _root == null:
		return
	var npc_definition: Dictionary = _registry.get("npcs", {}).get(npc_id, {})
	var npc_view: Node3D = Node3D.new()
	npc_view.name = "Npc_%s" % npc_id
	var body_height: float = float(_config["player_visual_height"])
	var body_radius: float = float(_config["player_visual_radius"])
	var npc_color: Color = Color(0.85, 0.72, 0.3)
	var use_glb: bool = (
		_quality >= CharacterMeshBuilderType.Quality.MEDIUM
		and ResourceLoader.exists(CHARACTER_GLB_PATH)
	)
	var built: Dictionary
	if use_glb:
		built = CharacterMeshBuilderType.build_glb_character(
			npc_view,
			CHARACTER_GLB_PATH,
			npc_color,
			false,
			_quality,
			body_height,
			body_radius,
		)
	else:
		built = CharacterMeshBuilderType.build_character(
			npc_view,
			npc_color,
			false,
			_quality,
			body_height,
			body_radius,
		)
	npc_view.set_meta("character_material", built["material"])
	_root.add_child(npc_view)
	npc_views[npc_id] = npc_view
	var animation_player: AnimationPlayer = built.get("animation_player", null)
	if use_glb and animation_player != null:
		# The NPC breathes and moves on its own, so it waits for the player
		# like a living character.
		var animator: RefCounted = CharacterAnimatorType.new()
		if bool(animator.call("setup", animation_player)):
			_character_animators["npc_%s" % npc_id] = animator
	var nameplate: Dictionary = _build_nameplate(
		npc_view,
		body_height + 0.4,
		NAME_COLOR_NPC,
	)
	nameplate["label"].text = tr(str(npc_definition.get("name_key", npc_id)))
	_npc_nameplates[npc_id] = nameplate


## Builds the view of a drop.
func ensure_loot_view(drop_id: int) -> void:
	if drop_views.has(drop_id) or _root == null:
		return
	var loot_view: MeshInstance3D = MeshInstance3D.new()
	loot_view.name = "Loot_%d" % drop_id
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = float(_config["loot_visual_radius"])
	sphere.height = sphere.radius * 2.0
	loot_view.mesh = sphere
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.78, 0.2)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.78, 0.2)
	material.emission_energy_multiplier = 0.6
	loot_view.material_override = material
	_root.add_child(loot_view)
	drop_views[drop_id] = loot_view


## Removes the view of a player.
func remove_player_view(peer_id: int) -> void:
	if not player_views.has(peer_id):
		return
	var player_view: Node3D = player_views[peer_id]
	player_view.queue_free()
	player_views.erase(peer_id)
	_player_names.erase(peer_id)
	_animation_positions.erase(peer_id)
	_character_animators.erase("player_%d" % peer_id)
	clear_entity_target("player_%d" % peer_id)
	_previous_health.erase("player_%d" % peer_id)


## Removes the view of a mob.
func remove_mob_view(mob_id: String) -> void:
	if not mob_views.has(mob_id):
		return
	var mob_view: Node3D = mob_views[mob_id]
	mob_view.queue_free()
	mob_views.erase(mob_id)
	_mob_nameplates.erase(mob_id)
	_animation_positions.erase("mob_%s" % mob_id)
	_dead_mobs.erase(mob_id)
	_corpse_timers.erase(mob_id)
	_mob_body_colors.erase(mob_id)
	_character_animators.erase("mob_%s" % mob_id)
	clear_entity_target("mob_%s" % mob_id)
	_previous_health.erase("mob_%s" % mob_id)


## Removes the view of an NPC.
func remove_npc_view(npc_id: String) -> void:
	if not npc_views.has(npc_id):
		return
	var npc_view: Node3D = npc_views[npc_id]
	npc_view.queue_free()
	npc_views.erase(npc_id)
	_npc_nameplates.erase(npc_id)
	_character_animators.erase("npc_%s" % npc_id)
	clear_entity_target("npc_%s" % npc_id)


## Removes the view of a drop.
func remove_drop_view(drop_id: int) -> void:
	if not drop_views.has(drop_id):
		return
	var drop_view: Node3D = drop_views[drop_id]
	drop_view.queue_free()
	drop_views.erase(drop_id)


## Sets the color of the body of a player.
func set_player_color(peer_id: int, color: Color) -> void:
	var player_view: PlayerBodyAdapter = player_views.get(peer_id)
	if player_view == null:
		return
	var material: ShaderMaterial = player_view.get_meta("character_material", null)
	if material != null:
		material.set_shader_parameter("body_color", Vector3(color.r, color.g, color.b))


## Plays the clip of the state of every character of the world.
##
## The state of a character comes from how fast it moves: a character that
## stands still rests, a character that moves slowly walks, and a character
## that moves fast runs. The models carry a skeleton, so the clips move the
## bones of the body and the character steps over the ground instead of
## sliding over it.
func update_character_animations(delta: float) -> void:
	if delta <= 0.0 or not is_finite(delta):
		return
	_advance_corpse_timers(delta)
	for peer_id: Variant in player_views:
		var player_view: Node3D = player_views[peer_id]
		var entity_key: String = "player_%d" % int(peer_id)
		var animator: Variant = _character_animators.get(entity_key)
		if animator == null:
			continue
		var previous_position: Vector3 = _animation_positions.get(
			peer_id,
			player_view.global_position,
		)
		var speed: float = previous_position.distance_to(player_view.global_position) / delta
		animator.call("update_movement", speed)
		_animation_positions[peer_id] = player_view.global_position
	# The mobs walk over the ground on their own, so their models play the
	# clips of the locomotion by the speed of their view.
	for mob_id: String in mob_views:
		var mob_view: Node3D = mob_views[mob_id]
		var mob_key: String = "mob_%s" % mob_id
		var mob_animator: Variant = _character_animators.get(mob_key)
		if mob_animator == null:
			continue
		var mob_previous: Vector3 = _animation_positions.get(
			mob_key,
			mob_view.global_position,
		)
		var mob_speed: float = (
			mob_previous.distance_to(mob_view.global_position) / delta
		)
		mob_animator.call("update_movement", mob_speed)
		_animation_positions[mob_key] = mob_view.global_position


## Plays the clip of the state of a player.
##
## The state is the state of the character: the rest, the walk, the run, or
## the attack. The animator holds the clip of every state of the model and
## picks the one that belongs to the state.
func play_player_animation(peer_id: int, state: String) -> void:
	var animator: Variant = _character_animators.get("player_%d" % peer_id)
	if animator == null:
		return
	animator.call("set_state", state)


## Remembers the name of a player.
func set_player_name(peer_id: int, player_name: String) -> void:
	if player_name.strip_edges().is_empty():
		return
	_player_names[peer_id] = player_name


## Remembers the members of the party of the player.
##
## The names of the members of the party are green, so the player sees who
## belongs to the group. The server sends the members as dictionaries with the
## peer and the name of every member.
func set_party_members(members: Array) -> void:
	_party_members.clear()
	for member: Variant in members:
		var peer_id: int = 0
		if member is Dictionary:
			peer_id = int((member as Dictionary).get("peer_id", 0))
		elif member is int or member is float:
			peer_id = int(member)
		if peer_id == 0:
			continue
		_party_members[peer_id] = true


## Updates the nameplates above the players.
##
## The plate of a player shows the level, the health, and the resource that the
## server reported for it.
func update_nameplates(
	player_health_states: Dictionary,
	local_player_id: int = 0,
) -> void:
	for player_id: Variant in player_health_states:
		var player_view: PlayerBodyAdapter = player_views.get(player_id)
		if player_view == null:
			continue
		var state: Dictionary = player_health_states[player_id]
		player_view.update_nameplate(
			int(state.get("level", 1)),
			float(state.get("health", 0.0)),
			float(state.get("max_health", 1.0)),
			float(state.get("resource", 0.0)),
			float(state.get("max_resource", 1.0)),
		)
		var name_label: Label3D = player_view.get_node_or_null("Nameplate/LevelLabel")
		if name_label == null:
			continue
		# The name of the local player is in the frame of the player in the
		# corner of the screen, so the name above the head of the character is
		# hidden: it would only cover the names of the mobs near the player.
		if int(player_id) == local_player_id:
			name_label.visible = false
			continue
		var display_name: String = str(_player_names.get(player_id, ""))
		var color: Color = (
			NAME_COLOR_PARTY
			if _party_members.has(int(player_id))
			else NAME_COLOR_PLAYER
		)
		name_label.modulate = color
		if display_name.is_empty():
			name_label.text = tr("nameplate_level") % int(state.get("level", 1))
		else:
			name_label.text = tr("nameplate_player_name") % [
				display_name,
				int(state.get("level", 1)),
			]


## Reads the texts of the names in the language of the player.
##
## The names above the heads are written once, when the view of an entity is
## built, so they are written again when the language of the interface
## changes.
func refresh_texts() -> void:
	for mob_id: String in _mob_nameplates:
		var nameplate: Dictionary = _mob_nameplates[mob_id]
		if nameplate.is_empty():
			continue
		var mob_def: Dictionary = mob_definition(mob_id)
		nameplate["label"].text = tr("nameplate_mob_name") % [
			tr(str(mob_def.get("name_key", mob_id))),
			int(mob_def.get("level", 1)),
		]
	for npc_id: String in _npc_nameplates:
		var nameplate: Dictionary = _npc_nameplates[npc_id]
		if nameplate.is_empty():
			continue
		var npc_definition: Dictionary = _registry.get("npcs", {}).get(npc_id, {})
		nameplate["label"].text = tr(str(npc_definition.get("name_key", npc_id)))


## Returns the color of the body of a mob.
##
## The registry may carry a color for the kind of the mob, so the player tells
## the kinds apart by the color as well as by the shape. A kind without a
## color keeps the default color of the client.
func _mob_body_color(mob_def: Dictionary, is_boss: bool) -> Color:
	if is_boss:
		return Color(0.78, 0.24, 0.2)
	var default_color: Color = Color(0.22, 0.58, 0.28)
	var color_text: String = str(mob_def.get("body_color", ""))
	if color_text.is_empty() or not Color.html_is_valid(color_text):
		return default_color
	return Color.html(color_text)


## Updates the nameplates of the mobs and of the NPCs.
##
## The bar of a mob shows only when it lost health or when it is the target,
## so the screen stays clean in a peaceful zone.
func update_entity_nameplates(
	mob_states: Dictionary,
	npc_states: Dictionary,
	quest_states: Array,
	target_mob_id: String,
	player_position: Vector3 = Vector3.ZERO,
	camera: Camera3D = null,
) -> void:
	# Several instances of the same kind of mob often stand near each other,
	# and their names cover each other on the screen. The name of a kind of mob
	# is therefore shown for one instance of it: the one that is nearest to
	# the player. The mob the player aims at is always named.
	var nearest_by_type: Dictionary = {}
	for mob_id: String in mob_states:
		var state: Dictionary = mob_states[mob_id]
		if float(state.get("health", 0.0)) <= 0.0:
			continue
		var mob_type: String = str(mob_types_by_instance.get(mob_id, mob_id))
		var distance: float = _horizontal_distance(
			player_position,
			state.get("position", Vector3.ZERO),
		)
		if distance > NAMEPLATE_NAME_RANGE and mob_id != target_mob_id:
			continue
		if not nearest_by_type.has(mob_type):
			nearest_by_type[mob_type] = mob_id
			continue
		var current_id: String = str(nearest_by_type[mob_type])
		var current_distance: float = _horizontal_distance(
			player_position,
			(mob_states[current_id] as Dictionary).get("position", Vector3.ZERO),
		)
		if distance < current_distance:
			nearest_by_type[mob_type] = mob_id
	for mob_id: String in mob_states:
		var nameplate: Dictionary = _mob_nameplates.get(mob_id, {})
		if nameplate.is_empty():
			continue
		var state: Dictionary = mob_states[mob_id]
		var health: float = float(state.get("health", 0.0))
		var max_health: float = float(state.get("max_health", 1.0))
		var is_target: bool = mob_id == target_mob_id
		_update_nameplate_bar(nameplate, health, max_health, is_target)
		# The name of a mob is shown for the mob the player aims at and for the
		# nearest instance of every kind of mob, so the names of the mobs that
		# stand close to each other do not cover each other.
		var mob_type: String = str(mob_types_by_instance.get(mob_id, mob_id))
		var named_instance: bool = (
			str(nearest_by_type.get(mob_type, "")) == mob_id
		)
		var show_name: bool = (
			not _dead_mobs.has(mob_id)
			and (is_target or named_instance)
		)
		if show_name and not is_target and camera != null:
			# Two names that cover each other on the screen are unreadable, so
			# the name of the mob that stands farther from the camera is hidden.
			show_name = not _name_covers_another(
				mob_id,
				nearest_by_type,
				target_mob_id,
				camera,
			)
		nameplate["label"].visible = show_name
	for npc_id: String in _npc_nameplates:
		var nameplate: Dictionary = _npc_nameplates[npc_id]
		nameplate["marker"].text = _quest_marker(npc_id, quest_states)
		var npc_state: Dictionary = npc_states.get(npc_id, {})
		var npc_distance: float = _horizontal_distance(
			player_position,
			npc_state.get("position", Vector3.ZERO),
		)
		nameplate["label"].visible = npc_distance <= NAMEPLATE_NAME_RANGE


## Reports whether the name of a mob covers the name of another mob.
##
## The names of the mobs that stand close to each other cover each other on
## the screen. The name of the mob that is nearer to the camera wins, so the
## screen shows every name at its place.
func _name_covers_another(
	mob_id: String,
	nearest_by_type: Dictionary,
	target_mob_id: String,
	camera: Camera3D,
) -> bool:
	var own_rect: Rect2 = _nameplate_screen_rect(mob_id, camera)
	if own_rect.size == Vector2.ZERO:
		return false
	var own_distance: float = _view_distance_to_camera(mob_id, camera)
	# The name of the mob the player aims at always stays on the screen, so
	# the name that covers it is hidden.
	if not target_mob_id.is_empty() and target_mob_id != mob_id:
		var target_rect: Rect2 = _nameplate_screen_rect(target_mob_id, camera)
		if target_rect.size != Vector2.ZERO and _nameplates_overlap(own_rect, target_rect):
			return true
	for other_type: String in nearest_by_type:
		var other_id: String = str(nearest_by_type[other_type])
		if other_id == mob_id or other_id == target_mob_id:
			continue
		var other_rect: Rect2 = _nameplate_screen_rect(other_id, camera)
		if other_rect.size == Vector2.ZERO:
			continue
		if not _nameplates_overlap(own_rect, other_rect):
			continue
		# The name of the mob that stands farther from the camera is hidden.
		if own_distance >= _view_distance_to_camera(other_id, camera):
			return true
	return false


## Reports whether two names cover each other on the screen.
##
## The names of the mobs are long, so two names of mobs that stand near each
## other touch even when their middles are far from each other. The boxes of
## the names are compared, so the text of one name never runs over the text of
## another name.
func _nameplates_overlap(first: Rect2, second: Rect2) -> bool:
	return second.grow(NAMEPLATE_SCREEN_GAP * 0.05).intersects(first, true)


## Returns the place of the name of a mob on the screen.
##
## The place is a box, so the whole name is measured and not only its middle.
## The box is empty when the camera does not see the mob.
func _nameplate_screen_rect(mob_id: String, camera: Camera3D) -> Rect2:
	var nameplate: Dictionary = _mob_nameplates.get(mob_id, {})
	if nameplate.is_empty():
		return Rect2()
	var label: Label3D = nameplate.get("label", null)
	if label == null or not is_instance_valid(label):
		return Rect2()
	var box: AABB = label.get_aabb()
	if box.size.length() <= 0.0:
		return Rect2()
	var result: Rect2 = Rect2()
	var has_point: bool = false
	for corner_x: float in [box.position.x, box.end.x]:
		for corner_y: float in [box.position.y, box.end.y]:
			for corner_z: float in [box.position.z, box.end.z]:
				var world_point: Vector3 = (
					label.global_transform * Vector3(corner_x, corner_y, corner_z)
				)
				if camera.is_position_behind(world_point):
					return Rect2()
				var screen_point: Vector2 = camera.unproject_position(world_point)
				if not has_point:
					result = Rect2(screen_point, Vector2.ZERO)
					has_point = true
				else:
					result = result.expand(screen_point)
	return result



## Returns how far the body of a mob is from the camera.
func _view_distance_to_camera(mob_id: String, camera: Camera3D) -> float:
	var view: Node3D = mob_views.get(mob_id)
	if view == null or not is_instance_valid(view):
		return INF
	return view.global_position.distance_to(camera.global_position)


## Shows the marker of the quests above an NPC.
##
## The marker is `!` when a quest is ready to be handed in, and `?` when a
## quest is available or in progress.
func _quest_marker(npc_id: String, quest_states: Array) -> String:
	var npc_definition: Dictionary = _registry.get("npcs", {}).get(npc_id, {})
	var quest_ids: Array = npc_definition.get("quest_ids", [])
	if quest_ids.is_empty():
		return ""
	var status_by_quest: Dictionary = {}
	for entry: Variant in quest_states:
		if entry is Array and (entry as Array).size() > 1:
			status_by_quest[str((entry as Array)[0])] = str((entry as Array)[1])
	for quest_id: Variant in quest_ids:
		if str(status_by_quest.get(str(quest_id), "")) == "completed":
			return QUEST_MARKER_READY
	for quest_id: Variant in quest_ids:
		var status: String = str(status_by_quest.get(str(quest_id), ""))
		if status == "active" or status.is_empty():
			return QUEST_MARKER_AVAILABLE
	return ""


## Builds the nameplate of a mob or of an NPC.
##
## The plate carries the name, the marker of the quests, and a bar of the
## health that stays hidden while the entity is untouched.
func _build_nameplate(view: Node3D, plate_height: float, color: Color) -> Dictionary:
	var plate: Node3D = Node3D.new()
	plate.name = "Nameplate"
	plate.position.y = plate_height
	view.add_child(plate)

	var label: Label3D = Label3D.new()
	label.name = "NameLabel"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 64
	label.pixel_size = 0.007
	label.position.y = NAMEPLATE_BAR_OFFSET + NAMEPLATE_LABEL_OFFSET
	label.outline_size = 12
	label.outline_modulate = Color(0.05, 0.05, 0.08, 0.9)
	label.no_depth_test = true
	label.render_priority = 6
	label.modulate = color
	plate.add_child(label)

	var marker: Label3D = Label3D.new()
	marker.name = "QuestMarker"
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.font_size = 64
	marker.pixel_size = 0.006
	marker.position.y = NAMEPLATE_BAR_OFFSET + NAMEPLATE_LABEL_OFFSET * 2.2
	marker.outline_size = 14
	marker.outline_modulate = Color(0.05, 0.05, 0.08, 0.9)
	marker.no_depth_test = true
	marker.render_priority = 6
	marker.modulate = NAME_COLOR_NPC
	plate.add_child(marker)

	var background: MeshInstance3D = _build_bar_quad(
		"HealthBarBackground",
		Color(0.08, 0.08, 0.1, 0.75),
	)
	background.position.y = NAMEPLATE_BAR_OFFSET
	plate.add_child(background)

	var fill: MeshInstance3D = _build_bar_quad("HealthBar", Color(0.83, 0.24, 0.2))
	fill.position.y = NAMEPLATE_BAR_OFFSET
	plate.add_child(fill)

	return {
		"label": label,
		"marker": marker,
		"background": background,
		"fill": fill,
	}


## Builds the quad of a bar of a nameplate.
func _build_bar_quad(bar_name: String, color: Color) -> MeshInstance3D:
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(NAMEPLATE_WIDTH, NAMEPLATE_HEIGHT)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.no_depth_test = true
	material.render_priority = 5
	quad.material = material
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = bar_name
	mesh_instance.mesh = quad
	return mesh_instance


## Updates the bar of a nameplate.
##
## The bar shows only when the entity lost health or when it is the target.
func _update_nameplate_bar(
	nameplate: Dictionary,
	health: float,
	max_health: float,
	is_target: bool,
) -> void:
	var fill: MeshInstance3D = nameplate.get("fill")
	var background: MeshInstance3D = nameplate.get("background")
	if fill == null or background == null:
		return
	var ratio: float = 0.0
	if max_health > 0.0:
		ratio = clampf(health / max_health, 0.0, 1.0)
	var width: float = NAMEPLATE_WIDTH * ratio
	var quad: QuadMesh = fill.mesh as QuadMesh
	if quad != null:
		quad.size = Vector2(maxf(width, 0.001), NAMEPLATE_HEIGHT)
		quad.center_offset = Vector3(-(NAMEPLATE_WIDTH - width) * 0.5, 0.0, 0.0)
	var visible_bar: bool = is_target or ratio < 1.0
	fill.visible = visible_bar
	background.visible = visible_bar


## Flashes the entities that lost health in the last snapshot.
##
## The server reports the health of the mobs and of the players, so a drop of
## the value means that the entity was hit. The number of the damage floats up
## over the entity.
##
## A mob that hit the player is shown as well: the mob turns towards the
## player and plays the clip of the attack.
func flash_damaged_entities(
	mob_states: Dictionary,
	player_health_states: Dictionary,
	local_player_id: int = 0,
	local_position: Vector3 = Vector3.ZERO,
) -> void:
	for mob_id: String in mob_states:
		_show_change(
			"mob_%s" % mob_id,
			float(mob_states[mob_id].get("health", 0.0)),
			mob_views.get(mob_id),
		)
	# The health of the local player is read before the change is written,
	# because the drop of the health is the sign that a mob hit the player.
	var local_key: String = "player_%d" % local_player_id
	var local_state: Dictionary = player_health_states.get(local_player_id, {})
	var local_health_before: float = float(local_state.get("health", 0.0))
	if _previous_health.has(local_key):
		local_health_before = float(_previous_health[local_key])
	for player_id: Variant in player_health_states:
		_show_change(
			"player_%d" % int(player_id),
			float(player_health_states[player_id].get("health", 0.0)),
			player_views.get(player_id),
		)
	if local_player_id == 0 or local_state.is_empty():
		return
	if float(local_state.get("health", 0.0)) >= local_health_before:
		return
	react_to_player_damage(mob_states, local_player_id, local_position)


## Turns the body of a defeated mob into a corpse.
##
## The body plays the clip of the death, it takes the color of a dead body,
## and it stays in the world until the clip of the death is over. The player
## sees the mob fall and lies on the ground.
func _start_corpse(key: String, view: Node3D) -> void:
	var mob_id: String = key.trim_prefix("mob_")
	if mob_id.is_empty():
		return
	_dead_mobs[mob_id] = true
	_corpse_timers[mob_id] = CORPSE_SECONDS
	_stop_flash("mob_%s" % mob_id)
	if view == null:
		return
	view.visible = true
	_set_body_color(view, CORPSE_COLOR)
	_set_flash(view, 0.0)
	# The body falls to one side, so the corpse of a mob does not look like a
	# copy of the body of another mob.
	view.rotation.z = deg_to_rad(_corpse_lean(mob_id))


## Brings the body of a mob back to life.
##
## The body of a mob that comes back takes its color again and shows itself,
## so the mob that was defeated is standing in the world again.
func _end_corpse(key: String, view: Node3D) -> void:
	var mob_id: String = key.trim_prefix("mob_")
	_dead_mobs.erase(mob_id)
	_corpse_timers.erase(mob_id)
	if view == null:
		return
	view.visible = true
	var color: Color = _mob_body_colors.get(mob_id, Color(0.22, 0.58, 0.28))
	_set_body_color(view, color)
	_set_flash(view, 0.0)
	view.rotation.z = 0.0


## Returns the lean of the body of a defeated mob.
##
## The lean is counted from the name of the mob, so the same mob always falls
## in the same way and the world looks the same in every run.
func _corpse_lean(mob_id: String) -> float:
	var seed_value: int = absi(mob_id.hash())
	var ratio: float = float(seed_value % 1000) / 1000.0
	return (ratio * 2.0 - 1.0) * CORPSE_LEAN_DEGREES


## Sets the color of the body of a view.
##
## Every part of the body has its own material, so every part is told the
## new color. The body of a defeated mob is dark as a whole, and not only
## in one part of it.
func _set_body_color(view: Node3D, color: Color) -> void:
	var value: Vector3 = Vector3(color.r, color.g, color.b)
	var material: Material = view.get_meta("character_material", null)
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("body_color", value)
	for child: Node in _collect_descendants(view):
		if not child is MeshInstance3D:
			continue
		var part_material: Material = (child as MeshInstance3D).material_override
		if part_material is ShaderMaterial:
			(part_material as ShaderMaterial).set_shader_parameter("body_color", value)

## Stops the flash of a body.
##
## The tween of the flash of the last hit of a defeated mob is stopped, so
## the body of the mob does not look white while it lies on the ground.
func _stop_flash(key: String) -> void:
	var tween: Tween = _flash_tweens.get(key, null)
	_flash_tweens.erase(key)
	if tween != null and tween.is_valid():
		tween.kill()


## Sets the flash of the body of a view.
##
## The flash is the light of a hit. The body of a defeated mob keeps the
## light of the last hit otherwise, and it looks white on the screen.
func _set_flash(view: Node3D, value: float) -> void:
	var material: Material = view.get_meta("character_material", null)
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("flash", value)
	for child: Node in _collect_descendants(view):
		if not child is MeshInstance3D:
			continue
		var part_material: Material = (child as MeshInstance3D).material_override
		if part_material is ShaderMaterial:
			(part_material as ShaderMaterial).set_shader_parameter("flash", value)


## Takes the bodies of the defeated mobs away when their clip is over.
##
## The body stays in the world for the time of the clip of the death, and the
## world does not fill up with the bodies of the defeated mobs.
func _advance_corpse_timers(delta: float) -> void:
	for mob_id: String in _corpse_timers.keys():
		var remaining: float = float(_corpse_timers[mob_id]) - delta
		if remaining > 0.0:
			_corpse_timers[mob_id] = remaining
			continue
		_corpse_timers.erase(mob_id)
		var mob_view: Node3D = mob_views.get(mob_id)
		if mob_view != null:
			mob_view.visible = false


## Shows the attack of the mob that hit the player.
##
## The server reports the health of the player and not the behavior of the
## mobs, so the mob that hit the player is the one that stands inside of its
## own reach of the player. The mob turns towards the player and plays the
## clip of the attack, so the player sees who hit it.
func react_to_player_damage(
	mob_states: Dictionary,
	local_player_id: int,
	local_position: Vector3,
) -> void:
	var attacker_id: String = ""
	var attacker_distance: float = INF
	for mob_id: String in mob_states:
		var state: Dictionary = mob_states[mob_id]
		if float(state.get("health", 0.0)) <= 0.0:
			continue
		var definition: Dictionary = mob_definition(mob_id)
		var attack_range: float = float(definition.get("attack_range", 1.5))
		var distance: float = _horizontal_distance(
			local_position,
			state.get("position", Vector3.ZERO),
		)
		if distance > attack_range + ATTACK_REACTION_TOLERANCE:
			continue
		if distance < attacker_distance:
			attacker_distance = distance
			attacker_id = mob_id
	if attacker_id.is_empty():
		return
	var animator: Variant = _character_animators.get("mob_%s" % attacker_id)
	if animator != null:
		animator.call("play_attack")
	face_entity_towards("mob_%s" % attacker_id, local_position)


## Turns a view towards a place and keeps it turned there.
##
## The view walks towards the pose of the last snapshot, so the facing of a
## body that stands still is kept between two snapshots.
func face_entity_towards(entity_key: String, point: Vector3) -> void:
	var target: Dictionary = _target_poses.get(entity_key, {})
	if target.is_empty():
		return
	var view: Node3D = target["view"]
	if view == null or not is_instance_valid(view):
		return
	var offset: Vector3 = point - view.global_position
	offset.y = 0.0
	if offset.length_squared() <= FACING_MOVE_EPSILON_SQUARED:
		return
	target["yaw"] = atan2(offset.x, offset.z)
	_target_poses[entity_key] = target


## Returns the distance between two places along the ground.
func _horizontal_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(from.x - to.x, from.z - to.z).length()

## Collects a node and all the nodes under it.
func _collect_descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = [node]
	for child: Node in node.get_children():
		result.append_array(_collect_descendants(child))
	return result


## Shows the change of the health of an entity.
##
## A drop of the health is damage, a rise is healing.
func _show_change(key: String, health: float, view: Node3D) -> void:
	var previous: float = float(_previous_health.get(key, health))
	_previous_health[key] = health
	if view == null:
		return
	var animator: Variant = _character_animators.get(key)
	if previous <= 0.0:
		if health > 0.0:
			if animator != null:
				animator.call("reset_alive")
			_end_corpse(key, view)
		return
	if health <= 0.0 and animator != null:
		animator.call("play_death")
		_start_corpse(key, view)
	var difference: int = int(round(abs(health - previous)))
	if difference <= 0:
		return
	var kind: String = "damage" if health < previous else "heal"
	EntityVisualEffectsType.spawn_floating_combat_text(
		_root,
		view.global_position,
		difference,
		kind,
	)
	if kind != "damage":
		return
	if health <= 0.0:
		# The body of a defeated mob lies on the ground, and the light of the
		# last hit would make it look white on the screen.
		_set_flash(view, 0.0)
		return
	if animator != null:
		animator.call("play_hit")
	var material: Material = view.get_meta("character_material", null)
	if material == null:
		return
	var tween: Tween = EntityVisualEffectsType.flash_damage(view, material)
	if tween != null:
		_flash_tweens[key] = tween


## Marks the entity the player aims at.
##
## The ring follows the view of the target and changes its color with the kind
## of the target.
func set_target(kind: String, view: Node3D, radius: float, ground_height: float) -> void:
	if _target_ring == null:
		return
	if view == null:
		_target_view = null
		_target_ring.visible = false
		return
	_target_view = view
	_target_ring.visible = true
	var color: Color = EntityVisualEffectsType.target_color(kind)
	var material: StandardMaterial3D = _target_ring.mesh.surface_get_material(0)
	material.albedo_color = Color(color.r, color.g, color.b, 0.85)
	material.emission = color
	var torus: TorusMesh = _target_ring.mesh as TorusMesh
	if torus != null:
		torus.inner_radius = maxf(radius * 0.82, 0.05)
		torus.outer_radius = maxf(radius, 0.08)


## Marks the entity under the pointer.
##
## The softer ring tells the player which entity a click would use, so the
## ring of the target keeps its strong color. The mark of the target wins
## when both rings would sit on the same entity.
func set_hover(view: Node3D, radius: float) -> void:
	if _hover_ring == null:
		return
	_hover_view = view
	if view == null:
		_hover_ring.visible = false
		return
	_hover_ring.visible = view != _target_view
	var torus: TorusMesh = _hover_ring.mesh as TorusMesh
	if torus != null:
		var ring_radius: float = maxf(radius, 0.1)
		torus.inner_radius = maxf(ring_radius * 0.86, 0.05)
		torus.outer_radius = maxf(ring_radius, 0.08)


## Moves the ring of the target onto the entity.
func update_target_position() -> void:
	if _target_ring == null:
		return
	if _hover_ring != null:
		_hover_ring.visible = _hover_view != null and _hover_view != _target_view
		if _hover_view != null:
			_hover_ring.global_position = Vector3(
				_hover_view.global_position.x,
				_hover_view.global_position.y + EntityVisualEffectsType.RING_HEIGHT,
				_hover_view.global_position.z,
			)
	if _target_view == null:
		return
	_target_ring.global_position = Vector3(
		_target_view.global_position.x,
		_target_view.global_position.y + EntityVisualEffectsType.RING_HEIGHT,
		_target_view.global_position.z,
	)
