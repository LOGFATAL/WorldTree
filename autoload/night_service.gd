extends Node

# 正常游戏使用的正式主场景路径。
const MAIN_SCENE_PATH: String = "res://scenes/app/main.tscn"

# 开始结算当前夜晚时发出。
# day：正在结束的当前天数。
signal night_started(day: int)

# 夜晚结算和日期推进完成时发出。
# summary：本次结算的结果摘要。
signal night_completed(summary: Dictionary)

# 当前正式注册的唯一世界树控制器。
var _world_tree: WorldTreeController = null

# 是否曾检测到第二个世界树注册。
var _duplicate_registration_detected: bool = false


# 服务启动后等待正式主场景加载，再验证世界树注册。形参：无。
func _ready() -> void:
	call_deferred("_validate_startup_registration")


# 注册正式世界树控制器。
# controller：进入场景树的 WorldTreeController。
func register_world_tree(controller: WorldTreeController) -> bool:
	if not is_instance_valid(controller):
		GameLog.error(GameLog.WORLD_TREE, "不能注册无效的世界树控制器。")
		return false

	if _world_tree == controller:
		return true

	if is_instance_valid(_world_tree):
		_duplicate_registration_detected = true
		GameLog.error(GameLog.WORLD_TREE, "场景中存在多个世界树控制器。")
		return false

	_world_tree = controller
	return true


# 注销离开场景树的世界树控制器。
# controller：准备离开场景树的 WorldTreeController。
func unregister_world_tree(controller: WorldTreeController) -> void:
	if _world_tree == controller:
		_world_tree = null


# 判断当前是否拥有一个有效世界树。形参：无。
func has_world_tree() -> bool:
	return is_instance_valid(_world_tree)


# 验证唯一世界树及其关键依赖是否正确装配。形参：无。
func validate_world_tree_registration() -> bool:
	if _duplicate_registration_detected:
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
	if _world_tree.facility_comp.facility_id != WorldTreeController.WORLD_TREE_FACILITY_ID:
		return false
	if _world_tree.water_storage_binder.container != _world_tree.water_container:
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(
		_world_tree.facility_comp.facility_id,
		_world_tree.get_current_level(),
		_world_tree.water_storage_binder.storage_key
	)
	return not slot_infos.is_empty()


# 结算当前夜晚、完成 pending 升级、推进日期并写入清晨反馈。形参：无。
func resolve_night() -> SystemResult:
	if not validate_world_tree_registration():
		return SystemResult.failure("世界树运行时装配无效，无法完成夜晚结算。")

	var previous_day := GameClockService.get_day()
	var previous_level := _world_tree.get_current_level()
	var upgrade_validation := _world_tree.can_complete_pending_upgrade()
	if not upgrade_validation.succeeded:
		return upgrade_validation

	night_started.emit(previous_day)

	var upgrade_result := _world_tree.complete_pending_upgrade()
	if not upgrade_result.succeeded:
		GameLog.error(GameLog.WORLD_TREE, "夜晚预检通过后，世界树升级提交失败。", {
			"previous_day": previous_day,
			"previous_level": previous_level,
			"pending_upgrade_level": _world_tree.pending_upgrade_level,
		})
		return upgrade_result

	var current_day := GameClockService.advance_day()
	var current_level := _world_tree.get_current_level()
	var upgrade_completed := current_level != previous_level
	var feedback_message := ""

	if upgrade_completed:
		feedback_message = "第 %d 天清晨：世界树成长至 Lv%d。" % [current_day, current_level]
	else:
		feedback_message = "第 %d 天清晨：一夜平静过去。" % current_day

	FeedbackService.set_message(feedback_message)

	var summary := {
		"previous_day": previous_day,
		"current_day": current_day,
		"world_tree": {
			"previous_level": previous_level,
			"current_level": current_level,
			"upgrade_completed": upgrade_completed,
		},
		"feedback_message": feedback_message,
	}
	night_completed.emit(summary)
	return SystemResult.success(feedback_message, summary)


# 正式主场景加载完成后验证世界树启动不变量。形参：无。
func _validate_startup_registration() -> void:
	await get_tree().process_frame

	var current_scene := get_tree().current_scene
	if current_scene == null or current_scene.scene_file_path != MAIN_SCENE_PATH:
		return

	var registration_valid := validate_world_tree_registration()
	if registration_valid:
		return

	GameLog.error(GameLog.WORLD_TREE, "正式主场景没有且仅有一个有效世界树。")
	assert(registration_valid, "NightService：正式主场景世界树注册验证失败。")

	# Release 构建会移除断言，因此仍需主动停止错误装配的游戏。
	get_tree().quit(1)