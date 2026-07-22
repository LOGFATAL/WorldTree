extends Node

# WT-037/WT-088 嫩枝移动、高精度启停、多 owner 位置约束和确定性待机整理专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")


# 场景就绪后验证正式 Main 中的嫩枝控制器合同。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "TwiglingCtrlTest：ConfigDb 应该已经加载。"):
		return
	var base_level_info := ConfigDb.twigling.get_base_level_info(30000)
	if not _expect(base_level_info != null, "基础嫩枝应该拥有有效的 Lv1 配置。"):
		return
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var marker := _add_marker(region, "TestSpawn", Vector2(240, 240))
	var first_result := roster.try_create_twigling(30000, marker)
	if not _expect(first_result.succeeded, "基础嫩枝应该能够创建。"):
		return
	var first := first_result.changes["twigling"] as TwiglingCtrl
	if not _expect(first.type_id is int and first.type_id == 30000, "嫩枝 type_id 应该是 int 30000。"):
		return
	if not _expect(first.inventory.get_slot_count() == base_level_info.slot_count, "基础嫩枝应该读取当前配置的 Lv1 携带槽位。"):
		return
	if not _expect(first.get_region_ctrl() == region, "嫩枝应该挂在出生点所属区域。"):
		return

	var start_position := first.position
	if not _expect(first.set_move_intent(Vector2.RIGHT).succeeded, "有效方向应该能够设置移动意图。"):
		return
	for _frame: int in 3:
		await get_tree().physics_frame
	if not _expect(first.position.x > start_position.x, "移动意图应该驱动 CharacterBody2D 前进。"):
		return
	if not _expect(first.facing_direction == Vector2.RIGHT, "命令移动应该更新朝向。"):
		return
	first.clear_move_intent()
	if not _expect(not first.is_moving() and first.velocity == Vector2.ZERO, "清除移动意图应该立即回到 IDLE。"):
		return

	var second_marker := _add_marker(region, "TestSpawnTwo", Vector2(320, 240))
	var second_result := roster.try_create_twigling(30000, second_marker)
	if not _expect(second_result.succeeded, "第二只基础嫩枝应该能够创建。"):
		return
	var second := second_result.changes["twigling"] as TwiglingCtrl
	if not _expect(second.add_position_constraint(&"test_release"), "有效 owner 应该能增加位置约束。"):
		return
	if not _expect(second.add_position_constraint(&"test_work_point"), "第二个 owner 应该能与释放约束并存。"):
		return
	if not _expect(not second.add_position_constraint(&""), "空 owner ID 不能建立位置约束。"):
		return
	var constrained_move_start := second.position
	if not _expect(second.set_move_intent(Vector2.RIGHT).succeeded, "位置约束不能阻止命令移动。"):
		return
	for _frame: int in 2:
		await get_tree().physics_frame
	if not _expect(second.position.x > constrained_move_start.x, "位置约束存在时命令移动仍应生效。"):
		return
	second.clear_move_intent()

	var stable_position := first.position
	second.position = stable_position
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not _expect(first.position.is_equal_approx(stable_position), "较小实例 ID 不应该被待机整理移动。"):
		return
	if not _expect(second.position.is_equal_approx(stable_position), "位置约束应该禁止待机整理移动。"):
		return
	second.remove_position_constraint(&"test_release")
	await get_tree().physics_frame
	if not _expect(second.position.is_equal_approx(stable_position), "剩余 owner 应继续禁止待机整理。"):
		return
	second.remove_position_constraint(&"test_work_point")
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not _expect(not second.has_position_constraint(), "最后一个 owner 移除后不应保留位置约束。"):
		return
	if not _expect(second.position.distance_to(first.position) > 0.1, "约束清空后较大实例 ID 应恢复待机整理。"):
		return

	region.set_region_active(false)
	if not _expect(not first.is_high_fidelity_active() and not second.visible, "非当前区域应该停用嫩枝高精度状态。"):
		return
	if not _expect(first.body_collision.disabled and not first.personal_space_area.monitoring, "停用区域应该关闭嫩枝碰撞和个人空间检测。"):
		return
	region.set_region_active(true)
	if not _expect(first.is_high_fidelity_active() and second.visible, "恢复区域后应该恢复嫩枝高精度状态。"):
		return

	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-037 twigling ctrl passed")
	get_tree().quit(0)


# 在区域 Actors 下添加测试出生点。
# region：测试用的正式区域。
# point_name：Marker2D 名称。
# point_position：区域局部坐标。
func _add_marker(region: RegionCtrl, point_name: String, point_position: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = point_name
	marker.position = point_position
	region.actors.add_child(marker)
	return marker


# 验证测试条件，失败时结束当前 Godot 测试进程。
# condition：必须满足的条件。
# message：失败时显示的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
