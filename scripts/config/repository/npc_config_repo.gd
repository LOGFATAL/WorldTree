extends RefCounted
class_name NpcConfigRepo

# NPC A 阶段配置仓库：封装 catalog/dialog 查询并执行静态合同校验。

var _catalog_table: GlobalConfig.NpcTbNpcInfo
var _dialog_table: GlobalConfig.NpcTbDialog


func _init(
	catalog_table: GlobalConfig.NpcTbNpcInfo,
	dialog_table: GlobalConfig.NpcTbDialog
) -> void:
	assert(catalog_table != null, "NpcConfigRepo：catalog 表不能为空。")
	assert(dialog_table != null, "NpcConfigRepo：dialog 表不能为空。")
	_catalog_table = catalog_table
	_dialog_table = dialog_table


# 返回指定 NPC 的目录记录；不存在时返回 null。
func get_catalog(npc_id: int) -> GlobalConfig.NpcNpcInfo:
	return _catalog_table.get_item(npc_id)


# 返回指定 NPC 的对话记录；不存在时返回 null。
func get_dialog(npc_id: int) -> GlobalConfig.NpcDialog:
	return _dialog_table.get_item(npc_id)


# 返回 catalog 中的唯一玩家可见名称；不存在时返回空字符串。
func get_display_name(npc_id: int) -> String:
	var info := get_catalog(npc_id)
	return info.name if info != null else ""


# 按配置原序返回指定 NPC 的全部对话链副本。
func get_chains(npc_id: int) -> Array[GlobalConfig.ChainInfo]:
	var result: Array[GlobalConfig.ChainInfo] = []
	var info := get_dialog(npc_id)
	if info != null:
		result.assign(info.chains)
	return result


# 按局部稳定 ID 查询指定 NPC 的对话链。
func get_chain(npc_id: int, chain_id: int) -> GlobalConfig.ChainInfo:
	for chain: GlobalConfig.ChainInfo in get_chains(npc_id):
		if chain.id == chain_id:
			return chain
	return null


# 返回 dialog_id 在指定链中的配置数组位置；不存在时返回 -1。
func get_dialog_index(npc_id: int, chain_id: int, dialog_id: int) -> int:
	var chain := get_chain(npc_id, chain_id)
	if chain == null:
		return -1
	for index: int in chain.dialogs.size():
		if chain.dialogs[index].id == dialog_id:
			return index
	return -1


# 返回指定链中的对话记录；不存在时返回 null。
func get_dialog_info(npc_id: int, chain_id: int, dialog_id: int) -> GlobalConfig.DialogInfo:
	var chain := get_chain(npc_id, chain_id)
	if chain == null:
		return null
	var index := get_dialog_index(npc_id, chain_id, dialog_id)
	return chain.dialogs[index] if index >= 0 else null


# 验证 NPC catalog、dialog、局部 ID、Condition 和跨领域外键。
func validate_catalog(ids_repo: IdsConfigRepo, facility_repo: FacilityConfigRepo) -> SystemResult:
	if ids_repo == null or facility_repo == null:
		return SystemResult.failure("NPC 配置校验缺少 ID 或设施仓库。")

	var catalog_ids: Dictionary[int, bool] = {}
	var catalog_keys: Dictionary[String, bool] = {}
	for info: GlobalConfig.NpcNpcInfo in _catalog_table.get_data_list():
		if info.id <= 0 or catalog_ids.has(info.id):
			return SystemResult.failure("NPC catalog ID 无效或重复：%d。" % info.id)
		if info.key.strip_edges().is_empty() or catalog_keys.has(info.key):
			return SystemResult.failure("NPC catalog key 为空或重复：%s。" % info.key)
		if info.name.strip_edges().is_empty():
			return SystemResult.failure("NPC catalog %d 缺少显示名称。" % info.id)
		if ids_repo.get_object_kind(info.id) != GlobalConfig.ObjectKind.NPC:
			return SystemResult.failure("NPC catalog ID %d 没有映射到 NPC。" % info.id)
		catalog_ids[info.id] = true
		catalog_keys[info.key] = true

	var dialog_npc_ids: Dictionary[int, bool] = {}
	for info: GlobalConfig.NpcDialog in _dialog_table.get_data_list():
		if dialog_npc_ids.has(info.id):
			return SystemResult.failure("NPC dialog 顶层 ID 重复：%d。" % info.id)
		if not catalog_ids.has(info.id):
			return SystemResult.failure("NPC dialog %d 引用了未知 catalog。" % info.id)
		var dialog_validation := _validate_dialog(info, ids_repo, facility_repo)
		if not dialog_validation.succeeded:
			return dialog_validation
		dialog_npc_ids[info.id] = true

	return SystemResult.success("NPC catalog/dialog 配置有效。")


func _validate_dialog(
	info: GlobalConfig.NpcDialog,
	ids_repo: IdsConfigRepo,
	facility_repo: FacilityConfigRepo
) -> SystemResult:
	if info.chains.is_empty():
		return SystemResult.failure("NPC dialog %d 至少需要一条链。" % info.id)
	var default_chain := info.chains[0]
	if default_chain.id != 0 or not default_chain.conds.is_empty() or not default_chain.repeat:
		return SystemResult.failure("NPC dialog %d 的首项不是合法默认链。" % info.id)

	var chain_ids: Dictionary[int, bool] = {}
	for index: int in info.chains.size():
		var chain := info.chains[index]
		if chain.id < 0 or chain_ids.has(chain.id) or (index > 0 and chain.id == 0):
			return SystemResult.failure("NPC dialog %d 的 chain ID 无效或重复：%d。" % [info.id, chain.id])
		if chain.dialogs.is_empty():
			return SystemResult.failure("NPC %d 的 chain %d 没有对白。" % [info.id, chain.id])
		var condition_validation := _validate_conditions(info.id, chain, ids_repo, facility_repo)
		if not condition_validation.succeeded:
			return condition_validation
		var dialog_ids: Dictionary[int, bool] = {}
		for dialog: GlobalConfig.DialogInfo in chain.dialogs:
			if dialog.id <= 0 or dialog_ids.has(dialog.id):
				return SystemResult.failure(
					"NPC %d 的 chain %d 对白 ID 无效或重复：%d。" % [info.id, chain.id, dialog.id]
				)
			if dialog.text.strip_edges().is_empty():
				return SystemResult.failure("NPC %d 的 chain %d 包含空对白。" % [info.id, chain.id])
			dialog_ids[dialog.id] = true
		chain_ids[chain.id] = true
	return SystemResult.success("NPC dialog 有效。")


func _validate_conditions(
	npc_id: int,
	chain: GlobalConfig.ChainInfo,
	ids_repo: IdsConfigRepo,
	facility_repo: FacilityConfigRepo
) -> SystemResult:
	for condition: GlobalConfig.Condition in chain.conds:
		if condition.type != GlobalConfig.CondType.BUILDING_LEVEL:
			return SystemResult.failure("NPC %d 的 chain %d 使用了未支持的条件类型。" % [npc_id, chain.id])
		if condition.opt not in [
			GlobalConfig.CondOpt.GTE,
			GlobalConfig.CondOpt.GT,
			GlobalConfig.CondOpt.EQ,
			GlobalConfig.CondOpt.LTE,
			GlobalConfig.CondOpt.LT,
		]:
			return SystemResult.failure("NPC %d 的 chain %d 使用了未支持的判断方式。" % [npc_id, chain.id])
		if condition.target_id <= 0 or condition.target_value <= 0:
			return SystemResult.failure("NPC %d 的 chain %d 条件目标无效。" % [npc_id, chain.id])
		if ids_repo.get_object_kind(condition.target_id) != GlobalConfig.ObjectKind.FACILITY:
			return SystemResult.failure("NPC %d 的 chain %d 条件目标不是设施。" % [npc_id, chain.id])
		if facility_repo.get_facility(condition.target_id) == null:
			return SystemResult.failure("NPC %d 的 chain %d 引用了未知设施。" % [npc_id, chain.id])
	return SystemResult.success("NPC dialog 条件有效。")
