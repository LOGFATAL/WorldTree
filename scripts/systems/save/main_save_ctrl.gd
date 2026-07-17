extends Node
class_name MainSaveCtrl

# Main 存档编排控制器：同步构建完整玩法快照、静默恢复，并独占睡眠写盘监听。

# 隐藏 Main 完成全部静默恢复后发出一次。
signal load_completed()

# 当前 Main 的永久区域宿主。
@export var region_host_ctrl: RegionHostCtrl = null

# 当前 Main 的唯一玩家。
@export var player: PlayerCtrl = null

# 当前 Main 的专属世界树控制器。
@export var world_tree_ctrl: WorldTreeCtrl = null

# 当前 Main 的世界解锁控制器。
@export var world_unlock_ctrl: WorldUnlockCtrl = null

# 当前 Main 的公共物品 UI 会话。
@export var item_ui_session: ItemUiSessionCtrl = null

# 可整体隐藏的世界根节点。
@export var world_root: Node2D = null

# 可整体隐藏的游戏内 UI 根节点。
@export var ui_root: CanvasLayer = null

# 当前是否正在提交一次恢复事务。
var _restoring: bool = false


# 节点就绪时验证完整快照依赖并连接唯一睡眠保存信号。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "MainSaveCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(player), "MainSaveCtrl：缺少 Player。")
	assert(is_instance_valid(world_tree_ctrl), "MainSaveCtrl：缺少 WorldTreeCtrl。")
	assert(is_instance_valid(world_unlock_ctrl), "MainSaveCtrl：缺少 WorldUnlockCtrl。")
	assert(is_instance_valid(item_ui_session), "MainSaveCtrl：缺少 ItemUiSessionCtrl。")
	assert(is_instance_valid(world_root), "MainSaveCtrl：缺少 WorldRoot。")
	assert(is_instance_valid(ui_root), "MainSaveCtrl：缺少 UiRoot。")
	NightService.night_completed.connect(_on_night_completed)


# 离开场景树时断开睡眠保存信号。
# 形参：无。
func _exit_tree() -> void:
	if NightService.night_completed.is_connected(_on_night_completed):
		NightService.night_completed.disconnect(_on_night_completed)


# 设置候选 Main 的世界与游戏内 UI 是否可见。
# visible_value：false 保持读档候选不可见；true 在交付后显示。
func set_session_visible(visible_value: bool) -> void:
	world_root.visible = visible_value
	ui_root.visible = visible_value


# 同步构建不含顶层版本和保存时间的完整玩法快照。
# 形参：无。
func build_gameplay_snapshot() -> SystemResult:
	var eligibility := _can_build_snapshot()
	if not eligibility.succeeded:
		return eligibility

	var session_data := region_host_ctrl.get_save_data()
	var region_data := {}
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_save_ctrl):
			return SystemResult.failure("已访问区域缺少有效存档所有者。")
		region_data[String(region.region_id)] = region.region_save_ctrl.get_save_data()

	var clock_data := GameClockService.get_save_data()
	var world_tree_data := world_tree_ctrl.get_save_data()
	var snapshot := {
		"summary": {
			"day": int(clock_data["day"]),
			"world_tree_level": int(world_tree_data["level"]),
		},
		"clock": clock_data,
		"session": session_data,
		"player": player.get_save_data(),
		"world_tree": world_tree_data,
		"world_unlock": world_unlock_ctrl.get_save_data(),
		"regions": region_data,
	}
	return SystemResult.success("玩法快照已经构建。", {"snapshot": snapshot})


# 无副作用地预检完整存档中的全部正式领域状态。
# snapshot：SaveService 已完成文件层验证的完整存档信封。
func can_restore_snapshot(snapshot: Dictionary) -> SystemResult:
	if _restoring:
		return SystemResult.failure("正在恢复存档。")
	for section_name: String in ["clock", "session", "player", "world_tree", "world_unlock", "regions"]:
		if not snapshot.get(section_name) is Dictionary:
			return SystemResult.failure("存档缺少领域分区：%s。" % section_name)
	if not NightService.validate_world_tree_registration() or not NightService.validate_world_unlock_registration():
		return SystemResult.failure("隐藏 Main 的世界树或世界解锁注册无效。")

	var player_data := snapshot["player"] as Dictionary
	var player_validation := player.can_load_save_data(player_data)
	if not player_validation.succeeded:
		return player_validation
	var position_data := player_data["position"] as Dictionary
	var saved_position := Vector2(float(position_data["x"]), float(position_data["y"]))
	var session_validation := region_host_ctrl.can_load_save_data(snapshot["session"], saved_position)
	if not session_validation.succeeded:
		return session_validation
	var clock_validation := GameClockService.can_load_save_data(snapshot["clock"])
	if not clock_validation.succeeded:
		return clock_validation
	var world_tree_validation := world_tree_ctrl.can_load_save_data(snapshot["world_tree"])
	if not world_tree_validation.succeeded:
		return world_tree_validation
	var unlock_validation := world_unlock_ctrl.can_load_save_data(snapshot["world_unlock"])
	if not unlock_validation.succeeded:
		return unlock_validation

	var regions := snapshot["regions"] as Dictionary
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not regions.has(String(region_id)) or not regions[String(region_id)] is Dictionary:
			return SystemResult.failure("存档缺少已准备区域：%s。" % region_id)
		var region_validation := region.region_save_ctrl.can_load_save_data(regions[String(region_id)])
		if not region_validation.succeeded:
			return SystemResult.failure("区域 %s 无法恢复：%s" % [region_id, region_validation.message])
	return SystemResult.success("完整玩法快照有效。")


# 按冻结顺序静默提交全部领域状态，成功后仅发一次 load_completed。
# snapshot：已经准备全部 visited regions 的完整存档信封。
func restore_snapshot(snapshot: Dictionary) -> SystemResult:
	var validation := can_restore_snapshot(snapshot)
	if not validation.succeeded:
		return validation

	_restoring = true
	var restore_result := _commit_restore(snapshot)
	_restoring = false
	if not restore_result.succeeded:
		return restore_result
	load_completed.emit()
	return SystemResult.success("存档已经完整恢复。")


# 判断当前运行状态是否允许同步构建睡眠快照。
# 形参：无。
func _can_build_snapshot() -> SystemResult:
	if SaveService.get_active_slot_id() <= 0:
		return SystemResult.failure("当前没有活动存档槽位。")
	if SaveService.is_writing() or _restoring:
		return SystemResult.failure("存档系统正忙。")
	if region_host_ctrl.is_traveling():
		return SystemResult.failure("区域切换中不能保存。")
	if is_instance_valid(player.collect_ctrl) and player.collect_ctrl.is_collecting():
		return SystemResult.failure("采集中不能保存。")
	if item_ui_session.is_active() or not item_ui_session.is_cursor_empty() or UiStateService.is_modal_open():
		return SystemResult.failure("物品界面活动时不能保存。")
	return SystemResult.success("当前状态允许保存。")


# 执行预检后的静默领域提交；候选 Main 失败时由 AppRoot 整体释放。
# snapshot：已经通过 can_restore_snapshot() 的完整存档。
func _commit_restore(snapshot: Dictionary) -> SystemResult:
	var regions := snapshot["regions"] as Dictionary
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		var region_result := region.region_save_ctrl.load_save_data(regions[String(region_id)])
		if not region_result.succeeded:
			return region_result

	var world_tree_result := world_tree_ctrl.load_save_data(snapshot["world_tree"])
	if not world_tree_result.succeeded:
		return world_tree_result
	var clock_result := GameClockService.load_save_data(snapshot["clock"])
	if not clock_result.succeeded:
		return clock_result
	var player_result := player.load_save_data(snapshot["player"])
	if not player_result.succeeded:
		return player_result
	var unlock_result := world_unlock_ctrl.load_save_data(snapshot["world_unlock"])
	if not unlock_result.succeeded:
		return unlock_result

	world_unlock_ctrl.rebuild_from_sources(true)
	var session_result := region_host_ctrl.load_save_data(snapshot["session"])
	if not session_result.succeeded:
		return session_result
	return SystemResult.success("全部领域状态已经静默提交。")


# 夜晚领域事务完成后同步构建并写入当前活动槽位。
# _summary：NightService 已经提交完成的清晨摘要。
func _on_night_completed(_summary: Dictionary) -> void:
	var snapshot_result := build_gameplay_snapshot()
	if not snapshot_result.succeeded:
		_append_save_failure_feedback()
		return
	var write_result := SaveService.write_active_snapshot(snapshot_result.changes["snapshot"])
	if not write_result.succeeded:
		_append_save_failure_feedback()


# 在现有清晨反馈后追加固定的睡眠存档失败提示。
# 形参：无。
func _append_save_failure_feedback() -> void:
	var current_message := FeedbackService.get_latest_message()
	var suffix := "保存失败，上一份存档仍保留"
	FeedbackService.set_message("%s\n%s" % [current_message, suffix] if not current_message.is_empty() else suffix)
