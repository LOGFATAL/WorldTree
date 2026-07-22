extends Node

# PlayerCollectCtrl 状态机专项集成测试。
# 它验证重复请求阻断、取消路径、完成时原子性和按住 E 连续采集。

# 测试使用的玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")

# 测试使用的污水池场景。
const POLLUTED_POOL_SCENE: PackedScene = preload("res://scenes/world/resources/polluted_pool.tscn")

# 测试使用的正式区域掉落合同。
const ROOT_SURFACE_SCENE: PackedScene = preload("res://scenes/world/root_surface/root_surface_formal.tscn")


# 场景就绪后依次执行全部采集状态机验收。
# 形参：无。
func _ready() -> void:
	if not _test_repeated_request_blocked():
		return
	if not _test_movement_cancellation():
		return
	if not _test_modal_cancellation():
		return
	if not _test_target_invalidation():
		return
	if not _test_disabled_target_cancellation():
		return
	if not _test_destroyed_target_cancellation():
		return
	if not _test_completion_capacity_change():
		return
	if not await _test_nearer_target_does_not_replace_lock():
		return
	if not await _test_held_continuous_collection():
		return

	print("[WorldTreeTest] collect ctrl passed")
	get_tree().quit(0)


# 验证采集中再次请求交互不会重入或切换动作。
# 形参：无。
func _test_repeated_request_blocked() -> bool:
	var fixture := _create_fixture()
	var interactor := fixture["interactor"] as PlayerInteractor
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var duration: float = fixture["duration"]

	if not _expect(interactor.try_interact(), "第一次世界交互应该启动采集。"):
		return false
	if not _expect(collect_ctrl.is_collecting(), "第一次交互后应该处于采集中。"):
		return false
	if not _expect(not interactor.try_interact(), "采集中再次交互应该被静默阻断。"):
		return false

	collect_ctrl._physics_process(duration)
	_dispose_fixture(fixture)
	return true


# 验证玩家开始移动时立即取消当前轮且不产生物品。
# 形参：无。
func _test_movement_cancellation() -> bool:
	var fixture := _create_fixture()
	var player := fixture["player"] as PlayerCtrl
	var container := fixture["container"] as ItemContainerComp
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var progress_view := player.get_node("HarvestProgressView") as HarvestProgressView
	var output_item_id: int = fixture["output_item_id"]

	if not _expect(_start_collection(fixture).succeeded, "移动取消测试应该成功开始采集。"):
		return false
	player.movement_started.emit()
	if not _expect(not collect_ctrl.is_collecting() and container.get_amount(output_item_id) == 0, "移动取消后必须回到空闲且不产出。"):
		return false
	if not _expect(not progress_view.visible, "移动取消后采集进度条应该隐藏。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "采集已取消。", "移动取消应该显示明确反馈。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证打开模态界面会取消当前轮采集。
# 形参：无。
func _test_modal_cancellation() -> bool:
	var fixture := _create_fixture()
	var player := fixture["player"] as PlayerCtrl
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var progress_view := player.get_node("HarvestProgressView") as HarvestProgressView

	if not _expect(_start_collection(fixture).succeeded, "模态取消测试应该成功开始采集。"):
		return false
	if not _expect(UiStateService.open_player_panel(player).succeeded, "测试应该能够打开玩家面板状态。"):
		return false
	if not _expect(not collect_ctrl.is_collecting(), "模态界面打开后采集应该立即取消。"):
		return false
	if not _expect(not progress_view.visible, "模态界面取消采集后进度条应该隐藏。"):
		return false
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.PLAYER_PANEL).succeeded, "测试结束后应该关闭玩家面板状态。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证原锁定目标离开交互范围后取消当前轮。
# 形参：无。
func _test_target_invalidation() -> bool:
	var fixture := _create_fixture()
	var interactable := fixture["interactable"] as Area2D
	var interactor := fixture["interactor"] as PlayerInteractor
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var player := fixture["player"] as PlayerCtrl
	var progress_view := player.get_node("HarvestProgressView") as HarvestProgressView

	if not _expect(_start_collection(fixture).succeeded, "目标失效测试应该成功开始采集。"):
		return false
	interactor._on_area_exited(interactable)
	collect_ctrl._physics_process(0.1)
	if not _expect(not collect_ctrl.is_collecting(), "锁定目标离开范围后采集应该取消。"):
		return false
	if not _expect(not progress_view.visible, "目标离开范围后采集进度条应该隐藏。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "采集目标已失效。", "目标失效应该显示明确反馈。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证锁定目标被禁用后取消当前轮。
# 形参：无。
func _test_disabled_target_cancellation() -> bool:
	var fixture := _create_fixture()
	var interactable := fixture["interactable"] as InteractableComp
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl

	if not _expect(_start_collection(fixture).succeeded, "目标禁用测试应该成功开始采集。"):
		return false
	interactable.enabled = false
	collect_ctrl._physics_process(0.1)
	if not _expect(not collect_ctrl.is_collecting(), "锁定目标被禁用后采集应该取消。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "采集目标已失效。", "目标禁用应该显示目标失效反馈。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证锁定目标被销毁后取消当前轮。
# 形参：无。
func _test_destroyed_target_cancellation() -> bool:
	var fixture := _create_fixture()
	var interactable := fixture["interactable"] as InteractableComp
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl

	if not _expect(_start_collection(fixture).succeeded, "目标销毁测试应该成功开始采集。"):
		return false
	interactable.free()
	collect_ctrl._physics_process(0.1)
	if not _expect(not collect_ctrl.is_collecting(), "锁定目标被销毁后采集应该取消。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "采集目标已失效。", "目标销毁应该显示目标失效反馈。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证计时期间背包被填满后，本轮合法产物会完整转移到地面。
# 形参：无。
func _test_completion_capacity_change() -> bool:
	var fixture := _create_fixture()
	var container := fixture["container"] as ItemContainerComp
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var drop_ctrl := fixture["drop_ctrl"] as RegionDropCtrl
	var output_item_id: int = fixture["output_item_id"]
	var duration: float = fixture["duration"]

	if not _expect(_start_collection(fixture).succeeded, "容量变化测试应该成功开始采集。"):
		return false
	if not _expect(container.try_add_item(1003, 1), "计时期间应该能够由其他系统占用唯一格子。"):
		return false
	collect_ctrl._physics_process(duration)
	if not _expect(container.get_amount(output_item_id) == 0 and container.get_amount(1003) == 1, "背包满时不能覆盖已有物品。"):
		return false
	if not _expect(drop_ctrl.get_drop_count() == 1, "背包满时本轮采集产物必须转移到地面。"):
		return false
	var drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(drop) and drop.item_id == output_item_id, "地面产物必须保留正确物品 ID。"):
		return false
	if not _expect(not collect_ctrl.is_collecting(), "落地产物提交后应该回到空闲状态。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证更近目标出现后，连续下一轮仍然使用最初锁定目标。
# 形参：无。
func _test_nearer_target_does_not_replace_lock() -> bool:
	var fixture := _create_fixture(2)
	var player := fixture["player"] as PlayerCtrl
	var original_pool := fixture["pool"] as Node2D
	var original_target := fixture["interactable"] as Area2D
	var interactor := fixture["interactor"] as PlayerInteractor
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var duration: float = fixture["duration"]
	var started_targets: Array[Area2D] = []
	collect_ctrl.collection_started.connect(func(ctx: InteractionCtx, _duration: float) -> void:
		started_targets.append(ctx.target as Area2D)
	)

	original_pool.global_position = Vector2(20.0, 0.0)
	if not _expect(_start_collection(fixture).succeeded, "目标锁定测试应该成功开始第一轮。"):
		return false

	var nearer_pool := POLLUTED_POOL_SCENE.instantiate() as Node2D
	nearer_pool.global_position = player.global_position
	add_child(nearer_pool)
	var nearer_target := nearer_pool.get_node("MainInteractable") as Area2D
	interactor._on_area_entered(nearer_target)
	if not _expect(interactor.get_active_interactable() == nearer_target, "新增目标应该成为当前更近交互目标。"):
		return false

	Input.action_press(&"interact")
	collect_ctrl._physics_process(duration)
	await get_tree().process_frame
	if not _expect(started_targets.size() == 2, "按住 E 时应该开始连续第二轮。"):
		return false
	if not _expect(
		started_targets[0] == original_target and started_targets[1] == original_target,
		"连续下一轮必须继续使用最初锁定目标。"
	):
		return false

	Input.action_release(&"interact")
	collect_ctrl._physics_process(duration)
	nearer_pool.free()
	_dispose_fixture(fixture)
	return true


# 验证按住 E 会在成功后重新经过完整交互链开始下一轮。
# 形参：无。
func _test_held_continuous_collection() -> bool:
	var fixture := _create_fixture(2)
	var container := fixture["container"] as ItemContainerComp
	var collect_ctrl := fixture["collect_ctrl"] as PlayerCollectCtrl
	var output_item_id: int = fixture["output_item_id"]
	var output_amount: int = fixture["output_amount"]
	var duration: float = fixture["duration"]

	Input.action_press(&"interact")
	if not _expect(_start_collection(fixture).succeeded, "连续采集测试应该成功开始第一轮。"):
		return false
	collect_ctrl._physics_process(duration)
	await get_tree().process_frame

	if not _expect(container.get_amount(output_item_id) == output_amount, "第一轮完成后应该获得配置数量的采集产物。"):
		return false
	if not _expect(collect_ctrl.is_collecting(), "E 仍按住时应该自动开始第二轮。"):
		return false

	Input.action_release(&"interact")
	collect_ctrl._physics_process(duration)
	if not _expect(container.get_amount(output_item_id) == output_amount * 2, "第二轮完成后应该累计两轮配置产物。"):
		return false
	if not _expect(not collect_ctrl.is_collecting(), "E 已松开时第二轮完成后不应继续采集。"):
		return false

	_dispose_fixture(fixture)
	return true


# 创建一个已经完成范围登记和输入绑定的采集测试环境。
# slot_count：玩家背包初始格子数量。
# 返回：包含玩家、容器、交互器、采集控制器和污水池节点的字典。
func _create_fixture(slot_count: int = 1) -> Dictionary:
	_reset_global_state()

	var player := PLAYER_SCENE.instantiate() as PlayerCtrl
	var region := ROOT_SURFACE_SCENE.instantiate() as RegionCtrl
	var polluted_pool := POLLUTED_POOL_SCENE.instantiate()
	var container := player.get_node("Inventory") as ItemContainerComp
	var input_ctrl := GameInputCtrl.new()
	container.initial_slot_count = slot_count
	player.bind_input_ctrl(input_ctrl)
	add_child(region)
	add_child(player)
	add_child(polluted_pool)
	region.region_drop_ctrl.bind_player(player)
	(player.get_node("PlayerCollectCtrl") as PlayerCollectCtrl).bind_region_drop_ctrl(region.region_drop_ctrl)

	var interactable := polluted_pool.get_node("MainInteractable") as Area2D
	var interactor := player.get_node("InteractionDetector") as PlayerInteractor
	var typed_interactable := interactable as InteractableComp
	var collection_info := ConfigDb.resource_point.get_point(typed_interactable.source_comp.get_interaction_object_id())
	assert(collection_info != null, "CollectCtrlTest：污水池缺少采集配置。")
	assert(collection_info.outputs.size() == 1, "CollectCtrlTest：当前测试要求污水池恰好配置一种产物。")
	assert(collection_info.time_cost > 0.0, "CollectCtrlTest：采集时间必须大于 0。")
	assert(collection_info.outputs[0].amount > 0, "CollectCtrlTest：采集产物数量必须大于 0。")
	interactor._on_area_entered(interactable)

	return {
		"player": player,
		"region": region,
		"drop_ctrl": region.region_drop_ctrl,
		"pool": polluted_pool,
		"container": container,
		"interactable": interactable,
		"interactor": interactor,
		"collect_ctrl": player.get_node("PlayerCollectCtrl") as PlayerCollectCtrl,
		"input_ctrl": input_ctrl,
		"output_item_id": collection_info.outputs[0].id,
		"output_amount": collection_info.outputs[0].amount,
		"duration": collection_info.time_cost,
	}


# 通过正式设施交互链启动一轮采集。
# fixture：由 _create_fixture() 返回的测试环境。
func _start_collection(fixture: Dictionary) -> SystemResult:
	var player := fixture["player"] as PlayerCtrl
	var interactable := fixture["interactable"] as InteractableComp
	return interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)


# 释放一个测试环境创建的全部节点。
# fixture：由 _create_fixture() 返回的测试环境。
func _dispose_fixture(fixture: Dictionary) -> void:
	var player := fixture["player"] as PlayerCtrl
	var region := fixture["region"] as RegionCtrl
	var polluted_pool := fixture["pool"] as Node
	var input_ctrl := fixture["input_ctrl"] as GameInputCtrl
	if is_instance_valid(player):
		player.free()
	if is_instance_valid(region):
		region.free()
	if is_instance_valid(polluted_pool):
		polluted_pool.free()
	if is_instance_valid(input_ctrl):
		input_ctrl.free()


# 清理测试之间共享的输入、反馈和模态状态。
# 形参：无。
func _reset_global_state() -> void:
	Input.action_release(&"interact")
	FeedbackService.clear_message()
	if UiStateService.is_modal_open():
		var result := UiStateService.commit_close(UiStateService.active_modal)
		assert(result.succeeded, "CollectCtrlTest：清理模态状态失败。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
