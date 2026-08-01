extends Node

# WT-011 SaveService 五槽位、文件轮换、坏档、备份恢复和写盘锁集成测试。

# 本测试独占的 user:// 存档根，禁止接触开发者真实槽位。
const TEST_SAVE_ROOT: String = "user://tests/wt011_save_service"


# 依次验证 SaveService 文件层验收矩阵。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = TEST_SAVE_ROOT
	_cleanup_slots()
	if not _test_empty_and_invalid_slots():
		return
	if not _test_write_rotation_and_backup_recovery():
		return
	if not _test_legacy_schema_rejected():
		return
	if not _test_release_intent_schema_validation():
		return
	if not _test_talk_progress_schema_validation():
		return
	if not _test_npc_roster_schema_validation():
		return
	if not _test_corrupted_unsupported_and_lock():
		return
	_cleanup_slots()
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-011 save service passed")
	get_tree().quit(0)


# 验证固定五槽位、空槽位状态和越界请求。
# 形参：无。
func _test_empty_and_invalid_slots() -> bool:
	var slots := SaveService.inspect_slots()
	if not _expect(slots.size() == 5, "SaveService 必须固定返回五个槽位。"):
		return false
	for index: int in slots.size():
		if not _expect(slots[index].slot_id == index + 1, "槽位编号必须固定为 1 至 5。"):
			return false
		if not _expect(slots[index].status == SaveSlotInfo.Status.EMPTY, "测试初始槽位必须为空。"):
			return false
	if not _expect(not SaveService.read_slot(0).succeeded, "槽位 0 必须被拒绝。"):
		return false
	return _expect(not SaveService.activate_slot(6, false).succeeded, "槽位 6 必须被拒绝。")


# 验证首次写入、第二次轮换、遗留 tmp 清理和正式档损坏时的备份读取。
# 形参：无。
func _test_write_rotation_and_backup_recovery() -> bool:
	SaveService.activate_slot(1, false)
	if not _expect(SaveService.write_active_snapshot(_build_gameplay_snapshot(2)).succeeded, "首次写盘应该成功。"):
		return false
	if not _expect(SaveService.write_active_snapshot(_build_gameplay_snapshot(3)).succeeded, "第二次写盘应该成功。"):
		return false

	var slot := SaveService.inspect_slots()[0] as SaveSlotInfo
	if not _expect(slot.status == SaveSlotInfo.Status.VALID and slot.day == 3, "正式档应该显示第二次睡眠摘要。"):
		return false
	var temp_path := "%s/slot_1/save.tmp" % TEST_SAVE_ROOT
	if not _expect(_write_text(temp_path, "stale tmp"), "测试应该能够写入遗留 tmp。"):
		return false
	SaveService.inspect_slots()
	if not _expect(not FileAccess.file_exists(temp_path), "槽位检查必须清理遗留 tmp。"):
		return false

	var save_path := "%s/slot_1/save.json" % TEST_SAVE_ROOT
	if not _expect(_write_text(save_path, "{broken"), "测试应该能够损坏正式档。"):
		return false
	slot = SaveService.inspect_slots()[0]
	if not _expect(slot.status == SaveSlotInfo.Status.BACKUP_RECOVERABLE, "正式档损坏且 bak 有效时应可恢复备份。"):
		return false
	var read_result := SaveService.read_slot(1)
	if not _expect(read_result.succeeded and read_result.changes["source"] == SaveService.SOURCE_BACKUP, "读档应明确使用 bak。"):
		return false
	if not _expect(int(read_result.changes["snapshot"]["clock"]["day"]) == 2, "bak 应保留上一份正式快照。"):
		return false

	SaveService.activate_slot(1, true)
	if not _expect(SaveService.write_active_snapshot(_build_gameplay_snapshot(4)).succeeded, "备份恢复会话应能提交新正式档。"):
		return false
	var backup_result := SaveService._read_candidate("%s/slot_1/save.bak" % TEST_SAVE_ROOT)
	var backup_day := int(backup_result.changes["snapshot"]["clock"]["day"]) if backup_result.succeeded else 0
	return _expect(backup_result.succeeded and backup_day == 2, "恢复会话写盘必须保留唯一有效 bak。")


# 验证完全坏档、高版本和写盘锁拒绝重入。
# 形参：无。
func _test_corrupted_unsupported_and_lock() -> bool:
	var slot_2_directory := "%s/slot_2" % TEST_SAVE_ROOT
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(slot_2_directory))
	_write_text("%s/save.json" % slot_2_directory, "not json")
	var slot_2 := SaveService.inspect_slots()[1] as SaveSlotInfo
	if not _expect(slot_2.status == SaveSlotInfo.Status.CORRUPTED, "无有效备份的坏档应标记 CORRUPTED。"):
		return false

	var unsupported := _build_envelope(4)
	unsupported["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION + 1
	var slot_3_directory := "%s/slot_3" % TEST_SAVE_ROOT
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(slot_3_directory))
	_write_text("%s/save.json" % slot_3_directory, JSON.stringify(unsupported))
	var slot_3 := SaveService.inspect_slots()[2] as SaveSlotInfo
	if not _expect(slot_3.status == SaveSlotInfo.Status.UNSUPPORTED, "高版本存档应标记 UNSUPPORTED。"):
		return false

	SaveService.activate_slot(4, false)
	SaveService._is_writing = true
	var locked_result := SaveService.write_active_snapshot(_build_gameplay_snapshot(4))
	SaveService._is_writing = false
	return _expect(not locked_result.succeeded, "写盘锁必须立即拒绝重入。")


# 验证开发阶段的历史 schema 不再静默迁移。
# 形参：无。
func _test_legacy_schema_rejected() -> bool:
	var old_envelope := _build_envelope(3)
	old_envelope["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION - 1
	var preparation := SaveService._prepare_snapshot(old_envelope)
	return _expect(not preparation.succeeded, "当前开发版本必须明确拒绝历史 schema。")


# 验证当前 schema 严格要求 release_intents 数组、精确字段和唯一小人 ID。
# 形参：无。
func _test_release_intent_schema_validation() -> bool:
	var missing := _build_envelope(3)
	(missing["twig_nest"] as Dictionary).erase("release_intents")
	if not _expect(not SaveService._prepare_snapshot(missing).succeeded, "当前 schema 不能默认补空 release_intents。"):
		return false
	var wrong_type := _build_envelope(3)
	(wrong_type["twig_nest"] as Dictionary)["release_intents"] = {}
	if not _expect(not SaveService._prepare_snapshot(wrong_type).succeeded, "release_intents 必须是 Array。"):
		return false
	var duplicate := _build_envelope(3)
	var intent := {"twigling_instance_id": "twigling_0001", "preferred_release_point_id": "Release01"}
	(duplicate["twig_nest"] as Dictionary)["release_intents"] = [intent, intent.duplicate(true)]
	if not _expect(not SaveService._prepare_snapshot(duplicate).succeeded, "重复 release intent 小人 ID 必须拒绝。"):
		return false
	var extra_field := _build_envelope(3)
	var invalid_intent := intent.duplicate(true)
	invalid_intent["path"] = []
	(extra_field["twig_nest"] as Dictionary)["release_intents"] = [invalid_intent]
	return _expect(not SaveService._prepare_snapshot(extra_field).succeeded, "release intent 不能保存导航路径字段。")


# 验证 schema 19 的 talk_progress 精确字段、基础类型和局部唯一性。
# 形参：无。
func _test_talk_progress_schema_validation() -> bool:
	var valid := _build_envelope(3)
	valid["talk_progress"] = {"npcs": [{
		"npc_id": 20000,
		"talk_count": 2,
		"chains": [{"chain_id": 0, "last_read_dialog_id": 2}],
	}]}
	if not _expect(SaveService._prepare_snapshot(valid).succeeded, "合法非空 talk_progress 应该通过文件层校验。"):
		return false

	var missing := _build_envelope(3)
	missing.erase("talk_progress")
	if not _expect(not SaveService._prepare_snapshot(missing).succeeded, "schema 19 不能缺少 talk_progress。"):
		return false
	var extra_field := valid.duplicate(true)
	(extra_field["talk_progress"] as Dictionary)["current_chain_id"] = 0
	if not _expect(not SaveService._prepare_snapshot(extra_field).succeeded, "talk_progress 不能包含额外字段。"):
		return false
	var wrong_type := valid.duplicate(true)
	(wrong_type["talk_progress"] as Dictionary)["npcs"] = {}
	if not _expect(not SaveService._prepare_snapshot(wrong_type).succeeded, "talk_progress.npcs 必须是 Array。"):
		return false
	var negative_count := valid.duplicate(true)
	(negative_count["talk_progress"]["npcs"][0] as Dictionary)["talk_count"] = -1
	if not _expect(not SaveService._prepare_snapshot(negative_count).succeeded, "负数 talk_count 必须拒绝。"):
		return false
	var duplicate_npc := valid.duplicate(true)
	var npc_entry := duplicate_npc["talk_progress"]["npcs"][0] as Dictionary
	(duplicate_npc["talk_progress"]["npcs"] as Array).append(npc_entry.duplicate(true))
	if not _expect(not SaveService._prepare_snapshot(duplicate_npc).succeeded, "重复 NPC 进度必须拒绝。"):
		return false
	var duplicate_chain := valid.duplicate(true)
	var chain_entry := duplicate_chain["talk_progress"]["npcs"][0]["chains"][0] as Dictionary
	(duplicate_chain["talk_progress"]["npcs"][0]["chains"] as Array).append(chain_entry.duplicate(true))
	if not _expect(not SaveService._prepare_snapshot(duplicate_chain).succeeded, "重复 chain 进度必须拒绝。"):
		return false
	var wrong_chain_type := valid.duplicate(true)
	wrong_chain_type["talk_progress"]["npcs"][0]["chains"] = ["invalid"]
	return _expect(not SaveService._prepare_snapshot(wrong_chain_type).succeeded, "chain 进度条目必须是 Dictionary。")


func _test_npc_roster_schema_validation() -> bool:
	var valid := _build_envelope(3)
	valid["npcs"] = {"returned_npc_ids": [20001]}
	valid["npc_schedule"] = {"actors": {"20001": {
		"region_id": "root_surface",
		"position": {"x": 512.0, "y": 512.0},
		"facing": {"x": 0.0, "y": 1.0},
	}}}
	if not _expect(SaveService._prepare_snapshot(valid).succeeded, "合法动态 NPC 名册应该通过文件层校验。"):
		return false
	var missing_pose := valid.duplicate(true)
	(missing_pose["npc_schedule"] as Dictionary)["actors"] = {}
	if not _expect(not SaveService._prepare_snapshot(missing_pose).succeeded, "已实例化 NPC 缺少真实位姿必须拒绝。"):
		return false
	var missing := valid.duplicate(true)
	missing.erase("npcs")
	if not _expect(not SaveService._prepare_snapshot(missing).succeeded, "schema 19 不能缺少 npcs。"):
		return false
	var extra := valid.duplicate(true)
	(extra["npcs"] as Dictionary)["positions"] = {}
	if not _expect(not SaveService._prepare_snapshot(extra).succeeded, "NPC 名册不能包含实例状态。"):
		return false
	var duplicate := valid.duplicate(true)
	(duplicate["npcs"] as Dictionary)["returned_npc_ids"] = [20001, 20001]
	if not _expect(not SaveService._prepare_snapshot(duplicate).succeeded, "NPC 名册重复 ID 必须拒绝。"):
		return false
	var fixed_npc := valid.duplicate(true)
	(fixed_npc["npcs"] as Dictionary)["returned_npc_ids"] = [20000]
	if not _expect(not SaveService._prepare_snapshot(fixed_npc).succeeded, "固定枝管家不能进入动态名册。"):
		return false
	var unknown_npc := valid.duplicate(true)
	(unknown_npc["npcs"] as Dictionary)["returned_npc_ids"] = [20002]
	if not _expect(not SaveService._prepare_snapshot(unknown_npc).succeeded, "未知 NPC 不能进入动态名册。"):
		return false
	var non_npc := valid.duplicate(true)
	(non_npc["npcs"] as Dictionary)["returned_npc_ids"] = [10000]
	return _expect(not SaveService._prepare_snapshot(non_npc).succeeded, "非 NPC 段 ID 不能进入动态名册。")


# 构造不含顶层元数据的最小合法玩法快照。
# day：摘要和正式时钟使用的当前天数。
func _build_gameplay_snapshot(day: int) -> Dictionary:
	return {
		"summary": {"day": day, "world_tree_level": 1},
		"clock": {
			"day": day,
			"minute_of_day": GameClockService.SESSION_START_MINUTE,
			"game_day_real_seconds": 1080.0,
		},
		"weather": {
			"current_weather": GlobalConfig.WeatherType.CLEAR,
			"forecast_weather": GlobalConfig.WeatherType.CLOUDY,
			"forecast_day": day + 1,
			"miss_counts": {"0": 0, "1": 0, "2": 0, "3": 0},
		},
		"session": {
			"active_region_id": "root_surface",
			"fallback_spawn_id": "initial",
			"visited_region_ids": ["root_surface"],
			"world_seed": 7319,
		},
		"player": {
			"position": {"x": 512.0, "y": 512.0},
			"facing": {"x": 0.0, "y": 1.0},
			"inventory_slots": [],
		},
		"world_tree": {
			"level": 1,
			"pending_upgrade_level": 0,
			"input_slots": [],
			"water_slots": [],
			"processing": {"state": "IDLE", "selected_recipe_id": 0},
		},
		"water_network": {
			"minimum_water_reserve": 0,
			"last_granted_once_consumer_id": "",
			"last_granted_background_consumer_id": "",
		},
		"world_unlock": {"acknowledged_unlock_ids": []},
		"talk_progress": {"npcs": []},
		"npcs": {"returned_npc_ids": []},
		"npc_schedule": {"actors": {}},
		"twiglings": {"next_twigling_index": 1, "units": {}},
		"twigling_tasks": {
			"next_request_index": 1,
			"next_order_index": 1,
			"requests": [],
			"active_orders": [],
			"handoffs": [],
		},
		"twig_nest": {
			"first_birth_completed": false,
			"pending_kind": "none",
			"pending_type_id": 0,
			"release_intents": [],
		},
		"regions": {"root_surface": {
			"facilities": {},
			"drops": [],
			"next_drop_index": 1,
			"resources": {
				"initialized_rule_ids": [],
				"active_resources": [],
				"pending_respawns": [],
				"next_resource_instance_index": 1,
				"next_respawn_ticket_index": 1,
				"weather_effects": [],
			},
		}},
	}


# 为直接写入 fixture 添加当前顶层存档信封。
# day：fixture 使用的当前天数。
func _build_envelope(day: int) -> Dictionary:
	var envelope := _build_gameplay_snapshot(day)
	envelope["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION
	envelope["game_version"] = SaveService.GAME_VERSION
	envelope["saved_at_utc"] = "2026-07-17T00:00:00Z"
	return envelope


# 向测试专用路径写入 UTF-8 文本。
# path：TEST_SAVE_ROOT 下的文件路径。
# content：准备写入的完整文本。
func _write_text(path: String, content: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(content)
	file.close()
	return true


# 清理测试五槽位文件并重置 SaveService 会话状态。
# 形参：无。
func _cleanup_slots() -> void:
	SaveService.clear_active_slot()
	SaveService._is_writing = false
	for slot_id: int in range(1, SaveService.SLOT_COUNT + 1):
		SaveService.clear_slot(slot_id)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
