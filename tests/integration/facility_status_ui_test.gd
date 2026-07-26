extends Node

const PROCESSING_VIEW_SCENE: PackedScene = preload("res://scenes/ui/facility/processing_view.tscn")
const STATUS_OVERLAY_SCENE: PackedScene = preload("res://scenes/ui/facility/facility_status_overlay.tscn")


class MockStatusSource:
	extends Node

	signal facility_status_changed()

	var summary: FacilityStatusSummary = null


	func get_facility_status_summary() -> FacilityStatusSummary:
		return summary


class MockInteractable:
	extends InteractableComp

	func get_prompt_text() -> String:
		return "[E] 打开"


func _ready() -> void:
	if not _test_summary_and_text():
		return
	if not _test_processing_status_source():
		return
	if not _test_world_tree_status_source():
		return
	if not _test_facility_ui_aggregation():
		return
	if not _test_overlay_positioner():
		return
	print("[WorldTreeTest] facility status UI passed")
	get_tree().quit(0)


func _test_summary_and_text() -> bool:
	var source_args := {"value": {"nested": 1}}
	var summary := FacilityStatusSummary.new(
		FacilityStatusSummary.OUTPUT_BLOCKED,
		110,
		FacilityStatusSummary.Severity.WARNING,
		source_args
	)
	source_args["value"]["nested"] = 2
	if not _expect(summary.is_valid(), "正式设施状态摘要应该通过合法性校验。"):
		return false
	if not _expect(summary.text_args["value"]["nested"] == 1, "摘要必须深复制 text_args。"):
		return false
	if not _expect(FacilityStatusText.format_summary(summary) == "输出受阻", "状态 code 应映射为统一中文。"):
		return false
	if not _expect(not FacilityStatusSummary.new().is_valid(), "空 code 和负 priority 必须被拒绝。"):
		return false
	var invalid_severity := FacilityStatusSummary.new(&"INVALID", 0, 99)
	if not _expect(not invalid_severity.is_valid(), "非法 severity 必须被拒绝。"):
		return false
	return _expect(
		FacilityStatusText.format_code(&"UNKNOWN") == FacilityStatusText.UNAVAILABLE_TEXT,
		"未知 code 应返回状态不可用。"
	)


func _test_processing_status_source() -> bool:
	var processing := ProcessingComp.new()
	if not _expect(_status_code(processing) == FacilityStatusSummary.NO_RECIPE, "无配方应显示未选择配方。"):
		return false
	processing.selected_recipe_id = 1
	if not _expect(_status_code(processing) == FacilityStatusSummary.IDLE, "已选配方的空闲状态应显示空闲。"):
		return false
	processing.last_stop_reason = ProcessingComp.StopReason.INPUT_SHORTAGE
	if not _expect(_status_code(processing) == FacilityStatusSummary.WAITING_INPUT, "原料不足停机应保持等待原料。"):
		return false
	processing.last_stop_reason = ProcessingComp.StopReason.CATALYST_SHORTAGE
	if not _expect(_status_code(processing) == FacilityStatusSummary.WAITING_CATALYST, "触媒不足停机应保持等待触媒。"):
		return false
	processing.last_stop_reason = ProcessingComp.StopReason.RECIPE_UNAVAILABLE
	if not _expect(_status_code(processing) == FacilityStatusSummary.RECIPE_UNAVAILABLE, "失效配方应显示配方不可用。"):
		return false
	processing.last_stop_reason = ProcessingComp.StopReason.NONE
	processing.state = ProcessingComp.State.RUNNING
	processing.set("_control_owner_kind", ProcessingComp.ControlOwnerKind.AUTO)
	if not _expect(_status_code(processing) == FacilityStatusSummary.AUTO_RUNNING, "普通连续加工应显示自动加工中。"):
		return false
	processing.selected_recipe_id = 0
	if not _expect(_status_code(processing) == FacilityStatusSummary.AUTO_FINISHING, "取消配方后应显示当前轮完成后停止。"):
		return false
	processing.state = ProcessingComp.State.BLOCKED_OUTPUT
	if not _expect(_status_code(processing) == FacilityStatusSummary.OUTPUT_BLOCKED, "停止中的输出受阻必须保持高优先级。"):
		return false
	processing.state = ProcessingComp.State.WAITING_SUPPLY
	processing.set("_control_owner_kind", ProcessingComp.ControlOwnerKind.CRAFT_BATCH)
	processing.set("_craft_stop_requested", false)
	if not _expect(_status_code(processing) == FacilityStatusSummary.WAITING_SUPPLY, "制作供给等待应显示等待小人补料。"):
		return false
	processing.state = ProcessingComp.State.AWAITING_RELEASE
	if not _expect(_status_code(processing) == FacilityStatusSummary.AWAITING_RELEASE, "制作收尾应显示等待小人收取。"):
		return false
	processing.set("_transaction_faulted", true)
	if not _expect(_status_code(processing) == FacilityStatusSummary.FAULTED, "内部事务故障应覆盖其他状态。"):
		return false
	processing.set("_transaction_faulted", false)
	processing.state = ProcessingComp.State.IDLE
	var observed := {"code": StringName()}
	processing.facility_status_changed.connect(func() -> void: observed["code"] = _status_code(processing))
	processing._set_state(ProcessingComp.State.WAITING_SUPPLY)
	return _expect(
		observed["code"] == FacilityStatusSummary.WAITING_SUPPLY,
		"加工状态通知必须在最终状态可查询后发出。"
	)


func _test_world_tree_status_source() -> bool:
	var world_tree := WorldTreeCtrl.new()
	if not _expect(world_tree.get_facility_status_summary() == null, "没有 pending upgrade 时不应提供世界树候选。"):
		return false
	world_tree.pending_upgrade_level = 2
	var summary := world_tree.get_facility_status_summary()
	return _expect(
		summary.code == FacilityStatusSummary.PENDING_UPGRADE and summary.priority == 100,
		"世界树 pending upgrade 应映射为正式摘要。"
	)


func _test_facility_ui_aggregation() -> bool:
	var facility_root := Node2D.new()
	var facility := FacilityComp.new()
	facility.facility_id = 11000
	facility.level = 1
	facility_root.add_child(facility)
	var anchor := Marker2D.new()
	facility_root.add_child(anchor)
	var source_a := MockStatusSource.new()
	var source_b := MockStatusSource.new()
	facility_root.add_child(source_a)
	facility_root.add_child(source_b)
	var facility_ui := FacilityUiComp.new()
	facility_ui.facility_comp = facility
	facility_ui.detail_scene = PROCESSING_VIEW_SCENE
	facility_ui.detail_target = source_a
	facility_ui.status_ui_anchor = anchor
	facility_ui.status_sources.assign([source_a, source_b])
	facility_root.add_child(facility_ui)
	add_child(facility_root)

	if not _expect(_facility_status_code(facility_ui) == FacilityStatusSummary.AVAILABLE, "空来源应回退为可用。"):
		return false
	source_a.summary = FacilityStatusSummary.new(&"B_STATUS", 50, FacilityStatusSummary.Severity.NORMAL)
	source_b.summary = FacilityStatusSummary.new(&"A_STATUS", 50, FacilityStatusSummary.Severity.WARNING)
	if not _expect(_facility_status_code(facility_ui) == &"A_STATUS", "同优先级摘要必须按 code 稳定排序。"):
		return false
	source_a.summary = FacilityStatusSummary.new(
		FacilityStatusSummary.WAITING_SUPPLY,
		80,
		FacilityStatusSummary.Severity.WARNING
	)
	if not _expect(_facility_status_code(facility_ui) == FacilityStatusSummary.WAITING_SUPPLY, "聚合器必须选择最高 priority。"):
		return false
	var overlay := STATUS_OVERLAY_SCENE.instantiate() as FacilityStatusOverlay
	add_child(overlay)
	var interactable := MockInteractable.new()
	overlay.show_facility(interactable, facility_ui)
	if not _expect(overlay.visible, "正常设施绑定后应显示顶部状态条。"):
		return false
	if not _expect(
		overlay.get_node("StatusPanel/Margin/RootVBox/IdentityRow/FacilityNameLabel").text == "净水器"
		and overlay.get_node("StatusPanel/Margin/RootVBox/StatusLabel").text == "等待小人补料",
		"Overlay 应显示设施身份和统一状态文本。"
	):
		return false
	if not _expect(
		overlay.get_node("StatusPanel/Margin/RootVBox/PromptLabel").text == "[E] 打开",
		"Overlay 应复用当前交互 prompt。"
	):
		return false
	overlay.clear_facility()
	overlay.free()
	var observed := {"refreshes": 0}
	facility_ui.facility_status_changed.connect(func() -> void: observed["refreshes"] += 1)
	source_a.facility_status_changed.emit()
	if not _expect(observed["refreshes"] == 1, "来源通知必须转发为设施级摘要变化。"):
		return false
	var first := facility_ui.get_facility_status_summary()
	first.code = &"MUTATED"
	var second := facility_ui.get_facility_status_summary()
	if not _expect(second.code == FacilityStatusSummary.WAITING_SUPPLY, "聚合查询不得缓存或返回来源持有的同一对象。"):
		return false
	facility_root.queue_free()
	return true


func _test_overlay_positioner() -> bool:
	var viewport := Rect2(Vector2.ZERO, Vector2(320, 180))
	var panel_size := Vector2(100, 40)
	var centered := WorldOverlayPositioner.calculate_panel_position(Vector2(160, 100), panel_size, viewport)
	if not _expect(centered == Vector2(110, 48), "Overlay 应位于世界锚点正上方。"):
		return false
	var top_left := WorldOverlayPositioner.calculate_panel_position(Vector2.ZERO, panel_size, viewport)
	if not _expect(top_left == Vector2(12, 12), "Overlay 必须限制在视口左上安全边缘。"):
		return false
	var bottom_right := WorldOverlayPositioner.calculate_panel_position(Vector2(999, 999), panel_size, viewport)
	return _expect(bottom_right == Vector2(208, 128), "Overlay 必须限制在视口右下安全边缘。")


func _status_code(processing: ProcessingComp) -> StringName:
	return processing.get_facility_status_summary().code


func _facility_status_code(facility_ui: FacilityUiComp) -> StringName:
	return facility_ui.get_facility_status_summary().code


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
