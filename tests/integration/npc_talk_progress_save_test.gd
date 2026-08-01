extends Node

# WT-046A NpcTalkProgressCtrl 原子推进与严格恢复专项测试。


func _ready() -> void:
	var repo := _build_repo()
	if not _test_progress_plans(repo):
		return
	if not _test_strict_restore(repo):
		return
	print("[WorldTreeTest] WT-046A npc talk progress save passed")
	get_tree().quit(0)


# 验证数组位置推进、过期计划、repeat 末句和一次性链完成语义。
func _test_progress_plans(repo: NpcConfigRepo) -> bool:
	var progress := NpcTalkProgressCtrl.new(repo)
	var signals: Array[Array] = []
	progress.progress_changed.connect(
		func(npc_id: int, chain_id: int, dialog_id: int, count: int) -> void:
			signals.append([npc_id, chain_id, dialog_id, count])
	)
	var first := progress.build_display_plan(20000, 0)
	if not _expect(_plan_matches(first, 0, 10, 0), "默认链首次计划错误。"):
		return false
	if not _expect(progress.commit_display_plan(first.changes).succeeded, "默认链首次提交失败。"):
		return false
	if not _expect(not progress.commit_display_plan(first.changes).succeeded, "过期显示计划必须原子拒绝。"):
		return false
	if not _expect(progress.get_talk_count(20000) == 1 and signals.size() == 1, "过期计划不能改变次数或发信号。"):
		return false

	var second := progress.build_display_plan(20000, 0)
	if not _expect(_plan_matches(second, 0, 30, 1), "默认链必须按数组位置而不是 ID 数值推进。"):
		return false
	if not _expect(progress.commit_display_plan(second.changes).succeeded, "默认链第二句提交失败。"):
		return false
	var repeated := progress.build_display_plan(20000, 0)
	if not _expect(_plan_matches(repeated, 0, 30, 2), "repeat 链到末尾后必须继续选择末句。"):
		return false
	if not _expect(progress.commit_display_plan(repeated.changes).succeeded, "repeat 末句重复提交失败。"):
		return false

	for expected_dialog_id: int in [7, 9]:
		var one_shot := progress.build_display_plan(20000, 5)
		if not _expect(
			one_shot.succeeded and int(one_shot.changes["dialog_id"]) == expected_dialog_id,
			"一次性链没有按数组位置推进。"
		):
			return false
		if not _expect(progress.commit_display_plan(one_shot.changes).succeeded, "一次性链提交失败。"):
			return false
	if not _expect(progress.is_chain_completed(20000, 5), "一次性链末句提交后必须标记完成。"):
		return false
	if not _expect(not progress.build_display_plan(20000, 5).succeeded, "已完成一次性链不能再次建立计划。"):
		return false
	return _expect(
		progress.get_talk_count(20000) == 5
		and progress.get_last_read_dialog_id(20000, 0) == 30
		and progress.get_last_read_dialog_id(20000, 5) == 9
		and signals.size() == 5,
		"进度提交后的完整状态或信号数量错误。"
	)


# 验证跨配置外键、次数下界与静默恢复。
func _test_strict_restore(repo: NpcConfigRepo) -> bool:
	var progress := NpcTalkProgressCtrl.new(repo)
	var valid := {"npcs": [{
		"npc_id": 20000,
		"talk_count": 4,
		"chains": [
			{"chain_id": 0, "last_read_dialog_id": 30},
			{"chain_id": 5, "last_read_dialog_id": 9},
		],
	}]}
	var plan := progress.build_restore_plan(valid)
	if not _expect(plan.succeeded, "合法多链进度应该通过联合恢复预检。"):
		return false
	var restored_events: Array[Array] = []
	progress.progress_changed.connect(
		func(npc_id: int, chain_id: int, dialog_id: int, count: int) -> void:
			restored_events.append([npc_id, chain_id, dialog_id, count])
	)
	if not _expect(progress.commit_restore_plan(plan.changes).succeeded, "合法进度计划应该能够静默恢复。"):
		return false
	if not _expect(
		restored_events.is_empty()
		and progress.get_talk_count(20000) == 4
		and progress.get_last_read_dialog_id(20000, 0) == 30
		and progress.get_last_read_dialog_id(20000, 5) == 9,
		"恢复不得发布历史信号，且必须完整保留多链进度。"
	):
		return false

	var unknown_npc := valid.duplicate(true)
	unknown_npc["npcs"][0]["npc_id"] = 29999
	if not _expect(not progress.build_restore_plan(unknown_npc).succeeded, "未知 NPC 引用必须拒绝。"):
		return false
	var unknown_chain := valid.duplicate(true)
	unknown_chain["npcs"][0]["chains"][0]["chain_id"] = 99
	if not _expect(not progress.build_restore_plan(unknown_chain).succeeded, "未知 chain 引用必须拒绝。"):
		return false
	var unknown_dialog := valid.duplicate(true)
	unknown_dialog["npcs"][0]["chains"][0]["last_read_dialog_id"] = 999
	if not _expect(not progress.build_restore_plan(unknown_dialog).succeeded, "未知 dialog 引用必须拒绝。"):
		return false
	var below_minimum := valid.duplicate(true)
	below_minimum["npcs"][0]["talk_count"] = 3
	if not _expect(not progress.build_restore_plan(below_minimum).succeeded, "talk_count 小于数组位置总下界必须拒绝。"):
		return false
	var zero_with_chain := valid.duplicate(true)
	zero_with_chain["npcs"][0]["talk_count"] = 0
	if not _expect(not progress.build_restore_plan(zero_with_chain).succeeded, "talk_count=0 与非空 chains 不一致时必须拒绝。"):
		return false
	var positive_without_chain := {"npcs": [{"npc_id": 20000, "talk_count": 1, "chains": []}]}
	return _expect(
		not progress.build_restore_plan(positive_without_chain).succeeded,
		"正数 talk_count 与空 chains 不一致时必须拒绝。"
	)


func _build_repo() -> NpcConfigRepo:
	var catalogs := [{"id": 20000, "key": "twig_steward", "name": "嫩枝管家", "desc": "测试"}]
	var dialogs := [{
		"id": 20000,
		"chains": [
			{
				"id": 0,
				"repeat": true,
				"conds": [],
				"dialogs": [{"id": 10, "text": "第一句"}, {"id": 30, "text": "第二句"}],
			},
			{
				"id": 5,
				"repeat": false,
				"conds": [],
				"dialogs": [{"id": 7, "text": "一次一"}, {"id": 9, "text": "一次二"}],
			},
		],
	}]
	return NpcConfigRepo.new(
		GlobalConfig.NpcTbNpcInfo.new(catalogs),
		GlobalConfig.NpcTbDialog.new(dialogs),
		GlobalConfig.NpcTbNpcUnlock.new([]),
		GlobalConfig.NpcTbSchedule.new([]),
		GlobalConfig.NpcTbSchedulePlan.new([]),
		GlobalConfig.NpcTbNpcSetting.new([{"id": "default", "move_speed": 80.0}])
	)


func _plan_matches(result: SystemResult, chain_id: int, dialog_id: int, count: int) -> bool:
	return (
		result.succeeded
		and int(result.changes.get("chain_id", -1)) == chain_id
		and int(result.changes.get("dialog_id", -1)) == dialog_id
		and int(result.changes.get("expected_talk_count", -1)) == count
	)


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
