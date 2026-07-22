extends Node

# WT-039 RegionActor 正式交互旅行、稳定到达格和玩家运行时隔离专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const WAIT_FRAMES := 600


# 场景就绪后验证两只嫩枝依次通过同一正式通道同步换区。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var root_surface := host.initial_region
	if not _expect(host.initialize_new_session(39003).succeeded, "区域角色旅行测试应该初始化新会话。"):
		return
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var camera := main.get_node("WorldRoot/CameraRig") as PixelCameraFollow
	var passage_root := root_surface.get_node("Interactables/WorldTreeMiddleEntrance") as Node2D
	var passage := passage_root.get_node("MainInteractable") as InteractableComp
	var travel := passage_root.get_node("TravelComp") as TravelComp
	var travel_point := passage_root.get_node("TravelPoint") as Marker2D
	var travel_point_bound := travel.allow_region_actors and travel.region_actor_travel_point == travel_point
	if not _expect(travel_point_bound, "正式通道必须显式绑定区域角色 TravelPoint。"):
		return
	var travel_point_walkable := root_surface.region_navigation_ctrl.is_world_position_walkable(
		travel_point.global_position
	)
	if not _expect(travel_point_walkable, "TravelPoint 必须位于可走格。"):
		return

	var first := _create_twigling(roster, root_surface, "ActorTravelOne", Vector2(440, 430))
	var second := _create_twigling(roster, root_surface, "ActorTravelTwo", Vector2(600, 430))
	if not _expect(is_instance_valid(first) and is_instance_valid(second), "旅行测试应该创建两只嫩枝。"):
		return
	var active_region_before := host.get_active_region_id()
	var player_id := player.get_instance_id()
	var camera_id := camera.get_instance_id()
	var reentrant_results: Array[SystemResult] = []
	host.region_registered.connect(func(_region: RegionCtrl) -> void:
		reentrant_results.append(travel.request_travel(first))
	, CONNECT_ONE_SHOT)
	if not _expect(first.nav_ctrl.try_travel_via(passage).succeeded, "第一只嫩枝应该接受正式旅行命令。"):
		return
	if not await _wait_for_region(first, &"world_tree_middle"):
		return
	if not _expect(reentrant_results.size() == 1 and not reentrant_results[0].succeeded, "目标区域注册回调不能重入同一角色旅行事务。"):
		return
	if not _expect(second.nav_ctrl.try_travel_via(passage).succeeded, "第二只嫩枝应该依次使用同一通道。"):
		return
	if not await _wait_for_region(second, &"world_tree_middle"):
		return

	var middle := host.get_registered_region(&"world_tree_middle")
	var first_cell := middle.region_navigation_ctrl.world_to_cell(first.global_position)
	var second_cell := middle.region_navigation_ctrl.world_to_cell(second.global_position)
	if not _expect(first.get_parent() == middle.actors and second.get_parent() == middle.actors, "旅行后嫩枝必须直属目标 Actors。"):
		return
	if not _expect(first_cell != second_cell, "多个嫩枝必须获得不同的稳定到达格。"):
		return
	if not _expect(not first.is_high_fidelity_active() and not second.is_high_fidelity_active(), "进入非活动区域后高精度应该停用。"):
		return
	var player_runtime_unchanged := host.get_active_region_id() == active_region_before
	player_runtime_unchanged = player_runtime_unchanged and player.get_instance_id() == player_id
	player_runtime_unchanged = player_runtime_unchanged and camera.get_instance_id() == camera_id
	if not _expect(player_runtime_unchanged, "RegionActor 旅行不能改变玩家活动区域、玩家或相机实例。"):
		return

	var third := _create_twigling(roster, root_surface, "ActorTravelThree", Vector2(520, 460))
	FeedbackService.set_message("反馈哨兵")
	var mismatched := host.request_travel(third, &"back_mountain", &"from_root_surface", travel)
	if not _expect(not mismatched.succeeded, "区域角色请求参数必须与正式通道目的地一致。"):
		return
	travel.allow_region_actors = false
	var rejected := passage.request_interaction(third, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(not rejected.succeeded, "关闭 allow_region_actors 后正式交互必须拒绝嫩枝。"):
		return
	if not _expect(FeedbackService.get_latest_message() == "反馈哨兵", "非玩家旅行失败不能覆盖玩家反馈。"):
		return

	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-039 region actor travel passed")
	get_tree().quit(0)


# 在指定区域创建一只正式嫩枝。
# roster：当前 Main 的嫩枝名册。
# region：出生区域。
# marker_name：测试 Marker 名称。
# position_value：区域局部出生坐标。
func _create_twigling(
	roster: TwiglingRosterCtrl,
	region: RegionCtrl,
	marker_name: String,
	position_value: Vector2
) -> TwiglingCtrl:
	var marker := Marker2D.new()
	marker.name = marker_name
	marker.position = position_value
	region.actors.add_child(marker)
	var result := roster.try_create_twigling(30000, marker)
	return result.changes.get("twigling") as TwiglingCtrl if result.succeeded else null


# 等待指定嫩枝完成同步旅行并进入目标区域。
# twigling：正在执行旅行导航的嫩枝。
# region_id：期望到达的区域 ID。
func _wait_for_region(twigling: TwiglingCtrl, region_id: StringName) -> bool:
	for _frame: int in WAIT_FRAMES:
		if not twigling.nav_ctrl.is_navigating() and twigling.get_region_id() == region_id:
			return true
		await get_tree().physics_frame
	return _expect(false, "区域角色旅行等待超时。")


# 验证测试条件，失败时结束当前 Godot 进程。
# condition：必须满足的条件。
# message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
