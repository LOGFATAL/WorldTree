extends Node

# WT-023 区域掉落生成、合并、部分拾取、重试和区域启停集成测试。

# 正式地表区域场景。
const ROOT_SURFACE_SCENE: PackedScene = preload("res://scenes/world/root_surface/root_surface_formal.tscn")

# 正式玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")

# 正式 Main 场景，用于验证公共物品 UI 的地面失败出口。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")


# 依次验证地面掉落运行时数量守恒和区域生命周期。
# 形参：无。
func _ready() -> void:
	_reset_session_state()
	if not _test_creation_merge_and_stable_ids():
		return
	if not await _test_automatic_partial_pickup_and_retry():
		return
	if not await _test_non_player_and_stable_pickup_order():
		return
	if not await _test_fallback_placement_and_overlap():
		return
	if not await _test_region_deactivation_and_reactivation():
		return
	if not await _test_cursor_cancel_uses_ground_without_closing_panel():
		return

	_reset_session_state()
	print("[WorldTreeTest] WT-023 region drop ctrl passed")
	get_tree().quit(0)


# 验证同类近距离合并、不同物品分位、远距离新建和递增 ID 不浪费。
# 形参：无。
func _test_creation_merge_and_stable_ids() -> bool:
	var fixture := _create_fixture()
	var drop_ctrl := fixture["drop_ctrl"] as RegionDropCtrl
	var player := fixture["player"] as PlayerCtrl
	var origin := Vector2(704.0, 704.0)
	var reentry_observation := {"count": 0, "succeeded": true}
	drop_ctrl.drop_created.connect(func(_drop: WorldItemDrop) -> void:
		reentry_observation["count"] = int(reentry_observation["count"]) + 1
		var result := drop_ctrl.try_distribute_items(player.item_container, origin, [ItemStack.new(1001, 1)])
		reentry_observation["succeeded"] = result.succeeded
	)

	if not _drop_from_new_source(drop_ctrl, 1000, 5, origin):
		return false
	if not _expect(reentry_observation == {"count": 1, "succeeded": false}, "同步创建回调重入必须被事务锁拒绝。"):
		return false
	if not _expect(player.item_container.get_total_amount() == 0, "同步重入失败不能提前修改玩家背包。"):
		return false
	if not _drop_from_new_source(drop_ctrl, 1000, 3, origin + Vector2(4.0, 0.0)):
		return false
	var first_drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(drop_ctrl.get_drop_count() == 1 and first_drop.amount == 8, "近距离同类物品应合并到最小 drop_id。"):
		return false
	if not _expect(drop_ctrl.get_next_drop_index() == 2, "同类合并不能消耗新 drop_id。"):
		return false

	if not _drop_from_new_source(drop_ctrl, 1001, 2, origin):
		return false
	var second_drop := drop_ctrl.get_drop(&"root_surface:2")
	if not _expect(is_instance_valid(second_drop) and second_drop.position != first_drop.position, "不同物品普通落点不能完全重叠。"):
		return false

	if not _drop_from_new_source(drop_ctrl, 1000, 1, origin + Vector2(96.0, 0.0)):
		return false
	var third_drop := drop_ctrl.get_drop(&"root_surface:3")
	if not _expect(is_instance_valid(third_drop) and drop_ctrl.get_next_drop_index() == 4, "远距离同类物品应分配新递增 ID。"):
		return false
	var amount_label := third_drop.get_node("AmountLabel") as Label
	if not _expect(not amount_label.visible, "amount 为一时数量文本必须隐藏。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证背包满时不吞物、腾出部分空间后重试、完全拾取后移除节点。
# 形参：无。
func _test_automatic_partial_pickup_and_retry() -> bool:
	var fixture := _create_fixture()
	var player := fixture["player"] as PlayerCtrl
	var inventory := player.item_container
	var drop_ctrl := fixture["drop_ctrl"] as RegionDropCtrl
	var max_stack := ConfigDb.item.get_max_stack(1000)
	if not _expect(inventory.try_add_item(1000, max_stack), "自动拾取测试应该先填满玩家背包。"):
		return false
	if not _drop_from_new_source(drop_ctrl, 1000, 10, player.global_position):
		return false

	await get_tree().physics_frame
	await get_tree().process_frame
	var drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(drop) and drop.amount == 10, "背包完全满时地面数量必须保持不变。"):
		return false

	if not _expect(inventory.try_remove_item(1000, 5), "测试应该腾出五份背包空间。"):
		return false
	await get_tree().process_frame
	await get_tree().physics_frame
	drop = drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(drop) and drop.amount == 5, "背包变化重试应该只拾取可接收的五份。"):
		return false
	if not _expect(inventory.get_amount(1000) == max_stack, "部分拾取后玩家背包应再次填满。"):
		return false

	if not _expect(inventory.try_remove_item(1000, max_stack), "测试应该为剩余掉落腾出空间。"):
		return false
	await get_tree().process_frame
	await get_tree().physics_frame
	if not _expect(drop_ctrl.get_drop_count() == 0, "完整拾取后掉落必须退出索引。"):
		return false
	if not _expect(inventory.get_amount(1000) == 5, "完整拾取后只能增加地面剩余数量。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证非玩家物理体不会触发拾取，并验证多个重叠掉落不依赖 Area2D 回调顺序。
# 形参：无。
func _test_non_player_and_stable_pickup_order() -> bool:
	var fixture := _create_fixture()
	var player := fixture["player"] as PlayerCtrl
	var inventory := player.item_container
	var drop_ctrl := fixture["drop_ctrl"] as RegionDropCtrl
	var non_player := CharacterBody2D.new()
	var non_player_shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 8.0
	non_player_shape.shape = circle
	non_player.add_child(non_player_shape)
	non_player.global_position = player.global_position + Vector2(96.0, 0.0)
	add_child(non_player)
	if not _drop_from_new_source(drop_ctrl, 1000, 1, non_player.global_position):
		return false
	await get_tree().physics_frame
	await get_tree().process_frame
	if not _expect(drop_ctrl.get_drop_count() == 1 and inventory.get_total_amount() == 0, "非 PlayerCtrl 不能触发自动拾取。"):
		return false
	non_player.free()
	_dispose_fixture(fixture)

	fixture = _create_fixture()
	player = fixture["player"] as PlayerCtrl
	inventory = player.item_container
	drop_ctrl = fixture["drop_ctrl"] as RegionDropCtrl
	var different_items := [
		{"drop_id": "root_surface:2", "item_id": 1001, "amount": 1, "position": _saved_position(player.position)},
		{"drop_id": "root_surface:1", "item_id": 1000, "amount": 1, "position": _saved_position(player.position)},
	]
	if not _commit_saved_drops(drop_ctrl, different_items, 3):
		return false
	var different_candidates: Array[WorldItemDrop] = [
		drop_ctrl.get_drop(&"root_surface:2"),
		drop_ctrl.get_drop(&"root_surface:1"),
	]
	different_candidates.sort_custom(Callable(drop_ctrl, "_drop_precedes"))
	for drop: WorldItemDrop in different_candidates:
		drop_ctrl.try_pickup(drop.drop_id, inventory)
	var item_order_valid := inventory.get_amount(1000) == 1 and inventory.get_amount(1001) == 0
	if not _expect(item_order_valid, "多个物品必须先拾取较小 item_id。"):
		return false
	_dispose_fixture(fixture)

	fixture = _create_fixture()
	player = fixture["player"] as PlayerCtrl
	inventory = player.item_container
	drop_ctrl = fixture["drop_ctrl"] as RegionDropCtrl
	var max_stack := ConfigDb.item.get_max_stack(1000)
	if not _expect(inventory.try_add_item(1000, max_stack - 1), "drop_id 顺序测试应该预留一个污水空位。"):
		return false
	var same_items := [
		{"drop_id": "root_surface:2", "item_id": 1000, "amount": 1, "position": _saved_position(player.position)},
		{"drop_id": "root_surface:1", "item_id": 1000, "amount": 1, "position": _saved_position(player.position)},
	]
	if not _commit_saved_drops(drop_ctrl, same_items, 3):
		return false
	var same_candidates: Array[WorldItemDrop] = [
		drop_ctrl.get_drop(&"root_surface:2"),
		drop_ctrl.get_drop(&"root_surface:1"),
	]
	same_candidates.sort_custom(Callable(drop_ctrl, "_drop_precedes"))
	for drop: WorldItemDrop in same_candidates:
		drop_ctrl.try_pickup(drop.drop_id, inventory)
	if not _expect(drop_ctrl.get_drop(&"root_surface:1") == null, "同类掉落必须先拾取较小 drop_id。"):
		return false
	if not _expect(is_instance_valid(drop_ctrl.get_drop(&"root_surface:2")), "背包填满后较大 drop_id 应继续留在地面。"):
		return false
	_dispose_fixture(fixture)
	return true


# 验证普通来源点失败后使用 DropFallback，并允许不同物品最终共享保底点。
# 形参：无。
func _test_fallback_placement_and_overlap() -> bool:
	var fixture := _create_fixture()
	var region := fixture["region"] as RegionCtrl
	var drop_ctrl := fixture["drop_ctrl"] as RegionDropCtrl
	var outside_origin := region.to_global(Vector2(-128.0, -128.0))
	if not _drop_from_new_source(drop_ctrl, 1000, 1, outside_origin):
		return false
	var fallback_position := region.to_local(drop_ctrl.drop_fallback.global_position)
	var first_drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(first_drop.position.is_equal_approx(fallback_position), "来源附近无合法位置时必须使用 DropFallback。"):
		return false

	var blockers: Array[StaticBody2D] = []
	for candidate: Vector2 in drop_ctrl._get_search_candidates(fallback_position):
		if candidate.is_equal_approx(fallback_position):
			continue
		var blocker := StaticBody2D.new()
		var blocker_shape := CollisionShape2D.new()
		var blocker_circle := CircleShape2D.new()
		blocker_circle.radius = 4.0
		blocker_shape.shape = blocker_circle
		blocker.add_child(blocker_shape)
		blocker.position = candidate
		region.add_child(blocker)
		blockers.append(blocker)
	await get_tree().physics_frame
	if not _drop_from_new_source(drop_ctrl, 1001, 1, outside_origin):
		return false
	var second_drop := drop_ctrl.get_drop(&"root_surface:2")
	if not _expect(second_drop.position.is_equal_approx(fallback_position), "保底候选耗尽时不同物品可以共享 DropFallback。"):
		return false
	for blocker: StaticBody2D in blockers:
		blocker.free()
	_dispose_fixture(fixture)
	return true


# 验证非活动区域隐藏并关闭检测，重新激活后主动发现已重叠玩家。
# 形参：无。
func _test_region_deactivation_and_reactivation() -> bool:
	var fixture := _create_fixture()
	var region := fixture["region"] as RegionCtrl
	var player := fixture["player"] as PlayerCtrl
	var inventory := player.item_container
	var drop_ctrl := fixture["drop_ctrl"] as RegionDropCtrl
	if not _drop_from_new_source(drop_ctrl, 1001, 1, player.global_position):
		return false
	region.set_region_active(false)
	await get_tree().physics_frame
	var drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(drop) and not drop.monitoring, "停用区域必须关闭动态掉落检测。"):
		return false
	if not _expect(inventory.get_amount(1001) == 0, "非活动区域不能自动拾取。"):
		return false

	region.set_region_active(true)
	await get_tree().physics_frame
	await get_tree().process_frame
	if not _expect(drop_ctrl.get_drop_count() == 0 and inventory.get_amount(1001) == 1, "重新激活后应主动发现重叠掉落。"):
		return false

	_dispose_fixture(fixture)
	return true


# 验证来源和背包都满时右键取消会安全掉地，但不会关闭玩家面板。
# 形参：无。
func _test_cursor_cancel_uses_ground_without_closing_panel() -> bool:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var item_ui_session := main.get_node("UiRoot/ItemUiSession") as ItemUiSessionCtrl
	var player_panel := main.get_node("UiRoot/PlayerPanel") as PlayerPanelCtrl
	var drop_ctrl := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal/RegionDropCtrl") as RegionDropCtrl
	var max_stack := ConfigDb.item.get_max_stack(1000)
	if not _expect(player.item_container.try_add_item(1000, max_stack), "鼠标掉地测试应该先准备一组污水。"):
		return false
	if not _expect(UiStateService.open_player_panel(player).succeeded, "鼠标掉地测试应该打开玩家面板。"):
		return false
	if not _expect(item_ui_session.try_primary_click(player.item_container, 0).succeeded, "应该把整组物品拿到鼠标。"):
		return false
	if not _expect(player.item_container.try_add_item(1000, max_stack * 12), "外部系统应该重新填满全部来源背包。"):
		return false

	var cancel_result := item_ui_session.try_cancel_cursor_item()
	if not _expect(cancel_result.succeeded and item_ui_session.is_cursor_empty(), "右键取消应该把剩余鼠标物品安全放到地面。"):
		return false
	var panel_still_open := player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL
	if not _expect(panel_still_open, "右键取消不能关闭面板。"):
		return false
	var drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(drop) and drop.amount == max_stack, "鼠标剩余物品必须完整保存在当前区域地面。"):
		return false
	if not _expect(player_panel.try_close_panel().succeeded, "鼠标清空后关闭命令应该独立成功。"):
		return false

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	return true


# 创建正式区域、单格背包玩家和已经绑定的掉落控制器。
# 形参：无。
func _create_fixture() -> Dictionary:
	var region := ROOT_SURFACE_SCENE.instantiate() as RegionCtrl
	var player := PLAYER_SCENE.instantiate() as PlayerCtrl
	player.item_container.initial_slot_count = 1
	add_child(region)
	add_child(player)
	player.global_position = Vector2(512.0, 512.0)
	region.region_drop_ctrl.bind_player(player)
	return {"region": region, "player": player, "drop_ctrl": region.region_drop_ctrl}


# 创建单槽源容器并通过正式 API 把全部物品放到地面。
# drop_ctrl：目标区域控制器；item_id、amount：物品；origin：全局来源点。
func _drop_from_new_source(drop_ctrl: RegionDropCtrl, item_id: int, amount: int, origin: Vector2) -> bool:
	var source := ItemContainerComp.new()
	add_child(source)
	if not source.try_add_item(item_id, amount):
		return _expect(false, "测试源容器应该能够加入待掉地物品。")
	var result := drop_ctrl.try_drop_from_container(source, 0, item_id, amount, origin)
	var conserved := result.succeeded and source.get_amount(item_id) == 0
	source.free()
	return _expect(conserved, "容器掉地事务必须成功且精确扣除源物品。")


# 提交一批测试旧掉落，并保持拾取关闭直到调用者显式激活。
# drop_ctrl：目标区域控制器；raw_drops：当前 schema 掉落记录；next_drop_index：下一稳定序号。
func _commit_saved_drops(drop_ctrl: RegionDropCtrl, raw_drops: Array, next_drop_index: int) -> bool:
	var plan := drop_ctrl.build_restore_plan(raw_drops, next_drop_index, [])
	if not _expect(plan.succeeded, "测试旧掉落应该能够建立恢复计划。"):
		return false
	return _expect(drop_ctrl.commit_restore_plan(plan.changes), "测试旧掉落应该能够静默提交。")


# 把局部坐标转换为当前 schema 使用的基础 Dictionary。
# local_position：准备写入测试旧档的区域局部坐标。
func _saved_position(local_position: Vector2) -> Dictionary:
	return {"x": local_position.x, "y": local_position.y}


# 释放一次测试环境并清理世界树注册。
# fixture：_create_fixture 返回的节点集合。
func _dispose_fixture(fixture: Dictionary) -> void:
	var region := fixture["region"] as RegionCtrl
	var player := fixture["player"] as PlayerCtrl
	if is_instance_valid(region):
		region.free()
	if is_instance_valid(player):
		player.free()
	NightService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()


# 清理测试使用的单局 Autoload 状态。
# 形参：无。
func _reset_session_state() -> void:
	NightService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
