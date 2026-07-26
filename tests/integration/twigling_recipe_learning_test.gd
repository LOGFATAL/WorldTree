extends Node

const MAIN_SCENE := preload("res://scenes/app/main.tscn")


func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(host.initialize_new_session(85001).succeeded, "配方学习测试应该初始化正式区域。"):
		return
	var region := host.get_registered_region(&"root_surface")
	var work_point := main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/SetPieces/WorldTreeRoot/FacilityWorkPoint"
	) as WorkPointComp
	var marker := Marker2D.new()
	region.actors.add_child(marker)
	marker.global_position = work_point.get_entry_target().global_position
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var craft_result := roster.try_create_twigling(30001, marker)
	marker.global_position += Vector2(32, 0)
	var gather_result := roster.try_create_twigling(30000, marker)
	if not _expect(
		craft_result.succeeded and gather_result.succeeded,
		"测试应该创建两种正式小人：%s / %s" % [craft_result.message, gather_result.message]
	):
		return
	var craft := craft_result.changes["twigling"] as TwiglingCtrl
	var gather := gather_result.changes["twigling"] as TwiglingCtrl
	if not _expect(craft.get_learned_recipe_ids().is_empty(), "制作小人初始不应掌握配方。"):
		return
	if not _expect(not gather.try_learn_recipe(1000).succeeded, "采集小人不能学习制作配方。"):
		return
	var observed := {"learned_signal_count": 0}
	craft.recipe_learned.connect(func(_recipe_id: int) -> void: observed["learned_signal_count"] += 1)
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	player.global_position = craft.global_position
	var work_ctrl := main.get_node(
		"ServicesRoot/TwiglingTaskCtrl/TwiglingCraftWorkCtrl"
	) as TwiglingCraftWorkCtrl
	if not _expect(work_ctrl.request_follow_learning(craft, player, true).succeeded, "制作小人应该开始跟学。"):
		return
	var processing := host.world_tree_ctrl.processing_comp
	if not _expect(host.world_tree_ctrl.input_container.try_add_item(1000, 2), "测试应该准备两份污水。"):
		return
	if not _expect(processing.set_selected_recipe(1000).succeeded, "玩家应该能够选择世界树净水。"):
		return
	player.global_position += Vector2(320.0, 0.0)
	processing._run_auto_check()
	processing._process(processing.active_duration)
	if not _expect(not craft.has_learned_recipe(1000), "玩家不在加工设施教学范围内时不能教学。"):
		return
	player.global_position = craft.global_position
	processing._run_auto_check()
	processing._process(processing.active_duration)
	if not _expect(craft.has_learned_recipe(1000), "教学范围内跟学小人应该学会真实完成的配方。"):
		return
	if not _expect(observed["learned_signal_count"] == 1, "首次学习应该只发送一次信号。"):
		return
	if not _expect(
		craft.try_learn_recipe(1000).succeeded and observed["learned_signal_count"] == 1,
		"重复学习必须幂等。"
	):
		return
	var save_data := craft.get_save_data()
	if not _expect(save_data["learned_recipe_ids"] == [1000], "小人存档应该保存升序配方知识。"):
		return
	main.queue_free()
	print("[WorldTreeTest] WT-085 recipe learning passed")
	get_tree().quit(0)


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
