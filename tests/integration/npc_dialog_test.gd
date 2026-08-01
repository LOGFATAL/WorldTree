extends Node

# WT-046A NPC 配置、统一条件查询和链选择专项测试。

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")


# 跳过正式区域装配，只保留 FacilityRegistryCtrl 所需的区域身份。
class TestRegion extends RegionCtrl:
	func _ready() -> void:
		pass


func _ready() -> void:
	if not _test_catalog_and_dialog_contract():
		return
	if not _test_condition_comparisons_and_facility_uniqueness():
		return
	if not await _test_formal_chain_selection():
		return
	print("[WorldTreeTest] WT-046A npc dialog passed")
	get_tree().quit(0)


# 验证正式 catalog/dialog 查询、规范段身份和代表性静态失败。
func _test_catalog_and_dialog_contract() -> bool:
	if not _expect(ConfigDb.is_loaded() and ConfigDb.npc != null, "NPC 配置仓库必须在启动时完成加载。"):
		return false
	if not _expect(
		ConfigDb.npc.get_display_name(20000) == "嫩枝管家"
		and ConfigDb.npc.get_display_name(20001) == "种子守",
		"NPC 玩家可见名称必须唯一来自 catalog。"
	):
		return false
	if not _expect(
		ConfigDb.ids.get_object_kind(20000) == GlobalConfig.ObjectKind.NPC
		and ConfigDb.ids.get_object_kind(20001) == GlobalConfig.ObjectKind.NPC,
		"20000 与 20001 必须由同一 NPC 规范段解析。"
	):
		return false
	var steward_dialog := ConfigDb.npc.get_dialog(20000)
	if not _expect(
		steward_dialog != null
		and steward_dialog.chains.size() == 3
		and steward_dialog.chains[0].id == 0
		and steward_dialog.chains[0].repeat
		and steward_dialog.chains[0].conds.is_empty(),
		"枝管家 dialog 必须保留首项默认链合同。"
	):
		return false

	var invalid_default := _build_repo([{
		"id": 20000,
		"chains": [{"id": 1, "repeat": true, "conds": [], "dialogs": [{"id": 1, "text": "对白"}]}],
	}])
	if not _expect(
		not invalid_default.validate_catalog(ConfigDb.ids, ConfigDb.facility).succeeded,
		"非零首项链必须被配置校验拒绝。"
	):
		return false
	var duplicate_dialog := _build_repo([{
		"id": 20000,
		"chains": [{
			"id": 0,
			"repeat": true,
			"conds": [],
			"dialogs": [{"id": 1, "text": "第一句"}, {"id": 1, "text": "重复 ID"}],
		}],
	}])
	return _expect(
		not duplicate_dialog.validate_catalog(ConfigDb.ids, ConfigDb.facility).succeeded,
		"同一链内重复对白 ID 必须被配置校验拒绝。"
	)


# 验证五种比较、AND、正常不满足，以及设施缺失和重复的不可判断语义。
func _test_condition_comparisons_and_facility_uniqueness() -> bool:
	var registry := FacilityRegistryCtrl.new()
	var condition_ctrl := GameConditionCtrl.new()
	condition_ctrl.facility_registry_ctrl = registry
	add_child(registry)
	add_child(condition_ctrl)
	var key := Vector2i(GlobalConfig.CondType.BUILDING_LEVEL, WorldTreeCtrl.WORLD_TREE_FACILITY_ID)
	var comparisons := [
		[GlobalConfig.CondOpt.GTE, 2, true],
		[GlobalConfig.CondOpt.GT, 2, false],
		[GlobalConfig.CondOpt.EQ, 2, true],
		[GlobalConfig.CondOpt.LTE, 2, true],
		[GlobalConfig.CondOpt.LT, 2, false],
	]
	for row: Array in comparisons:
		var result := condition_ctrl.evaluate(_condition(int(row[0]), int(row[1])), {key: 2})
		if not _expect(
			result.succeeded and bool(result.changes["satisfied"]) == bool(row[2]),
			"BUILDING_LEVEL 比较边界错误：%s。" % row
		):
			return false
	var all_result := condition_ctrl.evaluate_all([
		_condition(GlobalConfig.CondOpt.GTE, 2),
		_condition(GlobalConfig.CondOpt.LT, 3),
	], {key: 2})
	if not _expect(all_result.succeeded and bool(all_result.changes["satisfied"]), "多条件必须使用 AND 语义。"):
		return false
	var unmet := condition_ctrl.evaluate(_condition(GlobalConfig.CondOpt.GTE, 3), {key: 2})
	if not _expect(unmet.succeeded and not bool(unmet.changes["satisfied"]), "正常不满足不能伪装成查询失败。"):
		return false
	if not _expect(
		not condition_ctrl.evaluate(_condition(GlobalConfig.CondOpt.GTE, 1)).succeeded,
		"设施缺失时 BUILDING_LEVEL 必须不可判断。"
	):
		return false

	var first := _build_region_with_world_tree(&"condition_first", 2)
	add_child(first)
	if not _expect(registry.register_region(first).succeeded, "第一座测试世界树设施应该能够登记。"):
		return false
	var live_result := condition_ctrl.evaluate(_condition(GlobalConfig.CondOpt.EQ, 2))
	if not _expect(live_result.succeeded and bool(live_result.changes["satisfied"]), "条件查询必须读取登记设施实时等级。"):
		return false
	var second := _build_region_with_world_tree(&"condition_second", 2)
	add_child(second)
	if not _expect(registry.register_region(second).succeeded, "第二座同类测试设施应该能够进入注册表。"):
		return false
	return _expect(
		not condition_ctrl.evaluate(_condition(GlobalConfig.CondOpt.EQ, 2)).succeeded,
		"同类型设施重复时 BUILDING_LEVEL 必须不可判断。"
	)


# 验证正式 Main 中按配置数组顺序选最后可用链，并在条件切换后保留各链进度。
func _test_formal_chain_selection() -> bool:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	var progress := main.get_node("ServicesRoot/NpcTalkProgressCtrl") as NpcTalkProgressCtrl
	var facility := main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/SetPieces/WorldTreeRoot/FacilityComp"
	) as FacilityComp
	var first := panel._select_dialogue_plan(20000)
	if not _expect(_plan_matches(first, 0, 1), "Lv1 首次请求必须选择默认链第一句。"):
		return false
	if not _expect(progress.commit_display_plan(first.changes).succeeded, "默认链第一句提交失败。"):
		return false
	var second := panel._select_dialogue_plan(20000)
	if not _expect(_plan_matches(second, 0, 2), "默认链必须按数组位置推进到第二句。"):
		return false
	if not _expect(progress.commit_display_plan(second.changes).succeeded, "默认链第二句提交失败。"):
		return false

	facility.restore_level(2)
	var level_two := panel._select_dialogue_plan(20000)
	if not _expect(_plan_matches(level_two, 1, 1), "Lv2 必须切换到后置条件链。"):
		return false
	if not _expect(progress.commit_display_plan(level_two.changes).succeeded, "Lv2 条件链第一句提交失败。"):
		return false
	facility.restore_level(1)
	var fallback := panel._select_dialogue_plan(20000)
	if not _expect(_plan_matches(fallback, 0, 2), "条件失效后必须回到默认链并保留末句进度。"):
		return false
	facility.restore_level(2)
	var resumed := panel._select_dialogue_plan(20000)
	if not _expect(_plan_matches(resumed, 1, 2), "条件恢复后必须从条件链下一句继续。"):
		return false
	facility.restore_level(3)
	var highest := panel._select_dialogue_plan(20000)
	if not _expect(_plan_matches(highest, 2, 1), "多条条件链可用时必须选择配置数组最后一项。"):
		return false

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	return true


func _build_repo(dialog_rows: Array) -> NpcConfigRepo:
	var catalog_rows := [{"id": 20000, "key": "twig_steward", "name": "嫩枝管家", "desc": "测试"}]
	return NpcConfigRepo.new(
		GlobalConfig.NpcTbNpcInfo.new(catalog_rows),
		GlobalConfig.NpcTbDialog.new(dialog_rows),
		GlobalConfig.NpcTbNpcUnlock.new([]),
		GlobalConfig.NpcTbSchedule.new([]),
		GlobalConfig.NpcTbSchedulePlan.new([]),
		GlobalConfig.NpcTbNpcSetting.new([{"id": "default", "move_speed": 80.0}])
	)


func _condition(opt: int, target_value: int) -> GlobalConfig.Condition:
	return GlobalConfig.Condition.new({
		"type": GlobalConfig.CondType.BUILDING_LEVEL,
		"opt": opt,
		"target_id": WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		"target_value": target_value,
	})


func _build_region_with_world_tree(region_id: StringName, level: int) -> TestRegion:
	var region := TestRegion.new()
	region.region_id = region_id
	var facility := FacilityComp.new()
	facility.facility_id = WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	facility.level = level
	facility.instance_id = StringName("%s_world_tree" % region_id)
	region.add_child(facility)
	return region


func _plan_matches(result: SystemResult, chain_id: int, dialog_id: int) -> bool:
	return (
		result.succeeded
		and int(result.changes.get("chain_id", -1)) == chain_id
		and int(result.changes.get("dialog_id", -1)) == dialog_id
	)


func _reset_session_state() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
