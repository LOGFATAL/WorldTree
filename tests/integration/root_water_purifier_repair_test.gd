extends Node

# 通用破损设施的修复事务、视觉切换和连续加工集成测试。

# 测试直接实例化的正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 测试专用正常与破损加工设施场景；两者不再属于正式地表内容。
const SIMPLE_PURIFIER_SCENE := preload("res://scenes/interactables/simple_purifier.tscn")
const BROKEN_PURIFIER_SCENE := preload("res://scenes/interactables/root_water_purifier.tscn")

# 正式污水净化配方 ID。
const RECIPE_ID: int = 1000


# 场景就绪后验证正式第二台净水器从破损到连续加工的完整链路。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在正式修复测试开始前完成加载。"):
		return
	_reset_ui_state()

	var main := MAIN_SCENE.instantiate()
	_install_test_facilities(main)
	add_child(main)
	await get_tree().process_frame
	var root_surface := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl

	if not _test_scene_contract(root_surface):
		return
	if not _test_repair_and_processing(root_surface, player, main):
		return

	print("[WorldTreeTest] generic facility repair and processing passed")
	get_tree().quit(0)


# 在 Main 入树前安装并登记两台通用测试设施。
# main：尚未加入 SceneTree 的 Main 实例。
func _install_test_facilities(main: Node) -> void:
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var interactables := region.get_node("Interactables")
	var normal := SIMPLE_PURIFIER_SCENE.instantiate() as Node2D
	normal.name = "SimplePurifier01"
	normal.position = Vector2(640, 512)
	interactables.add_child(normal)
	region.region_save_ctrl.facilities.append(normal.get_node("FacilitySaveComp") as FacilitySaveComp)
	var broken := BROKEN_PURIFIER_SCENE.instantiate() as Node2D
	broken.name = "RootWaterPurifierRuin01"
	broken.position = Vector2(384, 640)
	interactables.add_child(broken)
	region.region_save_ctrl.facilities.append(broken.get_node("FacilitySaveComp") as FacilitySaveComp)


# 验证原净水器、破损净水器、地图位置、视觉资源和实例身份。
# root_surface：正式地表区域实例。
func _test_scene_contract(root_surface: RegionCtrl) -> bool:
	var normal := root_surface.get_node("Interactables/SimplePurifier01") as Node2D
	var broken := root_surface.get_node("Interactables/RootWaterPurifierRuin01") as Node2D
	var normal_facility := normal.get_node("FacilityComp") as FacilityComp
	var broken_facility := broken.get_node("FacilityComp") as FacilityComp
	var broken_visual := broken.get_node("Visuals/BrokenVisual") as Sprite2D
	var active_visual := broken.get_node("Visuals/ActiveVisual") as Sprite2D
	var normal_work_point := normal.get_node("FacilityWorkPoint") as WorkPointComp
	var broken_work_point := broken.get_node("FacilityWorkPoint") as WorkPointComp

	if not _expect(normal.position == Vector2(640, 512), "原净水器地图位置不能被修复设施替换。"):
		return false
	if not _expect(broken.position == Vector2(384, 640), "破损净水器应该位于冻结的地表位置。"):
		return false
	if not _expect(normal_facility.facility_id == 11000 and broken_facility.facility_id == 11000, "两座净水器应该共用设施配置。"):
		return false
	if not _expect(normal_facility.instance_id == &"facility_11000_0001", "原净水器实例 ID 必须保持不变。"):
		return false
	if not _expect(broken_facility.instance_id == &"facility_11000_0002", "破损净水器必须使用第二个稳定实例 ID。"):
		return false
	if not _expect(normal_facility.level == 1 and broken_facility.level == 0, "两座净水器的初始等级应该彼此独立。"):
		return false
	if not _expect(broken_visual.visible and not active_visual.visible, "Lv0 净水器应该只显示破损视觉。"):
		return false
	var normal_input := normal.get_node("InputStorageBinder") as FacilityStorageBinder
	var normal_output := normal.get_node("OutputStorageBinder") as FacilityStorageBinder
	var broken_input := broken.get_node("InputStorageBinder") as FacilityStorageBinder
	var broken_output := broken.get_node("OutputStorageBinder") as FacilityStorageBinder
	if not _expect(normal_input.work_point == normal_work_point and normal_output.work_point == normal_work_point,
		"正常净水器 input/output 必须共用单人设施 WorkPoint。"):
		return false
	if not _expect(broken_input.work_point == broken_work_point and broken_output.work_point == broken_work_point,
		"破损净水器修复前后必须保留同一个 WorkPoint。"):
		return false
	var visuals_share_pivot := broken_visual.offset == Vector2(0, -32) and active_visual.offset == Vector2(0, -32)
	if not _expect(visuals_share_pivot, "双视觉应该共用底部中心基准。"):
		return false
	if not _expect(broken_visual.texture.get_size() == Vector2(64, 64), "破损占位图应该保持 64x64。"):
		return false
	return _expect(active_visual.texture.get_size() == Vector2(64, 64), "启用占位图应该保持 64x64。")


# 按当前配置验证材料不足无副作用、精确扣费、状态切换和至少两轮净化。
# root_surface：包含两座正式净水器的地表区域。
# player：支付动态修复成本并执行交互的真实玩家。
# main：持有正式交互 UI、设施面板和公共物品会话的 Main。
func _test_repair_and_processing(root_surface: RegionCtrl, player: PlayerCtrl, main: Node) -> bool:
	var normal := root_surface.get_node("Interactables/SimplePurifier01") as Node2D
	var broken := root_surface.get_node("Interactables/RootWaterPurifierRuin01") as Node2D
	var normal_facility := normal.get_node("FacilityComp") as FacilityComp
	var facility := broken.get_node("FacilityComp") as FacilityComp
	var repair := broken.get_node("FacilityRepairComp") as FacilityRepairComp
	var interactable := broken.get_node("MainInteractable") as InteractableComp
	var input := broken.get_node("InputContainer") as ItemContainerComp
	var output := broken.get_node("OutputContainer") as ItemContainerComp
	var processing := broken.get_node("ProcessingComp") as ProcessingComp
	var facility_ui := broken.get_node("FacilityUiComp")
	var broken_visual := broken.get_node("Visuals/BrokenVisual") as Sprite2D
	var active_visual := broken.get_node("Visuals/ActiveVisual") as Sprite2D
	var costs := repair.get_repair_costs()
	var repair_info := ConfigDb.interaction.get_interact_info(
		11000, &"repair", GlobalConfig.InteractCmd.PRIMARY
	)
	var main_info := ConfigDb.interaction.get_interact_info(11000, &"main", GlobalConfig.InteractCmd.PRIMARY)
	var interactor := player.get_node("InteractionDetector") as PlayerInteractor
	var repair_overlay := main.get_node("UiRoot/RepairOverlay") as RepairOverlay
	var status_overlay := main.get_node("UiRoot/FacilityStatusOverlay") as FacilityStatusOverlay
	var prompt := main.get_node("UiRoot/InteractionPrompt") as InteractionPromptCtrl
	var facility_panel := main.get_node("UiRoot/FacilityPanel") as FacilityPanelCtrl

	if not _expect(not costs.is_empty(), "正式破损净水器必须从当前配置读取到修复成本。"):
		return false
	var has_repair_route := repair_info != null and repair_info.action == GlobalConfig.InteractAct.REPAIR
	if not _expect(has_repair_route, "repair 路由必须解析为 REPAIR。"):
		return false
	if not _expect(main_info != null and main_info.action == GlobalConfig.InteractAct.OPEN, "main 路由必须解析为 OPEN。"):
		return false
	if not _expect(interactable.get_prompt_text() == repair_info.prompt, "Lv0 提示必须使用当前 repair 配置。"):
		return false
	player.global_position = interactable.global_position
	player.velocity = Vector2.ZERO
	interactor._on_area_entered(interactable)
	if not _expect(repair_overlay.visible and not prompt.visible, "正式 Lv0 净水器进入候选后应该显示 RepairOverlay。"):
		return false
	if not _expect(player.item_container.try_add_items(costs), "玩家背包应该能够装入当前修复成本。"):
		return false

	var first_cost := costs[0]
	if not _expect(player.item_container.try_remove_item(first_cost.item_id, 1), "材料不足测试应该减少任一材料一份。"):
		return false
	var before_failure := player.item_container.get_all_item_amounts()
	var failed := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(not failed.succeeded, "任一修复材料不足时正式交互必须失败。"):
		return false
	if not _expect(player.item_container.get_all_item_amounts() == before_failure, "修复失败不能扣除任何玩家材料。"):
		return false
	if not _expect(facility.level == 0 and broken_visual.visible, "修复失败不能改变设施等级或视觉。"):
		return false

	if not _expect(player.item_container.try_add_item(first_cost.item_id, 1), "应该能够补齐刚好满足的修复材料。"):
		return false
	var repair_button := repair_overlay.get_node("RepairPanel/PanelMargin/RootVBox/RepairButton") as Button
	if not _expect(not repair_button.disabled, "刚好满足当前配置成本时正式修复按钮应该启用。"):
		return false
	repair_button.pressed.emit()
	for cost: ItemStack in costs:
		if not _expect(player.item_container.get_amount(cost.item_id) == 0, "修复应该精确扣除当前配置中的全部材料。"):
			return false

	if not _expect(facility.level == 1 and normal_facility.level == 1, "修复只能把第二台净水器提升到 Lv1。"):
		return false
	if not _expect(not broken_visual.visible and active_visual.visible, "修复成功后应该只显示启用视觉。"):
		return false
	if not _expect(interactable.slot == &"main" and interactable.action_target == facility_ui, "修复后应该切换到 main OPEN 目标。"):
		return false
	if not _expect(interactable.get_prompt_text() == main_info.prompt, "修复后提示必须使用当前 main 配置。"):
		return false
	var open_status_ready := not repair_overlay.visible and status_overlay.visible and not prompt.visible
	if not _expect(open_status_ready, "修复完成后应该切换为正式设施状态条。"):
		return false
	var expected_input_slots := ConfigDb.facility.get_storage_slots(11000, 1, &"input").size()
	if not _expect(input.get_slot_count() == expected_input_slots, "修复后应该应用 Lv1 输入仓配置。"):
		return false
	var expected_output_slots := ConfigDb.facility.get_storage_slots(11000, 1, &"output").size()
	if not _expect(output.get_slot_count() == expected_output_slots, "修复后应该应用 Lv1 输出仓配置。"):
		return false

	var cycle_inputs := _build_cycle_items(false)
	var cycle_outputs := _build_cycle_items(true)
	if not _expect(input.try_add_items(_multiply_items(cycle_inputs, 2)), "修复后的输入仓应该接受两轮正式原料。"):
		return false
	if not _expect(interactor.try_interact(), "修复后的同一交互目标应该通过 PlayerInteractor 执行 OPEN。"):
		return false
	var panel_opened := facility_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.FACILITY
	if not _expect(panel_opened, "OPEN 应该显示正式 FacilityPanel。"):
		return false
	var detail_host := facility_panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	var detail_ready := detail_host.get_child_count() == 1 and detail_host.get_child(0) is ProcessingView
	if not _expect(detail_ready, "FacilityPanel 应该创建正式 ProcessingView。"):
		return false
	var processing_view := detail_host.get_child(0) as ProcessingView
	var recipe_option := processing_view.get_node("RecipeRow/RecipeOption") as OptionButton
	var observed := {"cycles": 0}
	processing.cycle_completed.connect(func(_recipe_id: int) -> void: observed["cycles"] += 1)
	recipe_option.item_selected.emit(1)
	processing._run_auto_check()
	if not _expect(processing.state == ProcessingComp.State.RUNNING, "ProcessingView 选择应该启动自动 ProcessingComp。"):
		return false
	processing._process(processing.active_duration)
	processing._run_auto_check()
	processing._process(processing.active_duration)
	processing._run_auto_check()
	if not _expect(observed["cycles"] == 2, "修复后的净水器应该至少连续完成两轮加工。"):
		return false
	if not _expect(processing.state == ProcessingComp.State.IDLE, "两轮原料耗尽后应该正常停止。"):
		return false
	if not _expect(_contains_items(output, _multiply_items(cycle_outputs, 2)), "输出仓应该收到两轮完整产物。"):
		return false
	return _expect(facility_panel.try_close_panel().succeeded, "正式修复加工链完成后应该能够安全关闭设施面板。")


# 按正式配方和设施批量倍率构建一轮输入或输出物品。
# outputs：true 构建产物，false 构建原料。
func _build_cycle_items(outputs: bool) -> Array[ItemStack]:
	var recipe := ConfigDb.recipe.get_recipe(RECIPE_ID)
	var recipe_info := ConfigDb.facility.get_processing_recipe(11000, 1, RECIPE_ID)
	assert(recipe != null and recipe_info != null, "RootWaterPurifierRepairTest：正式加工配置缺失。")
	var pairs: Array[GlobalConfig.ItemPair] = recipe.outputs if outputs else recipe.inputs
	var result: Array[ItemStack] = []
	for pair: GlobalConfig.ItemPair in pairs:
		result.append(ItemStack.new(pair.id, pair.amount * recipe_info.batch_size))
	return result


# 把一轮物品快照扩展为指定轮数。
# items：单轮物品快照。
# multiplier：需要合并的轮数。
func _multiply_items(items: Array[ItemStack], multiplier: int) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: ItemStack in items:
		result.append(ItemStack.new(item.item_id, item.amount * multiplier))
	return result


# 判断容器是否至少包含给定物品快照。
# container：准备检查的容器。
# items：需要存在的物品和数量。
func _contains_items(container: ItemContainerComp, items: Array[ItemStack]) -> bool:
	for item: ItemStack in items:
		if not container.has_item(item.item_id, item.amount):
			return false
	return true


# 把测试开始前残留的模态状态恢复为 NONE。
# 形参：无。
func _reset_ui_state() -> void:
	if UiStateService.is_modal_open():
		var result := UiStateService.commit_close(UiStateService.active_modal)
		assert(result.succeeded, "RootWaterPurifierRepairTest：清理模态状态失败。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
