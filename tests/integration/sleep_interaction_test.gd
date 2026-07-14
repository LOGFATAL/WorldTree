extends Node

# 正式床场景经过配置解析、SLEEP 分发和夜晚升级的端到端集成测试。

# 正式世界树场景。
const WORLD_TREE_SCENE: PackedScene = preload("res://scenes/world/root_surface/world_tree_root.tscn")

# 正式归根共鸣土床场景。
const TREEHOUSE_BED_SCENE: PackedScene = preload("res://scenes/interactables/treehouse_bed.tscn")

# 正式玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")


# 验证床配置、正式交互和世界树夜晚升级闭环。形参：无。
func _ready() -> void:
	GameClockService.reset_clock()
	FeedbackService.clear_message()

	var world_tree := WORLD_TREE_SCENE.instantiate()
	var bed := TREEHOUSE_BED_SCENE.instantiate()
	var player := PLAYER_SCENE.instantiate() as PlayerController
	add_child(world_tree)
	add_child(bed)
	add_child(player)

	var facility := bed.get_node("FacilityComp") as FacilityComp
	var interactable := bed.get_node("MainInteractable") as InteractableComp
	var controller := world_tree.get_node("WorldTreeController") as WorldTreeController
	var water := world_tree.get_node("WaterContainer") as ItemContainerComp
	var player_items := player.item_container
	var info := ConfigDb.facility.get_interact_info(
		facility.facility_id,
		interactable.slot,
		GlobalConfig.InteractCmd.PRIMARY
	)

	if not _expect(facility.facility_id == 1006 and facility.is_valid_facility(), "床没有正确配置设施身份。"):
		return
	if not _expect(interactable.facility_comp == facility and interactable.action_target == null, "床的交互区域装配错误。"):
		return
	if not _expect(info != null and info.action == GlobalConfig.InteractAct.SLEEP and info.prompt == "睡觉", "床没有解析出 SLEEP 配置。"):
		return
	if not _expect(interactable.check_interaction(player).succeeded, "正式床的睡眠交互预检应该成功。"):
		return

	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 20)
	if not _expect(controller.try_submit_upgrade(player_items).succeeded, "睡眠测试没有成功提交世界树升级。"):
		return

	var first_sleep := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(first_sleep.succeeded, "通过正式床执行第一次睡眠应该成功。"):
		return
	if not _expect(GameClockService.get_day() == 2 and controller.get_current_level() == 2, "第一次睡眠应该推进一天并完成世界树升级。"):
		return
	if not _expect(not controller.has_pending_upgrade() and water.get_amount(1001) == 10, "睡眠完成升级后应该清空 pending 并保留剩余淡水。"):
		return
	if not _expect(first_sleep.message == "第 2 天清晨：世界树成长至 Lv2。" and FeedbackService.get_latest_message() == first_sleep.message, "第一次睡眠没有生成升级清晨反馈。"):
		return

	var second_sleep := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(second_sleep.succeeded, "通过正式床执行第二次睡眠应该成功。"):
		return
	if not _expect(GameClockService.get_day() == 3 and controller.get_current_level() == 2, "第二次睡眠不能重复完成世界树升级。"):
		return
	if not _expect(water.get_amount(1001) == 10, "第二次睡眠不能再次扣除世界树淡水。"):
		return
	if not _expect(second_sleep.message == "第 3 天清晨：一夜平静过去。" and FeedbackService.get_latest_message() == second_sleep.message, "第二次睡眠没有生成平静清晨反馈。"):
		return

	world_tree.free()
	bed.free()
	player.free()
	print("[WorldTreeTest] sleep interaction passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
