extends RefCounted
class_name FacilityConfigRepo

# 设施配置查询仓库：封装 Luban 设施表的具体生成结构。

# 当前查询仓库使用的 Luban 配置表。
var _tables: GlobalConfig.ConfigTables


# 创建仓库并保存配置表引用。
# tables_value：ConfigDb 当前加载的完整 Luban 表。
func _init(tables_value: GlobalConfig.ConfigTables) -> void:
	assert(tables_value != null, "FacilityConfigRepo：配置表不能为空。")
	_tables = tables_value


# 查询设施指定位置和指令对应的交互配置。
# facility_id：设施配置 ID。
# slot：设施交互位置。
# cmd：InteractCmd 枚举值。
func get_interact_info(facility_id: int, slot: StringName, cmd: int) -> GlobalConfig.InteractInfo:
	var row: GlobalConfig.BuildingInteraction = _tables.TbInteraction.get_item(facility_id)
	if row == null:
		return null

	var slot_info := row.bindings.get(String(slot)) as GlobalConfig.InteractSlot
	if slot_info == null:
		return null

	return slot_info.slots.get(cmd) as GlobalConfig.InteractInfo


# 查询设施指定等级的采集配置。
# facility_id：设施配置 ID。
# level：设施当前等级。
func get_collection_info(facility_id: int, level: int) -> GlobalConfig.CollectionInfo:
	var row: GlobalConfig.BuildingCollection = _tables.TbCollection.get_item(facility_id)
	if row == null:
		return null

	return row.info.get(level) as GlobalConfig.CollectionInfo


# 查询设施指定等级和存储组包含的全部槽位配置。
# facility_id：设施配置 ID。
# level：设施当前等级。
# storage_key：命名存储组，例如 input、output 或 main。
func get_storage_slots(facility_id: int, level: int, storage_key: StringName) -> Array[GlobalConfig.StorageSlotInfo]:
	var group := _get_storage_group(facility_id, level, storage_key)
	if group != null:
		return group.slots

	var empty_slots: Array[GlobalConfig.StorageSlotInfo] = []
	return empty_slots


# 按稳定槽位 ID 查询指定槽位配置。
# facility_id：设施配置 ID。
# level：设施当前等级。
# storage_key：命名存储组。
# slot_id：槽位在存储组内的稳定 ID。
func get_storage_slot(facility_id: int, level: int, storage_key: StringName, slot_id: int) -> GlobalConfig.StorageSlotInfo:
	var group := _get_storage_group(facility_id, level, storage_key)
	if group == null:
		return null

	for slot: GlobalConfig.StorageSlotInfo in group.slots:
		if slot.slot_id == slot_id:
			return slot
	return null


# 查询设施指定等级下的命名存储组。
# facility_id：设施配置 ID。
# level：设施当前等级。
# storage_key：命名存储组。
func _get_storage_group(facility_id: int, level: int, storage_key: StringName) -> GlobalConfig.StorageGroupInfo:
	var row: GlobalConfig.BuildingStorage = _tables.TbStorage.get_item(facility_id)
	if row == null:
		return null

	var level_info := row.info.get(level) as GlobalConfig.StorageLevelInfo
	if level_info == null:
		return null

	return level_info.storages.get(String(storage_key)) as GlobalConfig.StorageGroupInfo


# 查询设施升到指定目标等级时需要满足的升级配置。
# facility_id：设施配置 ID。
# target_level：准备升级到的目标等级。
func get_upgrade_info(facility_id: int, target_level: int) -> GlobalConfig.UpgradeInfo:
	var row: GlobalConfig.BuildingUpgrade = _tables.TbUpgrade.get_item(facility_id)
	if row == null:
		return null

	return row.info.get(target_level) as GlobalConfig.UpgradeInfo


# 查询设施指定等级的加工配置。
# facility_id：设施配置 ID。
# level：设施当前等级。
func get_processing_info(facility_id: int, level: int) -> GlobalConfig.ProcessingInfo:
	var row: GlobalConfig.BuildingProcessing = _tables.TbProcessing.get_item(facility_id)
	if row == null:
		return null

	return row.recipe_infos.get(level) as GlobalConfig.ProcessingInfo


# 查询设施指定等级下某个配方的加工参数。
# facility_id：设施配置 ID。
# level：设施当前等级。
# recipe_id：需要查询的配方 ID。
func get_processing_recipe(facility_id: int, level: int, recipe_id: int) -> GlobalConfig.RecipeInfo:
	var processing := get_processing_info(facility_id, level)
	if processing == null:
		return null

	for recipe: GlobalConfig.RecipeInfo in processing.infos:
		if recipe.recipe_id == recipe_id:
			return recipe
	return null


# 根据设施 ID 查询设施目录信息。
# facility_id：设施配置 ID。
func get_facility(facility_id: int) -> GlobalConfig.BuildingCatalog:
	return _tables.TbCatalog.get_item(facility_id)
