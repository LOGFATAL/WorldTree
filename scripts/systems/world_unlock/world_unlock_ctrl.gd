# 永久世界解锁控制器：计算解锁规则、保存活动 ID，并同步已注册区域效果。

extends Node
class_name WorldUnlockCtrl

# 一批世界解锁已经在全部已注册区域完成应用时发出。
# unlock_ids：本批首次解锁的全部稳定 ID。
signal unlocks_applied(unlock_ids: Array[StringName])

# 永久持有区域目录和已注册区域的控制器。
@export var region_host_ctrl: RegionHostCtrl = null

# 无状态只读条件求值入口。
@export var game_condition_ctrl: GameConditionCtrl = null

# 当前正式条件已经满足的永久解锁 ID。
var _active_unlock_ids: Dictionary[StringName, bool] = {}

# 已经完成反馈处理、不应再次显示历史摘要的解锁 ID。
var _acknowledged_unlock_ids: Dictionary[StringName, bool] = {}


# 节点就绪时验证区域依赖，并向 NightService 注册唯一世界解锁控制器。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "WorldUnlockCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(game_condition_ctrl), "WorldUnlockCtrl：缺少 GameConditionCtrl。")

	var registered := NightService.register_world_unlock(self)
	assert(registered, "WorldUnlockCtrl：注册到 NightService 失败。")


# 离开场景树时注销当前世界解锁控制器。
# 形参：无。
func _exit_tree() -> void:
	NightService.unregister_world_unlock(self)


# 在设施注册完成后，原子初始化 active IDs 与初始区域效果，不发布历史反馈。
func initialize_region(initial_region: RegionCtrl) -> SystemResult:
	var runtime_error := _get_runtime_error()
	if not runtime_error.is_empty():
		return SystemResult.failure(runtime_error)
	if not is_instance_valid(initial_region) or initial_region != region_host_ctrl.initial_region:
		return SystemResult.failure("世界解锁初始化区域不是正式初始区域。")
	if not is_instance_valid(initial_region.region_unlock_ctrl):
		return SystemResult.failure("世界解锁初始区域缺少 RegionUnlockCtrl。")

	var rebuilt_ids: Array[StringName] = []
	var collect_result := _collect_matching_unlock_ids(
		ConfigDb.world.get_all_ids(),
		false,
		0,
		0,
		0,
		false,
		rebuilt_ids
	)
	if not collect_result.succeeded:
		return collect_result

	var initial_ids := _filter_ids_by_region(rebuilt_ids, initial_region.region_id)
	var configured_ids := ConfigDb.world.get_ids_by_region(initial_region.region_id)
	var binding_validation := initial_region.region_unlock_ctrl.validate_bindings(initial_region, configured_ids)
	if not binding_validation.succeeded:
		return binding_validation
	var effect_preflight := initial_region.region_unlock_ctrl.can_apply_unlocks(initial_ids)
	if not effect_preflight.succeeded:
		return effect_preflight
	var apply_result := initial_region.region_unlock_ctrl.apply_unlocks(initial_ids)
	if not apply_result.succeeded:
		return apply_result

	_active_unlock_ids.clear()
	for unlock_id: StringName in rebuilt_ids:
		_active_unlock_ids[unlock_id] = true
	return SystemResult.success("世界解锁与初始区域效果已经初始化。")


# 使用目标状态的预期值，无副作用地检查本次条件变化及全部已注册区域效果。
# condition_type：发生变化的条件类型。
# target_id：发生变化的正式领域对象 ID。
# prospective_value：提交后将要生效的目标值。
func can_apply_condition_change(
	condition_type: int,
	target_id: int,
	prospective_value: int
) -> SystemResult:
	var runtime_error := _get_runtime_error()
	if not runtime_error.is_empty():
		return SystemResult.failure(runtime_error)

	var request_validation := _validate_change_request(condition_type, target_id, prospective_value)
	if not request_validation.succeeded:
		return request_validation

	var candidate_ids := ConfigDb.world.get_ids_by_dependency(condition_type, target_id)
	var newly_unlocked_ids: Array[StringName] = []
	var collect_result := _collect_matching_unlock_ids(
		candidate_ids,
		true,
		condition_type,
		target_id,
		prospective_value,
		true,
		newly_unlocked_ids
	)
	if not collect_result.succeeded:
		return collect_result

	return _can_apply_unlock_ids_to_registered_regions(newly_unlocked_ids)


# 从已经提交的正式状态重新求值，并应用本次首次满足的解锁规则。
# condition_type：已经发生变化的条件类型。
# target_id：已经发生变化的正式领域对象 ID。
func apply_condition_change(condition_type: int, target_id: int) -> WorldUnlockBatch:
	var runtime_error := _get_runtime_error()
	if not runtime_error.is_empty():
		_report_commit_failure(runtime_error, condition_type, target_id)
		return null

	var request_validation := _validate_change_request(condition_type, target_id, 0)
	if not request_validation.succeeded:
		_report_commit_failure(request_validation.message, condition_type, target_id)
		return null

	var candidate_ids := ConfigDb.world.get_ids_by_dependency(condition_type, target_id)
	var newly_unlocked_ids: Array[StringName] = []
	var collect_result := _collect_matching_unlock_ids(
		candidate_ids,
		false,
		condition_type,
		target_id,
		0,
		true,
		newly_unlocked_ids
	)
	if not collect_result.succeeded:
		_report_commit_failure(collect_result.message, condition_type, target_id)
		return null

	var preflight := _can_apply_unlock_ids_to_registered_regions(newly_unlocked_ids)
	if not preflight.succeeded:
		_report_commit_failure(preflight.message, condition_type, target_id)
		return null

	var apply_result := _apply_unlock_ids_to_registered_regions(newly_unlocked_ids)
	if not apply_result.succeeded:
		_report_commit_failure(apply_result.message, condition_type, target_id)
		return null

	for unlock_id: StringName in newly_unlocked_ids:
		_active_unlock_ids[unlock_id] = true

	var batch := _build_batch(newly_unlocked_ids)
	if not newly_unlocked_ids.is_empty():
		unlocks_applied.emit(newly_unlocked_ids)
	return batch

# 从全部正式条件源重建活动解锁，并同步所有已注册区域。
# suppress_feedback：true 时不发送历史解锁通知。
func rebuild_from_sources(suppress_feedback: bool) -> void:
	var runtime_error := _get_runtime_error()
	if not runtime_error.is_empty():
		_report_rebuild_failure(runtime_error)
		return

	var rebuilt_ids: Array[StringName] = []
	var collect_result := _collect_matching_unlock_ids(
		ConfigDb.world.get_all_ids(),
		false,
		0,
		0,
		0,
		false,
		rebuilt_ids
	)
	if not collect_result.succeeded:
		_report_rebuild_failure(collect_result.message)
		return

	var preflight := _can_apply_unlock_ids_to_registered_regions(rebuilt_ids)
	if not preflight.succeeded:
		_report_rebuild_failure(preflight.message)
		return

	var previous_active_ids := get_active_unlock_ids()
	_active_unlock_ids.clear()
	for unlock_id: StringName in rebuilt_ids:
		_active_unlock_ids[unlock_id] = true

	var apply_result := _apply_unlock_ids_to_registered_regions(rebuilt_ids)
	if not apply_result.succeeded:
		_active_unlock_ids.clear()
		for unlock_id: StringName in previous_active_ids:
			_active_unlock_ids[unlock_id] = true
		_report_rebuild_failure(apply_result.message)
		return

	if suppress_feedback:
		return

	var notification_ids: Array[StringName] = []
	for unlock_id: StringName in rebuilt_ids:
		if not _acknowledged_unlock_ids.has(unlock_id):
			notification_ids.append(unlock_id)

	if not notification_ids.is_empty():
		unlocks_applied.emit(notification_ids)


# 从已恢复条件源重建活动解锁，并同步应用隐藏候选专用效果。
# 形参：无。
func rebuild_from_sources_for_restore() -> SystemResult:
	var runtime_error := _get_runtime_error()
	if not runtime_error.is_empty():
		return SystemResult.failure(runtime_error)
	var rebuilt_ids: Array[StringName] = []
	var collect_result := _collect_matching_unlock_ids(
		ConfigDb.world.get_all_ids(),
		false,
		0,
		0,
		0,
		false,
		rebuilt_ids
	)
	if not collect_result.succeeded:
		return collect_result
	var preflight := _can_apply_unlock_ids_to_registered_regions(rebuilt_ids)
	if not preflight.succeeded:
		return preflight
	var apply_result := _apply_restore_unlock_ids_to_registered_regions(rebuilt_ids)
	if not apply_result.succeeded:
		return apply_result
	_active_unlock_ids.clear()
	for unlock_id: StringName in rebuilt_ids:
		_active_unlock_ids[unlock_id] = true
	return SystemResult.success("世界解锁已经按恢复语义重建。")


# 返回指定稳定 ID 当前是否已经永久解锁。
# unlock_id：需要查询的世界解锁 ID。
func is_unlocked(unlock_id: StringName) -> bool:
	return _active_unlock_ids.has(unlock_id)


# 按稳定 ID 升序返回全部当前活动解锁。
# 形参：无。
func get_active_unlock_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for unlock_id: StringName in _active_unlock_ids:
		result.append(unlock_id)
	result.sort_custom(Callable(self, "_string_name_precedes"))
	return result


# 验证并同步一个区域的配置绑定与全部当前活动效果。
# region：准备注册或已经注册的正式区域。
func sync_region(region: RegionCtrl) -> SystemResult:
	var runtime_error := _get_runtime_error()
	if not runtime_error.is_empty():
		return SystemResult.failure(runtime_error)
	if not is_instance_valid(region):
		return SystemResult.failure("无法同步无效区域的世界解锁。")
	if region.region_id.is_empty():
		return SystemResult.failure("准备同步的区域缺少 region_id。")
	if not region_host_ctrl.has_region_definition(region.region_id):
		return SystemResult.failure("区域 %s 不存在正式场景定义。" % region.region_id)
	if not is_instance_valid(region.region_unlock_ctrl):
		return SystemResult.failure("区域 %s 缺少 RegionUnlockCtrl。" % region.region_id)

	var configured_ids := ConfigDb.world.get_ids_by_region(region.region_id)
	var binding_validation := region.region_unlock_ctrl.validate_bindings(region, configured_ids)
	if not binding_validation.succeeded:
		return binding_validation

	var active_region_ids := _filter_ids_by_region(get_active_unlock_ids(), region.region_id)
	var preflight := region.region_unlock_ctrl.can_apply_unlocks(active_region_ids)
	if not preflight.succeeded:
		return preflight

	return region.region_unlock_ctrl.apply_unlocks(active_region_ids)


# 将一批解锁标记为已经完成反馈处理。
# unlock_ids：需要确认的稳定解锁 ID；未知历史 ID 也会作为不透明值保留。
func acknowledge_unlocks(unlock_ids: Array[StringName]) -> void:
	for unlock_id: StringName in unlock_ids:
		if not unlock_id.is_empty():
			_acknowledged_unlock_ids[unlock_id] = true


# 导出已经处理过反馈的稳定解锁 ID，不保存可重建的 active IDs。
# 形参：无。
func get_save_data() -> Dictionary:
	var acknowledged_ids: Array[String] = []
	for unlock_id: StringName in _acknowledged_unlock_ids:
		acknowledged_ids.append(String(unlock_id))
	acknowledged_ids.sort()
	return {"acknowledged_unlock_ids": acknowledged_ids}


# 无副作用地验证世界解锁确认状态。
# data：准备恢复的 world_unlock 分区。
func can_load_save_data(data: Dictionary) -> SystemResult:
	if data.size() != 1 or not data.has("acknowledged_unlock_ids"):
		return SystemResult.failure("世界解锁存档字段无效。")

	var raw_ids: Variant = data["acknowledged_unlock_ids"]
	if not raw_ids is Array:
		return SystemResult.failure("世界解锁确认 ID 必须是数组。")

	var previous_id := ""
	for raw_id: Variant in raw_ids as Array:
		if not raw_id is String or String(raw_id).is_empty():
			return SystemResult.failure("世界解锁确认 ID 无效。")

		var unlock_id := String(raw_id)
		if not previous_id.is_empty() and unlock_id <= previous_id:
			return SystemResult.failure("世界解锁确认 ID 必须按文本严格升序且不重复。")
		previous_id = unlock_id

	return SystemResult.success("世界解锁确认状态有效。")


# 静默恢复反馈确认集合，不重建 active IDs，也不发送 unlocks_applied。
# data：已经通过预检的 world_unlock 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	_acknowledged_unlock_ids.clear()
	for unlock_id: String in data["acknowledged_unlock_ids"]:
		_acknowledged_unlock_ids[StringName(unlock_id)] = true

	return SystemResult.success("世界解锁确认状态已经恢复。")


# 检查配置仓库、区域控制器和唯一世界树条件源是否可用。
# 形参：无。
func _get_runtime_error() -> String:
	if not ConfigDb.is_loaded() or ConfigDb.world == null:
		return "世界解锁配置尚未完成加载。"
	if not is_instance_valid(region_host_ctrl):
		return "世界解锁缺少有效 RegionHostCtrl。"
	if not is_instance_valid(game_condition_ctrl):
		return "世界解锁缺少有效 GameConditionCtrl。"
	return ""

# 验证公开条件变化请求属于首版支持的永久世界树等级增长。
# condition_type：请求中的条件类型。
# target_id：请求中的正式目标 ID。
# prospective_value：请求提交后的预期值。
func _validate_change_request(
	condition_type: int,
	target_id: int,
	prospective_value: int
) -> SystemResult:
	if condition_type != GlobalConfig.CondType.BUILDING_LEVEL:
		return SystemResult.failure("首版世界解锁只支持 BUILDING_LEVEL 条件变化。")
	if target_id != WorldTreeCtrl.WORLD_TREE_FACILITY_ID:
		return SystemResult.failure("首版世界解锁只接受正式世界树设施 ID。")
	if prospective_value < 0:
		return SystemResult.failure("世界解锁条件预期值不能为负数。")
	return SystemResult.success("世界解锁条件变化请求有效。")

# 收集在当前状态或预期状态下满足的规则，并完成规则静态合同校验。
# candidate_ids：本次需要求值的候选解锁 ID。
# use_prospective_value：是否使用尚未提交的预期值覆盖对应条件源。
# prospective_condition_type：预期变化的条件类型。
# prospective_target_id：预期变化的目标 ID。
# prospective_value：预期变化提交后的值。
# only_inactive：true 时排除已经活动的解锁。
# result_ids：接收满足条件的稳定解锁 ID。
func _collect_matching_unlock_ids(
	candidate_ids: Array[StringName],
	use_prospective_value: bool,
	prospective_condition_type: int,
	prospective_target_id: int,
	prospective_value: int,
	only_inactive: bool,
	result_ids: Array[StringName]
) -> SystemResult:
	result_ids.clear()

	for unlock_id: StringName in candidate_ids:
		var info := ConfigDb.world.get_info(unlock_id)
		var rule_validation := _validate_rule(unlock_id, info)
		if not rule_validation.succeeded:
			return rule_validation

		if only_inactive and _active_unlock_ids.has(unlock_id):
			continue
		var satisfaction := _is_rule_satisfied(
			info,
			use_prospective_value,
			prospective_condition_type,
			prospective_target_id,
			prospective_value
		)
		if not satisfaction.succeeded:
			return SystemResult.failure("世界解锁 %s 条件不可判断：%s" % [unlock_id, satisfaction.message])
		if bool(satisfaction.changes.get("satisfied", false)):
			result_ids.append(unlock_id)

	result_ids.sort_custom(Callable(self, "_string_name_precedes"))
	return SystemResult.success("世界解锁候选规则有效。")

# 验证一条解锁规则、所属区域和首版条件合同。
# unlock_id：Repo 查询使用的稳定 ID。
# info：对应的 Luban 世界解锁配置。
func _validate_rule(unlock_id: StringName, info: GlobalConfig.WorldUnlock) -> SystemResult:
	if info == null:
		return SystemResult.failure("缺少世界解锁配置：%s。" % unlock_id)
	if StringName(info.id) != unlock_id:
		return SystemResult.failure("世界解锁配置 ID 与索引不一致：%s。" % unlock_id)
	if info.region_id.is_empty():
		return SystemResult.failure("世界解锁 %s 缺少 region_id。" % unlock_id)
	if not region_host_ctrl.has_region_definition(StringName(info.region_id)):
		return SystemResult.failure("世界解锁 %s 引用了未登记区域 %s。" % [unlock_id, info.region_id])
	if info.conds.is_empty():
		return SystemResult.failure("世界解锁 %s 至少需要一个条件。" % unlock_id)

	for condition: GlobalConfig.Condition in info.conds:
		var condition_validation := _validate_condition(unlock_id, condition)
		if not condition_validation.succeeded:
			return condition_validation

	return SystemResult.success("世界解锁规则有效。")


# 验证首版条件只引用唯一世界树，并使用 BUILDING_LEVEL + GTE。
# unlock_id：拥有该条件的稳定解锁 ID。
# condition：需要验证的 Luban 条件。
func _validate_condition(unlock_id: StringName, condition: GlobalConfig.Condition) -> SystemResult:
	if condition.type != GlobalConfig.CondType.BUILDING_LEVEL:
		return SystemResult.failure("世界解锁 %s 使用了未支持的条件类型。" % unlock_id)
	if condition.opt != GlobalConfig.CondOpt.GTE:
		return SystemResult.failure("世界解锁 %s 使用了未支持的判断方式。" % unlock_id)
	if condition.target_id != WorldTreeCtrl.WORLD_TREE_FACILITY_ID:
		return SystemResult.failure("世界解锁 %s 引用了非正式世界树条件源。" % unlock_id)
	return SystemResult.success("世界解锁条件有效。")

# 按 AND 语义判断一条规则的全部条件是否满足。
# info：需要求值的世界解锁配置。
# use_prospective_value：是否使用预期值覆盖对应条件源。
# prospective_condition_type：预期变化的条件类型。
# prospective_target_id：预期变化的目标 ID。
# prospective_value：预期变化提交后的值。
func _is_rule_satisfied(
	info: GlobalConfig.WorldUnlock,
	use_prospective_value: bool,
	prospective_condition_type: int,
	prospective_target_id: int,
	prospective_value: int
) -> SystemResult:
	var overrides := {}
	if use_prospective_value:
		overrides[Vector2i(prospective_condition_type, prospective_target_id)] = prospective_value
	return game_condition_ctrl.evaluate_all(info.conds, overrides)

# 无副作用验证全部已注册区域的双向绑定和本批效果。
# unlock_ids：准备首次应用的解锁 ID。
func _can_apply_unlock_ids_to_registered_regions(unlock_ids: Array[StringName]) -> SystemResult:
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region):
			return SystemResult.failure("RegionHostCtrl 中存在失效的区域缓存。")
		if not is_instance_valid(region.region_unlock_ctrl):
			return SystemResult.failure("区域 %s 缺少 RegionUnlockCtrl。" % region.region_id)

		var configured_ids := ConfigDb.world.get_ids_by_region(region.region_id)
		var binding_validation := region.region_unlock_ctrl.validate_bindings(region, configured_ids)
		if not binding_validation.succeeded:
			return binding_validation

		var region_unlock_ids := _filter_ids_by_region(unlock_ids, region.region_id)
		var effect_validation := region.region_unlock_ctrl.can_apply_unlocks(region_unlock_ids)
		if not effect_validation.succeeded:
			return effect_validation

	return SystemResult.success("全部已注册区域可以应用世界解锁。")


# 按 RegionHost 提供的区域稳定顺序应用本批解锁效果。
# unlock_ids：准备应用的解锁 ID。
func _apply_unlock_ids_to_registered_regions(unlock_ids: Array[StringName]) -> SystemResult:
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region):
			return SystemResult.failure("应用世界解锁时发现失效区域缓存。")

		var region_unlock_ids := _filter_ids_by_region(unlock_ids, region.region_id)
		var apply_result := region.region_unlock_ctrl.apply_unlocks(region_unlock_ids)
		if not apply_result.succeeded:
			return apply_result

	return SystemResult.success("全部已注册区域已经应用世界解锁。")


# 按区域稳定顺序同步应用隐藏读档候选的永久解锁效果。
# unlock_ids：从已恢复条件源重建出的全部活动解锁 ID。
func _apply_restore_unlock_ids_to_registered_regions(unlock_ids: Array[StringName]) -> SystemResult:
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region):
			return SystemResult.failure("恢复世界解锁时发现失效区域缓存。")
		var region_unlock_ids := _filter_ids_by_region(unlock_ids, region.region_id)
		var apply_result := region.region_unlock_ctrl.apply_restore_unlocks(region_unlock_ids)
		if not apply_result.succeeded:
			return apply_result
	return SystemResult.success("全部已注册区域已经同步恢复世界解锁。")


# 从一批 ID 中筛选属于指定区域的规则，并按稳定 ID 升序返回。
# unlock_ids：需要筛选的解锁 ID。
# region_id：目标区域稳定 ID。
func _filter_ids_by_region(
	unlock_ids: Array[StringName],
	region_id: StringName
) -> Array[StringName]:
	var result: Array[StringName] = []
	for unlock_id: StringName in unlock_ids:
		var info := ConfigDb.world.get_info(unlock_id)
		if info != null and StringName(info.region_id) == region_id:
			result.append(unlock_id)

	result.sort_custom(Callable(self, "_string_name_precedes"))
	return result


# 构造本次解锁批次，并按摘要优先级降序、稳定 ID 升序整理文本。
# newly_unlocked_ids：本次首次满足的全部解锁 ID。
func _build_batch(newly_unlocked_ids: Array[StringName]) -> WorldUnlockBatch:
	var batch := WorldUnlockBatch.new()
	batch.newly_unlocked_ids.assign(newly_unlocked_ids)
	batch.newly_unlocked_ids.sort_custom(Callable(self, "_string_name_precedes"))

	var summary_ids: Array[StringName] = []
	for unlock_id: StringName in newly_unlocked_ids:
		if not _acknowledged_unlock_ids.has(unlock_id):
			summary_ids.append(unlock_id)
	summary_ids.sort_custom(Callable(self, "_summary_id_precedes"))

	for unlock_id: StringName in summary_ids:
		var info := ConfigDb.world.get_info(unlock_id)
		if info != null and not info.summary_text.is_empty():
			batch.summary_messages.append(info.summary_text)

	return batch


# 比较两个解锁摘要的显示顺序。
# left_id：左侧解锁 ID。
# right_id：右侧解锁 ID。
func _summary_id_precedes(left_id: StringName, right_id: StringName) -> bool:
	var left_info := ConfigDb.world.get_info(left_id)
	var right_info := ConfigDb.world.get_info(right_id)
	if left_info.summary_priority != right_info.summary_priority:
		return left_info.summary_priority > right_info.summary_priority
	return String(left_id) < String(right_id)


# 按 StringName 的文本内容提供稳定字典序。
# left_id：左侧稳定 ID。
# right_id：右侧稳定 ID。
func _string_name_precedes(left_id: StringName, right_id: StringName) -> bool:
	return String(left_id) < String(right_id)


# 记录预检通过后的提交不变量错误。
# message：提交失败原因。
# condition_type：本次提交的条件类型。
# target_id：本次提交的目标 ID。
func _report_commit_failure(message: String, condition_type: int, target_id: int) -> void:
	GameLog.error(GameLog.SYSTEM, "世界解锁提交失败。", {
		"condition_type": condition_type,
		"target_id": target_id,
		"reason": message,
	})
	assert(false, "WorldUnlockCtrl：%s" % message)


# 记录从正式条件源重建活动解锁时的不变量错误。
# message：重建失败原因。
func _report_rebuild_failure(message: String) -> void:
	GameLog.error(GameLog.SYSTEM, "世界解锁重建失败。", {"reason": message})
	assert(false, "WorldUnlockCtrl：%s" % message)
