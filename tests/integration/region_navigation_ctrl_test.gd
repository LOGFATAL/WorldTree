extends Node

# WT-039 区域共享网格、静态格、动态阻挡引用计数和角色占用专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")


# 场景就绪后验证区域导航的基础事务合同。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var region := host.initial_region
	var navigation := region.region_navigation_ctrl
	var static_layer := navigation.navigation_blockers
	static_layer.set_cell(Vector2i(10, 10), 0, Vector2i.ZERO, 0)
	if not _expect(host.initialize_new_session(39001).succeeded, "区域导航测试应该完成新会话初始化。"):
		return
	if not _expect(navigation.get_grid_size() == Vector2i(192, 96), "地表应该建立 192x96 的 16px 网格。"):
		return
	if not _expect(not navigation.is_cell_walkable(Vector2i(10, 10)), "NavigationBlockers 中的 Tile 必须成为静态阻挡。"):
		return
	if not _expect(navigation.validate_region_targets().succeeded, "正式 Spawn 和 TravelPoint 必须位于可走格。"):
		return
	var non_finite_blocker := NavigationBlockerComp.new()
	var non_finite_result := non_finite_blocker.get_footprint_cells_at(region, Vector2(INF, 0.0))
	if not _expect(not non_finite_result.succeeded, "对象阻挡预检必须拒绝非有限世界坐标。"):
		return
	non_finite_blocker.free()

	var first := _add_blocker(region, Vector2(400, 400), true)
	var first_blocker := first["blocker"] as NavigationBlockerComp
	var blocked_cell := navigation.world_to_cell(Vector2(400, 400))
	var revision_after_first := navigation.get_revision()
	if not _expect(navigation.has_registered_blocker(first_blocker), "动态阻挡进入区域后必须自动登记。"):
		return
	if not _expect(not navigation.is_cell_walkable(blocked_cell), "动态阻挡占用格必须变为不可走。"):
		return
	if not _expect(navigation.register_blocker(first_blocker).succeeded, "相同来源和占地重复登记应该成功。"):
		return
	if not _expect(navigation.get_revision() == revision_after_first, "重复登记相同占地不能增加 revision。"):
		return

	var second := _add_blocker(region, Vector2(400, 400), true)
	var second_blocker := second["blocker"] as NavigationBlockerComp
	if not _expect(navigation.get_revision() == revision_after_first, "重叠来源不改变最终可走性时不能增加 revision。"):
		return
	if not _expect(first_blocker.set_blocking(false).succeeded, "第一个重叠来源应该能够注销。"):
		return
	if not _expect(not navigation.is_cell_walkable(blocked_cell), "仍有第二个来源时格子必须保持阻挡。"):
		return
	if not _expect(second_blocker.set_blocking(false).succeeded, "第二个重叠来源应该能够注销。"):
		return
	if not _expect(navigation.is_cell_walkable(blocked_cell), "最后一个来源注销后格子必须恢复可走。"):
		return

	var moved := _add_blocker(region, Vector2(480, 480), true)
	var moved_root := moved["root"] as Node2D
	var moved_blocker := moved["blocker"] as NavigationBlockerComp
	moved_root.position += Vector2(16, 0)
	if not _expect(not navigation.register_blocker(moved_blocker).succeeded, "来源改变占地前未注销必须失败。"):
		return
	if not _expect(moved_blocker.set_blocking(false).succeeded, "移动来源应该先注销旧占地。"):
		return
	if not _expect(moved_blocker.set_blocking(true).succeeded, "注销后应该能够按新位置重新登记。"):
		return

	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var actor_marker := _add_marker(region, "OccupiedCell", Vector2(900, 900))
	var actor_result := roster.try_create_twigling(30000, actor_marker)
	if not _expect(actor_result.succeeded, "占用预检测试应该创建一只嫩枝。"):
		return
	var occupied := _add_blocker(region, actor_marker.position, false)
	var occupied_blocker := occupied["blocker"] as NavigationBlockerComp
	if not _expect(not occupied_blocker.set_blocking(true).succeeded, "动态阻挡不能覆盖现有 RegionActor。"):
		return
	if not _expect(not navigation.has_registered_blocker(occupied_blocker), "占用预检失败不能留下半登记。"):
		return

	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-039 region navigation passed")
	get_tree().quit(0)


# 在区域中创建一个可选自动登记的单格对象阻挡。
# region：目标正式区域。
# position_value：区域局部位置。
# enabled：加入场景树时是否启用阻挡。
func _add_blocker(region: RegionCtrl, position_value: Vector2, enabled: bool) -> Dictionary:
	var root := Node2D.new()
	root.position = position_value
	var blocker := NavigationBlockerComp.new()
	blocker.blocking_enabled = enabled
	root.add_child(blocker)
	region.get_node("SetPieces").add_child(root)
	return {"root": root, "blocker": blocker}


# 在区域 Actors 下创建测试定位点。
# region：目标区域。
# marker_name：节点名称。
# position_value：区域局部位置。
func _add_marker(region: RegionCtrl, marker_name: String, position_value: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = marker_name
	marker.position = position_value
	region.actors.add_child(marker)
	return marker
# 验证测试条件，失败时结束当前 Godot 进程。
# condition：必须满足的条件。
# message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
