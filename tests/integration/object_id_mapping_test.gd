extends Node

# WT-089 对象 ID 段解析、跨领域身份组件和交互路由专项测试。

# 旅行点模板场景，用于确认 SPECIAL 不再伪装成 Facility。
const TRAVEL_PASSAGE_SCENE: PackedScene = preload("res://scenes/interactables/travel_passage.tscn")


# 场景就绪后验证 ID 段、真实身份消费者、交互上下文和存档版本合同。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在对象 ID 测试前完成加载。"):
		return
	if not _test_segment_mapping():
		return
	if not _test_real_identity_consumers():
		return
	if not _test_interaction_contract():
		return

	print("[WorldTreeTest] WT-089 object ID mapping passed")
	get_tree().quit(0)


# 验证规范段首、段内 ID、旧编号和非法段定义。
# 形参：无。
func _test_segment_mapping() -> bool:
	var cases: Array = [
		[10000, GlobalConfig.ObjectKind.FACILITY],
		[11000, GlobalConfig.ObjectKind.FACILITY],
		[11999, GlobalConfig.ObjectKind.FACILITY],
		[20000, GlobalConfig.ObjectKind.NPC],
		[30000, GlobalConfig.ObjectKind.TWIGLING],
		[30001, GlobalConfig.ObjectKind.TWIGLING],
		[40000, GlobalConfig.ObjectKind.RESOURCE_POINT],
		[40003, GlobalConfig.ObjectKind.RESOURCE_POINT],
		[100000, GlobalConfig.ObjectKind.SPECIAL],
		[100001, GlobalConfig.ObjectKind.SPECIAL],
	]
	for case_data: Array in cases:
		var object_id: int = case_data[0]
		var expected_kind: int = case_data[1]
		if not _expect(
			ConfigDb.ids.get_object_kind(object_id) == expected_kind,
			"对象 ID %d 应该解析为 ObjectKind %d。" % [object_id, expected_kind]
		):
			return false

	if not _expect(ConfigDb.ids.get_info(1000) == null, "旧四位交互对象 ID 不应再命中对象 ID 段。"):
		return false
	if not _expect(ConfigDb.ids.get_object_kind(1001) == 0, "物品 ID 1001 不应被迁移到对象 ID 段。"):
		return false
	if not _expect(ConfigDb.ids.get_object_kind(0) == 0, "零 ID 不应解析为 ObjectKind。"):
		return false
	if not _expect(ConfigDb.ids.get_object_kind(-1) == 0, "负数 ID 不应解析为 ObjectKind。"):
		return false
	if not _expect(ConfigDb.ids.get_object_kind(99999) == 0, "未配置的对象 ID 段不应静默回退。"):
		return false

	var invalid_segment_rows := _valid_segment_rows()
	invalid_segment_rows.append({
		"id": 31000,
		"object_kind": GlobalConfig.ObjectKind.TWIGLING,
		"desc": "invalid",
	})
	var invalid_segment_repo := IdsConfigRepo.new(GlobalConfig.CommonTbIds.new(invalid_segment_rows))
	if not _expect(
		not invalid_segment_repo.validate_catalog().succeeded,
		"非规范段首 31000 必须被拒绝。"
	):
		return false

	var duplicate_rows := _valid_segment_rows()
	duplicate_rows.append(duplicate_rows[0].duplicate(true))
	var duplicate_repo := IdsConfigRepo.new(GlobalConfig.CommonTbIds.new(duplicate_rows))
	if not _expect(not duplicate_repo.validate_catalog().succeeded, "重复规范段必须被拒绝。"):
		return false

	var invalid_kind_rows := _valid_segment_rows()
	invalid_kind_rows[0]["object_kind"] = 99
	var invalid_kind_repo := IdsConfigRepo.new(GlobalConfig.CommonTbIds.new(invalid_kind_rows))
	return _expect(not invalid_kind_repo.validate_catalog().succeeded, "非法 ObjectKind 必须被拒绝。")


# 验证设施、资源点、NPC 和 SPECIAL 真实场景组件都从统一 ID 仓库解析身份。
# 形参：无。
func _test_real_identity_consumers() -> bool:
	var source_cases: Array = [
		["res://scenes/world/root_surface/world_tree_root.tscn", "FacilityComp", 10000, GlobalConfig.ObjectKind.FACILITY],
		["res://scenes/interactables/twig_nest.tscn", "FacilityComp", 10001, GlobalConfig.ObjectKind.FACILITY],
		["res://scenes/interactables/simple_purifier.tscn", "FacilityComp", 11000, GlobalConfig.ObjectKind.FACILITY],
		["res://scenes/interactables/treehouse_bed.tscn", "FacilityComp", 11001, GlobalConfig.ObjectKind.FACILITY],
		["res://scenes/interactables/storage_chest.tscn", "FacilityComp", 11002, GlobalConfig.ObjectKind.FACILITY],
		["res://scenes/interactables/task_board.tscn", "FacilityComp", 11003, GlobalConfig.ObjectKind.FACILITY],
		[
			"res://scenes/world/resources/polluted_pool.tscn",
			"ResourcePointComp",
			40000,
			GlobalConfig.ObjectKind.RESOURCE_POINT,
		],
		[
			"res://scenes/world/resources/deadwood_resource_point.tscn",
			"ResourcePointComp",
			40001,
			GlobalConfig.ObjectKind.RESOURCE_POINT,
		],
		[
			"res://scenes/world/resources/loose_stone_resource_point.tscn",
			"ResourcePointComp",
			40002,
			GlobalConfig.ObjectKind.RESOURCE_POINT,
		],
		[
			"res://scenes/world/resources/life_sprout_resource_point.tscn",
			"ResourcePointComp",
			40003,
			GlobalConfig.ObjectKind.RESOURCE_POINT,
		],
		["res://scenes/actors/npcs/twig_steward.tscn", "NpcInteractionSource", 20000, GlobalConfig.ObjectKind.NPC],
	]
	for case_data: Array in source_cases:
		var scene := load(case_data[0]) as PackedScene
		if not _expect(scene != null, "身份消费者场景加载失败：%s。" % case_data[0]):
			return false
		var root := scene.instantiate()
		var source := root.get_node(case_data[1]) as InteractionSourceComp
		var expected_id: int = case_data[2]
		var expected_kind: int = case_data[3]
		if not _expect(source != null, "身份消费者缺少来源组件：%s。" % case_data[0]):
			root.free()
			return false
		var valid := source.get_interaction_object_id() == expected_id
		valid = valid and source.get_interaction_object_kind() == expected_kind
		if not _expect(valid, "身份消费者映射不一致：%s。" % case_data[0]):
			root.free()
			return false
		root.free()

	var travel := TRAVEL_PASSAGE_SCENE.instantiate()
	var travel_source := travel.get_node("StaticInteractionSourceComp") as StaticInteractionSourceComp
	var travel_valid := travel.get_node_or_null("FacilityComp") == null
	travel_valid = travel_valid and travel_source.object_id == 100000
	travel_valid = travel_valid and travel_source.get_interaction_object_kind() == GlobalConfig.ObjectKind.SPECIAL
	if not _expect(travel_valid, "旅行点必须使用 SPECIAL 静态身份，不能包含 FacilityComp。"):
		travel.free()
		return false
	travel.free()

	if not _expect(ConfigDb.twigling.get_type(30000) != null, "采集小人类型 ID 30000 必须存在。"):
		return false
	if not _expect(ConfigDb.twigling.get_type(30001) != null, "制作小人类型 ID 30001 必须存在。"):
		return false
	return true


# 验证 InteractionCtx 不保存可写 ObjectKind，且所有旅行指令仍来自统一配置。
# 形参：无。
func _test_interaction_contract() -> bool:
	var actor := Node.new()
	var target := Node.new()
	var action_target := Node.new()
	var source := FacilityComp.new()
	source.facility_id = 11000
	source.instance_id = &"object_id_test_facility"
	var ctx := InteractionCtx.new(
		actor,
		target,
		action_target,
		source,
		11000,
		source.instance_id,
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	var has_writable_kind := false
	for property: Dictionary in ctx.get_property_list():
		if property.get("name", "") == "object_kind":
			has_writable_kind = true
			break
	if not _expect(not has_writable_kind, "InteractionCtx 不应保存可写 object_kind 字段。"):
		return false
	if not _expect(
		ctx.get_object_kind() == GlobalConfig.ObjectKind.FACILITY,
		"InteractionCtx 应按 object_id 查询 ObjectKind。"
	):
		return false

	var purifier_info := ConfigDb.interaction.get_interact_info(
		11000,
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	if not _expect(
		purifier_info != null and purifier_info.action == GlobalConfig.InteractAct.OPEN,
		"净水器 OPEN 路由应该通过对象 ID 配置解析。"
	):
		return false
	for command: int in [GlobalConfig.InteractCmd.PRIMARY, GlobalConfig.InteractCmd.AUTO]:
		var travel_info := ConfigDb.interaction.get_interact_info(100000, &"main", command)
		if not _expect(
			travel_info != null and travel_info.action == GlobalConfig.InteractAct.TRAVEL,
			"旅行点 %d 路由应该解析为 TRAVEL。" % command
		):
			return false

	actor.free()
	target.free()
	action_target.free()
	source.free()
	return true


# 返回当前正式对象 ID 段的内存配置行。
# 形参：无。
func _valid_segment_rows() -> Array:
	return [
		{"id": 10000, "object_kind": GlobalConfig.ObjectKind.FACILITY, "desc": ""},
		{"id": 20000, "object_kind": GlobalConfig.ObjectKind.NPC, "desc": ""},
		{"id": 30000, "object_kind": GlobalConfig.ObjectKind.TWIGLING, "desc": ""},
		{"id": 40000, "object_kind": GlobalConfig.ObjectKind.RESOURCE_POINT, "desc": ""},
		{"id": 100000, "object_kind": GlobalConfig.ObjectKind.SPECIAL, "desc": ""},
	]


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
