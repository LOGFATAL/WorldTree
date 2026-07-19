extends Node

# WT-038 schema v6 巢庭四种合法状态往返、静默恢复和非法组合拒绝专项测试。

# 正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 本测试独占的存档根目录。
const TEST_SAVE_ROOT: String = "user://tests/wt038_twig_nest_save"

# 测试使用的固定存档槽位。
const TEST_SLOT: int = 1

# Level 0 且尚未修复的状态名称。
const STATE_LEVEL_ZERO: StringName = &"level_zero"

# 修复后等待首次免费出生的状态名称。
const STATE_FIRST_FREE: StringName = &"first_free"

# 首次出生完成且没有 pending 的状态名称。
const STATE_NONE: StringName = &"none"

# 已支付成本并等待夜晚出生的状态名称。
const STATE_PAID: StringName = &"paid"

# 各合法状态构建出的完整快照。
var _snapshots: Dictionary[StringName, Dictionary] = {}

# 当前快照中外部巢庭的稳定设施实例 ID。
var _nest_instance_id: String = ""

# 恢复期间收到的培育提交信号数量。
var _cultivation_signal_count: int = 0

# 恢复期间收到的出生完成信号数量。
var _birth_signal_count: int = 0

# 恢复期间收到的巢庭普通状态变化信号数量。
var _state_signal_count: int = 0

# 当前隐藏恢复完成信号数量。
var _load_completed_count: int = 0


# 构造四种合法状态并验证完整往返和非法快照拒绝。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = TEST_SAVE_ROOT
	_reset_session_state()
	SaveService.clear_slot(TEST_SLOT)
	for state: StringName in [STATE_LEVEL_ZERO, STATE_FIRST_FREE, STATE_NONE, STATE_PAID]:
		if not _test_state_round_trip(state):
			return
	if not _test_invalid_snapshots():
		return

	_reset_session_state()
	SaveService.clear_slot(TEST_SLOT)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-038 twig nest save passed")
	get_tree().quit(0)


# 构造指定合法状态，完成 schema v6 文件层验证和 Main 隐藏恢复往返。
# state：准备测试的四种稳定状态名称之一。
func _test_state_round_trip(state: StringName) -> bool:
	var snapshot := _build_snapshot_for_state(state)
	if snapshot.is_empty():
		return false
	_snapshots[state] = snapshot
	var envelope := _build_envelope(snapshot)
	if not _expect(SaveService._prepare_snapshot(envelope).succeeded, "schema v6 巢庭快照应该通过文件层验证。"):
		return false
	var nest_data := snapshot["twig_nest"] as Dictionary
	if not _expect(nest_data.size() == 3 and not nest_data.has("level"), "twig_nest 分区不能重复保存设施等级。"):
		return false
	if not _expect(not nest_data.has("twiglings") and not nest_data.has("capacity"), "twig_nest 不能重复保存名册或容量。"):
		return false

	var restored := _create_main(true)
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _prepare_restore_environment(restored_save, snapshot):
		return false
	var restored_nest := restored_save.twig_nest_ctrl
	_reset_signal_counts()
	restored_nest.cultivation_submitted.connect(_on_cultivation_submitted)
	restored_nest.birth_completed.connect(_on_birth_completed)
	restored_nest.nest_state_changed.connect(_on_nest_state_changed)
	restored_save.load_completed.connect(_on_load_completed)
	if not _expect(restored_save.can_restore_snapshot(snapshot).succeeded, "合法巢庭快照应该通过完整恢复预检。"):
		return false
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "合法巢庭快照应该完成隐藏恢复。"):
		return false
	if not _expect(restored_nest.get_save_data() == nest_data, "巢庭状态恢复后必须与原快照等价。"):
		return false
	var expected_level := _get_saved_nest_level(snapshot)
	if not _expect(restored_nest.facility_comp.level == expected_level, "外部巢庭等级应该由设施分区恢复。"):
		return false
	var expected_count := ((snapshot["twiglings"] as Dictionary)["units"] as Dictionary).size()
	if not _expect(restored_save.twigling_roster_ctrl.get_twiglings().size() == expected_count, "名册应该独立恢复小人。"):
		return false
	var no_domain_signals := _cultivation_signal_count == 0 and _birth_signal_count == 0 and _state_signal_count == 0
	if not _expect(no_domain_signals and _load_completed_count == 1, "恢复只能发出一次 load_completed。"):
		return false

	restored.free()
	_reset_session_state()
	return true


# 验证非法 pending、类型、容量、Level 0 人口和旧 schema 均被拒绝。
# 形参：无。
func _test_invalid_snapshots() -> bool:
	var paid_snapshot := _snapshots[STATE_PAID].duplicate(true) as Dictionary
	var candidate := _create_main(true)
	var main_save := candidate.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _prepare_restore_environment(main_save, paid_snapshot):
		return false

	var invalid_kind := paid_snapshot.duplicate(true)
	(invalid_kind["twig_nest"] as Dictionary)["pending_kind"] = "unknown"
	if not _expect(not main_save.can_restore_snapshot(invalid_kind).succeeded, "非法 pending_kind 必须拒绝读档。"):
		return false
	var invalid_type := paid_snapshot.duplicate(true)
	(invalid_type["twig_nest"] as Dictionary)["pending_type_id"] = 999999
	if not _expect(not main_save.can_restore_snapshot(invalid_type).succeeded, "失效 pending_type_id 必须拒绝读档。"):
		return false
	var invalid_first := paid_snapshot.duplicate(true)
	(invalid_first["twig_nest"] as Dictionary)["first_birth_completed"] = false
	if not _expect(not main_save.can_restore_snapshot(invalid_first).succeeded, "PAID 与首次出生状态冲突必须拒绝。"):
		return false
	var over_capacity := paid_snapshot.duplicate(true)
	var units := ((over_capacity["twiglings"] as Dictionary)["units"] as Dictionary)
	var template := units.values()[0].duplicate(true) as Dictionary
	units["twigling_0002"] = template.duplicate(true)
	units["twigling_0003"] = template.duplicate(true)
	(over_capacity["twiglings"] as Dictionary)["next_twigling_index"] = 4
	if not _expect(not main_save.can_restore_snapshot(over_capacity).succeeded, "名册加 pending 超容量必须拒绝。"):
		return false
	var level_zero_with_roster := _snapshots[STATE_NONE].duplicate(true) as Dictionary
	_set_saved_nest_level(level_zero_with_roster, 0)
	level_zero_with_roster["twig_nest"] = {
		"first_birth_completed": false,
		"pending_kind": "none",
		"pending_type_id": 0,
	}
	if not _expect(not main_save.can_restore_snapshot(level_zero_with_roster).succeeded, "Level 0 不能恢复已有小人的名册。"):
		return false

	var old_envelope := _build_envelope(paid_snapshot)
	old_envelope["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION - 1
	if not _expect(not SaveService._prepare_snapshot(old_envelope).succeeded, "schema v4 必须保持不兼容。"):
		return false
	candidate.free()
	_reset_session_state()
	return true


# 使用正式玩法动作构造指定巢庭状态并返回完整玩法快照。
# state：准备构造的四种稳定状态名称之一。
func _build_snapshot_for_state(state: StringName) -> Dictionary:
	SaveService.activate_slot(TEST_SLOT, false)
	var source := _create_main(false)
	var main_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var nest := main_save.twig_nest_ctrl
	_nest_instance_id = String(nest.facility_comp.instance_id)
	if not _advance_nest_to_state(main_save, state):
		source.free()
		_reset_session_state()
		return {}
	var snapshot_result := main_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "无法为状态 %s 构建巢庭快照。" % state):
		return {}
	var snapshot := (snapshot_result.changes["snapshot"] as Dictionary).duplicate(true)
	source.free()
	_reset_session_state()
	return snapshot


# 通过修复、夜晚和培育入口把当前新会话推进到指定合法状态。
# main_save：当前正式 Main 的存档编排器。
# state：准备到达的稳定状态名称。
func _advance_nest_to_state(main_save: MainSaveCtrl, state: StringName) -> bool:
	if state == STATE_LEVEL_ZERO:
		return true
	var nest := main_save.twig_nest_ctrl
	var repair := nest.get_parent().get_node("FacilityRepairComp") as FacilityRepairComp
	var player_inventory := main_save.player.item_container
	if not _expect(player_inventory.try_add_items(repair.get_repair_costs()), "存档测试无法准备巢庭修复成本。"):
		return false
	if not _expect(repair.try_repair(player_inventory).succeeded, "存档测试无法修复巢庭。"):
		return false
	if state == STATE_FIRST_FREE:
		return true
	if not _expect(NightService.resolve_night().succeeded, "存档测试无法完成首次免费出生。"):
		return false
	if state == STATE_NONE:
		return true
	if state != STATE_PAID:
		return _expect(false, "存档测试收到未知巢庭状态。")
	var costs := nest.get_current_cultivation_costs()
	if not _expect(player_inventory.try_add_items(costs), "存档测试无法准备完整培育成本。"):
		return false
	return _expect(nest.try_submit_cultivation(player_inventory).succeeded, "存档测试无法提交 PAID pending。")


# 创建正式 Main，并按需保持整棵候选树禁止处理。
# disabled：true 用于隐藏恢复候选，false 用于构造新游戏快照。
func _create_main(disabled: bool) -> Node:
	var main := MAIN_SCENE.instantiate()
	if disabled:
		main.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(main)
	if not disabled:
		var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
		assert(region_host.initialize_new_session(380042).succeeded, "TwigNestSaveTest：新区域会话初始化失败。")
	return main


# 为隐藏候选准备已访问区域和资源恢复环境。
# main_save：候选 Main 的存档编排器。
# snapshot：准备恢复的完整玩法快照。
func _prepare_restore_environment(main_save: MainSaveCtrl, snapshot: Dictionary) -> bool:
	var session := snapshot["session"] as Dictionary
	var visited := session["visited_region_ids"] as Array
	if not _expect(main_save.region_host_ctrl.prepare_visited_regions(visited).succeeded, "恢复测试无法准备已访问区域。"):
		return false
	var world_seed := int(session["world_seed"])
	return _expect(main_save.region_host_ctrl.prepare_resource_restore(world_seed).succeeded, "恢复测试无法准备区域资源。")


# 为玩法快照补充当前 SaveService 信封字段。
# snapshot：不含顶层元数据的完整玩法快照。
func _build_envelope(snapshot: Dictionary) -> Dictionary:
	var envelope := snapshot.duplicate(true)
	envelope["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION
	envelope["game_version"] = SaveService.GAME_VERSION
	envelope["saved_at_utc"] = "2026-07-20T00:00:00Z"
	return envelope


# 从地表设施分区取得巢庭保存等级。
# snapshot：包含 root_surface 设施存档的完整快照。
func _get_saved_nest_level(snapshot: Dictionary) -> int:
	var facilities := snapshot["regions"]["root_surface"]["facilities"] as Dictionary
	return int((facilities[_nest_instance_id] as Dictionary)["level"])


# 修改测试快照中唯一外部巢庭的设施等级。
# snapshot：准备修改的完整测试快照。
# level：准备写入的候选等级。
func _set_saved_nest_level(snapshot: Dictionary, level: int) -> void:
	var facilities := snapshot["regions"]["root_surface"]["facilities"] as Dictionary
	(facilities[_nest_instance_id] as Dictionary)["level"] = level


# 清零当前隐藏恢复的信号计数。
# 形参：无。
func _reset_signal_counts() -> void:
	_cultivation_signal_count = 0
	_birth_signal_count = 0
	_state_signal_count = 0
	_load_completed_count = 0


# 记录恢复期间意外发出的培育提交信号。
# _kind：恢复不应发出的 pending 类型。
# _type_id：恢复不应发出的嫩枝类型 ID。
func _on_cultivation_submitted(_kind: TwigNestCtrl.PendingKind, _type_id: int) -> void:
	_cultivation_signal_count += 1


# 记录恢复期间意外发出的出生完成信号。
# _kind：恢复不应发出的 pending 类型。
# _twigling：恢复不应创建并发布的嫩枝。
func _on_birth_completed(_kind: TwigNestCtrl.PendingKind, _twigling: TwiglingCtrl) -> void:
	_birth_signal_count += 1


# 记录恢复期间意外发出的巢庭普通状态变化信号。
# 形参：无。
func _on_nest_state_changed() -> void:
	_state_signal_count += 1


# 记录完整隐藏恢复完成信号。
# 形参：无。
func _on_load_completed() -> void:
	_load_completed_count += 1


# 清理不同正式 Main 之间的单局 Autoload 状态。
# 形参：无。
func _reset_session_state() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	SaveService.clear_active_slot()


# 验证测试条件，失败时输出说明并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
