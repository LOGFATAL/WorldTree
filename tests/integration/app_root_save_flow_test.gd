extends Node

# WT-011 AppRoot 标题、无 Main、新游戏、睡眠保存、读档和失败清理集成测试。

# 正式 AppRoot 场景。
const APP_ROOT_SCENE: PackedScene = preload("res://scenes/app/app_root.tscn")

# 本测试独占的 SaveService 根目录。
const TEST_SAVE_ROOT: String = "user://tests/wt011_app_root"


# 验证完整应用会话流程和领域恢复失败事务边界。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = TEST_SAVE_ROOT
	_cleanup_state()
	SaveService.clear_slot(1)

	var first_app := APP_ROOT_SCENE.instantiate() as AppRootCtrl
	add_child(first_app)
	var title_has_no_main := first_app.get_active_main() == null and first_app.session_host.get_child_count() == 0
	if not _expect(title_has_no_main, "标题启动时不能存在 Main。"):
		return
	var first_continue := first_app.title_screen.get_node("%ContinueButton") as Button
	if not _expect(first_continue.disabled, "没有可读槽位时继续按钮必须灰显。"):
		return
	if not _expect(first_app.request_new_game(1, false).succeeded, "空槽位应该能够创建新游戏。"):
		return
	var new_game_delivered := first_app.get_state() == AppRootCtrl.State.IN_GAME
	new_game_delivered = new_game_delivered and first_app.session_host.get_child_count() == 1
	if not _expect(new_game_delivered, "新游戏应交付唯一 Main。"):
		return
	if not _expect(not first_app.request_new_game(2, false).succeeded, "IN_GAME 期间必须拒绝重复创建 Main。"):
		return
	if not _expect(NightService.resolve_night().succeeded, "新游戏应能够完成首次睡眠。"):
		return
	if not _expect((SaveService.inspect_slots()[0] as SaveSlotInfo).status == SaveSlotInfo.Status.VALID, "睡眠后槽位应可读取。"):
		return
	first_app.free()
	_cleanup_session_only()

	var second_app := APP_ROOT_SCENE.instantiate() as AppRootCtrl
	add_child(second_app)
	var second_continue := second_app.title_screen.get_node("%ContinueButton") as Button
	if not _expect(not second_continue.disabled, "存在可读槽位时继续按钮必须启用。"):
		return
	var unconfirmed_overwrite := second_app.request_new_game(1, false)
	if not _expect(not unconfirmed_overwrite.succeeded and second_app.get_active_main() == null, "非空槽位未确认时不能覆盖。"):
		return
	if not _expect(second_app.request_load_game(1).succeeded, "有效槽位应该能够完整读档。"):
		return
	var loaded_main := second_app.get_active_main()
	var loaded_save := loaded_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(GameClockService.get_day() == 2, "读档应该恢复首次睡眠后的日期。"):
		return

	var invalid_snapshot_result := loaded_save.build_gameplay_snapshot()
	var invalid_snapshot := invalid_snapshot_result.changes["snapshot"] as Dictionary
	invalid_snapshot["regions"]["root_surface"]["facilities"]["removed_facility_9999"] = {
		"facility_id": 9999,
		"level": 1,
		"containers": {},
	}
	if not _expect(SaveService.write_active_snapshot(invalid_snapshot).succeeded, "文件层应接受结构合法的未知静态设施 fixture。"):
		return
	second_app.free()
	_cleanup_session_only()

	var failed_app := APP_ROOT_SCENE.instantiate() as AppRootCtrl
	add_child(failed_app)
	var failed_result := failed_app.request_load_game(1)
	if not _expect(not failed_result.succeeded, "当前场景不存在的已保存设施必须导致读档失败。"):
		return
	var candidate_released := failed_app.session_host.get_child_count() == 0 and failed_app.get_active_main() == null
	if not _expect(candidate_released, "读档失败必须释放候选 Main。"):
		return
	if not _expect(not NightService.has_world_tree() and not NightService.has_world_unlock(), "读档失败必须清理 NightService 注册。"):
		return
	if not _expect(SaveService.get_active_slot_id() == 0, "读档失败必须清理活动槽位。"):
		return
	if not _expect(failed_app.get_state() == AppRootCtrl.State.SAVE_SLOTS_LOAD, "读档失败必须返回读取槽位界面。"):
		return

	failed_app.free()
	_cleanup_state()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-011 app root save flow passed")
	get_tree().quit(0)


# 清理测试文件、活动槽位和全部单局状态。
# 形参：无。
func _cleanup_state() -> void:
	_cleanup_session_only()
	SaveService.clear_active_slot()


# 清理一棵 Main 可能留下的全部单局 Autoload 状态。
# 形参：无。
func _cleanup_session_only() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
