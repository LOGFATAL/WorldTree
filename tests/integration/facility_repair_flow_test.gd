extends Node

# Level 0 设施修复领域事务、交互 Handler、UI 路由和生命周期集成测试。

# 测试设施和物品使用的内存配置 ID。
const TEST_FACILITY_ID: int = 11999
const TEST_COST_ITEM_A: int = 990101
const TEST_COST_ITEM_B: int = 990102

# 测试使用的破损设施、玩家和正式 UI 场景。
const BROKEN_FACILITY_SCENE: PackedScene = preload("res://tests/fixtures/test_broken_facility.tscn")
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")
const INTERACTION_PROMPT_SCENE: PackedScene = preload("res://scenes/ui/interaction_prompt.tscn")
const REPAIR_OVERLAY_SCENE: PackedScene = preload("res://scenes/ui/repair_overlay.tscn")
const FACILITY_STATUS_OVERLAY_SCENE: PackedScene = preload("res://scenes/ui/facility/facility_status_overlay.tscn")

# 测试前 ConfigDb 使用的正式仓库。
var _previous_facility_repo: FacilityConfigRepo = null
var _previous_item_repo: ItemConfigRepo = null
var _previous_interaction_repo: InteractionConfigRepo = null

# 为每个测试设施生成不同的实例 ID。
var _fixture_index: int = 0

# 当前测试观察到的修复交互返回结果。
var _repair_request_results: Array[SystemResult] = []


# 安装内存配置并依次执行领域、UI、原子性和生命周期验收。
# 形参：无。
func _ready() -> void:
	get_window().size = Vector2i(1024, 576)
	_install_test_config()
	var passed := await _run_all_tests()
	_restore_config()

	if passed:
		print("[WorldTreeTest] facility repair flow passed")
		get_tree().quit(0)
	else:
		get_tree().quit(1)


# 运行 WT-001 的全部集成场景。
# 形参：无。
func _run_all_tests() -> bool:
	if not _test_level_zero_and_direct_level_one():
		return false
	if not _test_multi_binder_preflight_is_atomic():
		return false
	if not _test_nonempty_invalid_binder_preflight_is_atomic():
		return false
	if not await _test_overlay_target_exit_cleanup():
		return false
	return await _test_complete_repair_flow()


# 验证 Lv0 合法、相同等级不发信号，以及直接 Lv1 场景正确初始化。
# 形参：无。
func _test_level_zero_and_direct_level_one() -> bool:
	var broken := _make_fixture(0)
	var broken_facility := broken.get_node("FacilityComp") as FacilityComp
	var broken_repair := broken.get_node("FacilityRepairComp") as FacilityRepairComp
	var broken_interactable := broken.get_node("MainInteractable") as InteractableComp
	var level_changes: Array[Vector2i] = []
	broken_facility.level_changed.connect(func(previous: int, current: int) -> void:
		level_changes.append(Vector2i(previous, current))
	)

	if not _expect(broken_facility.is_valid_facility(), "level = 0 应该是合法设施身份。"):
		return false
	if not _expect(broken_repair.broken_visual.visible and not broken_repair.active_visual.visible, "Lv0 应该只显示破损视觉。"):
		return false
	if not _expect(
		broken_interactable.slot == &"repair" and broken_interactable.action_target == broken_repair,
		"Lv0 应该路由到 repair 和 FacilityRepairComp。"
	):
		return false
	broken_facility.set_level(0)
	if not _expect(level_changes.is_empty(), "重复设置相同等级不能发送 level_changed。"):
		return false
	broken.free()

	var active := _make_fixture(1)
	var active_repair := active.get_node("FacilityRepairComp") as FacilityRepairComp
	var active_interactable := active.get_node("MainInteractable") as InteractableComp
	var input := active.get_node("InputContainer") as ItemContainerComp
	if not _expect(not active_repair.broken_visual.visible and active_repair.active_visual.visible, "直接 Lv1 场景应该显示正式视觉。"):
		return false
	if not _expect(
		active_interactable.slot == &"main"
		and active_interactable.action_target == active.get_node("MainActionTarget"),
		"直接 Lv1 场景应该使用 main 交互。"
	):
		return false
	if not _expect(
		input.can_add_item(TEST_COST_ITEM_A, 5) and not input.can_add_item(TEST_COST_ITEM_A, 6),
		"直接 Lv1 场景应该应用 input storage 配置。"
	):
		return false
	active.free()
	return true


# 验证任意 Binder 配置缺失时不会扣材料或提前修改其他容器。
# 形参：无。
func _test_multi_binder_preflight_is_atomic() -> bool:
	var fixture := _make_fixture(0)
	var facility := fixture.get_node("FacilityComp") as FacilityComp
	var repair := fixture.get_node("FacilityRepairComp") as FacilityRepairComp
	var input := fixture.get_node("InputContainer") as ItemContainerComp
	var player_items := ItemContainerComp.new()
	player_items.initial_slot_count = 4
	add_child(player_items)
	player_items.try_add_item(TEST_COST_ITEM_A, 3)
	player_items.try_add_item(TEST_COST_ITEM_B, 1)

	var missing_binder := FacilityStorageBinder.new()
	missing_binder.facility_comp = facility
	missing_binder.storage_key = &"missing"
	missing_binder.container = ItemContainerComp.new()
	fixture.add_child(missing_binder.container)
	fixture.add_child(missing_binder)
	repair.storage_binders.append(missing_binder)

	var result := repair.try_repair(player_items)
	if not _expect(not result.succeeded, "任意 Binder 配置缺失时修复必须失败。"):
		return false
	if not _expect(
		player_items.get_amount(TEST_COST_ITEM_A) == 3 and player_items.get_amount(TEST_COST_ITEM_B) == 1,
		"Binder 预检失败不能扣除玩家材料。"
	):
		return false
	if not _expect(facility.level == 0 and input.get_total_amount() == 0, "Binder 预检失败不能修改等级或已存在容器。"):
		return false

	player_items.free()
	fixture.free()
	return true


# 验证非空但 slot_id 非连续的存储配置会在扣料前被完整预检拒绝。
# 形参：无。
func _test_nonempty_invalid_binder_preflight_is_atomic() -> bool:
	var invalid_storage_keys: Array[StringName] = [&"invalid_null", &"invalid_nonzero", &"invalid_gap"]
	for storage_key: StringName in invalid_storage_keys:
		if not _test_invalid_binder_case(storage_key):
			return false
	return true


# 验证一种非法非空存储配置不会产生任何修复事务副作用。
# storage_key：当前内存配置中准备验证的非法存储组键。
func _test_invalid_binder_case(storage_key: StringName) -> bool:
	var fixture := _make_fixture(0)
	var facility := fixture.get_node("FacilityComp") as FacilityComp
	var repair := fixture.get_node("FacilityRepairComp") as FacilityRepairComp
	var interactable := fixture.get_node("MainInteractable") as InteractableComp
	var input := fixture.get_node("InputContainer") as ItemContainerComp
	var output := fixture.get_node("OutputContainer") as ItemContainerComp
	var player_items := ItemContainerComp.new()
	player_items.initial_slot_count = 4
	add_child(player_items)
	var costs := repair.get_repair_costs()
	if not _expect(player_items.try_add_items(costs), "%s 测试应该能够加入完整修复材料。" % storage_key):
		return false

	var invalid_container := ItemContainerComp.new()
	invalid_container.name = "InvalidContainer"
	fixture.add_child(invalid_container)
	var invalid_binder := FacilityStorageBinder.new()
	invalid_binder.name = "InvalidStorageBinder"
	invalid_binder.facility_comp = facility
	invalid_binder.storage_key = storage_key
	invalid_binder.container = invalid_container
	fixture.add_child(invalid_binder)
	repair.storage_binders.append(invalid_binder)

	var inventory_before := player_items.get_all_item_amounts()
	var result := repair.try_repair(player_items)
	if not _expect(not result.succeeded, "%s 非法存储配置必须阻止设施修复。" % storage_key):
		return false
	if not _expect(player_items.get_all_item_amounts() == inventory_before, "%s 不能扣除任何修复材料。" % storage_key):
		return false
	var facility_unchanged := facility.level == 0 and repair.broken_visual.visible and not repair.active_visual.visible
	facility_unchanged = facility_unchanged and interactable.slot == &"repair" and interactable.action_target == repair
	var containers_unchanged := input.get_total_amount() == 0 and output.get_total_amount() == 0
	containers_unchanged = containers_unchanged and invalid_container.get_total_amount() == 0
	if not _expect(facility_unchanged and containers_unchanged, "%s 不能修改设施或容器状态。" % storage_key):
		return false

	player_items.free()
	fixture.free()
	return true


# 验证 Overlay 显示期间目标销毁会完整解绑并隐藏。
# 形参：无。
func _test_overlay_target_exit_cleanup() -> bool:
	var player := PLAYER_SCENE.instantiate() as PlayerCtrl
	add_child(player)
	var fixture := _make_fixture(0)
	var overlay := REPAIR_OVERLAY_SCENE.instantiate() as RepairOverlay
	add_child(overlay)
	overlay.show_repair(
		fixture.get_node("MainInteractable") as InteractableComp,
		fixture.get_node("FacilityRepairComp") as FacilityRepairComp,
		player
	)
	if not _expect(overlay.visible, "绑定破损目标后 RepairOverlay 应该显示。"):
		return false

	fixture.queue_free()
	await get_tree().process_frame
	if not _expect(not overlay.visible, "目标退出场景树后 RepairOverlay 应该隐藏。"):
		return false

	overlay.free()
	player.free()
	return true


# 验证材料刷新、模态隐藏、按钮交互、事务顺序、重复请求和成功后提示路由。
# 形参：无。
func _test_complete_repair_flow() -> bool:
	_reset_ui_state()
	_repair_request_results.clear()
	InteractionService.interaction_request_finished.connect(_on_interaction_request_finished)

	var player := PLAYER_SCENE.instantiate() as PlayerCtrl
	add_child(player)
	var interactor := player.get_node("InteractionDetector") as PlayerInteractor
	var player_items := player.item_container
	var fixture := _make_fixture(0)
	fixture.position = Vector2(120, 120)
	var farther_fixture := _make_fixture(0)
	farther_fixture.position = Vector2(240, 120)
	var facility := fixture.get_node("FacilityComp") as FacilityComp
	var repair := fixture.get_node("FacilityRepairComp") as FacilityRepairComp
	var interactable := fixture.get_node("MainInteractable") as InteractableComp
	var farther_interactable := farther_fixture.get_node("MainInteractable") as InteractableComp
	var farther_facility := farther_fixture.get_node("FacilityComp") as FacilityComp
	var input := fixture.get_node("InputContainer") as ItemContainerComp
	var output := fixture.get_node("OutputContainer") as ItemContainerComp
	var prompt := INTERACTION_PROMPT_SCENE.instantiate() as InteractionPromptCtrl
	add_child(prompt)
	var overlay := REPAIR_OVERLAY_SCENE.instantiate() as RepairOverlay
	add_child(overlay)
	var status_overlay := FACILITY_STATUS_OVERLAY_SCENE.instantiate() as FacilityStatusOverlay
	add_child(status_overlay)
	var ui_ctrl := InteractionUiCtrl.new()
	ui_ctrl.player_interactor = interactor
	ui_ctrl.interaction_prompt = prompt
	ui_ctrl.repair_overlay = overlay
	ui_ctrl.facility_status_overlay = status_overlay
	add_child(ui_ctrl)

	interactor._on_area_entered(farther_interactable)
	interactor._on_area_entered(interactable)
	await get_tree().process_frame
	await get_tree().process_frame
	if not _expect(overlay.visible and not prompt.visible, "最近目标为 Lv0 时应该只显示 RepairOverlay。"):
		return false
	interactable.enabled = false
	var switched_to_farther: bool = overlay.get("_interactable") == farther_interactable and overlay.visible
	if not _expect(switched_to_farther, "近修复目标禁用后 Overlay 应该立即切换到远目标。"):
		return false
	interactable.enabled = true
	if not _expect(overlay.get("_interactable") == interactable and overlay.visible, "近修复目标恢复后 Overlay 应该立即切回近目标。"):
		return false
	var repair_panel := overlay.get_node("RepairPanel") as PanelContainer
	var viewport_size := overlay.get_viewport_rect().size
	if not _expect(
		repair_panel.position.x >= RepairOverlay.VIEWPORT_MARGIN
		and repair_panel.position.y >= RepairOverlay.VIEWPORT_MARGIN
		and repair_panel.position.x + repair_panel.size.x <= viewport_size.x - RepairOverlay.VIEWPORT_MARGIN
		and repair_panel.position.y + repair_panel.size.y <= viewport_size.y - RepairOverlay.VIEWPORT_MARGIN,
		"RepairOverlay 在 1024x576 视口中不能越出安全边距：position=%s size=%s viewport=%s。"
		% [repair_panel.position, repair_panel.size, viewport_size]
	):
		return false
	var requirement_list := overlay.get_node("RepairPanel/PanelMargin/RootVBox/RequirementList") as VBoxContainer
	var repair_button := overlay.get_node("RepairPanel/PanelMargin/RootVBox/RepairButton") as Button
	if not _expect(requirement_list.get_child_count() == 2 and repair_button.disabled, "Overlay 应显示两种汇总材料，并在材料不足时禁用按钮。"):
		return false
	if not _expect(not repair.can_repair(player_items).succeeded and facility.level == 0, "材料不足预检必须无副作用。"):
		return false

	if not _expect(UiStateService.open_player_panel(player).succeeded, "测试应该能够打开玩家面板模态状态。"):
		return false
	if not _expect(not overlay.visible and not prompt.visible, "模态面板打开时应该隐藏全部交互 UI。"):
		return false
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.PLAYER_PANEL).succeeded, "测试应该能够关闭玩家面板模态状态。"):
		return false
	if not _expect(overlay.visible, "模态面板关闭后应该恢复当前破损目标 Overlay。"):
		return false

	player_items.try_add_item(TEST_COST_ITEM_A, 3)
	player_items.try_add_item(TEST_COST_ITEM_B, 1)
	if not _expect(not repair_button.disabled, "材料刚好满足时修复按钮应该启用。"):
		return false

	var level_observation := {
		"count": 0,
		"state_ready": false,
	}
	var callback_observation := {"player": false, "storage": false, "level": false, "completed": false}
	var reentry_blocked := {"player": false, "storage": false, "level": false, "completed": false}
	player_items.item_amount_changed.connect(func(_item_id: int, _previous: int, _current: int) -> void:
		if callback_observation["player"]:
			return
		callback_observation["player"] = facility.level == 1 and input.get_slot_count() == 2
		callback_observation["player"] = callback_observation["player"] and interactable.action_target != repair
		reentry_blocked["player"] = not repair.try_repair(player_items).succeeded
	)
	input.slot_count_changed.connect(func(previous_count: int, current_count: int) -> void:
		callback_observation["storage"] = previous_count == 1 and current_count == 2 and facility.level == 1
		reentry_blocked["storage"] = not repair.try_repair(player_items).succeeded
	)
	facility.level_changed.connect(func(previous: int, current: int) -> void:
		level_observation["count"] += 1
		level_observation["state_ready"] = (
			previous == 0
			and current == 1
			and repair.active_visual.visible
			and not repair.broken_visual.visible
			and interactable.slot == &"main"
			and interactable.action_target == fixture.get_node("MainActionTarget")
			and input.can_add_item(TEST_COST_ITEM_A, 5)
			and not input.can_add_item(TEST_COST_ITEM_A, 6)
			and output.can_add_item(TEST_COST_ITEM_B, 7)
			and not output.can_add_item(TEST_COST_ITEM_B, 8)
		)
		callback_observation["level"] = level_observation["state_ready"]
		reentry_blocked["level"] = not repair.try_repair(player_items).succeeded
	)
	repair.repair_completed.connect(func(previous: int, current: int) -> void:
		callback_observation["completed"] = previous == 0 and current == 1 and facility.level == 1
		callback_observation["completed"] = callback_observation["completed"] and player_items.get_total_amount() == 0
		reentry_blocked["completed"] = not repair.try_repair(player_items).succeeded
	)

	var stale_ctx := InteractionCtx.new(
		player,
		interactable,
		repair,
		facility,
		facility.get_interaction_object_id(),
		facility.get_interaction_instance_id(),
		&"repair",
		GlobalConfig.InteractCmd.PRIMARY
	)
	repair_button.pressed.emit()
	if not _expect(
		facility.level == 1 and level_observation["count"] == 1 and level_observation["state_ready"],
		"修复提交必须在 level_changed 前完成全部派生状态。"
	):
		return false
	if not _expect(
		player_items.get_amount(TEST_COST_ITEM_A) == 0 and player_items.get_amount(TEST_COST_ITEM_B) == 0,
		"修复成功应该一次性扣除全部汇总材料。"
	):
		return false
	if not _expect(callback_observation.values().all(func(value: bool) -> bool: return value), "修复全部回调必须观察到最终状态。"):
		return false
	if not _expect(reentry_blocked.values().all(func(value: bool) -> bool: return value), "修复全部回调内必须拒绝同领域命令重入。"):
		return false
	if not _expect(not overlay.visible and prompt.visible and prompt.text == "打开", "修复成功后同一目标应该重新路由为 main 普通提示。"):
		return false
	if not _expect(farther_facility.level == 0, "多个目标重叠时修复最近目标不能修改更远设施。"):
		return false
	if not _expect(
		_repair_request_results.size() == 1 and _repair_request_results[0].succeeded,
		"修复按钮必须通过 InteractionService 完成一次 REPAIR。"
	):
		return false

	var repeated := InteractionService.execute(stale_ctx)
	if not _expect(not repeated.succeeded and level_observation["count"] == 1, "重复的旧修复请求不能再次提交等级。"):
		return false
	if not _expect(_repair_request_results.size() == 2 and not _repair_request_results[1].succeeded, "重复修复请求应该返回一次明确失败。"):
		return false

	interactor._on_area_exited(interactable)
	if not _expect(overlay.visible and not prompt.visible, "离开最近目标后应该切换到仍在范围内的更远破损目标。"):
		return false
	interactor._on_area_exited(farther_interactable)
	if not _expect(not overlay.visible and not prompt.visible, "离开全部交互范围后应该隐藏交互 UI。"):
		return false

	InteractionService.interaction_request_finished.disconnect(_on_interaction_request_finished)
	ui_ctrl.free()
	overlay.free()
	status_overlay.free()
	prompt.free()
	fixture.free()
	farther_fixture.free()
	player.free()
	return true


# 创建并加入一座指定初始等级的测试设施。
# level_value：设施进入场景树前使用的等级。
func _make_fixture(level_value: int) -> Node2D:
	_fixture_index += 1
	var fixture := BROKEN_FACILITY_SCENE.instantiate() as Node2D
	var facility := fixture.get_node("FacilityComp") as FacilityComp
	facility.level = level_value
	facility.instance_id = StringName("test_broken_facility_%04d" % _fixture_index)
	add_child(fixture)
	return fixture


# 使用内存 JSON 结构替换设施与物品仓库。
# 形参：无。
func _install_test_config() -> void:
	_previous_facility_repo = ConfigDb.facility
	_previous_item_repo = ConfigDb.item
	_previous_interaction_repo = ConfigDb.interaction

	var table_data := {
		"common_tbitem": [
			{"id": TEST_COST_ITEM_A, "desc": "测试材料甲", "type": GlobalConfig.ItemType.MATERIAL, "max_stack": 20, "notes": ""},
			{"id": TEST_COST_ITEM_B, "desc": "测试材料乙", "type": GlobalConfig.ItemType.MATERIAL, "max_stack": 20, "notes": ""},
		],
		"common_tbrecipe": [],
		"building_tbcatalog": [
			{
				"id": TEST_FACILITY_ID,
				"key": "test_broken_facility",
				"name": "测试破损设施",
				"desc": "",
			},
		],
		"building_tbcomp": [],
		"building_tbupgrade": [
			{"id": TEST_FACILITY_ID, "info": [[1, {"conds": [
				{
					"target_id": TEST_COST_ITEM_A,
					"target_value": 1,
					"opt": GlobalConfig.CondOpt.CONSUME,
					"type": GlobalConfig.CondType.ITEM,
				},
				{
					"target_id": TEST_COST_ITEM_A,
					"target_value": 2,
					"opt": GlobalConfig.CondOpt.CONSUME,
					"type": GlobalConfig.CondType.ITEM,
				},
				{
					"target_id": TEST_COST_ITEM_B,
					"target_value": 1,
					"opt": GlobalConfig.CondOpt.CONSUME,
					"type": GlobalConfig.CondType.ITEM,
				},
			]}]], "desc": ""},
		],
		"building_tbstorage": [
			{"id": TEST_FACILITY_ID, "info": [[1, {"storages": [
				["input", {"slots": [
					{"slot_id": 0, "max_stack": 5, "item_ids": [TEST_COST_ITEM_A], "item_types": []},
					{"slot_id": 1, "max_stack": 1, "item_ids": [TEST_COST_ITEM_B], "item_types": []},
				]}],
				["output", {"slots": [{"slot_id": 0, "max_stack": 7, "item_ids": [TEST_COST_ITEM_B], "item_types": []}]}],
				["invalid_null", {"slots": [{"slot_id": 0, "max_stack": 5, "item_ids": [TEST_COST_ITEM_A], "item_types": []}]}],
				["invalid_nonzero", {"slots": [{"slot_id": 1, "max_stack": 5, "item_ids": [TEST_COST_ITEM_A], "item_types": []}]}],
				["invalid_gap", {"slots": [
					{"slot_id": 0, "max_stack": 5, "item_ids": [TEST_COST_ITEM_A], "item_types": []},
					{"slot_id": 2, "max_stack": 5, "item_ids": [TEST_COST_ITEM_A], "item_types": []},
				]}],
			]}]]},
		],
		"world_tbinteraction": [
			{"id": TEST_FACILITY_ID, "bindings": [
				[
					"repair",
					{"slots": [[GlobalConfig.InteractCmd.PRIMARY, {
						"action": GlobalConfig.InteractAct.REPAIR,
						"prompt": "修复",
					}]]},
				],
				[
					"main",
					{"slots": [[GlobalConfig.InteractCmd.PRIMARY, {
						"action": GlobalConfig.InteractAct.OPEN,
						"prompt": "打开",
					}]]},
				],
			]},
		],
		"building_tbprocessing": [],
	}
	var tables := GlobalConfig.ConfigTables.new(func(table_name: String) -> Variant:
		return table_data.get(table_name, [])
	)
	ConfigDb.facility = FacilityConfigRepo.new(tables)
	ConfigDb.item = ItemConfigRepo.new(tables.TbItem)
	ConfigDb.interaction = InteractionConfigRepo.new(tables.TbInteraction)
	ConfigDb.facility.get_storage_slots(TEST_FACILITY_ID, 1, &"invalid_null").append(null)


# 恢复测试前 ConfigDb 使用的正式仓库。
# 形参：无。
func _restore_config() -> void:
	ConfigDb.facility = _previous_facility_repo
	ConfigDb.item = _previous_item_repo
	ConfigDb.interaction = _previous_interaction_repo


# 记录当前测试设施的修复交互返回结果。
# ctx：刚刚完成的交互上下文。
# result：Handler 返回结果。
func _on_interaction_request_finished(ctx: InteractionCtx, result: SystemResult) -> void:
	if ctx.object_id == TEST_FACILITY_ID and ctx.act == GlobalConfig.InteractAct.REPAIR:
		_repair_request_results.append(result)


# 把测试开始前残留的模态状态恢复为 NONE。
# 形参：无。
func _reset_ui_state() -> void:
	if not UiStateService.is_modal_open():
		return
	var result := UiStateService.commit_close(UiStateService.active_modal)
	assert(result.succeeded, "FacilityRepairFlowTest：测试初始化时清理模态状态失败。")


# 验证测试条件并输出失败说明。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	return false
