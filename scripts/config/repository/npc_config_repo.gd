extends RefCounted
class_name NpcConfigRepo

# NPC 统一配置仓库：封装 catalog/dialog/unlock/schedule 查询、稳定索引和静态合同校验。

var _catalog_table: GlobalConfig.NpcTbNpcInfo
var _dialog_table: GlobalConfig.NpcTbDialog
var _unlock_table: GlobalConfig.NpcTbNpcUnlock
var _schedule_table: GlobalConfig.NpcTbSchedule
var _schedule_plan_table: GlobalConfig.NpcTbSchedulePlan
var _setting_table: GlobalConfig.NpcTbNpcSetting
var _unlock_ids_by_dependency: Dictionary[Vector2i, Array] = {}
var _unlock_ids_by_region: Dictionary[StringName, Array] = {}
var _schedule_ids_by_dependency: Dictionary[Vector2i, Array] = {}
var _parsed_entries_by_plan: Dictionary[StringName, Array] = {}


func _init(
	catalog_table: GlobalConfig.NpcTbNpcInfo,
	dialog_table: GlobalConfig.NpcTbDialog,
	unlock_table: GlobalConfig.NpcTbNpcUnlock,
	schedule_table: GlobalConfig.NpcTbSchedule,
	schedule_plan_table: GlobalConfig.NpcTbSchedulePlan,
	setting_table: GlobalConfig.NpcTbNpcSetting
) -> void:
	assert(catalog_table != null, "NpcConfigRepo：catalog 表不能为空。")
	assert(dialog_table != null, "NpcConfigRepo：dialog 表不能为空。")
	assert(unlock_table != null, "NpcConfigRepo：unlock 表不能为空。")
	assert(schedule_table != null, "NpcConfigRepo：schedule 表不能为空。")
	assert(schedule_plan_table != null, "NpcConfigRepo：schedule_plan 表不能为空。")
	assert(setting_table != null, "NpcConfigRepo：npc_setting 表不能为空。")
	_catalog_table = catalog_table
	_dialog_table = dialog_table
	_unlock_table = unlock_table
	_schedule_table = schedule_table
	_schedule_plan_table = schedule_plan_table
	_setting_table = setting_table
	_build_unlock_indexes()


# 返回指定 NPC 的目录记录；不存在时返回 null。
func get_catalog(npc_id: int) -> GlobalConfig.NpcNpcInfo:
	return _catalog_table.get_item(npc_id)


# 返回指定 NPC 的对话记录；不存在时返回 null。
func get_dialog(npc_id: int) -> GlobalConfig.NpcDialog:
	return _dialog_table.get_item(npc_id)


func get_unlock(npc_id: int) -> GlobalConfig.NpcNpcUnlock:
	return _unlock_table.get_item(npc_id)


func get_schedule(npc_id: int) -> GlobalConfig.NpcSchedule:
	return _schedule_table.get_item(npc_id)


func get_schedule_plan(plan_id: StringName) -> GlobalConfig.NpcSchedulePlan:
	return _schedule_plan_table.get_item(String(plan_id))


func get_scheduled_npc_ids() -> Array[int]:
	var result: Array[int] = []
	for info: GlobalConfig.NpcSchedule in _schedule_table.get_data_list():
		result.append(info.id)
	result.sort()
	return result


func get_schedule_ids_by_dependency(condition_type: int, target_id: int) -> Array[int]:
	var result: Array[int] = []
	var key := Vector2i(condition_type, target_id)
	if _schedule_ids_by_dependency.has(key):
		result.assign(_schedule_ids_by_dependency[key])
	result.sort()
	return result


func get_schedule_entries(plan_id: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in _parsed_entries_by_plan.get(plan_id, []):
		result.append(entry.duplicate())
	return result


func get_current_entry_index(plan_id: StringName, minute_of_day: float) -> int:
	if is_nan(minute_of_day) or is_inf(minute_of_day) or minute_of_day < 0.0 or minute_of_day >= 1440.0:
		return -1
	var elapsed := minute_of_day - 360.0 if minute_of_day >= 360.0 else minute_of_day + 1080.0
	var entries := get_schedule_entries(plan_id)
	var selected := -1
	for index: int in entries.size():
		if float(entries[index]["elapsed_minutes"]) > elapsed:
			break
		selected = index
	return selected


func get_move_speed() -> float:
	var setting := _setting_table.get_item("default")
	return float(setting.move_speed) if setting != null else 0.0


func get_unlock_ids() -> Array[int]:
	var result: Array[int] = []
	for info: GlobalConfig.NpcNpcUnlock in _unlock_table.get_data_list():
		result.append(info.id)
	result.sort()
	return result


func get_unlock_ids_by_dependency(condition_type: int, target_id: int) -> Array[int]:
	var result: Array[int] = []
	var key := Vector2i(condition_type, target_id)
	if _unlock_ids_by_dependency.has(key):
		result.assign(_unlock_ids_by_dependency[key])
	result.sort()
	return result


func get_unlock_ids_by_region(region_id: StringName) -> Array[int]:
	var result: Array[int] = []
	if _unlock_ids_by_region.has(region_id):
		result.assign(_unlock_ids_by_region[region_id])
	result.sort()
	return result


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

	var unlock_ids: Dictionary[int, bool] = {}
	for info: GlobalConfig.NpcNpcUnlock in _unlock_table.get_data_list():
		if unlock_ids.has(info.id) or not catalog_ids.has(info.id):
			return SystemResult.failure("NPC unlock ID 重复或未出现在 catalog：%d。" % info.id)
		if info.region_id.strip_edges().is_empty() or info.spawn_id.strip_edges().is_empty():
			return SystemResult.failure("NPC unlock %d 缺少区域或首次 Spawn。" % info.id)
		if info.feedback.strip_edges().is_empty() or info.conds.is_empty():
			return SystemResult.failure("NPC unlock %d 缺少反馈或正式条件。" % info.id)
		var condition_validation := _validate_condition_list(info.id, info.conds, ids_repo, facility_repo, "unlock")
		if not condition_validation.succeeded:
			return condition_validation
		unlock_ids[info.id] = true

	var schedule_validation := _validate_schedules(catalog_ids, unlock_ids, ids_repo, facility_repo)
	if not schedule_validation.succeeded:
		return schedule_validation
	var move_speed := get_move_speed()
	if is_nan(move_speed) or is_inf(move_speed) or move_speed <= 0.0:
		return SystemResult.failure("npc_setting/default.move_speed 必须是有限正数。")
	return SystemResult.success("NPC catalog/dialog/unlock/schedule 配置有效。")


func _validate_schedules(
	catalog_ids: Dictionary[int, bool],
	unlock_ids: Dictionary[int, bool],
	ids_repo: IdsConfigRepo,
	facility_repo: FacilityConfigRepo
) -> SystemResult:
	var plan_ids: Dictionary[StringName, bool] = {}
	_parsed_entries_by_plan.clear()
	for plan: GlobalConfig.NpcSchedulePlan in _schedule_plan_table.get_data_list():
		var plan_id := StringName(plan.id)
		if plan_id.is_empty() or plan_ids.has(plan_id):
			return SystemResult.failure("NPC schedule_plan ID 为空或重复：%s。" % plan.id)
		var condition_result := _validate_condition_list(0, plan.conds, ids_repo, facility_repo, "schedule_plan")
		if not condition_result.succeeded:
			return condition_result
		var entry_result := _parse_schedule_entries(plan)
		if not entry_result.succeeded:
			return entry_result
		_parsed_entries_by_plan[plan_id] = entry_result.changes["entries"]
		plan_ids[plan_id] = true

	var schedule_ids: Dictionary[int, bool] = {}
	for schedule: GlobalConfig.NpcSchedule in _schedule_table.get_data_list():
		if schedule.id <= 0 or schedule_ids.has(schedule.id):
			return SystemResult.failure("NPC schedule ID 无效或重复：%d。" % schedule.id)
		if not catalog_ids.has(schedule.id) or not unlock_ids.has(schedule.id):
			return SystemResult.failure("NPC schedule %d 没有动态 catalog/unlock 合同。" % schedule.id)
		if schedule.plans.is_empty():
			return SystemResult.failure("NPC schedule %d 没有计划。" % schedule.id)
		var referenced_plans: Dictionary[StringName, bool] = {}
		for index: int in schedule.plans.size():
			var plan_id := StringName(schedule.plans[index])
			if plan_id.is_empty() or referenced_plans.has(plan_id) or not plan_ids.has(plan_id):
				return SystemResult.failure("NPC schedule %d 引用了空、重复或未知计划。" % schedule.id)
			var plan := get_schedule_plan(plan_id)
			if index == 0 and not plan.conds.is_empty():
				return SystemResult.failure("NPC schedule %d 的第一项计划必须无条件。" % schedule.id)
			if index > 0 and plan.conds.is_empty():
				return SystemResult.failure("NPC schedule %d 的后续计划必须带条件。" % schedule.id)
			referenced_plans[plan_id] = true
		schedule_ids[schedule.id] = true
	_build_schedule_dependency_index()
	return SystemResult.success("NPC schedule 配置有效。")


func _parse_schedule_entries(plan: GlobalConfig.NpcSchedulePlan) -> SystemResult:
	if plan.entries.is_empty():
		return SystemResult.failure("NPC schedule_plan %s 没有条目。" % plan.id)
	var parsed: Array[Dictionary] = []
	var previous_minutes := -1
	for entry: GlobalConfig.ScheduleEntries in plan.entries:
		var time_result := _parse_schedule_time(entry.time)
		if not time_result.succeeded:
			return SystemResult.failure("NPC schedule_plan %s 包含非法时间：%s。" % [plan.id, entry.time])
		var elapsed_minutes := int(time_result.changes["elapsed_minutes"])
		if elapsed_minutes <= previous_minutes:
			return SystemResult.failure("NPC schedule_plan %s 的条目时间必须严格升序。" % plan.id)
		if entry.region_id.strip_edges().is_empty() or entry.spawn_id.strip_edges().is_empty():
			return SystemResult.failure("NPC schedule_plan %s 包含空区域或 Spawn。" % plan.id)
		parsed.append({
			"elapsed_minutes": elapsed_minutes,
			"region_id": StringName(entry.region_id),
			"spawn_id": StringName(entry.spawn_id),
		})
		previous_minutes = elapsed_minutes
	if int(parsed[0]["elapsed_minutes"]) != 0:
		return SystemResult.failure("NPC schedule_plan %s 的第一条必须是 06:00。" % plan.id)
	return SystemResult.success("NPC schedule_plan 条目有效。", {"entries": parsed})


func _parse_schedule_time(value: String) -> SystemResult:
	var expression := RegEx.new()
	if expression.compile("^(0?[6-9]|1[0-9]|2[0-3]|0[01]):[0-5][0-9]$") != OK:
		return SystemResult.failure("日程时间解析器初始化失败。")
	if expression.search(value) == null:
		return SystemResult.failure("日程时间格式无效。")
	var pieces := value.split(":", false, 1)
	var minute_of_day := int(pieces[0]) * 60 + int(pieces[1])
	var elapsed_minutes := minute_of_day - 360 if minute_of_day >= 360 else minute_of_day + 1080
	return SystemResult.success("日程时间已解析。", {"elapsed_minutes": elapsed_minutes})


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
	return _validate_condition_list(npc_id, chain.conds, ids_repo, facility_repo, "chain %d" % chain.id)


func _validate_condition_list(
	npc_id: int,
	conditions: Array,
	ids_repo: IdsConfigRepo,
	facility_repo: FacilityConfigRepo,
	label: String
) -> SystemResult:
	for condition: GlobalConfig.Condition in conditions:
		if condition.type != GlobalConfig.CondType.BUILDING_LEVEL:
			return SystemResult.failure("NPC %d 的 %s 使用了未支持的条件类型。" % [npc_id, label])
		if condition.opt not in [
			GlobalConfig.CondOpt.GTE,
			GlobalConfig.CondOpt.GT,
			GlobalConfig.CondOpt.EQ,
			GlobalConfig.CondOpt.LTE,
			GlobalConfig.CondOpt.LT,
		]:
			return SystemResult.failure("NPC %d 的 %s 使用了未支持的判断方式。" % [npc_id, label])
		if condition.target_id <= 0 or condition.target_value <= 0:
			return SystemResult.failure("NPC %d 的 %s 条件目标无效。" % [npc_id, label])
		if ids_repo.get_object_kind(condition.target_id) != GlobalConfig.ObjectKind.FACILITY:
			return SystemResult.failure("NPC %d 的 %s 条件目标不是设施。" % [npc_id, label])
		if facility_repo.get_facility(condition.target_id) == null:
			return SystemResult.failure("NPC %d 的 %s 引用了未知设施。" % [npc_id, label])
	return SystemResult.success("NPC 条件有效。")


func _build_unlock_indexes() -> void:
	_unlock_ids_by_dependency.clear()
	_unlock_ids_by_region.clear()
	for info: GlobalConfig.NpcNpcUnlock in _unlock_table.get_data_list():
		_add_unlock_index(_unlock_ids_by_region, StringName(info.region_id), info.id)
		for condition: GlobalConfig.Condition in info.conds:
			_add_unlock_index(_unlock_ids_by_dependency, Vector2i(condition.type, condition.target_id), info.id)


func _build_schedule_dependency_index() -> void:
	_schedule_ids_by_dependency.clear()
	for schedule: GlobalConfig.NpcSchedule in _schedule_table.get_data_list():
		for raw_plan_id: String in schedule.plans:
			var plan := get_schedule_plan(StringName(raw_plan_id))
			for condition: GlobalConfig.Condition in plan.conds:
				_add_unlock_index(
					_schedule_ids_by_dependency,
					Vector2i(condition.type, condition.target_id),
					schedule.id
				)


func _add_unlock_index(index: Dictionary, key: Variant, npc_id: int) -> void:
	if not index.has(key):
		index[key] = []
	if not (index[key] as Array).has(npc_id):
		(index[key] as Array).append(npc_id)
