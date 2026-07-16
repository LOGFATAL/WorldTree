# 夜晚结算服务：编排世界树升级、世界解锁、日期推进和清晨反馈，不拥有具体领域规则。

extends Node

# 正常游戏使用的正式主场景路径。
const MAIN_SCENE_PATH: String = "res://scenes/app/main.tscn"

# 清晨摘要最多显示的世界解锁消息数量。
const MAX_DISPLAYED_UNLOCK_MESSAGES: int = 3

# 开始结算当前夜晚时发出。
# day：正在结束的当前天数。
signal night_started(day: int)

# 夜晚结算和日期推进完成时发出。
# summary：本次结算的结果摘要。
signal night_completed(summary: Dictionary)

# 当前正式注册的唯一世界树控制器。
var _world_tree: WorldTreeCtrl = null

# 当前正式注册的唯一世界解锁控制器。
var _world_unlock: WorldUnlockCtrl = null

# 世界解锁是否已经绑定正式世界树并完成初始重建。
var _world_unlock_initialized: bool = false

# 是否曾检测到第二个世界树注册。
var _duplicate_world_tree_registration_detected: bool = false

# 是否曾检测到第二个世界解锁控制器注册。
var _duplicate_world_unlock_registration_detected: bool = false


# 服务启动后等待正式主场景加载，再验证完整夜晚结算装配。
# 形参：无。
func _ready() -> void:
	call_deferred("_validate_startup_registration")


# 注册正式世界树控制器，并在两个所有者齐备后初始化世界解锁。
# ctrl：进入场景树的 WorldTreeCtrl。
func register_world_tree(ctrl: WorldTreeCtrl) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.WORLD_TREE, "不能注册无效的世界树控制器。")
		return false

	if _world_tree == ctrl:
		return true

	if is_instance_valid(_world_tree):
		_duplicate_world_tree_registration_detected = true
		GameLog.error(GameLog.WORLD_TREE, "场景中存在多个世界树控制器。")
		return false

	_world_tree = ctrl
	if not _try_initialize_world_unlock():
		GameLog.error(GameLog.WORLD_TREE, "世界树注册后初始化世界解锁失败。")
		return false

	return true


# 注销离开场景树的世界树控制器，并解除对应条件源绑定。
# ctrl：准备离开场景树的 WorldTreeCtrl。
func unregister_world_tree(ctrl: WorldTreeCtrl) -> void:
	if _world_tree != ctrl:
		return

	if is_instance_valid(_world_unlock):
		_world_unlock.unbind_world_tree_source(ctrl)

	_world_tree = null
	_world_unlock_initialized = false


# 注册 Main 中唯一的世界解锁控制器，并在两个所有者齐备后完成初始重建。
# ctrl：进入场景树的 WorldUnlockCtrl。
func register_world_unlock(ctrl: WorldUnlockCtrl) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.SYSTEM, "不能注册无效的世界解锁控制器。")
		return false

	if _world_unlock == ctrl:
		return true

	if is_instance_valid(_world_unlock):
		_duplicate_world_unlock_registration_detected = true
		GameLog.error(GameLog.SYSTEM, "场景中存在多个世界解锁控制器。")
		return false

	_world_unlock = ctrl
	if not _try_initialize_world_unlock():
		GameLog.error(GameLog.SYSTEM, "世界解锁控制器注册后初始化失败。")
		return false

	return true


# 注销离开场景树的世界解锁控制器。
# ctrl：准备离开场景树的 WorldUnlockCtrl。
func unregister_world_unlock(ctrl: WorldUnlockCtrl) -> void:
	if _world_unlock != ctrl:
		return

	if is_instance_valid(_world_tree):
		ctrl.unbind_world_tree_source(_world_tree)

	_world_unlock = null
	_world_unlock_initialized = false


# 判断当前是否拥有一个有效世界树。
# 形参：无。
func has_world_tree() -> bool:
	return is_instance_valid(_world_tree)


# 判断当前是否拥有一个有效世界解锁控制器。
# 形参：无。
func has_world_unlock() -> bool:
	return is_instance_valid(_world_unlock)


# 验证唯一世界树及其关键依赖是否正确装配。
# 形参：无。
func validate_world_tree_registration() -> bool:
	if _duplicate_world_tree_registration_detected:
		return false
	if not is_instance_valid(_world_tree):
		return false
	if not _world_tree.is_inside_tree():
		return false
	if _world_tree.facility_comp == null:
		return false
	if _world_tree.water_container == null:
		return false
	if _world_tree.water_storage_binder == null:
		return false
	if _world_tree.facility_comp.facility_id != WorldTreeCtrl.WORLD_TREE_FACILITY_ID:
		return false
	if _world_tree.water_storage_binder.container != _world_tree.water_container:
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(
		_world_tree.facility_comp.facility_id,
		_world_tree.get_current_level(),
		_world_tree.water_storage_binder.storage_key
	)
	return not slot_infos.is_empty()


# 验证唯一世界解锁控制器、条件源绑定和当前区域合同。
# 形参：无。
func validate_world_unlock_registration() -> bool:
	if _duplicate_world_unlock_registration_detected:
		return false
	if not is_instance_valid(_world_unlock):
		return false
	if not _world_unlock.is_inside_tree():
		return false
	if not _world_unlock_initialized:
		return false
	if not validate_world_tree_registration():
		return false

	var validation := _world_unlock.can_apply_condition_change(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		_world_tree.get_current_level()
	)
	return validation.succeeded


# 结算当前夜晚，完成 pending 升级与世界解锁，然后推进日期并发布清晨反馈。
# 形参：无。
func resolve_night() -> SystemResult:
	if not validate_world_tree_registration():
		return SystemResult.failure("世界树运行时装配无效，无法完成夜晚结算。")
	if not validate_world_unlock_registration():
		return SystemResult.failure("世界解锁运行时装配无效，无法完成夜晚结算。")

	var previous_day := GameClockService.get_day()
	var previous_level := _world_tree.get_current_level()
	var has_pending_upgrade := _world_tree.has_pending_upgrade()
	var upgrade_validation := _world_tree.can_complete_pending_upgrade()
	if not upgrade_validation.succeeded:
		return upgrade_validation

	if has_pending_upgrade:
		var unlock_validation := _world_unlock.can_apply_condition_change(
			GlobalConfig.CondType.BUILDING_LEVEL,
			WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
			_world_tree.pending_upgrade_level
		)
		if not unlock_validation.succeeded:
			return unlock_validation

	night_started.emit(previous_day)

	var unlock_batch := WorldUnlockBatch.new()
	if has_pending_upgrade:
		var upgrade_result := _world_tree.complete_pending_upgrade()
		if not upgrade_result.succeeded:
			GameLog.error(GameLog.WORLD_TREE, "夜晚预检通过后，世界树升级提交失败。", {
				"previous_day": previous_day,
				"previous_level": previous_level,
				"pending_upgrade_level": _world_tree.pending_upgrade_level,
			})
			return upgrade_result

		unlock_batch = _world_unlock.apply_condition_change(
			GlobalConfig.CondType.BUILDING_LEVEL,
			WorldTreeCtrl.WORLD_TREE_FACILITY_ID
		)
		if unlock_batch == null:
			return SystemResult.failure("世界树升级完成，但世界解锁提交失败。")

	var current_day := GameClockService.advance_day()
	var current_level := _world_tree.get_current_level()
	var upgrade_completed := current_level != previous_level
	var displayed_messages := _get_displayed_messages(unlock_batch.summary_messages)
	var feedback_message := _build_feedback_message(
		current_day,
		current_level,
		upgrade_completed,
		displayed_messages
	)

	FeedbackService.set_message(feedback_message)
	_world_unlock.acknowledge_unlocks(unlock_batch.newly_unlocked_ids)

	var summary := {
		"previous_day": previous_day,
		"current_day": current_day,
		"world_tree": {
			"previous_level": previous_level,
			"current_level": current_level,
			"upgrade_completed": upgrade_completed,
		},
		"newly_unlocked_ids": unlock_batch.newly_unlocked_ids,
		"displayed_messages": displayed_messages,
		"feedback_message": feedback_message,
	}
	night_completed.emit(summary)
	return SystemResult.success(feedback_message, summary)


# 在世界树与世界解锁控制器都有效后绑定条件源并执行一次无历史反馈的重建。
# 形参：无。
func _try_initialize_world_unlock() -> bool:
	if _world_unlock_initialized:
		return true
	if not is_instance_valid(_world_tree) or not is_instance_valid(_world_unlock):
		return true
	if not ConfigDb.is_loaded() or ConfigDb.world == null:
		return false
	if not _world_unlock.bind_world_tree_source(_world_tree):
		return false

	_world_unlock.rebuild_from_sources(true)

	var validation := _world_unlock.can_apply_condition_change(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		_world_tree.get_current_level()
	)
	if not validation.succeeded:
		_world_unlock.unbind_world_tree_source(_world_tree)
		GameLog.error(GameLog.SYSTEM, "世界解锁初始重建后的合同验证失败。", {
			"reason": validation.message,
		})
		return false

	_world_unlock_initialized = true
	return true


# 从完整摘要中取得最多三条实际显示文本。
# summary_messages：已经按优先级和稳定 ID 排序的全部非空摘要。
func _get_displayed_messages(summary_messages: Array[String]) -> Array[String]:
	var displayed_messages: Array[String] = []
	for message: String in summary_messages:
		if displayed_messages.size() >= MAX_DISPLAYED_UNLOCK_MESSAGES:
			break
		displayed_messages.append(message)
	return displayed_messages


# 构造最终写入 FeedbackService 的清晨文本。
# current_day：日期推进后的当前天数。
# current_level：夜晚提交后的世界树等级。
# upgrade_completed：本夜是否完成了世界树升级。
# displayed_messages：本次实际显示的最多三条解锁摘要。
func _build_feedback_message(
	current_day: int,
	current_level: int,
	upgrade_completed: bool,
	displayed_messages: Array[String]
) -> String:
	if not upgrade_completed:
		return "第 %d 天清晨：一夜平静过去。" % current_day

	var lines := PackedStringArray([
		"第 %d 天清晨：世界树成长至 Lv%d。" % [current_day, current_level],
	])
	for message: String in displayed_messages:
		lines.append("- %s" % message)

	return "\n".join(lines)


# 正式主场景加载完成后验证夜晚结算的全部唯一注册不变量。
# 形参：无。
func _validate_startup_registration() -> void:
	await get_tree().process_frame

	var current_scene := get_tree().current_scene
	if current_scene == null or current_scene.scene_file_path != MAIN_SCENE_PATH:
		return

	var registration_valid := (
		validate_world_tree_registration()
		and validate_world_unlock_registration()
	)
	if registration_valid:
		return

	GameLog.error(GameLog.WORLD_TREE, "正式主场景没有正确装配唯一世界树和世界解锁控制器。")
	assert(registration_valid, "NightService：正式主场景夜晚结算注册验证失败。")

	# Release 构建会移除断言，因此仍需主动停止错误装配的游戏。
	get_tree().quit(1)