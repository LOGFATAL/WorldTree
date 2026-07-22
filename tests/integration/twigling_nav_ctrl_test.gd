extends Node

# WT-039 嫩枝固定目标导航、忙碌、取消、区域暂停和 revision 重算专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const WAIT_FRAMES := 600


# 场景就绪后验证嫩枝导航状态机和路径跟随。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var region := host.initial_region
	if not _expect(host.initialize_new_session(39002).succeeded, "嫩枝导航测试应该初始化区域导航。"):
		return
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var spawn := _add_marker(region, "NavSpawn", Vector2(900, 900))
	var create_result := roster.try_create_twigling(30000, spawn)
	if not _expect(create_result.succeeded, "嫩枝导航测试应该创建正式嫩枝。"):
		return
	var twigling := create_result.changes["twigling"] as TwiglingCtrl
	var first_target := _add_marker(region, "FirstTarget", Vector2(1080, 900))
	var busy_target := _add_marker(region, "BusyTarget", Vector2(1080, 980))
	if not _expect(twigling.nav_ctrl.try_navigate_to(first_target).succeeded, "有效固定目标应该开始导航。"):
		return
	if not _expect(twigling.nav_ctrl.try_navigate_to(first_target).succeeded, "重复同目标导航应该成功 no-op。"):
		return
	var busy := twigling.nav_ctrl.try_navigate_to(busy_target)
	if not _expect(not busy.succeeded and busy.changes.get("reason") == TwiglingNavCtrl.NAVIGATION_BUSY, "不同目标不能覆盖忙碌导航。"):
		return
	if not await _wait_for_idle(twigling.nav_ctrl):
		return
	if not _expect(twigling.global_position.distance_to(first_target.global_position) <= 4.0, "嫩枝应该到达精确目标位置。"):
		return

	if not _expect(twigling.nav_ctrl.try_navigate_to(busy_target).succeeded, "完成后应该能够接收新目标。"):
		return
	twigling.nav_ctrl.cancel_navigation(&"TEST_CANCEL")
	if not _expect(not twigling.nav_ctrl.is_navigating() and not twigling.is_moving(), "取消必须清除导航和移动意图。"):
		return

	var blocked_target := _add_marker(region, "BlockedTarget", Vector2(1000, 1040))
	_add_blocker(region, blocked_target.position)
	var blocked := twigling.nav_ctrl.try_navigate_to(blocked_target)
	var target_blocked: bool = not blocked.succeeded and blocked.changes.get("reason") == TwiglingNavCtrl.TARGET_BLOCKED
	if not _expect(target_blocked, "阻挡目标应该返回稳定原因。"):
		return

	var paused_target := _add_marker(region, "PausedTarget", Vector2(900, 1120))
	if not _expect(twigling.nav_ctrl.try_navigate_to(paused_target).succeeded, "暂停测试应该开始导航。"):
		return
	region.set_region_active(false)
	await get_tree().physics_frame
	if not _expect(twigling.nav_ctrl.get_state() == TwiglingNavCtrl.State.PAUSED_INACTIVE, "区域隐藏后导航应该暂停。"):
		return
	region.set_region_active(true)
	if not await _wait_for_idle(twigling.nav_ctrl):
		return
	if not _expect(twigling.global_position.distance_to(paused_target.global_position) <= 4.0, "区域恢复后应该从真实位置继续。"):
		return

	var replan_target := _add_marker(region, "ReplanTarget", Vector2(620, 1120))
	if not _expect(twigling.nav_ctrl.try_navigate_to(replan_target).succeeded, "重算测试应该开始导航。"):
		return
	for _frame: int in 8:
		await get_tree().physics_frame
	var revision_before := region.region_navigation_ctrl.get_revision()
	_add_blocker(region, Vector2(760, 1120))
	if not _expect(region.region_navigation_ctrl.get_revision() > revision_before, "新增阻挡必须增加网格 revision。"):
		return
	if not await _wait_for_idle(twigling.nav_ctrl):
		return
	if not _expect(twigling.global_position.distance_to(replan_target.global_position) <= 4.0, "revision 变化后应该绕行到达。"):
		return

	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-039 twigling navigation passed")
	get_tree().quit(0)


# 等待导航回到 IDLE，超时则使测试失败。
# nav_ctrl：正在执行命令的嫩枝导航控制器。
func _wait_for_idle(nav_ctrl: TwiglingNavCtrl) -> bool:
	for _frame: int in WAIT_FRAMES:
		if not nav_ctrl.is_navigating():
			return true
		await get_tree().physics_frame
	return _expect(false, "嫩枝导航等待超时。")


# 在区域 Actors 下添加固定测试目标。
# region：目标区域。
# marker_name：目标名称。
# position_value：区域局部位置。
func _add_marker(region: RegionCtrl, marker_name: String, position_value: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = marker_name
	marker.position = position_value
	region.actors.add_child(marker)
	return marker


# 在区域中添加一个单格动态导航阻挡。
# region：目标区域。
# position_value：区域局部位置。
func _add_blocker(region: RegionCtrl, position_value: Vector2) -> NavigationBlockerComp:
	var root := Node2D.new()
	root.position = position_value
	var blocker := NavigationBlockerComp.new()
	root.add_child(blocker)
	region.get_node("SetPieces").add_child(root)
	return blocker


# 验证测试条件，失败时结束当前 Godot 进程。
# condition：必须满足的条件。
# message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
