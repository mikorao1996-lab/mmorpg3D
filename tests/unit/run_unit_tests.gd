extends SceneTree

const ProtocolTest: GDScript = preload("res://tests/unit/protocol_constants_test.gd")
const CodecTest: GDScript = preload("res://tests/unit/packet_codec_test.gd")
const MovementTest: GDScript = preload("res://tests/unit/movement_simulation_test.gd")
const ServerWorldTest: GDScript = preload("res://tests/unit/server_world_test.gd")
const GameDataRegistryTest: GDScript = preload("res://tests/unit/game_data_registry_test.gd")
const CombatSystemTest: GDScript = preload("res://tests/unit/combat_system_test.gd")
const PlayerCombatTest: GDScript = preload("res://tests/unit/player_combat_test.gd")
const CharacterProgressionTest: GDScript = preload("res://tests/unit/character_progression_test.gd")
const LootInventoryTest: GDScript = preload("res://tests/unit/loot_inventory_test.gd")
const EquipmentTest: GDScript = preload("res://tests/unit/equipment_test.gd")
const ItemCatalogTest: GDScript = preload("res://tests/unit/item_catalog_test.gd")
const ConsumableTest: GDScript = preload("res://tests/unit/consumable_test.gd")
const InventoryPanelTest: GDScript = preload("res://tests/unit/inventory_panel_test.gd")
const QuestSystemTest: GDScript = preload("res://tests/unit/quest_system_test.gd")
const NpcRegistryTest: GDScript = preload("res://tests/unit/npc_registry_test.gd")
const TradeSystemTest: GDScript = preload("res://tests/unit/trade_system_test.gd")
const LootChanceTest: GDScript = preload("res://tests/unit/loot_chance_test.gd")
const CurrencyTest: GDScript = preload("res://tests/unit/currency_test.gd")
const ChatSystemTest: GDScript = preload("res://tests/unit/chat_system_test.gd")
const PartySystemTest: GDScript = preload("res://tests/unit/party_system_test.gd")
const WorldBuilderTest: GDScript = preload("res://tests/unit/world_builder_test.gd")
const HubLayoutTest: GDScript = preload("res://tests/unit/hub_layout_test.gd")
const CharacterSessionServiceTest: GDScript = preload("res://tests/unit/character_session_service_test.gd")
const CharacterStateSystemTest: GDScript = preload("res://tests/unit/character_state_system_test.gd")
const UiThemeFactoryTest: GDScript = preload("res://tests/unit/ui_theme_factory_test.gd")
const HudControllerTest: GDScript = preload("res://tests/unit/hud_controller_test.gd")
const WorldLivenessTest: GDScript = preload("res://tests/unit/world_liveness_test.gd")
const MouseNavigationTest: GDScript = preload("res://tests/unit/mouse_navigation_test.gd")
const SnapshotSizeTest: GDScript = preload("res://tests/unit/snapshot_size_test.gd")
const ZoneContentTest: GDScript = preload("res://tests/unit/zone_content_test.gd")
const KeepaliveTest: GDScript = preload("res://tests/unit/keepalive_test.gd")
const CharacterMeshBuilderTest: GDScript = preload(
	"res://tests/unit/character_mesh_builder_test.gd"
)
const CharacterModelAssetsTest: GDScript = preload(
	"res://tests/unit/character_model_assets_test.gd"
)
const MobModelAssetsTest: GDScript = preload(
	"res://tests/unit/mob_model_assets_test.gd"
)
const ContentExpansionTest: GDScript = preload(
	"res://tests/unit/content_expansion_test.gd"
)
const CharacterAnimatorTest: GDScript = preload(
	"res://tests/unit/character_animator_test.gd"
)
const CharacterSkeletonAssetsTest: GDScript = preload(
	"res://tests/unit/character_skeleton_assets_test.gd"
)
const CharacterRigAssetsTest: GDScript = preload(
	"res://tests/unit/character_rig_assets_test.gd"
)
const SecureChannelTest: GDScript = preload(
	"res://tests/unit/secure_channel_test.gd"
)
const PasswordHashTest: GDScript = preload(
	"res://tests/unit/password_hash_test.gd"
)
const PasswordAlgorithmTest: GDScript = preload(
	"res://tests/unit/password_algorithm_test.gd"
)
const CryptoWorkerPoolTest: GDScript = preload(
	"res://tests/unit/crypto_worker_pool_test.gd"
)
const AccountRepositoryTest: GDScript = preload(
	"res://tests/unit/account_repository_test.gd"
)
const NativeCryptoTest: GDScript = preload(
	"res://tests/unit/native_crypto_test.gd"
)
const CryptoBackendTest: GDScript = preload(
	"res://tests/unit/crypto_backend_test.gd"
)
const MobBehaviorTest: GDScript = preload(
	"res://tests/unit/mob_behavior_test.gd"
)
const QuestProgressReporterTest: GDScript = preload(
	"res://tests/unit/quest_progress_reporter_test.gd"
)
const NpcGreetingTrackerTest: GDScript = preload(
	"res://tests/unit/npc_greeting_tracker_test.gd"
)
const AccountSessionServiceTest: GDScript = preload(
	"res://tests/unit/account_session_service_test.gd"
)
const LocaleServiceTest: GDScript = preload("res://tests/unit/locale_service_test.gd")
const ReconnectSessionTest: GDScript = preload("res://tests/unit/reconnect_session_test.gd")
const SessionLivenessTest: GDScript = preload("res://tests/unit/session_liveness_test.gd")
const CharacterRepositoryValidationTest: GDScript = preload(
	"res://tests/unit/character_repository_validation_test.gd"
)


func _initialize() -> void:
	if not ProtocolTest.new().run():
		quit(1)
		return
	if not CodecTest.new().run():
		quit(1)
		return
	if not MovementTest.new().run():
		quit(1)
		return
	if not ServerWorldTest.new().run():
		quit(1)
		return
	if not GameDataRegistryTest.new().run():
		quit(1)
		return
	if not CombatSystemTest.new().run():
		quit(1)
		return
	if not PlayerCombatTest.new().run():
		quit(1)
		return
	if not CharacterProgressionTest.new().run():
		quit(1)
		return
	if not LootInventoryTest.new().run():
		quit(1)
		return
	if not EquipmentTest.new().run():
		quit(1)
		return
	if not ItemCatalogTest.new().run():
		quit(1)
		return
	if not ConsumableTest.new().run():
		quit(1)
		return
	if not InventoryPanelTest.new(root).run():
		quit(1)
		return
	if not QuestSystemTest.new().run():
		quit(1)
		return
	if not NpcRegistryTest.new().run():
		quit(1)
		return
	if not TradeSystemTest.new().run():
		quit(1)
		return
	if not LootChanceTest.new().run():
		quit(1)
		return
	if not CurrencyTest.new().run():
		quit(1)
		return
	if not ChatSystemTest.new().run():
		quit(1)
		return
	if not PartySystemTest.new().run():
		quit(1)
		return
	if not WorldBuilderTest.new().run():
		quit(1)
		return
	if not HubLayoutTest.new().run():
		quit(1)
		return
	if not CharacterSessionServiceTest.new().run():
		quit(1)
		return
	if not CharacterStateSystemTest.new().run():
		quit(1)
		return
	if not CharacterRepositoryValidationTest.new().run():
		quit(1)
		return
	if not UiThemeFactoryTest.new().run():
		quit(1)
		return
	if not HudControllerTest.new().run():
		quit(1)
		return
	if not WorldLivenessTest.new().run():
		quit(1)
		return
	if not MouseNavigationTest.new().run():
		quit(1)
		return
	if not SnapshotSizeTest.new().run():
		quit(1)
		return
	if not ZoneContentTest.new().run():
		quit(1)
		return
	if not KeepaliveTest.new().run():
		quit(1)
		return
	if not CharacterMeshBuilderTest.new().run():
		quit(1)
		return
	if not CharacterModelAssetsTest.new().run():
		quit(1)
		return
	if not MobModelAssetsTest.new().run():
		quit(1)
		return
	if not ContentExpansionTest.new().run():
		quit(1)
		return
	if not CharacterAnimatorTest.new(root).run():
		quit(1)
		return
	if not CharacterSkeletonAssetsTest.new().run():
		quit(1)
		return
	if not CharacterRigAssetsTest.new().run():
		quit(1)
		return
	if not SecureChannelTest.new().run():
		quit(1)
		return
	if not PasswordHashTest.new().run():
		quit(1)
		return
	if not PasswordAlgorithmTest.new().run():
		quit(1)
		return
	if not CryptoWorkerPoolTest.new().run():
		quit(1)
		return
	if not AccountRepositoryTest.new().run():
		quit(1)
		return
	if not NativeCryptoTest.new().run():
		quit(1)
		return
	if not CryptoBackendTest.new().run():
		quit(1)
		return
	if not MobBehaviorTest.new().run():
		quit(1)
		return
	if not QuestProgressReporterTest.new().run():
		quit(1)
		return
	if not NpcGreetingTrackerTest.new().run():
		quit(1)
		return
	if not AccountSessionServiceTest.new().run():
		quit(1)
		return
	if not LocaleServiceTest.new().run():
		quit(1)
		return
	if not ReconnectSessionTest.new().run():
		quit(1)
		return
	if not SessionLivenessTest.new().run():
		quit(1)
		return
	print("UNIT_TESTS_OK")
	quit(0)
