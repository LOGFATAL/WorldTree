extends Node
class_name NpcTalkProgressCtrl

# NPC 对白进度唯一所有者：按配置数组位置推进，并提供严格保存恢复计划。

signal progress_changed(npc_id: int, chain_id: int, dialog_id: int, talk_count: int)

var _repo_override: NpcConfigRepo = null
var _talk_counts: Dictionary[int, int] = {}
var _last_read_dialog_ids: Dictionary[int, Dictionary] = {}


func _init(repo_override: NpcConfigRepo = null) -> void:
	_repo_override = repo_override


func _ready() -> void:
	assert(_get_repo() != null, "NpcTalkProgressCtrl：缺少 NpcConfigRepo。")


func get_talk_count(npc_id: int) -> int:
	return _talk_counts.get(npc_id, 0)


func get_last_read_dialog_id(npc_id: int, chain_id: int) -> int:
	var chains := _last_read_dialog_ids.get(npc_id, {}) as Dictionary
	return int(chains.get(chain_id, 0))


func is_chain_completed(npc_id: int, chain_id: int) -> bool:
	var repo := _get_repo()
	if repo == null:
		return false
	var chain := repo.get_chain(npc_id, chain_id)
	if chain == null or chain.repeat:
		return false
	return get_last_read_dialog_id(npc_id, chain_id) == chain.dialogs[-1].id


# 根据当前保存位置建立不可变显示意图，不修改进度。
func build_display_plan(npc_id: int, chain_id: int) -> SystemResult:
	var repo := _get_repo()
	if repo == null:
		return SystemResult.failure("NPC 对话配置尚未加载。")
	if repo.get_catalog(npc_id) == null or repo.get_dialog(npc_id) == null:
		return SystemResult.failure("NPC %d 缺少 catalog 或 dialog。" % npc_id)
	var chain := repo.get_chain(npc_id, chain_id)
	if chain == null or chain.dialogs.is_empty():
		return SystemResult.failure("NPC %d 缺少 chain %d。" % [npc_id, chain_id])

	var previous_id := get_last_read_dialog_id(npc_id, chain_id)
	var next_index := 0
	if previous_id > 0:
		var previous_index := repo.get_dialog_index(npc_id, chain_id, previous_id)
		if previous_index < 0:
			return SystemResult.failure("NPC %d 的 chain %d 保存位置无效。" % [npc_id, chain_id])
		if previous_index == chain.dialogs.size() - 1:
			if not chain.repeat:
				return SystemResult.failure("NPC %d 的一次性 chain %d 已经完成。" % [npc_id, chain_id])
			next_index = previous_index
		else:
			next_index = previous_index + 1

	var next_dialog := chain.dialogs[next_index]
	return SystemResult.success("NPC 对白显示计划已经建立。", {
		"npc_id": npc_id,
		"chain_id": chain_id,
		"dialog_id": next_dialog.id,
		"text": next_dialog.text,
		"expected_last_read_dialog_id": previous_id,
		"expected_talk_count": get_talk_count(npc_id),
	})


# 重新验证显示计划和预期旧状态后，原子提交最后已读位置与总次数。
func commit_display_plan(plan: Dictionary) -> SystemResult:
	var required_keys := [
		"npc_id",
		"chain_id",
		"dialog_id",
		"text",
		"expected_last_read_dialog_id",
		"expected_talk_count",
	]
	if not _has_exact_keys(plan, required_keys):
		return SystemResult.failure("NPC 对白显示计划字段无效。")
	for key: String in required_keys:
		if key == "text":
			if not plan[key] is String or String(plan[key]).strip_edges().is_empty():
				return SystemResult.failure("NPC 对白显示计划文本无效。")
		elif not plan[key] is int:
			return SystemResult.failure("NPC 对白显示计划 ID 或次数无效。")

	var npc_id := int(plan["npc_id"])
	var chain_id := int(plan["chain_id"])
	if get_talk_count(npc_id) != int(plan["expected_talk_count"]):
		return SystemResult.failure("NPC %d 对话次数已变化，拒绝过期计划。" % npc_id)
	if get_last_read_dialog_id(npc_id, chain_id) != int(plan["expected_last_read_dialog_id"]):
		return SystemResult.failure("NPC %d 的 chain %d 进度已变化，拒绝过期计划。" % [npc_id, chain_id])

	var expected := build_display_plan(npc_id, chain_id)
	if not expected.succeeded:
		return expected
	for key: String in required_keys:
		if expected.changes[key] != plan[key]:
			return SystemResult.failure("NPC 对白显示计划与当前配置或进度不一致。")

	var npc_chains := _last_read_dialog_ids.get(npc_id, {}) as Dictionary
	npc_chains = npc_chains.duplicate()
	npc_chains[chain_id] = int(plan["dialog_id"])
	var next_count := int(plan["expected_talk_count"]) + 1
	_last_read_dialog_ids[npc_id] = npc_chains
	_talk_counts[npc_id] = next_count
	progress_changed.emit(npc_id, chain_id, int(plan["dialog_id"]), next_count)
	return SystemResult.success("NPC 对白进度已经提交。")


func can_build_save_data() -> SystemResult:
	var validation := build_restore_plan(get_save_data())
	return SystemResult.success("NPC 对话进度可以保存。") if validation.succeeded else validation


func get_save_data() -> Dictionary:
	var npc_ids: Array[int] = []
	npc_ids.assign(_talk_counts.keys())
	npc_ids.sort()
	var npcs: Array[Dictionary] = []
	for npc_id: int in npc_ids:
		var talk_count := get_talk_count(npc_id)
		if talk_count <= 0:
			continue
		var chains_by_id := _last_read_dialog_ids.get(npc_id, {}) as Dictionary
		var chain_ids: Array[int] = []
		chain_ids.assign(chains_by_id.keys())
		chain_ids.sort()
		var chains: Array[Dictionary] = []
		for chain_id: int in chain_ids:
			chains.append({
				"chain_id": chain_id,
				"last_read_dialog_id": int(chains_by_id[chain_id]),
			})
		npcs.append({
			"npc_id": npc_id,
			"talk_count": talk_count,
			"chains": chains,
		})
	return {"npcs": npcs}


# 联合校验文件层结构、配置外键和次数下界，并建立静默恢复计划。
func build_restore_plan(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, ["npcs"]) or not data["npcs"] is Array:
		return SystemResult.failure("NPC 对话进度分区无效。")
	var repo := _get_repo()
	if repo == null:
		return SystemResult.failure("NPC 对话配置尚未加载。")

	var talk_counts: Dictionary[int, int] = {}
	var last_read_ids: Dictionary[int, Dictionary] = {}
	for raw_npc: Variant in data["npcs"] as Array:
		if not raw_npc is Dictionary:
			return SystemResult.failure("NPC 对话进度条目必须是 Dictionary。")
		var npc := raw_npc as Dictionary
		if not _has_exact_keys(npc, ["npc_id", "talk_count", "chains"]):
			return SystemResult.failure("NPC 对话进度条目字段无效。")
		if not _is_integer_value(npc["npc_id"]) or int(npc["npc_id"]) <= 0:
			return SystemResult.failure("NPC 对话进度 npc_id 无效。")
		if not _is_integer_value(npc["talk_count"]) or int(npc["talk_count"]) < 0:
			return SystemResult.failure("NPC 对话进度 talk_count 无效。")
		if not npc["chains"] is Array:
			return SystemResult.failure("NPC 对话进度 chains 必须是数组。")

		var npc_id := int(npc["npc_id"])
		var talk_count := int(npc["talk_count"])
		if talk_counts.has(npc_id):
			return SystemResult.failure("NPC 对话进度 npc_id 重复：%d。" % npc_id)
		if repo.get_catalog(npc_id) == null or repo.get_dialog(npc_id) == null:
			return SystemResult.failure("NPC 对话进度引用了未知 NPC：%d。" % npc_id)
		var chain_result := _build_restored_chains(npc_id, npc["chains"] as Array)
		if not chain_result.succeeded:
			return chain_result
		var chains := chain_result.changes["chains"] as Dictionary
		var minimum_count := int(chain_result.changes["minimum_count"])
		if (talk_count == 0) != chains.is_empty():
			return SystemResult.failure("NPC %d 的 talk_count 与已读链是否为空不一致。" % npc_id)
		if talk_count < minimum_count:
			return SystemResult.failure("NPC %d 的 talk_count 小于已读位置下界。" % npc_id)
		talk_counts[npc_id] = talk_count
		last_read_ids[npc_id] = chains

	return SystemResult.success("NPC 对话进度恢复计划有效。", {
		"talk_counts": talk_counts,
		"last_read_dialog_ids": last_read_ids,
	})


# 静默提交已经联合预检的进度计划，不发布历史进度信号。
func commit_restore_plan(plan: Dictionary) -> SystemResult:
	if not _has_exact_keys(plan, ["talk_counts", "last_read_dialog_ids"]):
		return SystemResult.failure("NPC 对话进度恢复计划字段无效。")
	if not plan["talk_counts"] is Dictionary or not plan["last_read_dialog_ids"] is Dictionary:
		return SystemResult.failure("NPC 对话进度恢复计划类型无效。")
	_talk_counts.clear()
	_last_read_dialog_ids.clear()
	for raw_npc_id: Variant in (plan["talk_counts"] as Dictionary).keys():
		var npc_id := int(raw_npc_id)
		_talk_counts[npc_id] = int((plan["talk_counts"] as Dictionary)[raw_npc_id])
		var chains := (plan["last_read_dialog_ids"] as Dictionary).get(raw_npc_id, {}) as Dictionary
		_last_read_dialog_ids[npc_id] = chains.duplicate()
	return SystemResult.success("NPC 对话进度已经静默恢复。")


func reset_session_state() -> void:
	_talk_counts.clear()
	_last_read_dialog_ids.clear()


func _build_restored_chains(npc_id: int, raw_chains: Array) -> SystemResult:
	var repo := _get_repo()
	var chains: Dictionary[int, int] = {}
	var minimum_count := 0
	for raw_chain: Variant in raw_chains:
		if not raw_chain is Dictionary:
			return SystemResult.failure("NPC %d 的 chain 进度必须是 Dictionary。" % npc_id)
		var chain_data := raw_chain as Dictionary
		if not _has_exact_keys(chain_data, ["chain_id", "last_read_dialog_id"]):
			return SystemResult.failure("NPC %d 的 chain 进度字段无效。" % npc_id)
		if not _is_integer_value(chain_data["chain_id"]) or int(chain_data["chain_id"]) < 0:
			return SystemResult.failure("NPC %d 的 chain_id 无效。" % npc_id)
		if not _is_integer_value(chain_data["last_read_dialog_id"]) or int(chain_data["last_read_dialog_id"]) <= 0:
			return SystemResult.failure("NPC %d 的 last_read_dialog_id 无效。" % npc_id)
		var chain_id := int(chain_data["chain_id"])
		var dialog_id := int(chain_data["last_read_dialog_id"])
		if chains.has(chain_id):
			return SystemResult.failure("NPC %d 的 chain_id 重复：%d。" % [npc_id, chain_id])
		var dialog_index := repo.get_dialog_index(npc_id, chain_id, dialog_id)
		if dialog_index < 0:
			return SystemResult.failure("NPC %d 的 chain/dialog 引用无效：%d/%d。" % [npc_id, chain_id, dialog_id])
		chains[chain_id] = dialog_id
		minimum_count += dialog_index + 1
	return SystemResult.success("NPC chain 进度有效。", {"chains": chains, "minimum_count": minimum_count})


func _get_repo() -> NpcConfigRepo:
	return _repo_override if _repo_override != null else ConfigDb.npc


func _has_exact_keys(data: Dictionary, expected_keys: Array) -> bool:
	if data.size() != expected_keys.size():
		return false
	for key: Variant in expected_keys:
		if not data.has(key):
			return false
	return true


func _is_integer_value(value: Variant) -> bool:
	return (
		(value is int or value is float)
		and not is_nan(float(value))
		and not is_inf(float(value))
		and float(value) == floorf(float(value))
	)
