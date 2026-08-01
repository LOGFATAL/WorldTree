# 夜晚结算服务：编排世界树升级、世界解锁、日期推进和清晨反馈，不拥有具体领域规则。

extends Node

# 清晨摘要最多显示的世界解锁消息数量。
const MAX_DISPLAYED_UNLOCK_MESSAGES: int = 3

enum SleepReason {
	ACTIVE_SLEEP,
	FORCED_FAINT,
}

# 开始结算当前夜晚时发出。
# day：正在结束的当前天数。
signal night_started(day: int)

# 夜晚结算和日期推进完成时发出。
# summary：本次结算的结果摘要。
signal night_completed(summary: Dictionary)

# 当前正式注册的唯一世界树控制器。
var _world_tree: WorldTreeCtrl = null

# 当前正式注册的唯一世界解锁控制器。
var _world_unlock: WorldUnlockCtrl = null

# 当前正式注册的唯一动态 NPC 名册。
var _npc_roster: Node = null

# 当前正式注册的唯一 NPC 日程所有者。
var _npc_schedule: Node = null

# 世界解锁是否已经在设施注册后完成初始区域事务。
var _world_unlock_initialized: bool = false

# 首次初始化使用的正式初始区域，供重复调用验证幂等身份。
var _world_unlock_initial_region: RegionCtrl = null

# 当前正式注册的唯一嫩枝巢庭控制器；测试夹具允许为空。
var _twig_nest: TwigNestCtrl = null

# 是否曾检测到第二个世界树注册。
var _duplicate_world_tree_registration_detected: bool = false

# 是否曾检测到第二个世界解锁控制器注册。
var _duplicate_world_unlock_registration_detected: bool = false

# 是否曾检测到第二个动态 NPC 名册注册。
var _duplicate_npc_roster_registration_detected: bool = false

# 是否曾检测到第二个 NPC 日程所有者注册。
var _duplicate_npc_schedule_registration_detected: bool = false

# 是否曾检测到第二个嫩枝巢庭控制器注册。
var _duplicate_twig_nest_registration_detected: bool = false

# 当前已经完成关键预检、只允许提交或取消一次的夜晚计划。
var _prepared_night: Dictionary = {}

# 夜晚计划的单调递增运行时代次。
var _next_preparation_id: int = 1


# 注册正式世界树控制器并保持世界解锁 pending，不在节点就绪顺序中抢跑初始化。
# ctrl：进入场景树的 WorldTreeCtrl。
# 当前正式注册的唯一 Main WeatherCtrl。
var _weather_ctrl: WeatherCtrl = null

# 是否曾检测到第二个 WeatherCtrl 注册。
var _duplicate_weather_ctrl_registration_detected: bool = false


func register_world_tree(ctrl: WorldTreeCtrl) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.WORLD_TREE, "不能注册无效的世界树控制器。")
		return false
	if _world_tree == ctrl:
		return true
	if is_instance_valid(_world_tree):
		_duplicate_world_tree_registration_detected = true
		GameLog.error(GameLog.WORLD_TREE, "场景中存在多个世界树控制器。")
		return false
	_world_tree = ctrl
	return true

# 注销离开场景树的世界树控制器，并解除对应条件源绑定。
# ctrl：准备离开场景树的 WorldTreeCtrl。
func unregister_world_tree(ctrl: WorldTreeCtrl) -> void:
	if _world_tree != ctrl:
		return
	_world_tree = null
	_world_unlock_initialized = false
	_world_unlock_initial_region = null

# 注册 Main 中唯一的世界解锁控制器并保持 pending，等待 RegionHost 显式初始化。
# ctrl：进入场景树的 WorldUnlockCtrl。
func register_world_unlock(ctrl: WorldUnlockCtrl) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.SYSTEM, "不能注册无效的世界解锁控制器。")
		return false
	if _world_unlock == ctrl:
		return true
	if is_instance_valid(_world_unlock):
		_duplicate_world_unlock_registration_detected = true
		GameLog.error(GameLog.SYSTEM, "场景中存在多个世界解锁控制器。")
		return false
	_world_unlock = ctrl
	return true

# 注销离开场景树的世界解锁控制器。
# ctrl：准备离开场景树的 WorldUnlockCtrl。
func unregister_world_unlock(ctrl: WorldUnlockCtrl) -> void:
	if _world_unlock != ctrl:
		return
	_world_unlock = null
	_world_unlock_initialized = false
	_world_unlock_initial_region = null


func register_npc_roster(ctrl: Node) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.SYSTEM, "不能注册无效的 NPC 名册。")
		return false
	if _npc_roster == ctrl:
		return true
	if is_instance_valid(_npc_roster):
		_duplicate_npc_roster_registration_detected = true
		GameLog.error(GameLog.SYSTEM, "场景中存在多个 NPC 名册。")
		return false
	_npc_roster = ctrl
	return true


func unregister_npc_roster(ctrl: Node) -> void:
	if _npc_roster == ctrl:
		_npc_roster = null


func validate_npc_roster_registration() -> bool:
	return (
		is_instance_valid(_npc_roster)
		and _npc_roster.is_inside_tree()
		and not _duplicate_npc_roster_registration_detected
	)


func register_npc_schedule(ctrl: Node) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.SYSTEM, "不能注册无效的 NPC 日程所有者。")
		return false
	if _npc_schedule == ctrl:
		return true
	if is_instance_valid(_npc_schedule):
		_duplicate_npc_schedule_registration_detected = true
		GameLog.error(GameLog.SYSTEM, "场景中存在多个 NPC 日程所有者。")
		return false
	_npc_schedule = ctrl
	return true


func unregister_npc_schedule(ctrl: Node) -> void:
	if _npc_schedule == ctrl:
		_npc_schedule = null


func validate_npc_schedule_registration() -> bool:
	return (
		is_instance_valid(_npc_schedule)
		and _npc_schedule.is_inside_tree()
		and not _duplicate_npc_schedule_registration_detected
	)

# 注册 Main 中唯一的嫩枝巢庭控制器。
# ctrl：完成运行时绑定的 TwigNestCtrl。
func register_twig_nest(ctrl: TwigNestCtrl) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.SYSTEM, "不能注册无效的嫩枝巢庭控制器。")
		return false
	if _twig_nest == ctrl:
		return true
	if is_instance_valid(_twig_nest):
		_duplicate_twig_nest_registration_detected = true
		GameLog.error(GameLog.SYSTEM, "场景中存在多个嫩枝巢庭控制器。")
		return false
	_twig_nest = ctrl
	return true


# 注销离开场景树的嫩枝巢庭控制器。
# ctrl：准备离开场景树的 TwigNestCtrl。
func unregister_twig_nest(ctrl: TwigNestCtrl) -> void:
	if _twig_nest == ctrl:
		_twig_nest = null


# 注册 Main 中唯一的天气状态所有者。
# ctrl：进入场景树的 WeatherCtrl。
func register_weather_ctrl(ctrl: WeatherCtrl) -> bool:
	if not is_instance_valid(ctrl):
		GameLog.error(GameLog.SYSTEM, "不能注册无效的天气控制器。")
		return false
	if _weather_ctrl == ctrl:
		return true
	if is_instance_valid(_weather_ctrl):
		_duplicate_weather_ctrl_registration_detected = true
		GameLog.error(GameLog.SYSTEM, "场景中存在多个天气控制器。")
		return false
	_weather_ctrl = ctrl
	return true


# 注销离开场景树的天气状态所有者。
# ctrl：准备离开场景树的 WeatherCtrl。
func unregister_weather_ctrl(ctrl: WeatherCtrl) -> void:
	if _weather_ctrl == ctrl:
		_weather_ctrl = null


# 判断当前是否拥有有效天气状态所有者。
# 形参：无。
func has_weather_ctrl() -> bool:
	return is_instance_valid(_weather_ctrl)


# 验证唯一 WeatherCtrl 已完成本局天气初始化。
# 形参：无。
func validate_weather_ctrl_registration() -> bool:
	return (
		not _duplicate_weather_ctrl_registration_detected
		and is_instance_valid(_weather_ctrl)
		and _weather_ctrl.is_inside_tree()
		and _weather_ctrl.is_initialized()
	)


# 判断当前是否拥有一个有效世界树。
# 形参：无。
func has_world_tree() -> bool:
	return is_instance_valid(_world_tree)


# 判断当前是否拥有一个有效世界解锁控制器。
# 形参：无。
func has_world_unlock() -> bool:
	return is_instance_valid(_world_unlock)


# 验证唯一世界树及其关键依赖是否正确装配。
# 形参：无。
func validate_world_tree_registration() -> bool:
	if _duplicate_world_tree_registration_detected:
		return false
	if not is_instance_valid(_world_tree):
		return false
	if not _world_tree.is_inside_tree():
		return false
	if _world_tree.facility_comp == null:
		return false
	if _world_tree.water_container == null:
		return false
	if _world_tree.water_storage_binder == null:
		return false
	if _world_tree.facility_comp.facility_id != WorldTreeCtrl.WORLD_TREE_FACILITY_ID:
		return false
	if _world_tree.water_storage_binder.container != _world_tree.water_container:
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(
		_world_tree.facility_comp.facility_id,
		_world_tree.get_current_level(),
		_world_tree.water_storage_binder.storage_key
	)
	return not slot_infos.is_empty()


# 验证唯一世界解锁控制器、条件源绑定和当前区域合同。
# 形参：无。
func validate_world_unlock_registration() -> bool:
	if _duplicate_world_unlock_registration_detected:
		return false
	if not is_instance_valid(_world_unlock):
		return false
	if not _world_unlock.is_inside_tree():
		return false
	if not _world_unlock_initialized:
		return false
	if not validate_world_tree_registration():
		return false

	var validation := _world_unlock.can_apply_condition_change(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		_world_tree.get_current_level()
	)
	return validation.succeeded


# 验证嫩枝巢庭注册；正式 Main 启动时 required 必须传 true。
# required：true 要求恰好存在一个有效巢庭，false 允许旧测试夹具没有巢庭。
func validate_twig_nest_registration(required: bool = false) -> bool:
	if _duplicate_twig_nest_registration_detected:
		return false
	if not is_instance_valid(_twig_nest):
		return not required
	if not _twig_nest.is_inside_tree():
		return false
	return _twig_nest.can_build_save_data().succeeded


# 清理上一局世界树、世界解锁、巢庭注册及重复注册标记。
# 形参：无。
func reset_session_state() -> void:
	if not _prepared_night.is_empty():
		if is_instance_valid(_npc_roster):
			_npc_roster.call("cancel_return_plan", _prepared_night.get("npc_return_plan", {}) as Dictionary)
		_cancel_prepared_nest_birth(_prepared_night.get("nest_status", TwigNestCtrl.NIGHT_NO_PENDING))
		if is_instance_valid(_weather_ctrl):
			_weather_ctrl.cancel_prepared_plan(_prepared_night.get("weather_plan", {}))
	_prepared_night.clear()
	_next_preparation_id = 1
	_world_tree = null
	_world_unlock = null
	_npc_roster = null
	_npc_schedule = null
	_world_unlock_initial_region = null
	_twig_nest = null
	_weather_ctrl = null
	_world_unlock_initialized = false
	_duplicate_world_tree_registration_detected = false
	_duplicate_world_unlock_registration_detected = false
	_duplicate_npc_roster_registration_detected = false
	_duplicate_npc_schedule_registration_detected = false
	_duplicate_twig_nest_registration_detected = false
	_duplicate_weather_ctrl_registration_detected = false
# 无副作用验证夜晚关键领域和时间跳跃合同。
# reason：主动睡眠或强制昏倒原因。
func can_prepare_night(reason: SleepReason) -> SystemResult:
	if reason not in [SleepReason.ACTIVE_SLEEP, SleepReason.FORCED_FAINT]:
		return SystemResult.failure("夜晚结算原因无效。")
	if not _prepared_night.is_empty():
		return SystemResult.failure("已经存在尚未结束的夜晚计划。")
	if not validate_world_tree_registration():
		return SystemResult.failure("世界树运行时装配无效，无法完成夜晚结算。")
	if not validate_world_unlock_registration():
		return SystemResult.failure("世界解锁运行时装配无效，无法完成夜晚结算。")
	if not validate_npc_roster_registration():
		return SystemResult.failure("NPC 名册运行时装配无效，无法完成夜晚结算。")
	if not validate_npc_schedule_registration():
		return SystemResult.failure("NPC 日程运行时装配无效，无法完成夜晚结算。")
	if not validate_twig_nest_registration(false):
		return SystemResult.failure("嫩枝巢庭运行时装配无效，无法完成夜晚结算。")
	if not validate_weather_ctrl_registration():
		return SystemResult.failure("天气运行时装配或初始化无效，无法完成夜晚结算。")
	var has_pending_upgrade := _world_tree.has_pending_upgrade()
	var upgrade_validation := _world_tree.can_complete_pending_upgrade()
	if not upgrade_validation.succeeded:
		return upgrade_validation
	if has_pending_upgrade:
		var unlock_validation := _world_unlock.can_apply_condition_change(
			GlobalConfig.CondType.BUILDING_LEVEL,
			WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
			_world_tree.pending_upgrade_level
		)
		if not unlock_validation.succeeded:
			return unlock_validation
	var jump_validation := GameClockService.prepare_next_morning_jump()
	if not jump_validation.succeeded:
		return jump_validation
	return SystemResult.success("夜晚关键预检通过。")

# 准备一次只允许提交或取消一次的夜晚计划。
# reason：主动睡眠或强制昏倒原因。
func prepare_night(reason: SleepReason) -> SystemResult:
	var validation := can_prepare_night(reason)
	if not validation.succeeded:
		return validation

	var npc_plan: Dictionary = {}
	var npc_schedule_plan: Dictionary = {}
	if _world_tree.has_pending_upgrade():
		var npc_plan_result: SystemResult = _npc_roster.call(
			"build_condition_change_plan",
			GlobalConfig.CondType.BUILDING_LEVEL,
			WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
			_world_tree.pending_upgrade_level,
			true
		)
		if not npc_plan_result.succeeded:
			return npc_plan_result
		npc_plan = npc_plan_result.changes["plan"] as Dictionary
		var schedule_plan_result: SystemResult = _npc_schedule.call(
			"build_condition_change_plan",
			GlobalConfig.CondType.BUILDING_LEVEL,
			WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
			_world_tree.pending_upgrade_level
		)
		if not schedule_plan_result.succeeded:
			_npc_roster.cancel_return_plan(npc_plan)
			return schedule_plan_result
		npc_schedule_plan = schedule_plan_result.changes["plan"] as Dictionary
	var nest_preparation := SystemResult.success("当前测试会话没有嫩枝巢庭。", {
		"status": TwigNestCtrl.NIGHT_NO_PENDING,
	})
	if is_instance_valid(_twig_nest):
		nest_preparation = _twig_nest.prepare_night_birth()
		if not nest_preparation.succeeded:
			_npc_roster.cancel_return_plan(npc_plan)
			_npc_schedule.call("cancel_condition_change_plan", npc_schedule_plan)
			return nest_preparation
	var weather_preparation := _weather_ctrl.prepare_next_day(GameClockService.get_day())
	if not weather_preparation.succeeded:
		_npc_roster.cancel_return_plan(npc_plan)
		_npc_schedule.call("cancel_condition_change_plan", npc_schedule_plan)
		_cancel_prepared_nest_birth(nest_preparation.changes.get("status", TwigNestCtrl.NIGHT_NO_PENDING))
		return weather_preparation
	var nest_status: StringName = nest_preparation.changes.get("status", TwigNestCtrl.NIGHT_NO_PENDING)
	var preparation := {
		"preparation_id": _next_preparation_id,
		"reason": reason,
		"previous_day": GameClockService.get_day(),
		"previous_level": _world_tree.get_current_level(),
		"has_pending_upgrade": _world_tree.has_pending_upgrade(),
		"npc_return_plan": npc_plan,
		"npc_schedule_plan": npc_schedule_plan,
		"nest_preparation": nest_preparation,
		"nest_status": nest_status,
		"weather_plan": weather_preparation.changes["plan"],
	}
	_next_preparation_id += 1
	_prepared_night = preparation
	return SystemResult.success("夜晚计划已经准备。", {"preparation": preparation})

# 取消尚未进入提交区的夜晚计划，并释放巢庭出生预留。
# preparation：prepare_night() 返回的计划。
func cancel_prepared_night(preparation: Dictionary) -> SystemResult:
	if not _is_current_preparation(preparation):
		return SystemResult.failure("夜晚计划已经失效。")
	_discard_preparation(true)
	return SystemResult.success("夜晚计划已经取消。")


# 提交已经通过关键预检的夜晚计划。
# preparation：prepare_night() 返回的一次性计划。
func commit_prepared_night(preparation: Dictionary) -> SystemResult:
	if not _is_current_preparation(preparation):
		return SystemResult.failure("夜晚计划已经失效或已经提交。")
	var previous_day := int(preparation["previous_day"])
	var previous_level := int(preparation["previous_level"])
	if GameClockService.get_day() != previous_day or _world_tree.get_current_level() != previous_level:
		_discard_preparation(true)
		return SystemResult.failure("夜晚预检后的日期或世界树状态已经变化。")
	var has_pending_upgrade := bool(preparation["has_pending_upgrade"])
	var nest_preparation := preparation["nest_preparation"] as SystemResult
	var nest_status: StringName = preparation["nest_status"]

	night_started.emit(previous_day)

	var unlock_batch := WorldUnlockBatch.new()
	var npc_feedback_messages: Array[String] = []
	var returned_npc_ids: Array[int] = []
	if has_pending_upgrade:
		var upgrade_result := _world_tree.complete_pending_upgrade()
		if not upgrade_result.succeeded:
			_discard_preparation(true)
			GameLog.error(GameLog.WORLD_TREE, "夜晚预检通过后，世界树升级提交失败。", {
				"previous_day": previous_day,
				"previous_level": previous_level,
				"pending_upgrade_level": _world_tree.pending_upgrade_level,
			})
			return upgrade_result

		unlock_batch = _world_unlock.apply_condition_change(
			GlobalConfig.CondType.BUILDING_LEVEL,
			WorldTreeCtrl.WORLD_TREE_FACILITY_ID
		)
		if unlock_batch == null:
			_discard_preparation(true)
			return SystemResult.failure("世界树升级完成，但世界解锁提交失败。")
		var npc_result: SystemResult = _npc_roster.call(
			"commit_return_plan",
			preparation["npc_return_plan"] as Dictionary
		)
		if not npc_result.succeeded:
			_discard_preparation(true)
			return npc_result
		var schedule_result: SystemResult = _npc_schedule.call(
			"commit_condition_change_plan",
			preparation["npc_schedule_plan"] as Dictionary
		)
		if not schedule_result.succeeded:
			_discard_preparation(true)
			return schedule_result
		npc_feedback_messages.assign(npc_result.changes.get("feedback_messages", []))
		returned_npc_ids.assign(npc_result.changes.get("returned_npc_ids", []))

	var nest_summary := {"status": "none", "kind": "none", "twigling_instance_id": ""}
	if nest_status == TwigNestCtrl.NIGHT_WAITING_FOR_SPACE:
		nest_summary["status"] = "waiting_for_space"
		nest_summary["kind"] = _get_nest_kind_name(int(nest_preparation.changes.get("kind", 0)))
	elif nest_status == TwigNestCtrl.NIGHT_READY:
		var birth_result := _twig_nest.commit_night_birth()
		if not birth_result.succeeded:
			_discard_preparation(true)
			return birth_result
		nest_summary["status"] = "completed"
		nest_summary["kind"] = _get_nest_kind_name(int(birth_result.changes.get("kind", 0)))
		nest_summary["twigling_instance_id"] = String(birth_result.changes.get("twigling_instance_id", ""))

	var weather_result := _weather_ctrl.commit_prepared_plan(preparation["weather_plan"] as Dictionary)
	if not weather_result.succeeded:
		_discard_preparation(false)
		return weather_result

	var current_day := GameClockService.commit_next_morning()
	var current_level := _world_tree.get_current_level()
	var upgrade_completed := current_level != previous_level
	var displayed_messages := _get_displayed_messages(unlock_batch.summary_messages)
	displayed_messages.append_array(npc_feedback_messages)
	var feedback_message := _build_feedback_message(
		current_day,
		current_level,
		upgrade_completed,
		displayed_messages,
		nest_summary
	)

	FeedbackService.set_message(feedback_message)
	_world_unlock.acknowledge_unlocks(unlock_batch.newly_unlocked_ids)

	var summary := {
		"sleep_reason": _get_sleep_reason_name(int(preparation["reason"])),
		"previous_day": previous_day,
		"current_day": current_day,
		"world_tree": {
			"previous_level": previous_level,
			"current_level": current_level,
			"upgrade_completed": upgrade_completed,
		},
		"newly_unlocked_ids": unlock_batch.newly_unlocked_ids,
		"returned_npc_ids": returned_npc_ids,
		"displayed_messages": displayed_messages,
		"twig_nest": nest_summary,
		"feedback_message": feedback_message,
	}
	_discard_preparation(false)
	night_completed.emit(summary)
	return SystemResult.success(feedback_message, summary)


# 兼容测试和无设施消费者的直接夜晚入口；正式 Main 由 SleepTransitionCtrl 编排。
# reason：主动睡眠或强制昏倒原因。
func resolve_night(reason: SleepReason = SleepReason.ACTIVE_SLEEP) -> SystemResult:
	var prepare_result := prepare_night(reason)
	if not prepare_result.succeeded:
		return prepare_result
	return commit_prepared_night(prepare_result.changes["preparation"])


# 判断调用方持有的夜晚计划是否仍是当前唯一计划。
# preparation：准备检查的计划。
func _is_current_preparation(preparation: Dictionary) -> bool:
	return (
		not _prepared_night.is_empty()
		and preparation.get("preparation_id", 0) == _prepared_night.get("preparation_id", -1)
	)


# 释放当前夜晚计划，并按需取消巢庭出生预留。
# cancel_nest：true 取消尚未提交的巢庭出生计划。
func _discard_preparation(cancel_nest: bool) -> void:
	if not _prepared_night.is_empty() and is_instance_valid(_npc_roster):
		_npc_roster.cancel_return_plan(_prepared_night.get("npc_return_plan", {}) as Dictionary)
	if not _prepared_night.is_empty() and is_instance_valid(_npc_schedule):
		_npc_schedule.call("cancel_condition_change_plan", _prepared_night.get("npc_schedule_plan", {}))
	if not _prepared_night.is_empty() and is_instance_valid(_weather_ctrl):
		_weather_ctrl.cancel_prepared_plan(_prepared_night.get("weather_plan", {}))
	if cancel_nest and not _prepared_night.is_empty():
		_cancel_prepared_nest_birth(_prepared_night.get("nest_status", TwigNestCtrl.NIGHT_NO_PENDING))
	_prepared_night.clear()

# 返回夜晚摘要使用的稳定睡眠原因名称。
# reason：SleepReason 枚举值。
func _get_sleep_reason_name(reason: int) -> String:
	return "forced_faint" if reason == SleepReason.FORCED_FAINT else "active_sleep"


# 在初始区域设施登记后显式执行一次无历史反馈的世界解锁初始化事务。
# initial_region：已经进入 FacilityRegistry 的正式初始区域。
func initialize_world_unlock(initial_region: RegionCtrl) -> SystemResult:
	if _world_unlock_initialized:
		if initial_region != _world_unlock_initial_region:
			return SystemResult.failure("世界解锁已经由另一个初始区域完成初始化。")
		if not validate_world_unlock_registration():
			return SystemResult.failure("世界解锁重复初始化时运行时合同已失效。")
		return SystemResult.success("世界解锁已经完成初始化。")
	if _duplicate_world_tree_registration_detected or _duplicate_world_unlock_registration_detected:
		return SystemResult.failure("世界树或世界解锁存在重复注册。")
	if not validate_world_tree_registration():
		return SystemResult.failure("世界树尚未完成有效注册。")
	if not is_instance_valid(_world_unlock) or not _world_unlock.is_inside_tree():
		return SystemResult.failure("世界解锁控制器尚未完成有效注册。")
	if not ConfigDb.is_loaded() or ConfigDb.world == null:
		return SystemResult.failure("世界解锁配置尚未完成加载。")
	if not is_instance_valid(initial_region) or not initial_region.is_inside_tree():
		return SystemResult.failure("世界解锁初始区域无效。")
	if initial_region != _world_unlock.region_host_ctrl.initial_region:
		return SystemResult.failure("世界解锁初始区域与 RegionHost 合同不一致。")

	var initialization := _world_unlock.initialize_region(initial_region)
	if not initialization.succeeded:
		return initialization
	_world_unlock_initial_region = initial_region
	_world_unlock_initialized = true
	return SystemResult.success("世界解锁初始化事务已经完成。")

# 从完整摘要中取得最多三条实际显示文本。
# summary_messages：已经按优先级和稳定 ID 排序的全部非空摘要。
func _get_displayed_messages(summary_messages: Array[String]) -> Array[String]:
	var displayed_messages: Array[String] = []
	for message: String in summary_messages:
		if displayed_messages.size() >= MAX_DISPLAYED_UNLOCK_MESSAGES:
			break
		displayed_messages.append(message)
	return displayed_messages


# 构造最终写入 FeedbackService 的清晨文本。
# current_day：日期推进后的当前天数。
# current_level：夜晚提交后的世界树等级。
# upgrade_completed：本夜是否完成了世界树升级。
# displayed_messages：本次实际显示的最多三条解锁摘要。
# nest_summary：本夜巢庭出生阶段的稳定摘要。
func _build_feedback_message(
	current_day: int,
	current_level: int,
	upgrade_completed: bool,
	displayed_messages: Array[String],
	nest_summary: Dictionary
) -> String:
	var nest_status := String(nest_summary.get("status", "none"))
	if not upgrade_completed and displayed_messages.is_empty() and nest_status == "none":
		return "第 %d 天清晨：一夜平静过去。" % current_day

	var headline := "第 %d 天清晨：" % current_day
	if upgrade_completed:
		headline += "世界树成长至 Lv%d。" % current_level
	elif nest_status == "completed":
		headline += "巢庭迎来了一位新的嫩枝小人。"
	elif nest_status == "waiting_for_space":
		headline += "巢庭的培育仍在等待空余位置。"
	else:
		headline += "新的变化已经发生。"
	var lines := PackedStringArray([headline])
	for message: String in displayed_messages:
		lines.append("- %s" % message)
	if upgrade_completed and nest_status == "completed":
		lines.append("- 巢庭迎来了一位新的嫩枝小人。")
	elif upgrade_completed and nest_status == "waiting_for_space":
		lines.append("- 巢庭的培育仍在等待空余位置。")

	return "\n".join(lines)


# 在其他夜晚阶段提交失败时释放尚未提交的巢庭出生计划。
# nest_status：prepare_night_birth() 返回的稳定状态。
func _cancel_prepared_nest_birth(nest_status: StringName) -> void:
	if nest_status == TwigNestCtrl.NIGHT_READY and is_instance_valid(_twig_nest):
		_twig_nest.cancel_night_birth()


# 把巢庭 PendingKind 转成清晨摘要使用的稳定文本。
# kind：TwigNestCtrl.PendingKind 枚举值。
func _get_nest_kind_name(kind: int) -> String:
	match kind:
		TwigNestCtrl.PendingKind.FIRST_FREE:
			return "first_free"
		TwigNestCtrl.PendingKind.PAID:
			return "paid"
		_:
			return "none"
