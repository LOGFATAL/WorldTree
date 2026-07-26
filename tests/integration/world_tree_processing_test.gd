extends Node

# 世界树正式污水输入、同一中央水槽产出和无触媒加工专项测试。

const WORLD_TREE_SCENE := preload("res://scenes/world/root_surface/world_tree_root.tscn")
const ROOT_SURFACE_SCENE := preload("res://scenes/world/root_surface/root_surface_formal.tscn")
const RECIPE_ID: int = 1000


# 验证淡水归零可恢复、满水槽原子失败和 BLOCKED_OUTPUT 保产物。
# 形参：无。
func _ready() -> void:
	var root := WORLD_TREE_SCENE.instantiate()
	add_child(root)
	var ctrl := root.get_node("WorldTreeCtrl") as WorldTreeCtrl
	var input := root.get_node("InputContainer") as ItemContainerComp
	var water := root.get_node("WaterContainer") as ItemContainerComp
	var processing := root.get_node("ProcessingComp") as ProcessingComp

	if not _expect(processing.catalyst_container == null, "世界树无触媒配方不得装配 CatalystContainer。"):
		return
	if not _expect(input.try_add_item(1000, 3), "世界树 input 应该接受污水。"):
		return
	if not _expect(processing.set_selected_recipe(RECIPE_ID).succeeded, "淡水为零时仍应选择净水。"):
		return
	processing._run_auto_check()
	processing._process(processing.active_duration)
	processing._run_auto_check()
	if not _expect(input.get_amount(1000) == 1 and water.get_amount(1001) == 1, "首轮产出后应直接启动并扣除第二轮污水。"):
		return
	if not _expect(processing.set_selected_recipe(0).succeeded, "运行中应该能够选择无。"):
		return
	processing._process(processing.active_duration)
	if not _expect(processing.state == ProcessingComp.State.IDLE, "延迟停止应在当前轮产出后回到 IDLE。"):
		return
	if not _expect(input.get_amount(1000) == 1 and water.get_amount(1001) == 2, "停止不能退款或预扣下一轮污水。"):
		return

	var capacity := _get_water_capacity(ctrl)
	if not _expect(water.try_add_item(1001, capacity - water.get_amount(1001)), "测试应该填满中央水槽。"):
		return
	var input_before := input.get_amount(1000)
	if not _expect(processing.set_selected_recipe(RECIPE_ID).succeeded, "腾出空间测试应该重新选择净水。"):
		return
	processing._run_auto_check()
	var waiting_without_input := processing.state == ProcessingComp.State.WAITING_OUTPUT
	waiting_without_input = waiting_without_input and input.get_amount(1000) == input_before
	if not _expect(waiting_without_input, "满水槽应等待且不能扣除污水。"):
		return
	if not _expect(water.try_remove_item(1001, 1), "测试应该腾出一轮产物空间。"):
		return
	processing._run_auto_check()
	if not _expect(processing.state == ProcessingComp.State.RUNNING, "腾出空间后应该恢复净水。"):
		return
	if not _expect(water.try_add_item(1001, 1), "运行期间应该允许其他逻辑占满中央水槽。"):
		return
	processing._process(processing.active_duration)
	if not _expect(processing.state == ProcessingComp.State.BLOCKED_OUTPUT, "计时结束时水槽满应进入 BLOCKED_OUTPUT。"):
		return
	processing.set_selected_recipe(0)
	if not _expect(water.try_remove_item(1001, 1), "测试应该释放阻塞产物空间。"):
		return
	processing._process(0.0)
	processing._run_auto_check()
	var blocked_completed := processing.state == ProcessingComp.State.IDLE and water.get_amount(1001) == capacity
	if not _expect(blocked_completed, "阻塞产物应完整进入同一水槽后停止。"):
		return

	root.free()
	var root_surface := ROOT_SURFACE_SCENE.instantiate()
	add_child(root_surface)
	var old_content_removed := not root_surface.has_node("Interactables/SimplePurifier01")
	old_content_removed = old_content_removed and not root_surface.has_node("Interactables/RootWaterPurifierRuin01")
	if not _expect(old_content_removed, "正式地表不得继续实例化正常或破损净水器。"):
		return
	root_surface.free()
	print("[WorldTreeTest] world tree processing passed")
	get_tree().quit(0)


# 返回当前世界树等级的中央水槽容量。
# ctrl：正式世界树控制器。
func _get_water_capacity(ctrl: WorldTreeCtrl) -> int:
	var slot := ConfigDb.facility.get_storage_slot(ctrl.facility_comp.facility_id, ctrl.get_current_level(), &"water", 0)
	assert(slot != null, "WorldTreeProcessingTest：缺少世界树 water 配置。")
	return slot.max_stack if slot.max_stack > 0 else ConfigDb.item.get_max_stack(WorldTreeCtrl.WATER_ITEM_ID)


# 验证测试条件，失败时结束测试。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
