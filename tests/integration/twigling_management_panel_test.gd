extends Node

# WT-082 小人管理入口、名册、资料、任务跳转和会话生命周期综合测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const TEST_PROCESSING_FACILITY_SCENE := preload("res://scenes/interactables/simple_purifier.tscn")


func _ready() -> void:
	UiStateService.reset_session_state()
	var main := MAIN_SCENE.instantiate()
	_install_test_processing_facility(main)
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not await _expect_result(host.initialize_new_session(82082), "WT-082 测试无法初始化正式会话。"):
		return
	var region := host.initial_region
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var craft_marker := _add_marker(region, "ManagementCraftSpawn", Vector2(720, 680))
	var gather_marker := _add_marker(region, "ManagementGatherSpawn", Vector2(800, 680))
	var craft_result := roster.try_create_twigling(30001, craft_marker)
	if not await _expect_result(craft_result, "WT-082 测试无法创建制作小人。"):
		return
	var gather_result := roster.try_create_twigling(30000, gather_marker)
	if not await _expect_result(gather_result, "WT-082 测试无法创建采集小人。"):
		return
	var craft := craft_result.changes["twigling"] as TwiglingCtrl
	var gather := gather_result.changes["twigling"] as TwiglingCtrl
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var source_container := main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/StorageChest01/StorageContainer"
	) as ItemContainerComp
	if not _expect(source_container.try_add_item(1000, 2), "测试来源容器无法准备污水。"):
		return
	var request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT,
		_build_endpoint("root_surface", "facility_11002_0001", "storage"),
		_build_endpoint("root_surface", "facility_11000_0001", "input"),
		1000,
		1,
		1,
		1,
		TwiglingWorkRequest.AssigneeMode.SPECIFIC,
		[gather.actor_instance_id]
	)
	var post_result := task_ctrl.try_post_request(request)
	if not await _expect_result(post_result, "WT-082 测试任务无法发布。"):
		return
	var request_id := post_result.changes["request_id"] as StringName
	if not _expect(task_ctrl.refresh_now().succeeded, "WT-082 测试任务无法生成订单。"):
		return
	var activity := task_ctrl.get_twigling_activity_snapshot(gather.actor_instance_id)
	if not _expect(
		String(activity["request_id"]) == String(request_id) and not String(activity["order_id"]).is_empty(),
		"活动小人必须同时暴露所属 Request 和当前 Order。"
	):
		return

	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var board := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal/Interactables/TaskBoard01") as Node2D
	var panel := main.get_node("UiRoot/TwiglingManagementPanel") as TwiglingManagementPanelCtrl
	if not _expect(UiStateService.open_twigling_management(player, board, &"tasks").succeeded, "管理面板无法打开。"):
		return
	await get_tree().process_frame
	if not _expect(panel.visible and not player.is_movement_enabled(), "管理面板打开后必须冻结玩家。"):
		return

	var tabs := panel.get_node("Center/Window/Margin/RootVBox/ManagementTabs") as TabBar
	var task_view := panel.get_node("Center/Window/Margin/RootVBox/TaskHost/TaskBoardView") as TaskBoardView
	var management_view := panel.get_node(
		"Center/Window/Margin/RootVBox/TwiglingHost/TwiglingManagementView"
	) as TwiglingManagementView
	if not _expect(tabs.current_tab == 0 and task_view.visible, "布告栏入口默认必须显示任务页。"):
		return
	var tree := management_view.get_node("Split/RosterColumn/TwiglingTree") as Tree
	var tree_items := _get_tree_items(tree)
	if not _expect(tree_items.size() == 2, "小人页必须显示全部两只小人。"):
		return
	if not _expect(
		String(tree_items[0].get_metadata(0)) == String(gather.actor_instance_id),
		"小人列表必须按工种而不是创建顺序稳定排序。"
	):
		return

	var name_search := management_view.get_node("Filters/NameSearch") as LineEdit
	name_search.text = String(craft.actor_instance_id)
	management_view._on_filter_changed(name_search.text)
	await get_tree().process_frame
	tree_items = _get_tree_items(tree)
	if not _expect(
		tree_items.size() == 1 and String(tree_items[0].get_metadata(0)) == String(craft.actor_instance_id),
		"ID 搜索筛选错误。"
	):
		return
	name_search.clear()
	management_view._on_filter_changed(name_search.text)
	await get_tree().process_frame
	_get_tree_items(tree)[0].select(0)
	management_view._on_twigling_selected()

	var profile := management_view.get_node("Split/DetailColumn/DetailScroll/ProfileView") as TwiglingProfileView
	var inventory_view := profile.get_node("InventoryView") as ItemContainerView
	if not _expect(gather.inventory.try_add_item(1000, 1), "测试小人背包无法准备显示物品。"):
		return
	await get_tree().process_frame
	var before_amount := gather.inventory.get_total_amount()
	if not _expect(inventory_view.read_only, "管理页背包必须是只读视图。"):
		return
	inventory_view._on_slot_view_clicked(0, MOUSE_BUTTON_LEFT, false, false)
	if not _expect(gather.inventory.get_total_amount() == before_amount, "只读背包点击不能改变物品。"):
		return
	var request_label := profile.get_node("RequestLabel") as Label
	var order_label := profile.get_node("OrderLabel") as Label
	if not _expect(
		request_label.text.contains("所属任务") and order_label.text.contains(String(activity["order_id"])),
		"资料页必须分开显示 Request 与当前 Order。"
	):
		return

	var view_request_button := management_view.get_node("Split/DetailColumn/ViewRequestButton") as Button
	view_request_button.pressed.emit()
	await get_tree().process_frame
	var request_tree := task_view.get_node("RootVBox/Body/RequestTree") as Tree
	var selected_request := request_tree.get_selected()
	if not _expect(
		tabs.current_tab == 0 and selected_request != null and selected_request.get_metadata(0) == request_id,
		"查看对应任务必须跳转到同一 Request。"
	):
		return

	var new_button := task_view.get_node("RootVBox/Toolbar/NewButton") as Button
	new_button.pressed.emit()
	var editor := task_view.find_child("TransferRequestEditorView", true, false) as TransferRequestEditorView
	if not _expect(is_instance_valid(editor), "任务页必须能够创建搬运草稿。"):
		return
	(editor.get_node("Scroll/EditorVBox/AmountRow/AmountSpin") as SpinBox).value = 2
	if not _expect(task_view.has_dirty_draft(), "修改编辑器后必须标记脏草稿。"):
		return
	tabs.current_tab = 1
	await get_tree().process_frame
	var dialog := panel.get_node("DiscardDialog") as ConfirmationDialog
	var twigling_host := panel.get_node("Center/Window/Margin/RootVBox/TwiglingHost") as Control
	if not _expect(dialog.visible and tabs.current_tab == 0 and not twigling_host.visible, "切页必须先确认放弃脏草稿。"):
		return
	dialog.canceled.emit()
	if not _expect(dialog.visible == false and task_view.has_dirty_draft(), "取消放弃必须保留草稿。"):
		return
	tabs.current_tab = 1
	await get_tree().process_frame
	if not _expect(dialog.visible, "再次切页仍必须要求确认放弃。"):
		return
	dialog.confirmed.emit()
	await get_tree().process_frame
	if not _expect(
		not dialog.visible and twigling_host.visible and not task_view.has_dirty_draft(),
		"确认放弃后必须切换页签并丢弃草稿。"
	):
		return

	var third_marker := _add_marker(region, "ManagementThirdSpawn", Vector2(920, 680))
	var third_result := roster.try_create_twigling(30000, third_marker)
	if not _expect(third_result.succeeded, "管理页打开期间创建小人应该成功。"):
		return
	await get_tree().process_frame
	if not _expect(_get_tree_items(tree).size() == 3, "小人创建信号必须刷新管理名册。"):
		return
	craft.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	if not _expect(_get_tree_items(tree).size() == 2, "小人移除信号必须刷新管理名册。"):
		return

	if not _expect(panel.try_close_panel().succeeded, "清理管理会话应该成功。"):
		return
	await get_tree().process_frame
	if not _expect(not panel.visible and player.is_movement_enabled(), "关闭管理会话必须恢复玩家。"):
		return
	var transient_source := Node.new()
	main.add_child(transient_source)
	if not _expect(
		UiStateService.open_twigling_management(player, transient_source, &"twiglings").succeeded,
		"未来入口应该能够打开默认小人页。"
	):
		return
	await get_tree().process_frame
	if not _expect(panel.visible and tabs.current_tab == 1, "未来入口默认页签错误。"):
		return
	transient_source.queue_free()
	await get_tree().process_frame
	if not _expect(
		not panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE and player.is_movement_enabled(),
		"来源失效必须关闭管理面板并恢复玩家。"
	):
		return

	task_ctrl.request_cancel(request_id)
	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-082 twigling management panel passed")
	get_tree().quit(0)


func _install_test_processing_facility(main: Node) -> void:
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var facility := TEST_PROCESSING_FACILITY_SCENE.instantiate() as Node2D
	facility.name = "SimplePurifier01"
	facility.position = Vector2(640, 512)
	region.get_node("Interactables").add_child(facility)
	region.region_save_ctrl.facilities.append(facility.get_node("FacilitySaveComp") as FacilitySaveComp)


func _add_marker(region: RegionCtrl, point_name: String, point_position: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = point_name
	marker.position = point_position
	region.actors.add_child(marker)
	return marker


func _build_endpoint(region_id: String, facility_id: String, storage_key: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_id, "storage_key": storage_key}


func _get_tree_items(tree: Tree) -> Array[TreeItem]:
	var result: Array[TreeItem] = []
	if tree.get_root() == null:
		return result
	var item := tree.get_root().get_first_child()
	while item != null:
		result.append(item)
		item = item.get_next()
	return result


func _expect_result(result: SystemResult, message: String) -> bool:
	return _expect(result.succeeded, "%s：%s" % [message, result.message])


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
