extends Node

# WT-037 嫩枝名册 ID 分配、原子创建、重入和保存快照专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")


# 场景就绪后验证名册的创建事务和稳定编号合同。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var first_marker := _add_marker(region, "RosterSpawnOne", Vector2(180, 180))
	var occupied_marker := _add_marker(region, "RosterSpawnOccupied", Vector2(180, 180))
	var second_marker := _add_marker(region, "RosterSpawnTwo", Vector2(280, 180))
	var observed := {"created": 0, "lookup_valid": false}
	roster.twigling_created.connect(func(twigling: TwiglingCtrl) -> void:
		observed["created"] += 1
		observed["lookup_valid"] = roster.get_twigling(twigling.actor_instance_id) == twigling
	)

	var first_result := roster.try_create_twigling(30000, first_marker)
	if not _expect(first_result.succeeded, "名册第一次创建应该成功。"):
		return
	var first := first_result.changes["twigling"] as TwiglingCtrl
	if not _expect(first.actor_instance_id == &"twigling_0001", "第一次创建应该分配 twigling_0001。"):
		return
	if not _expect(observed == {"created": 1, "lookup_valid": true}, "创建信号应该在名册提交后发出。"):
		return

	var occupied_result := roster.try_create_twigling(30000, occupied_marker)
	if not _expect(not occupied_result.succeeded, "被占用出生点应该拒绝创建。"):
		return
	if not _expect(roster.get_save_data()["next_twigling_index"] == 2, "创建失败不能消耗下一个实例编号。"):
		return

	var reentrant := {"result": null}
	var reentrant_marker := _add_marker(region, "RosterSpawnReentrant", Vector2(380, 180))
	roster.twigling_created.connect(func(twigling: TwiglingCtrl) -> void:
		if twigling.actor_instance_id == &"twigling_0002":
			reentrant["result"] = roster.try_create_twigling(30000, reentrant_marker)
	)
	var second_result := roster.try_create_twigling(30000, second_marker)
	if not _expect(second_result.succeeded, "名册第二次创建应该成功。"):
		return
	var reentrant_result := reentrant["result"] as SystemResult
	if not _expect(reentrant_result != null and reentrant_result.succeeded, "创建提交后的信号回调应该允许下一次独立创建。"):
		return
	if not _expect(roster.get_twigling(&"twigling_0002") != null, "第二只嫩枝应该保留稳定 ID。"):
		return
	if not _expect(roster.get_twigling(&"twigling_0003") != null, "重入创建应该分配下一个稳定 ID。"):
		return
	if not _expect(roster.get_twiglings().size() == 3, "名册应该只登记三只成功创建的嫩枝。"):
		return

	var save_data := roster.get_save_data()
	if not _expect(save_data["next_twigling_index"] == 4, "名册快照应该保存下一个编号。"):
		return
	var validation := roster.can_load_save_data(save_data)
	if not _expect(validation.succeeded, "当前名册快照应该通过恢复预检。"):
		return

	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-037 twigling roster passed")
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
