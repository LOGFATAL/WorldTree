extends Node

# 计时采集正式交互链集成测试。
# 它验证配置解析、异步开始、延迟产出、进度显示和背包不足反馈。

# 测试使用的玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")

# 测试使用的污水池场景。
const POLLUTED_POOL_SCENE: PackedScene = preload("res://scenes/interactables/polluted_pool.tscn")

# 测试使用的正式区域掉落合同。
const ROOT_SURFACE_SCENE: PackedScene = preload("res://scenes/world/root_surface/root_surface_formal.tscn")


# 场景就绪后执行正式采集交互链的主要验收。
# 形参：无。
func _ready() -> void:
	Input.action_release(&"interact")
	FeedbackService.clear_message()

	var player := PLAYER_SCENE.instantiate() as PlayerCtrl
	var region := ROOT_SURFACE_SCENE.instantiate() as RegionCtrl
	var polluted_pool := POLLUTED_POOL_SCENE.instantiate()
	var container := player.get_node("Inventory") as ItemContainerComp
	var input_ctrl := GameInputCtrl.new()
	container.initial_slot_count = 1
	player.bind_input_ctrl(input_ctrl)
	add_child(region)
	add_child(player)
	add_child(polluted_pool)
	region.region_drop_ctrl.bind_player(player)

	var interactable := polluted_pool.get_node("MainInteractable") as InteractableComp
	var interactor := player.get_node("InteractionDetector") as PlayerInteractor
	var collect_ctrl := player.get_node("CollectCtrl") as CollectCtrl
	collect_ctrl.bind_region_drop_ctrl(region.region_drop_ctrl)
	var progress_view := player.get_node("CollectProgressView") as CollectProgressView
	interactor._on_area_entered(interactable)
	var collection_info := ConfigDb.facility.get_collection_info(
		interactable.facility_comp.facility_id,
		interactable.facility_comp.level
	)

	if not _expect(interactable != null and container != null and collect_ctrl != null, "测试场景缺少采集链组件。"):
		return
	if not _expect(collection_info != null and collection_info.outputs.size() == 1, "污水池应该配置唯一采集产物。"):
		return
	var output_item_id := collection_info.outputs[0].id
	var output_amount := collection_info.outputs[0].amount
	var duration := collection_info.time_cost
	var max_stack := ConfigDb.item.get_max_stack(output_item_id)
	if not _expect(output_amount > 0 and duration > 0.0 and max_stack >= output_amount, "污水池采集数值必须有效。"):
		return
	if not _expect(progress_view.size == Vector2(48.0, 6.0), "采集进度条运行时尺寸应该保持为 48×6。"):
		return

	var available_result := interactable.check_interaction(player)
	if not _expect(available_result.succeeded, "空背包的采集预检应该成功。"):
		return

	var collect_result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(collect_result.succeeded and collect_ctrl.is_collecting(), "正式请求应该开始计时采集。"):
		return
	if not _expect(container.get_amount(output_item_id) == 0, "采集刚开始时不能立即发放产物。"):
		return
	if not _expect(progress_view.visible and progress_view.value == 0.0, "采集开始时进度条应该显示并归零。"):
		return

	collect_ctrl._physics_process(duration * 0.5)
	if not _expect(container.get_amount(output_item_id) == 0, "采集完成前不能发放部分产物。"):
		return
	if not _expect(is_equal_approx(progress_view.value, 50.0), "半轮采集后进度条应该显示 50%。"):
		return

	collect_ctrl._physics_process(duration)
	if not _expect(container.get_amount(output_item_id) == output_amount, "一轮完成后应获得配置数量的采集产物。"):
		return
	if not _expect(not collect_ctrl.is_collecting() and not progress_view.visible, "采集完成后状态和进度条都应该复位。"):
		return

	var fill_amount := max_stack - output_amount
	if fill_amount > 0 and not _expect(container.try_add_item(output_item_id, fill_amount), "剩余产物应该能够填满唯一格子。"):
		return
	var full_result := interactable.check_interaction(player)
	if not _expect(not full_result.succeeded and full_result.message == "背包空间不足。", "满背包预检应该返回冻结的失败原因。"):
		return

	var blocked_result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(not blocked_result.succeeded, "满背包时正式采集也必须失败。"):
		return
	if not _expect(
		container.get_amount(output_item_id) == max_stack and not collect_ctrl.is_collecting(),
		"失败请求不能改变背包或启动计时。"
	):
		return
	if not _expect(FeedbackService.get_latest_message() == "背包空间不足。", "立即请求失败应该发布全局反馈。"):
		return

	input_ctrl.free()
	print("[WorldTreeTest] collect interaction passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
