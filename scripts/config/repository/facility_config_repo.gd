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
func get_storage_slot(
	facility_id: int, level: int, storage_key: StringName, slot_id: int
) -> GlobalConfig.StorageSlotInfo:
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


# 返回设施指定等级配置的完整能力集合副本。
# facility_id：设施配置 ID；level：设施当前等级。
func get_components(facility_id: int, level: int) -> Array[int]:
	var row: GlobalConfig.BuildingComp = _tables.TbComp.get_item(facility_id)
	if row == null:
		return []
	var level_info := row.infos.get(level) as GlobalConfig.CompnentLevelInfo
	if level_info == null:
		return []
	var result: Array[int] = []
	result.assign(level_info.comps)
	return result


# 判断设施当前等级是否具备指定配置能力。
func has_component(facility_id: int, level: int, component: int) -> bool:
	return get_components(facility_id, level).has(component)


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


# 返回当前设施等级全部可用配方触媒物品 ID 的去重升序并集。
# facility_id：设施配置 ID；level：设施当前等级。
func get_required_catalyst_ids(facility_id: int, level: int) -> Array[int]:
	var processing := get_processing_info(facility_id, level)
	if processing == null:
		return []

	var required: Dictionary[int, bool] = {}
	for recipe_info: GlobalConfig.RecipeInfo in processing.infos:
		var recipe: GlobalConfig.CommonRecipe = _tables.TbRecipe.get_item(recipe_info.recipe_id)
		if recipe == null:
			continue
		for catalyst: GlobalConfig.ItemPair in recipe.catalysts:
			required[catalyst.id] = true

	var result: Array[int] = []
	result.assign(required.keys())
	result.sort()
	return result


# 验证设施加工引用、倍率和真实触媒存储覆盖。
# item_repo：用于解析触媒物品类型的物品仓库。
func validate_processing_catalog(item_repo: ItemConfigRepo) -> SystemResult:
	for row: GlobalConfig.BuildingProcessing in _tables.TbProcessing.get_data_list():
		for level: int in row.recipe_infos:
			var processing := row.recipe_infos[level] as GlobalConfig.ProcessingInfo
			if processing == null or processing.infos.is_empty():
				return SystemResult.failure("设施 %d Lv%d 的加工配方为空。" % [row.id, level])
			for recipe_info: GlobalConfig.RecipeInfo in processing.infos:
				if recipe_info.batch_size <= 0 or recipe_info.speed_multi <= 0.0:
					return SystemResult.failure("设施 %d Lv%d 的加工倍率无效。" % [row.id, level])
				if _tables.TbRecipe.get_item(recipe_info.recipe_id) == null:
					return SystemResult.failure("设施 %d Lv%d 引用了未知配方。" % [row.id, level])

			var required_ids := get_required_catalyst_ids(row.id, level)
			if required_ids.is_empty():
				continue
			var catalyst_slots := get_storage_slots(row.id, level, &"catalyst")
			if catalyst_slots.is_empty():
				return SystemResult.failure("设施 %d Lv%d 缺少触媒存储配置。" % [row.id, level])
			for item_id: int in required_ids:
				if not _storage_slots_allow_item(catalyst_slots, item_repo, item_id):
					return SystemResult.failure("设施 %d Lv%d 的触媒槽不允许物品 %d。" % [row.id, level, item_id])
	return SystemResult.success("设施加工配置合同有效。")


# 判断一组存储槽位是否至少有一个允许指定物品。
# slots：当前 catalyst storage 的槽位；item_repo：物品仓库；item_id：触媒物品 ID。
func _storage_slots_allow_item(
	slots: Array[GlobalConfig.StorageSlotInfo],
	item_repo: ItemConfigRepo,
	item_id: int
) -> bool:
	var item := item_repo.get_item(item_id)
	if item == null:
		return false
	for slot: GlobalConfig.StorageSlotInfo in slots:
		if slot.item_ids.has(item_id) or slot.item_types.has(item.type):
			return true
	return false


# 根据设施 ID 查询设施目录信息。
# facility_id：设施配置 ID。
func get_facility(facility_id: int) -> GlobalConfig.BuildingCatalog:
	return _tables.TbCatalog.get_item(facility_id)
