extends Node

# 正式 Main 上的 WT-087 OPEN、候选、发布、编辑和模态关闭综合测试。
const MAIN_SCENE := preload("res://scenes/app/main.tscn")

# 候选目录专项使用的通用加工设施，不属于正式地表内容。
const TEST_PROCESSING_FACILITY_SCENE := preload("res://scenes/interactables/simple_purifier.tscn")


# 建立正式 Main 并执行任务布告栏完整首版流程。
# 形参：无。
func _ready() -> void:
	UiStateService.reset_session_state()
	var main := MAIN_SCENE.instantiate()
	_install_test_processing_facility(main)
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(host.initialize_new_session(87001).succeeded, "任务布告栏测试无法初始化正式会话。"):
		return
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var board := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal/Interactables/TaskBoard01") as Node2D
	var interactable := board.get_node("MainInteractable") as InteractableComp
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var panel := main.get_node("UiRoot/TwiglingManagementPanel") as TwiglingManagementPanelCtrl
	if not _test_candidate_catalogs(task_ctrl):
		return
	if not _expect(interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY).succeeded, "布告栏 OPEN 失败。"):
		return
	if not _expect(panel.visible and not player.is_movement_enabled(), "打开布告栏必须显示面板并冻结玩家。"):
		return
	var view := panel.get_node("Center/Window/Margin/RootVBox/TaskHost/TaskBoardView") as TaskBoardView
	(view.get_node("RootVBox/Toolbar/NewButton") as Button).pressed.emit()
	var editor := view.find_child("TransferRequestEditorView", true, false) as TransferRequestEditorView
	if not _expect(is_instance_valid(editor), "新建命令应该创建搬运需求编辑器。"):
		return
	_select_endpoint(editor.get_node("Scroll/EditorVBox/SourceOption") as OptionButton, "facility_11002_0001", "storage")
	_select_endpoint(editor.get_node("Scroll/EditorVBox/TargetOption") as OptionButton, "facility_11000_0001", "input")
	_select_item(editor.get_node("Scroll/EditorVBox/ItemOption") as OptionButton, 1000)
	(editor.get_node("Scroll/EditorVBox/AmountRow/AmountSpin") as SpinBox).value = 2
	(editor.get_node("Scroll/EditorVBox/ActionRow/SubmitButton") as Button).pressed.emit()
	if not _expect(task_ctrl.get_request_snapshots().size() == 1, "发布按钮必须通过 TaskCtrl 创建唯一需求。"):
		return
	var request_id := StringName(task_ctrl.get_request_snapshots()[0]["request_id"])
	if not _expect(task_ctrl.request_pause(request_id).succeeded, "无执行者需求应该能够安全暂停。"):
		return
	await get_tree().process_frame
	(view.get_node("RootVBox/Body/RightHost/DetailBox/CommandRow/EditButton") as Button).pressed.emit()
	editor = view.find_child("TransferRequestEditorView", true, false) as TransferRequestEditorView
	if not _expect(is_instance_valid(editor), "PAUSED 需求应该能够进入编辑。"):
		return
	(editor.get_node("Scroll/EditorVBox/AmountRow/AmountSpin") as SpinBox).value = 3
	if not _expect(panel.try_close_panel().succeeded, "脏草稿关闭请求应该进入确认。"):
		return
	var dialog := panel.get_node("DiscardDialog") as ConfirmationDialog
	if not _expect(dialog.visible and not player.is_movement_enabled(), "放弃确认不能提前关闭面板或恢复移动。"):
		return
	var cancel_event := InputEventAction.new()
	cancel_event.action = &"ui_cancel"
	cancel_event.pressed = true
	(main.get_node("GameInputCtrl") as GameInputCtrl)._unhandled_input(cancel_event)
	if not _expect(not dialog.visible, "放弃确认显示时 Esc 应取消确认并留在面板。"):
		return
	if not _expect(panel.visible and editor.has_dirty_draft(), "取消放弃必须保留面板和草稿。"):
		return
	panel.try_close_panel()
	dialog.confirmed.emit()
	if not _expect(not panel.visible and player.is_movement_enabled(), "确认放弃后必须关闭面板并恢复移动。"):
		return
	if not _expect(UiStateService.active_modal == UiStateService.ModalUi.NONE, "关闭布告栏必须清理模态状态。"):
		return
	task_ctrl.request_cancel(request_id)
	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-087 task board flow passed")
	get_tree().quit(0)


# 在 Main 入树前安装并登记候选目录测试专用设施。
# main：尚未加入 SceneTree 的 Main 实例。
func _install_test_processing_facility(main: Node) -> void:
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var facility := TEST_PROCESSING_FACILITY_SCENE.instantiate() as Node2D
	facility.name = "SimplePurifier01"
	facility.position = Vector2(640, 512)
	region.get_node("Interactables").add_child(facility)
	region.region_save_ctrl.facilities.append(facility.get_node("FacilitySaveComp") as FacilitySaveComp)


# 验证端点权限、完整物品目录和正式地表布告栏身份。
# task_ctrl：Main 中唯一任务控制器。
func _test_candidate_catalogs(task_ctrl: TwiglingTaskCtrl) -> bool:
	var pickups := task_ctrl.get_transfer_pickup_candidates()
	var deliveries := task_ctrl.get_transfer_delivery_candidates()
	if not _expect(_has_endpoint(pickups, "facility_11002_0001", "storage"), "普通箱子必须允许 pickup。"):
		return false
	if not _expect(_has_endpoint(deliveries, "facility_11002_0001", "storage"), "普通箱子必须允许 delivery。"):
		return false
	if not _expect(_has_endpoint(pickups, "facility_11000_0001", "output"), "加工 output 必须允许 pickup。"):
		return false
	if not _expect(not _has_endpoint(deliveries, "facility_11000_0001", "output"), "加工 output 不能作为 delivery。"):
		return false
	var chest := task_ctrl.region_host_ctrl.initial_region.get_node(
		"Interactables/StorageChest01"
	) as Node2D
	var chest_binder := chest.get_node("StorageBinder") as FacilityStorageBinder
	var saved_work_point := chest_binder.work_point
	chest_binder.work_point = null
	var without_work_point := task_ctrl.get_transfer_pickup_candidates()
	if not _expect(
		not _has_endpoint(without_work_point, "facility_11002_0001", "storage"),
		"没有 WorkPoint 的 Binder 不能出现在 AI pickup 候选中。"
	):
		chest_binder.work_point = saved_work_point
		return false
	var invalid_request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.STANDING,
		_build_endpoint("root_surface", "facility_11002_0001", "storage"),
		_build_endpoint("root_surface", "facility_11000_0001", "input"),
		1000,
		1,
		1
	)
	if not _expect(not task_ctrl.try_post_request(invalid_request).succeeded, "没有 WorkPoint 的 Binder 不能发布搬运需求。"):
		chest_binder.work_point = saved_work_point
		return false
	chest_binder.work_point = saved_work_point
	for item: Dictionary in task_ctrl.get_item_candidates():
		if int(item["item_id"]) == 1000:
			return true
	return _expect(false, "完整物品目录缺少污水。")


# 判断候选目录是否包含指定稳定设施存储端点。
# candidates/instance_id/storage_key：候选集合和查询键。
func _has_endpoint(candidates: Array[Dictionary], instance_id: String, storage_key: String) -> bool:
	for candidate: Dictionary in candidates:
		var endpoint := candidate["endpoint"] as Dictionary
		if endpoint["facility_instance_id"] == instance_id and endpoint["storage_key"] == storage_key:
			return true
	return false


# 构造稳定的三元设施存储端点。
# region_id/facility_id/storage_key：端点的三个稳定身份字段。
func _build_endpoint(region_id: String, facility_id: String, storage_key: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_id, "storage_key": storage_key}


# 在 OptionButton 中选择指定稳定设施存储端点。
# option/instance_id/storage_key：目标控件和稳定端点键。
func _select_endpoint(option: OptionButton, instance_id: String, storage_key: String) -> void:
	for index: int in option.item_count:
		var endpoint := option.get_item_metadata(index) as Dictionary
		if endpoint["facility_instance_id"] == instance_id and endpoint["storage_key"] == storage_key:
			option.select(index)
			return


# 在完整物品 OptionButton 中选择指定 item_id。
# option/item_id：目标控件和物品 ID。
func _select_item(option: OptionButton, item_id: int) -> void:
	for index: int in option.item_count:
		if int(option.get_item_metadata(index)) == item_id:
			option.select(index)
			return


# 统一失败输出并结束测试进程。
# condition/message：必须满足的条件和失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
