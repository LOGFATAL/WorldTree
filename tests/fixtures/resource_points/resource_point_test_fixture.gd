extends RefCounted
class_name ResourcePointTestFixture

# WT-079 区域资源测试夹具：临时注入有限资源配置，并构造不进入正式场景树的区域运行时。

const POINT_ID: int = 40951
const RULE_ID: int = 9501
const REGION_ID: StringName = &"test_resource_region"
const SLOT_GROUP: StringName = &"wild"
const OUTPUT_ITEM_ID: int = 1000
const POINT_SCENE: PackedScene = preload("res://tests/fixtures/resource_points/test_finite_resource_point.tscn")

var point_info: GlobalConfig.ResourcePoint = null
var placement: GlobalConfig.ResourcePlacement = null
var catalog: ResourcePointSceneCatalog = null


# 把测试配置加入 ConfigDb 内存索引，不触碰任何生成文件。
# 形参：无。
func install() -> void:
	point_info = GlobalConfig.ResourcePoint.new({
		"id": POINT_ID,
		"display_name": "测试有限资源",
		"time_cost": 0.1,
		"max_harvests": 1,
		"outputs": [{"id": OUTPUT_ITEM_ID, "amount": 1}],
	})
	placement = GlobalConfig.ResourcePlacement.new({
		"id": RULE_ID,
		"region_id": String(REGION_ID),
		"resource_id": POINT_ID,
		"slot_group": String(SLOT_GROUP),
		"cap": 2,
		"min_days": 1,
		"max_days": 2,
		"mode": GlobalConfig.ResGenMode.RESPAWN,
		"season": 0,
		"weather_gen_rule": [],
	})
	ConfigDb.resource_point._tables.TbPoint.get_data_map()[POINT_ID] = point_info
	ConfigDb.resource_point._tables.TbPoint.get_data_list().append(point_info)
	var placements: Array[GlobalConfig.ResourcePlacement] = [placement]
	ConfigDb.resource_point._placements_by_region[REGION_ID] = placements

	var entry := ResourcePointSceneEntry.new()
	entry.resource_point_id = POINT_ID
	entry.scene = POINT_SCENE
	catalog = ResourcePointSceneCatalog.new()
	catalog.entries = [entry]


# 删除测试配置，防止后续集成测试看到临时资源类型和区域规则。
# 形参：无。
func uninstall() -> void:
	ConfigDb.resource_point._tables.TbPoint.get_data_map().erase(POINT_ID)
	ConfigDb.resource_point._tables.TbPoint.get_data_list().erase(point_info)
	ConfigDb.resource_point._placements_by_region.erase(REGION_ID)


# 构造包含三个随机槽位和一个外部固定槽位的区域资源运行时。
# 返回：region、ctrl、spawn_slots_root 和 resource_points_root。
func create_runtime() -> Dictionary:
	var region := RegionCtrl.new()
	region.name = "TestResourceRegion"
	region.region_id = REGION_ID
	var map_layers := RegionMapLayers.new()
	map_layers.map_size_pixels = Vector2(256, 256)
	map_layers.name = "MapLayers"
	region.add_child(map_layers)
	region.map_layers = map_layers
	var navigation_blockers := TileMapLayer.new()
	navigation_blockers.name = "NavigationBlockers"
	navigation_blockers.tile_set = load("res://assets/tilesets/navigation_blockers_16.tres")
	map_layers.add_child(navigation_blockers)
	var actors := Node2D.new()
	actors.name = "Actors"
	region.add_child(actors)
	region.actors = actors
	var spawn_points := Node2D.new()
	spawn_points.name = "SpawnPoints"
	region.add_child(spawn_points)
	region.spawn_points = spawn_points
	var navigation := RegionNavigationCtrl.new()
	navigation.name = "RegionNavigationCtrl"
	navigation.navigation_blockers = navigation_blockers
	region.add_child(navigation)
	region.region_navigation_ctrl = navigation

	var spawn_slots_root := Node2D.new()
	spawn_slots_root.name = "ResourceSpawnSlots"
	region.add_child(spawn_slots_root)
	for index in range(1, 4):
		var slot := ResourceSpawnSlot.new()
		slot.name = "WildSlot%02d" % index
		slot.slot_group = SLOT_GROUP
		slot.position = Vector2(index * 32.0, 0.0)
		spawn_slots_root.add_child(slot)
	var foreign_slot := ResourceSpawnSlot.new()
	foreign_slot.name = "ForeignFixedSlot"
	foreign_slot.fixed_rule_id = 9999
	spawn_slots_root.add_child(foreign_slot)

	var resource_points_root := Node2D.new()
	resource_points_root.name = "ResourcePoints"
	region.add_child(resource_points_root)

	var ctrl := RegionResourceCtrl.new()
	ctrl.name = "RegionResourceCtrl"
	ctrl.region_ctrl = region
	ctrl.spawn_slots_root = spawn_slots_root
	ctrl.resource_points_root = resource_points_root
	ctrl.scene_catalog = catalog
	region.add_child(ctrl)
	ctrl._build_indexes()
	navigation.initialize(region)
	return {
		"region": region,
		"ctrl": ctrl,
		"spawn_slots_root": spawn_slots_root,
		"resource_points_root": resource_points_root,
	}
