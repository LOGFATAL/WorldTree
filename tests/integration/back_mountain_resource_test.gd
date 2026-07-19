extends Node

# WT-025 正式后山资源布局、公共采集、耗尽刷新和内容配置集成测试。

# 正式后山区域场景。
const BACK_MOUNTAIN_SCENE: PackedScene = preload("res://scenes/world/back_mountain/back_mountain.tscn")

# 正式玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")

# 后山正式随机槽位组。
const EXPECTED_SLOT_GROUPS: Array[StringName] = [&"forest", &"mineral", &"forage"]

# 出生点和旅行入口到资源槽位的最小安全距离。
const SAFE_DISTANCE: float = 96.0


# 依次验证后山静态合同、确定性布局、三类采集和耗尽刷新。形参：无。
func _ready() -> void:
	Input.action_release(&"interact")
	FeedbackService.clear_message()
	if not _expect(ConfigDb.is_loaded(), "正式后山测试开始前必须完成配置加载。"):
		return

	var region := BACK_MOUNTAIN_SCENE.instantiate() as RegionCtrl
	add_child(region)
	if not _test_static_contract(region):
		return
	if not _test_deterministic_initial_layout(region):
		return
	if not await _test_collection_and_respawn(region):
		return

	region.free()
	print("[WorldTreeTest] WT-025 back mountain resource passed")
	get_tree().quit(0)


# 验证三组配置、槽位容量、安全区和资源场景目录。
# region：正式后山区域实例。
func _test_static_contract(region: RegionCtrl) -> bool:
	var resource_ctrl := region.region_resource_ctrl
	if not _expect(resource_ctrl.validate_contract().succeeded, "正式后山资源合同应该有效。"):
		return false

	var rules := ConfigDb.resource_point.get_placements_for_region(region.region_id)
	if not _expect(rules.size() == EXPECTED_SLOT_GROUPS.size(), "后山应该配置三条正式资源投放规则。"):
		return false
	var population_by_group: Dictionary[StringName, int] = {}
	for rule: GlobalConfig.ResourcePlacement in rules:
		var group := StringName(rule.slot_group)
		if not _expect(group in EXPECTED_SLOT_GROUPS, "后山投放规则使用了未冻结的槽位组。"):
			return false
		if not _expect(rule.population_cap > 0, "后山投放规则必须生成至少一个资源。"):
			return false
		if not _expect(rule.respawn_min_days >= 1 and rule.respawn_min_days <= rule.respawn_max_days, "后山资源刷新区间无效。"):
			return false
		population_by_group[group] = int(population_by_group.get(group, 0)) + rule.population_cap

		var point_info := ConfigDb.resource_point.get_point(rule.resource_point_id)
		if not _expect(point_info != null and point_info.max_harvests > 0, "后山资源点必须是有效有限资源。"):
			return false
		var interact_info := ConfigDb.interaction.get_interact_info(
			GlobalConfig.InteractObjectKind.RESOURCE_POINT,
			rule.resource_point_id,
			&"main",
			GlobalConfig.InteractCmd.PRIMARY
		)
		if not _expect(interact_info != null and interact_info.action == GlobalConfig.InteractAct.COLLECT, "后山资源缺少公共采集交互。"):
			return false
		if not _expect(not interact_info.prompt.is_empty(), "后山资源交互提示不能为空。"):
			return false

	var slot_counts: Dictionary[StringName, int] = {}
	var spawn := region.get_spawn(&"from_root_surface")
	var exit := region.get_node("Interactables/RootSurfaceSouthExit") as Node2D
	for slot: ResourceSpawnSlot in _get_spawn_slots(resource_ctrl.spawn_slots_root):
		slot_counts[slot.slot_group] = int(slot_counts.get(slot.slot_group, 0)) + 1
		if not _expect(slot.global_position.distance_to(spawn.global_position) > SAFE_DISTANCE, "资源槽位进入了出生安全区。"):
			return false
		if not _expect(slot.global_position.distance_to(exit.global_position) > SAFE_DISTANCE, "资源槽位进入了旅行出口安全区。"):
			return false
	for group: StringName in EXPECTED_SLOT_GROUPS:
		if not _expect(int(slot_counts.get(group, 0)) > int(population_by_group.get(group, 0)), "随机槽位没有保留空闲位置。"):
			return false
	return true


# 验证相同 world seed 的正式后山得到相同初始资源布局。
# first_region：第一个正式后山区域实例。
func _test_deterministic_initial_layout(first_region: RegionCtrl) -> bool:
	var first_ctrl := first_region.region_resource_ctrl
	if not _expect(first_region.region_navigation_ctrl.initialize(first_region).succeeded, "正式后山导航初始化失败。"):
		return false
	if not _expect(first_ctrl.initialize_new_region(7319).succeeded, "正式后山首次资源初始化失败。"):
		return false
	var first_save := first_ctrl.build_save_data()
	if not _expect(first_save.succeeded, "正式后山初始化后应该能够构建资源快照。"):
		return false

	var second_region := BACK_MOUNTAIN_SCENE.instantiate() as RegionCtrl
	add_child(second_region)
	var second_ctrl := second_region.region_resource_ctrl
	if not _expect(second_region.region_navigation_ctrl.initialize(second_region).succeeded, "第二个后山导航初始化失败。"):
		return false
	if not _expect(second_ctrl.initialize_new_region(7319).succeeded, "第二个同 seed 后山初始化失败。"):
		return false
	var second_save := second_ctrl.build_save_data()
	if not _expect(second_save.succeeded, "第二个后山应该能够构建资源快照。"):
		return false
	var first_data := first_save.changes["resources"] as Dictionary
	var second_data := second_save.changes["resources"] as Dictionary
	var same_layout: bool = first_data["active_resources"] == second_data["active_resources"]
	second_region.free()
	return _expect(same_layout, "相同 world seed 必须得到相同正式后山布局。")


# 验证三类资源都能走公共采集链，并在耗尽后按 ticket 补种。
# region：已经初始化资源的正式后山区域。
func _test_collection_and_respawn(region: RegionCtrl) -> bool:
	var resource_ctrl := region.region_resource_ctrl
	var initial_save := resource_ctrl.build_save_data().changes["resources"] as Dictionary
	var initial_resources := initial_save["active_resources"] as Array
	var initial_count := initial_resources.size()
	var player := PLAYER_SCENE.instantiate() as PlayerCtrl
	var input_ctrl := GameInputCtrl.new()
	player.bind_input_ctrl(input_ctrl)
	add_child(player)
	region.region_drop_ctrl.bind_player(player)
	player.collect_ctrl.bind_region_drop_ctrl(region.region_drop_ctrl)
	var interactor := player.get_node("InteractionDetector") as PlayerInteractor

	var sampled_resource: ResourcePointComp = null
	var sampled_rule_id := 0
	for rule: GlobalConfig.ResourcePlacement in ConfigDb.resource_point.get_placements_for_region(region.region_id):
		var resource := _find_resource_for_rule(resource_ctrl, rule.id)
		if not _expect(is_instance_valid(resource), "每条后山投放规则都应该生成活动资源。"):
			return false
		if not _test_resource_scene_contract(resource):
			return false
		if not _collect_once(player, interactor, resource):
			return false
		if sampled_resource == null:
			sampled_resource = resource
			sampled_rule_id = rule.id

	var sampled_info := ConfigDb.resource_point.get_point(sampled_resource.resource_point_id)
	var depleted_instance_id := sampled_resource.get_interaction_instance_id()
	while sampled_resource.harvests_used < sampled_info.max_harvests:
		if not _collect_once(player, interactor, sampled_resource):
			return false
	if not _expect(resource_ctrl.get_active_resource_count() == initial_count - 1, "资源耗尽后必须退出活动索引。"):
		return false
	if not _expect(resource_ctrl.get_pending_respawn_count() == 1, "资源耗尽后必须创建一个刷新 ticket。"):
		return false

	await get_tree().process_frame
	var depleted_data := resource_ctrl.build_save_data().changes["resources"] as Dictionary
	var ticket := (depleted_data["pending_respawns"] as Array)[0] as Dictionary
	var due_day := int(ticket["depleted_day"]) + int(ticket["rolled_respawn_days"])
	resource_ctrl._on_day_changed(due_day)
	if not _expect(resource_ctrl.get_active_resource_count() == initial_count, "刷新到期后应该恢复正式种群。"):
		return false
	if not _expect(resource_ctrl.get_pending_respawn_count() == 0, "补种成功后必须删除刷新 ticket。"):
		return false
	var refreshed := _find_resource_for_rule(resource_ctrl, sampled_rule_id, depleted_instance_id)
	if not _expect(is_instance_valid(refreshed), "补种后应该生成同规则的新资源实例。"):
		return false

	input_ctrl.free()
	player.free()
	return true


# 验证动态资源视觉、交互装配和无实体阻挡合同。
# resource：准备检查的正式资源领域组件。
func _test_resource_scene_contract(resource: ResourcePointComp) -> bool:
	var root := resource.get_parent() as Node2D
	var interactable := root.get_node("MainInteractable") as InteractableComp
	var visual := root.get_node("Visuals/ActiveVisual") as Sprite2D
	if not _expect(visual != null and visual.texture != null, "正式资源点必须显示有效视觉资产。"):
		return false
	if not _expect(interactable.source_comp == resource and interactable.action_target == resource, "资源点交互装配错误。"):
		return false
	return _expect(root.find_children("*", "StaticBody2D", true, false).is_empty(), "首版动态资源不能阻挡移动。")


# 通过公共交互链完成一轮配置化采集并验证背包产物。
# player：接收产物的正式玩家；interactor：玩家目标检测器；resource：当前采集目标。
func _collect_once(player: PlayerCtrl, interactor: PlayerInteractor, resource: ResourcePointComp) -> bool:
	var root := resource.get_parent() as Node2D
	var interactable := root.get_node("MainInteractable") as InteractableComp
	var point_info := ConfigDb.resource_point.get_point(resource.resource_point_id)
	var amounts_before: Dictionary[int, int] = {}
	for output: GlobalConfig.ItemPair in point_info.outputs:
		amounts_before[output.id] = player.item_container.get_amount(output.id)
	player.global_position = root.global_position
	interactor._on_area_entered(interactable)
	var result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(result.succeeded and player.collect_ctrl.is_collecting(), "正式资源应该开始计时采集。"):
		return false
	player.collect_ctrl._physics_process(point_info.time_cost)
	interactor._on_area_exited(interactable)
	if not _expect(not player.collect_ctrl.is_collecting(), "正式资源单轮完成后应该退出采集状态。"):
		return false
	for output: GlobalConfig.ItemPair in point_info.outputs:
		var expected := int(amounts_before.get(output.id, 0)) + output.amount
		if not _expect(player.item_container.get_amount(output.id) == expected, "正式资源没有发放配置产物。"):
			return false
	return true


# 返回指定投放规则的活动资源；可排除即将释放的旧实例。
# resource_ctrl：正式区域资源控制器；rule_id：目标投放规则；excluded_instance_id：可选排除实例 ID。
func _find_resource_for_rule(
	resource_ctrl: RegionResourceCtrl,
	rule_id: int,
	excluded_instance_id: StringName = &""
) -> ResourcePointComp:
	var save_result := resource_ctrl.build_save_data()
	if not save_result.succeeded:
		return null
	var resources := save_result.changes["resources"]["active_resources"] as Array
	for resource_data: Dictionary in resources:
		if int(resource_data["placement_rule_id"]) != rule_id:
			continue
		var resource := resource_ctrl.get_resource(StringName(resource_data["instance_id"]))
		if resource.get_interaction_instance_id() != excluded_instance_id:
			return resource
	return null


# 递归返回槽位根节点下全部 ResourceSpawnSlot。
# root：正式区域的 ResourceSpawnSlots 根节点。
func _get_spawn_slots(root: Node) -> Array[ResourceSpawnSlot]:
	var result: Array[ResourceSpawnSlot] = []
	for child: Node in root.get_children():
		if child is ResourceSpawnSlot:
			result.append(child as ResourceSpawnSlot)
		result.append_array(_get_spawn_slots(child))
	return result


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
