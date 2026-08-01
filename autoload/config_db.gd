extends Node

# ConfigDb：Luban 生成配置入口，负责加载 scripts/config/config.gd 与 data/json/*.json。

# 配置数据库加载状态。
enum LoadState {
	UNINITIALIZED,
	LOADING,
	READY,
	FAILED,
}

# Luban JSON 数据目录。
const JSON_DIR: String = "res://data/json/"
const NPC_SCENE_CATALOG_PATH: String = "res://data/definitions/npcs/npc_scene_catalog.tres"

# 是否在 Autoload 就绪时自动加载配置。
@export var load_on_ready: bool = true

# Luban 生成的完整配置表，仅供 ConfigDb 内部和查询仓库使用。
var _tables: GlobalConfig.ConfigTables = null

# 当前配置数据库加载状态。
var _load_state: LoadState = LoadState.UNINITIALIZED

# 本轮加载过程中发现的错误；任意必要 JSON 失败都会阻止进入 READY。
var _load_errors: Array[String] = []

#----------------------------------------------------------------------------#
# 可交互对象 ID 与 ObjectKind 的唯一配置查询仓库。
var ids: IdsConfigRepo = null

# 物品领域的配置查询仓库。
var item: ItemConfigRepo = null

# 配方领域的配置查询仓库。
var recipe: RecipeConfigRepo = null

# 设施领域的配置查询仓库。
var facility: FacilityConfigRepo = null

# 公共交互领域的配置查询仓库。
var interaction: InteractionConfigRepo = null

# 资源点领域的配置查询仓库。
var resource_point: ResourcePointConfigRepo = null

# 世界领域的配置查询仓库。
var world: WorldConfigRepo = null

# 嫩枝类型的配置查询仓库。
var twigling: TwiglingConfigRepo = null

# 嫩枝巢庭等级与培育成本的配置查询仓库。
var twig_nest: TwigNestConfigRepo = null

# NPC catalog、dialog、unlock 与 schedule 的统一只读查询仓库。
var npc: NpcConfigRepo = null

# 动态 NPC 稳定身份到正式 PackedScene 的唯一目录。
var npc_scene_catalog: Resource = null
#----------------------------------------------------------------------------#


# Autoload 就绪时按配置自动加载 Luban 数据。
# 形参：无。
func _ready() -> void:
	if load_on_ready and not reload_config():
		GameLog.error(GameLog.CONFIG, "配置加载失败，游戏配置不可用。")


# 重新加载 Luban 配置并刷新所有查询仓库。
# 形参：无。
func reload_config() -> bool:
	_load_state = LoadState.LOADING
	_load_errors.clear()
	_clear_repositories()

	_tables = GlobalConfig.ConfigTables.new(Callable(self, "_load_json_table"))
	if _tables == null or not _load_errors.is_empty():
		return _fail_load()

	ids = IdsConfigRepo.new(_tables.TbIds)
	var ids_validation := ids.validate_catalog()
	if not ids_validation.succeeded:
		return _fail_load(ids_validation.message)

	item = ItemConfigRepo.new(_tables.TbItem)
	recipe = RecipeConfigRepo.new(_tables.TbRecipe)
	var recipe_validation := recipe.validate_catalog(item)
	if not recipe_validation.succeeded:
		return _fail_load(recipe_validation.message)
	facility = FacilityConfigRepo.new(_tables)
	var processing_validation := facility.validate_processing_catalog(item)
	if not processing_validation.succeeded:
		return _fail_load(processing_validation.message)
	npc = NpcConfigRepo.new(
		_tables.TbNpcInfo,
		_tables.TbDialog,
		_tables.TbNpcUnlock,
		_tables.TbSchedule,
		_tables.TbSchedulePlan,
		_tables.TbNpcSetting
	)
	var npc_validation := npc.validate_catalog(ids, facility)
	if not npc_validation.succeeded:
		return _fail_load(npc_validation.message)
	npc_scene_catalog = load(NPC_SCENE_CATALOG_PATH) as Resource
	if npc_scene_catalog == null or not npc_scene_catalog.has_method("validate_catalog"):
		return _fail_load("NPC 场景目录无法加载。")
	var npc_scene_validation := npc_scene_catalog.call("validate_catalog", npc) as SystemResult
	if not npc_scene_validation.succeeded:
		return _fail_load(npc_scene_validation.message)
	interaction = InteractionConfigRepo.new(_tables.TbInteraction)
	resource_point = ResourcePointConfigRepo.new(_tables)
	world = WorldConfigRepo.new(_tables)
	var clock_validation := world.validate_clock()
	if not clock_validation.succeeded:
		return _fail_load(clock_validation.message)
	var weather_validation := world.validate_weather_catalog()
	if not weather_validation.succeeded:
		return _fail_load(weather_validation.message)
	var resource_validation := resource_point.validate_catalog(world)
	if not resource_validation.succeeded:
		return _fail_load(resource_validation.message)
	twigling = TwiglingConfigRepo.new(_tables.TbType)
	var twigling_validation := twigling.validate_catalog()
	if not twigling_validation.succeeded:
		return _fail_load(twigling_validation.message)

	twig_nest = TwigNestConfigRepo.new(_tables.TbNest, _tables.TbBreeding)
	var nest_validation := twig_nest.validate_catalog(twigling, item)
	if not nest_validation.succeeded:
		return _fail_load(nest_validation.message)

	var object_id_validation := _validate_object_id_contracts()
	if not object_id_validation.succeeded:
		return _fail_load(object_id_validation.message)

	_load_state = LoadState.READY
	return true


# 判断配置数据库是否已经完成加载。
# 形参：无。
func is_loaded() -> bool:
	return _load_state == LoadState.READY


# 清空全部运行时查询仓库，避免失败加载留下部分可用状态。
# 形参：无。
func _clear_repositories() -> void:
	ids = null
	item = null
	recipe = null
	facility = null
	interaction = null
	resource_point = null
	world = null
	twigling = null
	twig_nest = null
	npc = null
	npc_scene_catalog = null


# 终止当前加载并清空全部半初始化状态。
# message：新增的配置验证错误；JSON 加载阶段可留空以复用已有错误。
func _fail_load(message: String = "") -> bool:
	if not message.is_empty():
		_load_errors.append(message)
		GameLog.error(GameLog.CONFIG, message)
	_tables = null
	_clear_repositories()
	_load_state = LoadState.FAILED
	return false


# 验证各业务表中的对象 ID 都能解析为正确领域并引用现有目录项。
# 形参：无。
func _validate_object_id_contracts() -> SystemResult:
	var facility_ids: Dictionary[int, bool] = {}
	for info: GlobalConfig.BuildingCatalog in _tables.TbCatalog.get_data_list():
		if facility_ids.has(info.id):
			return SystemResult.failure("设施目录 ID 重复：%d。" % info.id)
		facility_ids[info.id] = true
	var result := _validate_domain_rows(
		_tables.TbCatalog.get_data_list(),
		GlobalConfig.ObjectKind.FACILITY,
		"设施目录"
	)
	if not result.succeeded:
		return result

	var facility_tables: Array = [
		[_tables.TbComp.get_data_list(), "设施能力"],
		[_tables.TbUpgrade.get_data_list(), "设施升级"],
		[_tables.TbStorage.get_data_list(), "设施存储"],
		[_tables.TbProcessing.get_data_list(), "设施加工"],
	]
	for table_info: Array in facility_tables:
		result = _validate_domain_rows(
			table_info[0],
			GlobalConfig.ObjectKind.FACILITY,
			String(table_info[1]),
			facility_ids
		)
		if not result.succeeded:
			return result

	var resource_ids: Dictionary[int, bool] = {}
	for info: GlobalConfig.ResourcePoint in _tables.TbPoint.get_data_list():
		if resource_ids.has(info.id):
			return SystemResult.failure("资源点目录 ID 重复：%d。" % info.id)
		resource_ids[info.id] = true
	result = _validate_domain_rows(
		_tables.TbPoint.get_data_list(),
		GlobalConfig.ObjectKind.RESOURCE_POINT,
		"资源点目录"
	)
	if not result.succeeded:
		return result
	for placement: GlobalConfig.ResourcePlacement in _tables.TbPlacement.get_data_list():
		if not resource_ids.has(placement.resource_id):
			return SystemResult.failure("资源投放 %d 引用了未知资源点。" % placement.id)
		if ids.get_object_kind(placement.resource_id) != GlobalConfig.ObjectKind.RESOURCE_POINT:
			return SystemResult.failure("资源投放 %d 引用了非 RESOURCE_POINT 对象。" % placement.id)

	var twigling_ids: Dictionary[int, bool] = {}
	for info: GlobalConfig.TwiglingType in _tables.TbType.get_data_list():
		if twigling_ids.has(info.id):
			return SystemResult.failure("小人类型 ID 重复：%d。" % info.id)
		twigling_ids[info.id] = true
	result = _validate_domain_rows(
		_tables.TbType.get_data_list(),
		GlobalConfig.ObjectKind.TWIGLING,
		"小人类型"
	)
	if not result.succeeded:
		return result
	for nest_info: GlobalConfig.TwiglingNest in _tables.TbNest.get_data_list():
		for type_id: int in nest_info.twigling_ids:
			if not twigling_ids.has(type_id):
				return SystemResult.failure("巢庭 Lv%d 引用了未知小人类型 %d。" % [nest_info.level, type_id])
	for breeding: GlobalConfig.TwiglingBreeding in _tables.TbBreeding.get_data_list():
		if not twigling_ids.has(breeding.id):
			return SystemResult.failure("小人培育配置引用了未知类型 %d。" % breeding.id)

	result = _validate_interaction_ids(facility_ids, resource_ids, twigling_ids)
	if not result.succeeded:
		return result
	return _validate_world_unlock_ids(facility_ids)


# 验证一组带 id 字段的业务行属于指定 ObjectKind，并可选检查目录存在性。
# rows：Luban 业务行集合。
# expected_kind：期望的 ObjectKind 枚举值。
# label：错误信息中的业务表名称。
# known_ids：可选的业务目录 ID 索引。
func _validate_domain_rows(
	rows: Array,
	expected_kind: int,
	label: String,
	known_ids: Dictionary = {}
) -> SystemResult:
	for row: Variant in rows:
		var object_id: int = row.id
		if ids.get_object_kind(object_id) != expected_kind:
			return SystemResult.failure("%s ID %d 的 ObjectKind 不正确。" % [label, object_id])
		if not known_ids.is_empty() and not known_ids.has(object_id):
			return SystemResult.failure("%s ID %d 未出现在对应目录中。" % [label, object_id])
	return SystemResult.success()


# 验证全部 Interaction 对象 ID、领域目录和动作语义。
# facility_ids：有效设施目录 ID 索引。
# resource_ids：有效资源点目录 ID 索引。
# twigling_ids：有效小人类型 ID 索引。
func _validate_interaction_ids(
	facility_ids: Dictionary[int, bool],
	resource_ids: Dictionary[int, bool],
	twigling_ids: Dictionary[int, bool]
) -> SystemResult:
	for info: GlobalConfig.WorldInteraction in _tables.TbInteraction.get_data_list():
		var kind := ids.get_object_kind(info.id)
		if kind == 0:
			return SystemResult.failure("交互对象 ID %d 没有 ObjectKind 映射。" % info.id)
		if kind == GlobalConfig.ObjectKind.FACILITY and not facility_ids.has(info.id):
			return SystemResult.failure("交互对象 ID %d 不在设施目录中。" % info.id)
		if kind == GlobalConfig.ObjectKind.RESOURCE_POINT and not resource_ids.has(info.id):
			return SystemResult.failure("交互对象 ID %d 不在资源点目录中。" % info.id)
		if kind == GlobalConfig.ObjectKind.TWIGLING and not twigling_ids.has(info.id):
			return SystemResult.failure("交互对象 ID %d 不在小人类型目录中。" % info.id)

		for slot_info: GlobalConfig.InteractSlot in info.bindings.values():
			for action_info: GlobalConfig.InteractInfo in slot_info.slots.values():
				if action_info.action == GlobalConfig.InteractAct.TALK and kind != GlobalConfig.ObjectKind.NPC:
					return SystemResult.failure("TALK 交互对象 %d 不是 NPC。" % info.id)
				if action_info.action == GlobalConfig.InteractAct.COLLECT and kind != GlobalConfig.ObjectKind.RESOURCE_POINT:
					return SystemResult.failure("COLLECT 交互对象 %d 不是 RESOURCE_POINT。" % info.id)

	var travel_info: GlobalConfig.WorldInteraction = _tables.TbInteraction.get_item(100000)
	if travel_info == null or ids.get_object_kind(100000) != GlobalConfig.ObjectKind.SPECIAL:
		return SystemResult.failure("缺少 SPECIAL 旅行点交互 100000。")
	var main_slot := travel_info.bindings.get("main") as GlobalConfig.InteractSlot
	if main_slot == null:
		return SystemResult.failure("旅行点 100000 缺少 main 交互槽。")
	for cmd: int in [GlobalConfig.InteractCmd.PRIMARY, GlobalConfig.InteractCmd.AUTO]:
		var action_info := main_slot.slots.get(cmd) as GlobalConfig.InteractInfo
		if action_info == null or action_info.action != GlobalConfig.InteractAct.TRAVEL:
			return SystemResult.failure("旅行点 100000 缺少 PRIMARY/AUTO -> TRAVEL。")

	var npc_info: GlobalConfig.WorldInteraction = _tables.TbInteraction.get_item(20000)
	if npc_info == null or ids.get_object_kind(20000) != GlobalConfig.ObjectKind.NPC:
		return SystemResult.failure("缺少 NPC 交互对象 20000。")
	return SystemResult.success()


# 验证 BUILDING_LEVEL 世界解锁只引用当前设施目录。
# facility_ids：有效设施目录 ID 索引。
func _validate_world_unlock_ids(facility_ids: Dictionary[int, bool]) -> SystemResult:
	for info: GlobalConfig.WorldUnlock in _tables.TbUnlock.get_data_list():
		for condition: GlobalConfig.Condition in info.conds:
			if condition.type != GlobalConfig.CondType.BUILDING_LEVEL:
				continue
			if not facility_ids.has(condition.target_id):
				return SystemResult.failure("世界解锁 %s 引用了未知设施。" % info.id)
			if ids.get_object_kind(condition.target_id) != GlobalConfig.ObjectKind.FACILITY:
				return SystemResult.failure("世界解锁 %s 的 BUILDING_LEVEL 目标不是 FACILITY。" % info.id)
	return SystemResult.success("对象 ID 跨表合同有效。")


# 读取并解析一个 Luban JSON 表。
# file_name：Luban 请求加载的不含扩展名的表文件名。
func _load_json_table(file_name: String) -> Variant:
	var path: String = JSON_DIR + file_name + ".json"
	var json_file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if json_file == null:
		_load_errors.append("缺少文件：%s" % path)
		GameLog.error(GameLog.CONFIG, "缺少 Luban JSON 文件。", {"path": path})
		return []

	var json_text: String = json_file.get_as_text()
	json_file.close()

	var data: Variant = JSON.parse_string(json_text)
	if data == null:
		_load_errors.append("JSON 解析失败：%s" % path)
		GameLog.error(GameLog.CONFIG, "Luban JSON 解析失败。", {"path": path})
		return []

	return data
