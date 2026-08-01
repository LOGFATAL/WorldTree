# 正式存档文件服务：管理固定槽位、JSON 信封、版本迁移、安全写入和备份恢复状态。

extends Node

# 当前正式存档结构版本。
const CURRENT_SCHEMA_VERSION: int = 19

# 当前游戏版本，仅用于存档诊断，不参与兼容性判断。
const GAME_VERSION: String = "0.1.0"

# 首版固定游戏槽位数量。
const SLOT_COUNT: int = 5

# 正式运行时使用的固定存档根目录。
const DEFAULT_SAVE_ROOT_PATH: String = "user://saves"

# 槽位目录名称格式。
const SLOT_DIRECTORY_FORMAT: String = "slot_%d"

# 正式存档文件名。
const SAVE_FILE_NAME: String = "save.json"

# 上一份成功存档的备份文件名。
const BACKUP_FILE_NAME: String = "save.bak"

# 当前写入中的临时文件名。
const TEMP_FILE_NAME: String = "save.tmp"

# 正式档读取来源标识。
const SOURCE_SAVE: String = "save"

# 备份档读取来源标识。
const SOURCE_BACKUP: String = "backup"

# 文件准备失败类型：文件损坏或结构不合法。
const FAILURE_CORRUPTED: String = "corrupted"

# 文件准备失败类型：存档版本不受当前版本支持。
const FAILURE_UNSUPPORTED: String = "unsupported"

# 文件准备失败类型：候选文件不存在。
const FAILURE_MISSING: String = "missing"

# 实际存档根目录；测试实例可在进入场景树前替换为隔离的 user:// 子目录。
var _save_root_path: String = DEFAULT_SAVE_ROOT_PATH

# 当前游戏会话绑定的固定槽位；0 表示没有活动会话。
var _active_slot_id: int = 0

# 当前会话是否从备份档恢复，决定下一次写盘是否保护现有 bak。
var _active_slot_loaded_from_backup: bool = false

# 当前是否持有同步写盘锁。
var _is_writing: bool = false


# 检查五个固定槽位，并返回供标题界面显示的只读结果。
# 形参：无。
func inspect_slots() -> Array[SaveSlotInfo]:
	var result: Array[SaveSlotInfo] = []
	for slot_id in range(1, SLOT_COUNT + 1):
		result.append(_inspect_slot(slot_id))
	return result


# 重新读取一个槽位的正式档或可恢复备份，并返回迁移后的完整快照。
# slot_id：准备读取的固定槽位编号。
func read_slot(slot_id: int) -> SystemResult:
	if not _is_valid_slot_id(slot_id):
		return SystemResult.failure("存档槽位编号无效。")

	var cleanup_result := _cleanup_temp_file(slot_id)
	if not cleanup_result.succeeded:
		return cleanup_result

	var save_path := _get_file_path(slot_id, SAVE_FILE_NAME)
	var backup_path := _get_file_path(slot_id, BACKUP_FILE_NAME)
	var save_exists := FileAccess.file_exists(save_path)
	var backup_exists := FileAccess.file_exists(backup_path)
	var save_result := _read_candidate(save_path) if save_exists else _missing_candidate_result()
	if save_result.succeeded:
		return _build_read_success(save_result, SOURCE_SAVE)

	var backup_result := _read_candidate(backup_path) if backup_exists else _missing_candidate_result()
	if backup_result.succeeded:
		return _build_read_success(backup_result, SOURCE_BACKUP)

	if not save_exists and not backup_exists:
		return SystemResult.failure("该存档槽位为空。")

	var status := _get_unreadable_status(save_exists, save_result, backup_exists, backup_result)
	if status == SaveSlotInfo.Status.UNSUPPORTED:
		return SystemResult.failure("该存档需要更新版本的游戏。")
	return SystemResult.failure("存档损坏，无法读取。")


# 删除指定槽位的 save、bak 和遗留 tmp；任一清理失败都会明确返回失败。
# slot_id：准备清空的固定槽位编号。
func clear_slot(slot_id: int) -> SystemResult:
	if not _is_valid_slot_id(slot_id):
		return SystemResult.failure("存档槽位编号无效。")
	if _is_writing:
		return SystemResult.failure("正在写入存档，不能清空槽位。")

	for file_name: String in [TEMP_FILE_NAME, SAVE_FILE_NAME, BACKUP_FILE_NAME]:
		var path := _get_file_path(slot_id, file_name)
		var remove_result := _remove_file_if_present(path)
		if not remove_result.succeeded:
			GameLog.error(GameLog.SAVE, "清理存档槽位失败。", {
				"slot_id": slot_id,
				"path": path,
				"reason": remove_result.message,
			})
			return SystemResult.failure("无法清空该存档槽位。")

	if _active_slot_id == slot_id:
		clear_active_slot()
	return SystemResult.success("存档槽位已经清空。")


# 把后续睡眠存档绑定到指定槽位，并记录本局是否从备份恢复。
# slot_id：准备绑定的固定槽位编号。
# loaded_from_backup：当前会话是否读取自 save.bak。
func activate_slot(slot_id: int, loaded_from_backup: bool) -> SystemResult:
	if not _is_valid_slot_id(slot_id):
		return SystemResult.failure("存档槽位编号无效。")
	if _is_writing:
		return SystemResult.failure("正在写入存档，不能切换活动槽位。")

	_active_slot_id = slot_id
	_active_slot_loaded_from_backup = loaded_from_backup
	return SystemResult.success("活动存档槽位已经绑定。")


# 清除当前活动槽位和备份恢复状态。
# 形参：无。
func clear_active_slot() -> void:
	_active_slot_id = 0
	_active_slot_loaded_from_backup = false


# 返回当前活动槽位；没有活动会话时返回 0。
# 形参：无。
func get_active_slot_id() -> int:
	return _active_slot_id


# 返回当前是否持有同步写盘锁。
# 形参：无。
func is_writing() -> bool:
	return _is_writing


# 为玩法快照添加顶层信封，并安全覆盖当前活动槽位。
# gameplay_data：MainSaveCtrl 构造的不含顶层版本和时间字段的纯 Dictionary。
func write_active_snapshot(gameplay_data: Dictionary) -> SystemResult:
	if not _is_valid_slot_id(_active_slot_id):
		return SystemResult.failure("当前没有有效的活动存档槽位。")
	if _is_writing:
		return SystemResult.failure("正在写入存档，本次保存请求已拒绝。")

	_is_writing = true
	var result := _write_snapshot_locked(gameplay_data)
	_is_writing = false
	return result


# 在写盘锁内完成 tmp 写入、回读验证、备份轮换和正式提交。
# gameplay_data：尚未添加顶层元数据的玩法快照。
func _write_snapshot_locked(gameplay_data: Dictionary) -> SystemResult:
	var envelope := gameplay_data.duplicate(true)
	envelope["schema_version"] = CURRENT_SCHEMA_VERSION
	envelope["game_version"] = GAME_VERSION
	envelope["saved_at_utc"] = "%sZ" % Time.get_datetime_string_from_system(true)

	var validation := _validate_current_snapshot(envelope)
	if not validation.succeeded:
		GameLog.error(GameLog.SAVE, "拒绝写入非法玩法快照。", {
			"slot_id": _active_slot_id,
			"reason": validation.message,
		})
		return SystemResult.failure("存档数据无效，无法保存。")

	var directory_result := _ensure_slot_directory(_active_slot_id)
	if not directory_result.succeeded:
		return directory_result

	var temp_path := _get_file_path(_active_slot_id, TEMP_FILE_NAME)
	var save_path := _get_file_path(_active_slot_id, SAVE_FILE_NAME)
	var backup_path := _get_file_path(_active_slot_id, BACKUP_FILE_NAME)
	var stale_temp_result := _remove_file_if_present(temp_path)
	if not stale_temp_result.succeeded:
		return stale_temp_result

	var write_result := _write_json_file(temp_path, envelope)
	if not write_result.succeeded:
		return write_result

	var temp_validation := _read_candidate(temp_path)
	if not temp_validation.succeeded:
		_remove_file_if_present(temp_path)
		return SystemResult.failure("临时存档验证失败，上一份存档仍保留。")

	var commit_result := _commit_temp_file(temp_path, save_path, backup_path)
	if not commit_result.succeeded:
		return commit_result

	_active_slot_loaded_from_backup = false
	return SystemResult.success("存档写入成功。")


# 检查一个槽位的正式档、备份档和摘要，不缓存完整快照。
# slot_id：准备检查的固定槽位编号。
func _inspect_slot(slot_id: int) -> SaveSlotInfo:
	var cleanup_result := _cleanup_temp_file(slot_id)
	if not cleanup_result.succeeded:
		return SaveSlotInfo.new().setup(
			slot_id,
			SaveSlotInfo.Status.CORRUPTED,
			"",
			0,
			0,
			"",
			"存档损坏，无法读取"
		)

	var save_path := _get_file_path(slot_id, SAVE_FILE_NAME)
	var backup_path := _get_file_path(slot_id, BACKUP_FILE_NAME)
	var save_exists := FileAccess.file_exists(save_path)
	var backup_exists := FileAccess.file_exists(backup_path)
	var save_result := _read_candidate(save_path) if save_exists else _missing_candidate_result()
	if save_result.succeeded:
		return _build_slot_info(slot_id, SaveSlotInfo.Status.VALID, save_result, SOURCE_SAVE, "可读取")

	var backup_result := _read_candidate(backup_path) if backup_exists else _missing_candidate_result()
	if backup_result.succeeded:
		return _build_slot_info(
			slot_id,
			SaveSlotInfo.Status.BACKUP_RECOVERABLE,
			backup_result,
			SOURCE_BACKUP,
			"读取上一份备份"
		)

	if not save_exists and not backup_exists:
		return SaveSlotInfo.new().setup(slot_id, SaveSlotInfo.Status.EMPTY, "", 0, 0, "", "空槽位")

	var status := _get_unreadable_status(save_exists, save_result, backup_exists, backup_result)
	var message := "该存档需要更新版本的游戏" if status == SaveSlotInfo.Status.UNSUPPORTED else "存档损坏，无法读取"
	return SaveSlotInfo.new().setup(slot_id, status, "", 0, 0, "", message)


# 使用已验证候选文件中的顶层摘要构造槽位显示结果。
# slot_id：当前固定槽位编号。
# status：当前槽位的正式检查状态。
# candidate_result：成功读取并验证的候选结果。
# source：save 或 backup。
# message：面向玩家的槽位状态说明。
func _build_slot_info(
	slot_id: int,
	status: SaveSlotInfo.Status,
	candidate_result: SystemResult,
	source: String,
	message: String
) -> SaveSlotInfo:
	var snapshot: Dictionary = candidate_result.changes.get("snapshot", {})
	var summary: Dictionary = snapshot.get("summary", {})
	return SaveSlotInfo.new().setup(
		slot_id,
		status,
		String(snapshot.get("saved_at_utc", "")),
		int(summary.get("day", 0)),
		int(summary.get("world_tree_level", 0)),
		source,
		message
	)


# 把成功候选转换成 read_slot() 的固定 changes 协议。
# candidate_result：成功读取并迁移的候选结果。
# source：save 或 backup。
func _build_read_success(candidate_result: SystemResult, source: String) -> SystemResult:
	return SystemResult.success("存档读取成功。", {
		"snapshot": candidate_result.changes.get("snapshot", {}).duplicate(true),
		"source": source,
	})


# 读取、解析、迁移并验证一个确定存在的候选文件。
# path：由固定槽位和内部文件名计算出的 user:// 路径。
func _read_candidate(path: String) -> SystemResult:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		var open_error := FileAccess.get_open_error()
		GameLog.error(GameLog.SAVE, "无法打开存档候选文件。", {
			"path": path,
			"error_code": open_error,
			"error": error_string(open_error),
		})
		return _candidate_failure(FAILURE_CORRUPTED, "无法打开存档文件。")

	var json_text := file.get_as_text()
	var read_error := file.get_error()
	file.close()
	if read_error != OK:
		GameLog.error(GameLog.SAVE, "读取存档候选文件失败。", {
			"path": path,
			"error_code": read_error,
			"error": error_string(read_error),
		})
		return _candidate_failure(FAILURE_CORRUPTED, "读取存档文件失败。")

	var parser := JSON.new()
	var parse_error := parser.parse(json_text)
	if parse_error != OK:
		GameLog.error(GameLog.SAVE, "解析存档 JSON 失败。", {
			"path": path,
			"error_code": parse_error,
			"line": parser.get_error_line(),
			"reason": parser.get_error_message(),
		})
		return _candidate_failure(FAILURE_CORRUPTED, "存档 JSON 无法解析。")

	var prepare_result := _prepare_snapshot(parser.data)
	if not prepare_result.succeeded:
		var failure_kind := String(prepare_result.changes.get("failure_kind", FAILURE_CORRUPTED))
		var details := {
			"path": path,
			"reason": prepare_result.message,
			"failure_kind": failure_kind,
		}
		if failure_kind == FAILURE_UNSUPPORTED:
			GameLog.warn(GameLog.SAVE, "存档版本与当前开发版本不兼容。", details)
		else:
			GameLog.error(GameLog.SAVE, "存档结构验证失败。", details)
	return prepare_result


# 在内存深拷贝上检查版本并验证当前 schema。
# raw_data：JSON 解析得到的任意 Variant。
func _prepare_snapshot(raw_data: Variant) -> SystemResult:
	if not raw_data is Dictionary:
		return _candidate_failure(FAILURE_CORRUPTED, "存档顶层必须是 Dictionary。")

	var source := raw_data as Dictionary
	if not _is_json_safe_value(source):
		return _candidate_failure(FAILURE_CORRUPTED, "存档包含不支持的数据类型。")
	if not source.has("schema_version") or not _is_integer_value(source["schema_version"]):
		return _candidate_failure(FAILURE_CORRUPTED, "存档缺少合法 schema_version。")
	if int(source["schema_version"]) != CURRENT_SCHEMA_VERSION:
		return _candidate_failure(FAILURE_UNSUPPORTED, "存档 schema_version 与当前开发版本不兼容。")

	var snapshot := source.duplicate(true)
	var validation := _validate_current_snapshot(snapshot)
	if not validation.succeeded:
		return _candidate_failure(FAILURE_CORRUPTED, validation.message)
	return SystemResult.success("存档候选已经准备完成。", {"snapshot": snapshot})

# 验证当前 schema 的完整持久化结构和基础语义。
# snapshot：准备写入或已经迁移到当前版本的完整存档信封。
func _validate_current_snapshot(snapshot: Dictionary) -> SystemResult:
	var top_keys: Array[String] = [
		"schema_version",
		"game_version",
		"saved_at_utc",
		"summary",
		"clock",
		"weather",
		"session",
		"player",
		"world_tree",
		"water_network",
		"world_unlock",
		"talk_progress",
		"npcs",
		"npc_schedule",
		"twiglings",
		"twigling_tasks",
		"twig_nest",
		"regions",
	]
	if not _has_exact_keys(snapshot, top_keys):
		return SystemResult.failure("存档顶层字段不完整或包含未知字段。")
	if not _is_integer_value(snapshot["schema_version"]) or int(snapshot["schema_version"]) != CURRENT_SCHEMA_VERSION:
		return SystemResult.failure("存档 schema_version 不是当前版本。")
	if not snapshot["game_version"] is String or String(snapshot["game_version"]).is_empty():
		return SystemResult.failure("存档 game_version 无效。")
	if not snapshot["saved_at_utc"] is String or String(snapshot["saved_at_utc"]).is_empty():
		return SystemResult.failure("存档 saved_at_utc 无效。")
	if not _is_json_safe_value(snapshot):
		return SystemResult.failure("存档包含无法写入 JSON 的值。")

	for section_name: String in [
		"summary", "clock", "weather", "session", "player", "world_tree", "water_network", "world_unlock",
		"talk_progress", "npcs", "npc_schedule", "twiglings", "twigling_tasks", "twig_nest", "regions"
	]:
		if not snapshot[section_name] is Dictionary:
			return SystemResult.failure("存档分区 %s 必须是 Dictionary。" % section_name)

	var summary_result := _validate_summary(snapshot["summary"] as Dictionary)
	if not summary_result.succeeded:
		return summary_result
	var clock_result := _validate_clock(snapshot["clock"] as Dictionary)
	if not clock_result.succeeded:
		return clock_result
	var session_result := _validate_session(snapshot["session"] as Dictionary, snapshot["regions"] as Dictionary)
	var weather_result := _validate_weather(snapshot["weather"] as Dictionary)
	if not weather_result.succeeded:
		return weather_result
	if not session_result.succeeded:
		return session_result
	var player_result := _validate_player(snapshot["player"] as Dictionary)
	if not player_result.succeeded:
		return player_result
	var world_tree_result := _validate_world_tree(snapshot["world_tree"] as Dictionary)
	if not world_tree_result.succeeded:
		return world_tree_result
	var water_network_result := _validate_water_network(snapshot["water_network"] as Dictionary)
	if not water_network_result.succeeded:
		return water_network_result
	var unlock_result := _validate_world_unlock(snapshot["world_unlock"] as Dictionary)
	if not unlock_result.succeeded:
		return unlock_result
	var talk_progress_result := _validate_talk_progress(snapshot["talk_progress"] as Dictionary)
	if not talk_progress_result.succeeded:
		return talk_progress_result
	var npc_result := _validate_npcs(snapshot["npcs"] as Dictionary)
	if not npc_result.succeeded:
		return npc_result
	var npc_schedule_result := _validate_npc_schedule(
		snapshot["npc_schedule"] as Dictionary,
		snapshot["npcs"] as Dictionary,
		snapshot["session"] as Dictionary
	)
	if not npc_schedule_result.succeeded:
		return npc_schedule_result
	var twigling_result := _validate_twiglings(snapshot["twiglings"] as Dictionary)
	if not twigling_result.succeeded:
		return twigling_result
	var task_result := _validate_twigling_tasks(snapshot["twigling_tasks"] as Dictionary)
	if not task_result.succeeded:
		return task_result
	var nest_result := _validate_twig_nest(snapshot["twig_nest"] as Dictionary)
	if not nest_result.succeeded:
		return nest_result
	var regions_result := _validate_regions(snapshot["regions"] as Dictionary)
	if not regions_result.succeeded:
		return regions_result

	var summary: Dictionary = snapshot["summary"]
	var clock: Dictionary = snapshot["clock"]
	var world_tree: Dictionary = snapshot["world_tree"]
	if int(summary["day"]) != int(clock["day"]):
		return SystemResult.failure("存档摘要天数与正式时钟不一致。")
	if int(summary["world_tree_level"]) != int(world_tree["level"]):
		return SystemResult.failure("存档摘要世界树等级与正式状态不一致。")
	return SystemResult.success("当前存档 schema 有效。")


# 验证 NPC 对话进度的 JSON 结构、基础类型和局部唯一性。
# data：talk_progress 分区的 JSON 字典。
func _validate_talk_progress(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["npcs"]) or not data["npcs"] is Array:
		return SystemResult.failure("存档 talk_progress 字段无效。")

	var npc_ids: Dictionary[int, bool] = {}
	for raw_npc: Variant in data["npcs"] as Array:
		if not raw_npc is Dictionary:
			return SystemResult.failure("存档 talk_progress NPC 条目必须是 Dictionary。")
		var npc := raw_npc as Dictionary
		if not _has_exact_keys(npc, ["npc_id", "talk_count", "chains"]):
			return SystemResult.failure("存档 talk_progress NPC 条目字段无效。")
		if not _is_positive_integer(npc["npc_id"]):
			return SystemResult.failure("存档 talk_progress npc_id 无效。")
		if not _is_integer_value(npc["talk_count"]) or int(npc["talk_count"]) < 0:
			return SystemResult.failure("存档 talk_progress talk_count 无效。")
		if not npc["chains"] is Array:
			return SystemResult.failure("存档 talk_progress chains 必须是数组。")
		var npc_id := int(npc["npc_id"])
		if npc_ids.has(npc_id):
			return SystemResult.failure("存档 talk_progress npc_id 重复。")
		npc_ids[npc_id] = true

		var chain_ids: Dictionary[int, bool] = {}
		for raw_chain: Variant in npc["chains"] as Array:
			if not raw_chain is Dictionary:
				return SystemResult.failure("存档 talk_progress chain 条目必须是 Dictionary。")
			var chain := raw_chain as Dictionary
			if not _has_exact_keys(chain, ["chain_id", "last_read_dialog_id"]):
				return SystemResult.failure("存档 talk_progress chain 条目字段无效。")
			if not _is_integer_value(chain["chain_id"]) or int(chain["chain_id"]) < 0:
				return SystemResult.failure("存档 talk_progress chain_id 无效。")
			if not _is_positive_integer(chain["last_read_dialog_id"]):
				return SystemResult.failure("存档 talk_progress last_read_dialog_id 无效。")
			var chain_id := int(chain["chain_id"])
			if chain_ids.has(chain_id):
				return SystemResult.failure("存档 talk_progress chain_id 重复。")
			chain_ids[chain_id] = true
	return SystemResult.success("存档 talk_progress 结构有效。")


func _validate_npcs(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["returned_npc_ids"]) or not data["returned_npc_ids"] is Array:
		return SystemResult.failure("存档 NPC 名册字段无效。")
	var previous_id := 0
	for raw_id: Variant in data["returned_npc_ids"] as Array:
		if not _is_positive_integer(raw_id):
			return SystemResult.failure("存档 NPC 名册包含非法 ID。")
		var npc_id := int(raw_id)
		if npc_id <= previous_id:
			return SystemResult.failure("存档 NPC 名册必须严格升序且不重复。")
		if ConfigDb.ids.get_object_kind(npc_id) != GlobalConfig.ObjectKind.NPC:
			return SystemResult.failure("存档 NPC 名册包含非 NPC 段 ID。")
		if ConfigDb.npc.get_unlock(npc_id) == null:
			return SystemResult.failure("存档 NPC 名册包含未知或固定 NPC。")
		if ConfigDb.npc_scene_catalog.call("get_scene", npc_id) == null:
			return SystemResult.failure("存档 NPC 名册包含没有场景映射的 NPC。")
		previous_id = npc_id
	return SystemResult.success("存档 NPC 名册结构有效。")


func _validate_npc_schedule(data: Dictionary, npcs: Dictionary, session: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["actors"]) or not data["actors"] is Dictionary:
		return SystemResult.failure("存档 NPC 日程字段无效。")
	var returned: Dictionary[int, bool] = {}
	for raw_id: Variant in npcs["returned_npc_ids"] as Array:
		returned[int(raw_id)] = true
	var visited: Dictionary[StringName, bool] = {}
	for raw_region: Variant in session["visited_region_ids"] as Array:
		visited[StringName(String(raw_region))] = true
	var actors := data["actors"] as Dictionary
	for raw_key: Variant in actors:
		if not raw_key is String or not String(raw_key).is_valid_int():
			return SystemResult.failure("存档 NPC 日程包含非法 actor key。")
		var npc_id := int(String(raw_key))
		if str(npc_id) != raw_key or npc_id <= 0:
			return SystemResult.failure("存档 NPC 日程 actor key 不是规范正整数。")
		if not returned.has(npc_id) or ConfigDb.npc.get_schedule(npc_id) == null:
			return SystemResult.failure("存档 NPC 日程包含未知、固定或未回归 NPC。")
		if not actors[raw_key] is Dictionary:
			return SystemResult.failure("存档 NPC 日程 actor 必须是 Dictionary。")
		var pose := actors[raw_key] as Dictionary
		if not _has_exact_keys(pose, ["region_id", "position", "facing"]):
			return SystemResult.failure("存档 NPC 日程 actor 字段无效。")
		if not pose["region_id"] is String:
			return SystemResult.failure("存档 NPC 日程 actor 区域类型无效。")
		var region_id := StringName(String(pose["region_id"]))
		if region_id.is_empty() or not visited.has(region_id):
			return SystemResult.failure("存档 NPC 日程 actor 区域未访问。")
		var position_result := _validate_vector_data(pose["position"])
		if not position_result.succeeded:
			return SystemResult.failure("存档 NPC 日程 actor 位置无效。")
		var facing_result := _validate_vector_data(pose["facing"])
		if not facing_result.succeeded:
			return SystemResult.failure("存档 NPC 日程 actor 朝向无效。")
		var facing_data := pose["facing"] as Dictionary
		var facing := Vector2(float(facing_data["x"]), float(facing_data["y"]))
		if facing.is_zero_approx():
			return SystemResult.failure("存档 NPC 日程 actor 朝向不能为零。")
	for npc_id: int in returned:
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		if unlock == null or ConfigDb.npc.get_schedule(npc_id) == null:
			continue
		if visited.has(StringName(unlock.region_id)) and not actors.has(str(npc_id)):
			return SystemResult.failure("存档 NPC 日程缺少已实例化 NPC %d 的真实位姿。" % npc_id)
	return SystemResult.success("存档 NPC 日程结构有效。")


# 验证嫩枝名册的 JSON 结构；类型、区域和容器兼容性由 TwiglingRosterCtrl 负责。
# data：twiglings 分区的 JSON 字典。
func _validate_twiglings(data: Dictionary) -> SystemResult:

	if not _has_exact_keys(data, ["next_twigling_index", "units"]):
		return SystemResult.failure("存档 twiglings 字段无效。")
	if not _is_positive_integer(data["next_twigling_index"]):
		return SystemResult.failure("存档 next_twigling_index 无效。")
	if not data["units"] is Dictionary:
		return SystemResult.failure("存档 twiglings.units 必须是 Dictionary。")
	for raw_instance_id: Variant in (data["units"] as Dictionary).keys():
		if not raw_instance_id is String or String(raw_instance_id).is_empty():
			return SystemResult.failure("存档嫩枝实例 ID 无效。")
		if not (data["units"] as Dictionary)[raw_instance_id] is Dictionary:
			return SystemResult.failure("存档嫩枝单体必须是 Dictionary。")
		var unit := (data["units"] as Dictionary)[raw_instance_id] as Dictionary
		var unit_keys := [
			"type_id", "level", "current_exp", "position", "facing", "inventory_slots", "learned_recipe_ids",
			"region_id",
		]
		if not _has_exact_keys(unit, unit_keys):
			return SystemResult.failure("存档嫩枝单体字段无效。")
		if not _is_positive_integer(unit["type_id"]) or not _is_positive_integer(unit["level"]):
			return SystemResult.failure("存档嫩枝类型或等级字段无效。")
		if not _is_integer_value(unit["current_exp"]) or int(unit["current_exp"]) < 0:
			return SystemResult.failure("存档嫩枝当前经验字段无效。")
		if not unit["inventory_slots"] is Array:
			return SystemResult.failure("存档嫩枝背包字段无效。")
		if not unit["region_id"] is String or String(unit["region_id"]).is_empty():
			return SystemResult.failure("存档嫩枝区域字段无效。")
		if not unit["learned_recipe_ids"] is Array:
			return SystemResult.failure("存档嫩枝已学配方必须是 Array。")
		var previous_recipe_id := 0
		for raw_recipe_id: Variant in unit["learned_recipe_ids"] as Array:
			if not _is_positive_integer(raw_recipe_id) or int(raw_recipe_id) <= previous_recipe_id:
				return SystemResult.failure("存档嫩枝已学配方必须是唯一升序正整数。")
			previous_recipe_id = int(raw_recipe_id)
	return SystemResult.success()


# 验证嫩枝任务分区的 JSON 基础结构；领域不变量由 TwiglingTaskCtrl 负责。
# data：twigling_tasks 分区的 JSON 字典。
func _validate_twigling_tasks(data: Dictionary) -> SystemResult:
	var keys: Array[String] = ["next_request_index", "next_order_index", "requests", "active_orders", "handoffs"]
	if not _has_exact_keys(data, keys):
		return SystemResult.failure("存档 twigling_tasks 字段无效。")
	if not _is_positive_integer(data["next_request_index"]):
		return SystemResult.failure("存档 twigling_tasks.next_request_index 无效。")
	if not _is_positive_integer(data["next_order_index"]):
		return SystemResult.failure("存档 twigling_tasks.next_order_index 无效。")
	if not data["requests"] is Array or not data["active_orders"] is Array or not data["handoffs"] is Array:
		return SystemResult.failure("存档 twigling_tasks 集合字段必须是 Array。")
	for raw_request: Variant in data["requests"] as Array:
		if not raw_request is Dictionary:
			return SystemResult.failure("存档 twigling_tasks 需求必须是 Dictionary。")
	for raw_order: Variant in data["active_orders"] as Array:
		if not raw_order is Dictionary:
			return SystemResult.failure("存档 twigling_tasks 订单必须是 Dictionary。")
	for raw_handoff: Variant in data["handoffs"] as Array:
		if not raw_handoff is Dictionary:
			return SystemResult.failure("存档 twigling_tasks handoff 必须是 Dictionary。")
	return SystemResult.success()


# 验证巢庭首次出生、唯一 pending 和释放意图的 JSON 结构与基础组合。
# data：twig_nest 分区的 JSON 字典。
func _validate_twig_nest(data: Dictionary) -> SystemResult:
	var required_keys := ["first_birth_completed", "pending_kind", "pending_type_id", "release_intents"]
	if not _has_exact_keys(data, required_keys):
		return SystemResult.failure("存档 twig_nest 字段无效。")
	if not data["first_birth_completed"] is bool or not data["pending_kind"] is String:
		return SystemResult.failure("存档 twig_nest 状态类型无效。")
	if not _is_integer_value(data["pending_type_id"]) or int(data["pending_type_id"]) < 0:
		return SystemResult.failure("存档 pending_type_id 无效。")
	if not data["release_intents"] is Array:
		return SystemResult.failure("存档 release_intents 必须是 Array。")
	var intent_twigling_ids: Dictionary[String, bool] = {}
	for raw_intent: Variant in data["release_intents"] as Array:
		if not raw_intent is Dictionary:
			return SystemResult.failure("存档 release intent 必须是 Dictionary。")
		var intent := raw_intent as Dictionary
		if not _has_exact_keys(intent, ["twigling_instance_id", "preferred_release_point_id"]):
			return SystemResult.failure("存档 release intent 字段无效。")
		if not intent["twigling_instance_id"] is String or not intent["preferred_release_point_id"] is String:
			return SystemResult.failure("存档 release intent 字段类型无效。")
		var twigling_id := String(intent["twigling_instance_id"])
		if twigling_id.is_empty() or String(intent["preferred_release_point_id"]).is_empty():
			return SystemResult.failure("存档 release intent ID 不能为空。")
		if intent_twigling_ids.has(twigling_id):
			return SystemResult.failure("存档 release intent 包含重复嫩枝 ID。")
		intent_twigling_ids[twigling_id] = true
	var first_completed := bool(data["first_birth_completed"])
	var pending_kind := String(data["pending_kind"])
	var type_id := int(data["pending_type_id"])
	if not ["none", "first_free", "paid"].has(pending_kind):
		return SystemResult.failure("存档 pending_kind 无效。")
	if pending_kind == "none" and type_id != 0:
		return SystemResult.failure("无 pending 时 pending_type_id 必须为零。")
	if pending_kind != "none" and type_id <= 0:
		return SystemResult.failure("存在 pending 时 pending_type_id 必须为正数。")
	if pending_kind == "first_free" and first_completed:
		return SystemResult.failure("首次免费出生与完成标记冲突。")
	if pending_kind == "paid" and not first_completed:
		return SystemResult.failure("付费培育只能发生在首次出生完成后。")
	return SystemResult.success()


# 验证标题界面使用的存档摘要。
# data：summary 分区。
func _validate_summary(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["day", "world_tree_level"]):
		return SystemResult.failure("存档 summary 字段无效。")
	if not _is_positive_integer(data["day"]) or not _is_positive_integer(data["world_tree_level"]):
		return SystemResult.failure("存档 summary 数值无效。")
	return SystemResult.success()


# 验证游戏日期分区。
# data：clock 分区。
func _validate_clock(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["day", "minute_of_day", "game_day_real_seconds"]):
		return SystemResult.failure("存档 clock 字段无效。")
	if not _is_positive_integer(data["day"]):
		return SystemResult.failure("存档 clock.day 必须是正整数。")
	if not _is_finite_number(data["minute_of_day"]):
		return SystemResult.failure("存档 clock.minute_of_day 必须是有限数值。")
	if not _is_finite_number(data["game_day_real_seconds"]):
		return SystemResult.failure("存档 clock.game_day_real_seconds 必须是有限数值。")
	var minute := float(data["minute_of_day"])
	if minute < 0.0 or minute >= GameClockService.MINUTES_PER_DAY:
		return SystemResult.failure("存档 clock.minute_of_day 超出 24 小时范围。")
	if minute > GameClockService.FORCED_FAINT_MINUTE and minute < GameClockService.SESSION_START_MINUTE:
		return SystemResult.failure("存档 clock.minute_of_day 位于睡眠跳过区间。")
	if float(data["game_day_real_seconds"]) <= 0.0:
		return SystemResult.failure("存档 clock.game_day_real_seconds 必须大于零。")
	return SystemResult.success()


# 验证天气分区的 JSON 基础结构；天气目录、季节和 miss 领域合同由 WeatherCtrl 负责。
# data：weather 分区。
func _validate_weather(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["current_weather", "forecast_weather", "forecast_day", "miss_counts"]):
		return SystemResult.failure("存档 weather 字段无效。")
	if not _is_integer_value(data["current_weather"]) or int(data["current_weather"]) < 0:
		return SystemResult.failure("存档 weather.current_weather 无效。")
	if not _is_integer_value(data["forecast_weather"]) or int(data["forecast_weather"]) < 0:
		return SystemResult.failure("存档 weather.forecast_weather 无效。")
	if not _is_positive_integer(data["forecast_day"]):
		return SystemResult.failure("存档 weather.forecast_day 无效。")
	if not data["miss_counts"] is Dictionary or (data["miss_counts"] as Dictionary).is_empty():
		return SystemResult.failure("存档 weather.miss_counts 无效。")
	for raw_weather_id: Variant in (data["miss_counts"] as Dictionary).keys():
		if not raw_weather_id is String or not String(raw_weather_id).is_valid_int() or int(raw_weather_id) < 0:
			return SystemResult.failure("存档 weather.miss_counts 天气 ID 无效。")
		var miss_count: Variant = (data["miss_counts"] as Dictionary)[raw_weather_id]
		if not _is_integer_value(miss_count) or int(miss_count) < 0:
			return SystemResult.failure("存档 weather.miss_counts 缺席计数无效。")
	return SystemResult.success()



# 验证活动区域、回退点、已访问区域及 regions 键集合。
# data：session 分区。
# regions：完整区域快照字典。
func _validate_session(data: Dictionary, regions: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["active_region_id", "fallback_spawn_id", "visited_region_ids", "world_seed"]):
		return SystemResult.failure("存档 session 字段无效。")
	if not data["active_region_id"] is String or String(data["active_region_id"]).is_empty():
		return SystemResult.failure("存档 active_region_id 无效。")
	if not data["fallback_spawn_id"] is String or String(data["fallback_spawn_id"]).is_empty():
		return SystemResult.failure("存档 fallback_spawn_id 无效。")
	if not data["visited_region_ids"] is Array:
		return SystemResult.failure("存档 visited_region_ids 必须是 Array。")
	if not _is_positive_integer(data["world_seed"]):
		return SystemResult.failure("存档 world_seed 无效。")

	var visited_result := _validate_sorted_string_array(data["visited_region_ids"] as Array, false)
	if not visited_result.succeeded:
		return SystemResult.failure("存档 visited_region_ids 无效：%s" % visited_result.message)
	var visited_ids: Array = data["visited_region_ids"]
	if not visited_ids.has(data["active_region_id"]):
		return SystemResult.failure("存档已访问区域不包含当前活动区域。")

	var region_ids: Array[String] = []
	for region_key: Variant in regions:
		if not region_key is String or String(region_key).is_empty():
			return SystemResult.failure("存档 regions 包含非法区域 ID。")
		region_ids.append(String(region_key))
	region_ids.sort()
	if region_ids != visited_ids:
		return SystemResult.failure("存档 regions 键集合与已访问区域不一致。")
	return SystemResult.success()


# 验证玩家位置、朝向和背包槽位结构。
# data：player 分区。
func _validate_player(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["position", "facing", "inventory_slots"]):
		return SystemResult.failure("存档 player 字段无效。")
	var position_result := _validate_vector_data(data["position"])
	if not position_result.succeeded:
		return SystemResult.failure("存档玩家位置无效。")
	var facing_result := _validate_vector_data(data["facing"])
	if not facing_result.succeeded:
		return SystemResult.failure("存档玩家朝向无效。")
	if float((data["facing"] as Dictionary)["x"]) == 0.0 and float((data["facing"] as Dictionary)["y"]) == 0.0:
		return SystemResult.failure("存档玩家朝向不能是零向量。")
	return _validate_slot_data_array(data["inventory_slots"])


# 验证世界树等级、待升级等级和中央水槽内容。
# data：world_tree 分区。
func _validate_water_network(data: Dictionary) -> SystemResult:
	var expected_keys: Array[String] = [
		"minimum_water_reserve",
		"last_granted_once_consumer_id",
		"last_granted_background_consumer_id",
	]
	if not _has_exact_keys(data, expected_keys):
		return SystemResult.failure("存档 water_network 字段无效。")
	if not _is_integer_value(data["minimum_water_reserve"]) or int(data["minimum_water_reserve"]) < 0:
		return SystemResult.failure("存档最低保留量无效。")
	if not data["last_granted_once_consumer_id"] is String:
		return SystemResult.failure("存档一次性订单供水游标无效。")
	if not data["last_granted_background_consumer_id"] is String:
		return SystemResult.failure("存档后台供水游标无效。")
	return SystemResult.success("存档水网分区有效。")


func _validate_world_tree(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["level", "pending_upgrade_level", "input_slots", "water_slots", "processing"]):
		return SystemResult.failure("存档 world_tree 字段无效。")
	if not _is_positive_integer(data["level"]) or not _is_integer_value(data["pending_upgrade_level"]):
		return SystemResult.failure("存档世界树等级字段无效。")
	var level := int(data["level"])
	var pending_level := int(data["pending_upgrade_level"])
	if pending_level != 0 and pending_level != level + 1:
		return SystemResult.failure("存档世界树待升级等级无效。")
	if not data["input_slots"] is Array or not data["water_slots"] is Array:
		return SystemResult.failure("存档世界树容器字段必须是数组。")
	var input_result := _validate_slot_data_array(data["input_slots"])
	if not input_result.succeeded:
		return input_result
	var water_result := _validate_slot_data_array(data["water_slots"])
	if not water_result.succeeded:
		return water_result
	return _validate_processing_data(data["processing"])


# 验证世界解锁反馈确认集合，并保留未知历史稳定 ID。
# data：world_unlock 分区。
func _validate_world_unlock(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["acknowledged_unlock_ids"]):
		return SystemResult.failure("存档 world_unlock 字段无效。")
	if not data["acknowledged_unlock_ids"] is Array:
		return SystemResult.failure("存档 acknowledged_unlock_ids 必须是 Array。")
	return _validate_sorted_string_array(data["acknowledged_unlock_ids"] as Array, true)


# 验证全部已访问区域、普通设施、掉落和动态资源的持久化结构。
# regions：region_id 到区域快照的字典。
func _validate_regions(regions: Dictionary) -> SystemResult:
	for region_id: Variant in regions:
		var region_data: Variant = regions[region_id]
		var region_keys := ["facilities", "drops", "next_drop_index", "resources"]
		if not region_data is Dictionary or not _has_exact_keys(region_data as Dictionary, region_keys):
			return SystemResult.failure("存档区域 %s 的结构无效。" % region_id)
		var facilities: Variant = (region_data as Dictionary)["facilities"]
		if not facilities is Dictionary:
			return SystemResult.failure("存档区域 %s 的 facilities 必须是 Dictionary。" % region_id)
		if not (region_data as Dictionary)["drops"] is Array:
			return SystemResult.failure("存档区域 %s 的 drops 必须是 Array。" % region_id)
		if not _is_positive_integer((region_data as Dictionary)["next_drop_index"]):
			return SystemResult.failure("存档区域 %s 的 next_drop_index 无效。" % region_id)
		var resources_result := _validate_region_resources((region_data as Dictionary)["resources"])
		if not resources_result.succeeded:
			return SystemResult.failure("区域 %s 资源存档无效：%s" % [region_id, resources_result.message])

		for instance_id: Variant in facilities:
			if not instance_id is String or String(instance_id).is_empty():
				return SystemResult.failure("存档包含非法设施 instance_id。")
			var facility_result := _validate_facility_data((facilities as Dictionary)[instance_id])
			if not facility_result.succeeded:
				return SystemResult.failure("设施 %s 存档无效：%s" % [instance_id, facility_result.message])
	return SystemResult.success()


# 验证区域资源集合的 JSON 基础结构；配置与槽位语义由 RegionResourceCtrl 复核。
# raw_data：区域 resources 分区。
func _validate_region_resources(raw_data: Variant) -> SystemResult:
	if not raw_data is Dictionary:
		return SystemResult.failure("resources 必须是 Dictionary。")
	var data := raw_data as Dictionary
	var keys := [
		"initialized_rule_ids",
		"active_resources",
		"pending_respawns",
		"next_resource_instance_index",
		"next_respawn_ticket_index",
		"weather_effects",
	]
	if not _has_exact_keys(data, keys):
		return SystemResult.failure("resources 字段不完整或包含未知字段。")
	for field: String in ["initialized_rule_ids", "active_resources", "pending_respawns", "weather_effects"]:
		if not data[field] is Array:
			return SystemResult.failure("resources.%s 必须是 Array。" % field)
	if not _is_positive_integer(data["next_resource_instance_index"]):
		return SystemResult.failure("next_resource_instance_index 无效。")
	if not _is_positive_integer(data["next_respawn_ticket_index"]):
		return SystemResult.failure("next_respawn_ticket_index 无效。")
	return SystemResult.success()

# 验证一个普通设施的等级、容器和可选加工状态。
# raw_data：设施快照 Variant。
func _validate_facility_data(raw_data: Variant) -> SystemResult:
	if not raw_data is Dictionary:
		return SystemResult.failure("设施快照必须是 Dictionary。")
	var data := raw_data as Dictionary
	if not _has_exact_keys(data, ["facility_id", "level", "containers"], ["processing"]):
		return SystemResult.failure("设施字段不完整或包含未知字段。")
	if not _is_positive_integer(data["facility_id"]):
		return SystemResult.failure("facility_id 无效。")
	if not _is_integer_value(data["level"]) or int(data["level"]) < 0:
		return SystemResult.failure("设施等级无效。")
	if not data["containers"] is Dictionary:
		return SystemResult.failure("设施 containers 必须是 Dictionary。")

	for storage_key: Variant in data["containers"]:
		if not storage_key is String or String(storage_key).is_empty():
			return SystemResult.failure("设施包含非法 storage_key。")
		var slots_result := _validate_slot_data_array((data["containers"] as Dictionary)[storage_key])
		if not slots_result.succeeded:
			return SystemResult.failure("容器 %s 存档无效：%s" % [storage_key, slots_result.message])

	if data.has("processing"):
		return _validate_processing_data(data["processing"])
	return SystemResult.success()


# 验证 ProcessingComp 的状态特定字段。
# raw_data：processing 快照 Variant。
func _validate_processing_data(raw_data: Variant) -> SystemResult:
	if not raw_data is Dictionary:
		return SystemResult.failure("processing 快照必须是 Dictionary。")
	var data := raw_data as Dictionary
	if not data.has("state") or not data["state"] is String:
		return SystemResult.failure("processing state 无效。")

	var state := String(data["state"])
	if state == "IDLE":
		if not _has_exact_keys(data, ["state", "selected_recipe_id"]):
			return SystemResult.failure("IDLE processing 字段无效。")
		if not _is_integer_value(data["selected_recipe_id"]) or int(data["selected_recipe_id"]) < 0:
			return SystemResult.failure("IDLE selected_recipe_id 无效。")
		return SystemResult.success()
	var control_keys := [
		"state", "selected_recipe_id", "active_recipe_id", "control_owner_kind", "control_owner_id",
		"cycle_limit", "cycles_completed", "craft_stop_requested",
	]
	if state in ["WAITING_OUTPUT", "WAITING_SUPPLY", "AWAITING_RELEASE"]:
		if not _has_exact_keys(data, control_keys):
			return SystemResult.failure("processing 等待状态字段无效。")
		return _validate_processing_control(data, state)
	if state != "RUNNING" and state != "BLOCKED_OUTPUT":
		return SystemResult.failure("processing state 不受支持。")

	var cycle_keys := control_keys + ["active_duration", "remaining_time", "pending_outputs"]
	if not _has_exact_keys(data, cycle_keys):
		return SystemResult.failure("processing 当前轮字段无效。")
	var control_validation := _validate_processing_control(data, state)
	if not control_validation.succeeded:
		return control_validation
	if not _is_finite_number(data["active_duration"]) or float(data["active_duration"]) <= 0.0:
		return SystemResult.failure("processing active_duration 无效。")
	if not _is_finite_number(data["remaining_time"]):
		return SystemResult.failure("processing remaining_time 无效。")

	var duration := float(data["active_duration"])
	var remaining := float(data["remaining_time"])
	if state == "RUNNING" and (remaining < 0.0 or remaining > duration):
		return SystemResult.failure("RUNNING remaining_time 超出范围。")
	if state == "BLOCKED_OUTPUT" and not is_zero_approx(remaining):
		return SystemResult.failure("BLOCKED_OUTPUT remaining_time 必须为 0。")
	return _validate_item_stack_array(data["pending_outputs"])


# 验证活动加工快照的玩家或制作订单 owner 字段组合。
# data/state：非空闲 processing 快照及其状态名。
func _validate_processing_control(data: Dictionary, state: String) -> SystemResult:
	if not _is_integer_value(data.get("selected_recipe_id")) or int(data["selected_recipe_id"]) < 0:
		return SystemResult.failure("processing selected_recipe_id 无效。")
	if not _is_positive_integer(data.get("active_recipe_id")):
		return SystemResult.failure("processing active_recipe_id 无效。")
	if not _is_integer_value(data.get("control_owner_kind")):
		return SystemResult.failure("processing owner 类型无效。")
	if not data.get("control_owner_id") is String:
		return SystemResult.failure("processing owner 身份无效。")
	if not _is_integer_value(data.get("cycle_limit")) or int(data["cycle_limit"]) < 0:
		return SystemResult.failure("processing cycle_limit 无效。")
	if not _is_integer_value(data.get("cycles_completed")) or int(data["cycles_completed"]) < 0:
		return SystemResult.failure("processing cycles_completed 无效。")
	if not data.get("craft_stop_requested") is bool:
		return SystemResult.failure("processing craft_stop_requested 无效。")
	var owner_kind := int(data["control_owner_kind"])
	var owner_id := String(data["control_owner_id"])
	var cycle_limit := int(data["cycle_limit"])
	var cycles_completed := int(data["cycles_completed"])
	if owner_kind == ProcessingComp.ControlOwnerKind.AUTO:
		var selected_id := int(data["selected_recipe_id"])
		var active_id := int(data["active_recipe_id"])
		if selected_id not in [0, active_id]:
			return SystemResult.failure("自动 processing 选择与当前轮不一致。")
		if state == "WAITING_OUTPUT" and selected_id != active_id:
			return SystemResult.failure("自动 WAITING_OUTPUT 不能保存无选择。")
		if not owner_id.is_empty() or cycle_limit != 0 or cycles_completed != 0:
			return SystemResult.failure("自动 processing 不能保存制作订单字段。")
		if bool(data["craft_stop_requested"]):
			return SystemResult.failure("自动 processing 不能保存制作停止意图。")
		if state in ["WAITING_SUPPLY", "AWAITING_RELEASE"]:
			return SystemResult.failure("自动 processing 不能使用制作等待状态。")
		return SystemResult.success()
	if owner_kind != ProcessingComp.ControlOwnerKind.CRAFT_BATCH:
		return SystemResult.failure("活动 processing 缺少合法 owner。")
	if owner_id.is_empty():
		return SystemResult.failure("制作 processing owner 不能为空。")
	if cycle_limit <= 0 or cycles_completed > cycle_limit:
		return SystemResult.failure("制作 processing 有限轮次无效。")
	return SystemResult.success()


# 验证容器非空槽位数组按 slot_id 严格升序且内容合法。
# raw_data：准备验证的槽位数组 Variant。
func _validate_slot_data_array(raw_data: Variant) -> SystemResult:
	if not raw_data is Array:
		return SystemResult.failure("槽位数据必须是 Array。")

	var previous_slot_id := -1
	for raw_slot: Variant in raw_data as Array:
		if not raw_slot is Dictionary:
			return SystemResult.failure("槽位条目必须是 Dictionary。")
		var slot := raw_slot as Dictionary
		if not _has_exact_keys(slot, ["slot_id", "item_id", "amount"]):
			return SystemResult.failure("槽位条目字段无效。")
		if not _is_integer_value(slot["slot_id"]) or int(slot["slot_id"]) < 0:
			return SystemResult.failure("槽位 slot_id 无效。")
		if not _is_positive_integer(slot["item_id"]) or not _is_positive_integer(slot["amount"]):
			return SystemResult.failure("槽位物品或数量无效。")

		var slot_id := int(slot["slot_id"])
		if slot_id <= previous_slot_id:
			return SystemResult.failure("槽位数据必须按 slot_id 严格升序且不重复。")
		previous_slot_id = slot_id
	return SystemResult.success()


# 验证尚未进入容器的物品堆数组。
# raw_data：pending_outputs 数组 Variant。
func _validate_item_stack_array(raw_data: Variant) -> SystemResult:
	if not raw_data is Array or (raw_data as Array).is_empty():
		return SystemResult.failure("pending_outputs 必须是非空 Array。")
	for raw_stack: Variant in raw_data as Array:
		if not raw_stack is Dictionary:
			return SystemResult.failure("pending output 必须是 Dictionary。")
		var stack := raw_stack as Dictionary
		if not _has_exact_keys(stack, ["item_id", "amount"]):
			return SystemResult.failure("pending output 字段无效。")
		if not _is_positive_integer(stack["item_id"]) or not _is_positive_integer(stack["amount"]):
			return SystemResult.failure("pending output 物品或数量无效。")
	return SystemResult.success()


# 验证一个由 x、y 数字组成的二维向量字典。
# raw_data：position 或 facing Variant。
func _validate_vector_data(raw_data: Variant) -> SystemResult:
	if not raw_data is Dictionary:
		return SystemResult.failure("二维向量必须是 Dictionary。")
	var data := raw_data as Dictionary
	if not _has_exact_keys(data, ["x", "y"]):
		return SystemResult.failure("二维向量字段无效。")
	if not _is_finite_number(data["x"]) or not _is_finite_number(data["y"]):
		return SystemResult.failure("二维向量数值无效。")
	return SystemResult.success()


# 验证字符串数组按文本严格升序、不重复且按需允许为空。
# values：准备验证的字符串数组。
# allow_empty：是否允许空数组。
func _validate_sorted_string_array(values: Array, allow_empty: bool) -> SystemResult:
	if not allow_empty and values.is_empty():
		return SystemResult.failure("数组不能为空。")

	var previous := ""
	for index in range(values.size()):
		var value: Variant = values[index]
		if not value is String or String(value).is_empty():
			return SystemResult.failure("数组包含空或非字符串 ID。")
		var text := String(value)
		if index > 0 and text <= previous:
			return SystemResult.failure("字符串 ID 必须按文本严格升序且不重复。")
		previous = text
	return SystemResult.success()


# 判断 Dictionary 是否只包含全部必填键和允许的可选键。
# data：准备检查的 Dictionary。
# required_keys：必须存在的字符串键。
# optional_keys：允许存在但不强制的字符串键。
func _has_exact_keys(data: Dictionary, required_keys: Array, optional_keys: Array = []) -> bool:
	for key: String in required_keys:
		if not data.has(key):
			return false
	for key: Variant in data:
		if not key is String or (not required_keys.has(key) and not optional_keys.has(key)):
			return false
	return true


# 判断一个值是否是 JSON round trip 可以无损表达的基础结构。
# value：准备递归检查的任意值。
func _is_json_safe_value(value: Variant) -> bool:
	if value == null or value is bool or value is String:
		return true
	if value is int or value is float:
		return _is_finite_number(value)
	if value is Array:
		for child: Variant in value as Array:
			if not _is_json_safe_value(child):
				return false
		return true
	if value is Dictionary:
		for key: Variant in value:
			if not key is String or not _is_json_safe_value((value as Dictionary)[key]):
				return false
		return true
	return false


# 判断一个值是否为有限数字。
# value：准备检查的数值 Variant。
func _is_finite_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number)


# 判断一个 JSON 数字是否可以无损转换为整数。
# value：准备检查的数值 Variant。
func _is_integer_value(value: Variant) -> bool:
	return _is_finite_number(value) and float(value) == floorf(float(value))


# 判断一个值是否为大于零的整数。
# value：准备检查的数值 Variant。
func _is_positive_integer(value: Variant) -> bool:
	return _is_integer_value(value) and int(value) > 0


# 写入 UTF-8 JSON 文件并 flush；失败时不修改正式档和备份档。
# path：固定槽位中的 save.tmp 路径。
# data：已经通过当前 schema 验证的完整存档信封。
func _write_json_file(path: String, data: Dictionary) -> SystemResult:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		var open_error := FileAccess.get_open_error()
		GameLog.error(GameLog.SAVE, "无法创建临时存档文件。", {
			"path": path,
			"error_code": open_error,
			"error": error_string(open_error),
		})
		return SystemResult.failure("无法写入临时存档。")

	file.store_string(JSON.stringify(data, "\t", true, true))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		GameLog.error(GameLog.SAVE, "写入临时存档失败。", {
			"path": path,
			"error_code": write_error,
			"error": error_string(write_error),
		})
		return SystemResult.failure("临时存档写入失败。")
	return SystemResult.success()


# 把已经验证的 tmp 提交为 save，并按普通或备份恢复模式保护上一份快照。
# temp_path：已经通过回读验证的临时档。
# save_path：当前正式档。
# backup_path：上一份成功正式档。
func _commit_temp_file(temp_path: String, save_path: String, backup_path: String) -> SystemResult:
	if _active_slot_loaded_from_backup:
		var remove_save_result := _remove_file_if_present(save_path)
		if not remove_save_result.succeeded:
			return remove_save_result
	elif FileAccess.file_exists(save_path):
		var remove_backup_result := _remove_file_if_present(backup_path)
		if not remove_backup_result.succeeded:
			return remove_backup_result
		var backup_error := _rename_file(save_path, backup_path)
		if backup_error != OK:
			GameLog.error(GameLog.SAVE, "正式存档轮换为备份失败。", {
				"source": save_path,
				"destination": backup_path,
				"error_code": backup_error,
				"error": error_string(backup_error),
			})
			return SystemResult.failure("无法保留上一份存档。")

	var commit_error := _rename_file(temp_path, save_path)
	if commit_error != OK:
		GameLog.error(GameLog.SAVE, "临时存档提交为正式档失败。", {
			"source": temp_path,
			"destination": save_path,
			"error_code": commit_error,
			"error": error_string(commit_error),
		})
		return SystemResult.failure("新存档提交失败，备份仍然保留。")
	return SystemResult.success()


# 创建指定槽位目录，不接受调用方提供的任意路径。
# slot_id：已经验证的固定槽位编号。
func _ensure_slot_directory(slot_id: int) -> SystemResult:
	var directory_path := _get_slot_directory(slot_id)
	var absolute_path := ProjectSettings.globalize_path(directory_path)
	var error_code := DirAccess.make_dir_recursive_absolute(absolute_path)
	if error_code != OK:
		GameLog.error(GameLog.SAVE, "创建存档槽位目录失败。", {
			"slot_id": slot_id,
			"path": directory_path,
			"error_code": error_code,
			"error": error_string(error_code),
		})
		return SystemResult.failure("无法创建存档目录。")
	return SystemResult.success()


# 清理一次启动或中断写盘遗留的 save.tmp。
# slot_id：准备清理的固定槽位编号。
func _cleanup_temp_file(slot_id: int) -> SystemResult:
	var temp_path := _get_file_path(slot_id, TEMP_FILE_NAME)
	var result := _remove_file_if_present(temp_path)
	if not result.succeeded:
		GameLog.error(GameLog.SAVE, "清理遗留临时存档失败。", {
			"slot_id": slot_id,
			"path": temp_path,
			"reason": result.message,
		})
		return SystemResult.failure("遗留临时存档无法清理。")
	return SystemResult.success()


# 删除一个可能不存在的文件。
# path：由 SaveService 内部固定规则计算出的文件路径。
func _remove_file_if_present(path: String) -> SystemResult:
	if not FileAccess.file_exists(path):
		return SystemResult.success()
	var error_code := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if error_code != OK:
		return SystemResult.failure("删除文件失败：%s。" % error_string(error_code))
	return SystemResult.success()


# 在同一槽位目录内移动文件。
# source_path：内部计算的源文件路径。
# destination_path：内部计算的目标文件路径。
func _rename_file(source_path: String, destination_path: String) -> Error:
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(source_path),
		ProjectSettings.globalize_path(destination_path)
	)


# 返回固定槽位目录。
# slot_id：已经验证的槽位编号。
func _get_slot_directory(slot_id: int) -> String:
	return "%s/%s" % [_save_root_path.trim_suffix("/"), SLOT_DIRECTORY_FORMAT % slot_id]


# 返回固定槽位中的内部文件路径。
# slot_id：已经验证的槽位编号。
# file_name：只由 SaveService 内部常量提供的文件名。
func _get_file_path(slot_id: int, file_name: String) -> String:
	return "%s/%s" % [_get_slot_directory(slot_id), file_name]


# 判断槽位编号是否属于首版固定范围。
# slot_id：准备验证的槽位编号。
func _is_valid_slot_id(slot_id: int) -> bool:
	return slot_id >= 1 and slot_id <= SLOT_COUNT


# 返回一个候选文件不存在的内部结果。
# 形参：无。
func _missing_candidate_result() -> SystemResult:
	return _candidate_failure(FAILURE_MISSING, "存档候选文件不存在。")


# 构造带固定失败类型的候选文件结果。
# failure_kind：corrupted、unsupported 或 missing。
# message：内部诊断信息。
# extra_changes：需要一并附带的额外诊断字段。
func _candidate_failure(failure_kind: String, message: String, extra_changes: Dictionary = {}) -> SystemResult:
	var changes := extra_changes.duplicate(true)
	changes["failure_kind"] = failure_kind
	return SystemResult.failure(message, changes)


# 在正式档和备份都不可读时决定玩家看到的最终槽位状态。
# save_exists：正式档是否存在。
# save_result：正式档读取结果。
# backup_exists：备份档是否存在。
# backup_result：备份档读取结果。
func _get_unreadable_status(
	save_exists: bool,
	save_result: SystemResult,
	backup_exists: bool,
	backup_result: SystemResult
) -> SaveSlotInfo.Status:
	var primary_result := save_result if save_exists else backup_result
	var primary_exists := save_exists or backup_exists
	if primary_exists and primary_result.changes.get("failure_kind", "") == FAILURE_UNSUPPORTED:
		return SaveSlotInfo.Status.UNSUPPORTED
	return SaveSlotInfo.Status.CORRUPTED
