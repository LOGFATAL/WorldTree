extends Node
class_name SleepTransitionCtrl

# Main 唯一睡眠过渡控制器：统一主动睡眠、强制昏倒、设施补算、回床和夜晚提交。

const FORMAL_BED_REGION_ID: StringName = &"root_surface"

enum Reason {
	ACTIVE_SLEEP,
	FORCED_FAINT,
}

signal transition_finished(reason: Reason, result: SystemResult)

@export var facility_registry_ctrl: FacilityRegistryCtrl = null
@export var region_host_ctrl: RegionHostCtrl = null
@export var player: PlayerCtrl = null
@export var game_input_ctrl: GameInputCtrl = null
@export var player_interactor: PlayerInteractor = null
@export var wake_point: Marker2D = null
@export var transition_fade: ColorRect = null

var _transition_locked := false
var _commit_faulted := false
var _previous_input_blocked := false
var _previous_movement_enabled := true
var _previous_detection_enabled := true
var _previous_fade_visible := false
var _previous_fade_color := Color.BLACK
var _clock_was_active := false
var _forced_faint_waiting_for_travel := false


# 验证 Main 装配、注册统一睡眠入口并监听 02:00 请求。形参：无。
func _ready() -> void:
	assert(is_instance_valid(facility_registry_ctrl), "SleepTransitionCtrl：缺少 FacilityRegistryCtrl。")
	assert(is_instance_valid(region_host_ctrl), "SleepTransitionCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(player), "SleepTransitionCtrl：缺少 Player。")
	assert(is_instance_valid(game_input_ctrl), "SleepTransitionCtrl：缺少 GameInputCtrl。")
	assert(is_instance_valid(player_interactor), "SleepTransitionCtrl：缺少 PlayerInteractor。")
	assert(is_instance_valid(wake_point), "SleepTransitionCtrl：缺少正式床 WakePoint。")
	assert(is_instance_valid(transition_fade), "SleepTransitionCtrl：缺少过渡遮罩。")
	assert(InteractionService.register_sleep_transition(self), "SleepTransitionCtrl：无法注册唯一睡眠入口。")
	GameClockService.forced_faint_requested.connect(_on_forced_faint_requested)


# 离开 Main 时注销入口和 02:00 监听。形参：无。
func _exit_tree() -> void:
	InteractionService.unregister_sleep_transition(self)
	if GameClockService.forced_faint_requested.is_connected(_on_forced_faint_requested):
		GameClockService.forced_faint_requested.disconnect(_on_forced_faint_requested)
	_disconnect_forced_faint_travel_wait()


# 无副作用验证当前能否启动指定睡眠过渡。
# reason：主动睡眠或强制昏倒。
func can_request_sleep(reason: Reason) -> SystemResult:
	if reason not in [Reason.ACTIVE_SLEEP, Reason.FORCED_FAINT]:
		return SystemResult.failure("睡眠过渡原因无效。")
	if _transition_locked:
		return SystemResult.failure("睡眠过渡正在执行。")
	if _commit_faulted:
		return SystemResult.failure("本次会话的睡眠提交区已经发生技术错误。")
	if not GameClockService.is_session_active():
		return SystemResult.failure("当前没有可推进的正式游戏会话。")
	var relocation := region_host_ctrl.can_relocate_player_for_sleep(FORMAL_BED_REGION_ID, wake_point)
	if not relocation.succeeded:
		return relocation
	var jump := GameClockService.prepare_next_morning_jump()
	if not jump.succeeded:
		return jump
	return NightService.can_prepare_night(_to_night_reason(reason))


# 同步执行完整睡眠事务；所有正式入口都必须经过此函数。
# reason：主动睡眠或强制昏倒。
func request_sleep(reason: Reason) -> SystemResult:
	var validation := can_request_sleep(reason)
	if not validation.succeeded:
		return validation
	var jump_result := GameClockService.prepare_next_morning_jump()
	if not jump_result.succeeded:
		return jump_result
	var simulated_real_seconds := float(jump_result.changes["simulated_real_seconds"])
	var processing_comps := _get_processing_comps()
	for processing: ProcessingComp in processing_comps:
		var processing_validation := processing.can_apply_time_skip(simulated_real_seconds)
		if not processing_validation.succeeded:
			return SystemResult.failure(
				"设施 %s 无法进入睡眠补算：%s" % [processing.facility_comp.instance_id, processing_validation.message]
			)
	var preparation_result := NightService.prepare_night(_to_night_reason(reason))
	if not preparation_result.succeeded:
		return preparation_result
	var preparation := preparation_result.changes["preparation"] as Dictionary

	_begin_transition()
	for processing: ProcessingComp in processing_comps:
		var apply_result := processing.apply_time_skip(simulated_real_seconds)
		if not apply_result.succeeded:
			return _fail_after_commit_started(reason, preparation, apply_result.message)
	var relocation_result := region_host_ctrl.relocate_player_for_sleep(FORMAL_BED_REGION_ID, wake_point)
	if not relocation_result.succeeded:
		return _fail_after_commit_started(reason, preparation, relocation_result.message)
	var night_result := NightService.commit_prepared_night(preparation)
	if not night_result.succeeded:
		return _fail_after_commit_started(reason, preparation, night_result.message)
	_finish_transition()
	transition_finished.emit(reason, night_result)
	return night_result


# 返回当前过渡锁状态，供输入和集成测试读取。形参：无。
func is_transition_locked() -> bool:
	return _transition_locked


# 取得注册表中全部正式 ProcessingComp，按设施实例 ID 稳定排序。
# 形参：无。
func _get_processing_comps() -> Array[ProcessingComp]:
	var result: Array[ProcessingComp] = []
	for facility: FacilityComp in facility_registry_ctrl.get_all_facilities():
		var facility_root := facility.get_parent()
		if not is_instance_valid(facility_root):
			continue
		var processing := facility_root.get_node_or_null("ProcessingComp") as ProcessingComp
		if is_instance_valid(processing):
			result.append(processing)
	return result


# 锁定输入、移动、交互检测和黑屏，并暂停普通时钟推进。形参：无。
func _begin_transition() -> void:
	_transition_locked = true
	_previous_input_blocked = game_input_ctrl.is_input_blocked()
	_previous_movement_enabled = player.is_movement_enabled()
	_previous_detection_enabled = player_interactor.is_detection_enabled()
	_previous_fade_visible = transition_fade.visible
	_previous_fade_color = transition_fade.color
	_clock_was_active = GameClockService.is_session_active()
	game_input_ctrl.set_input_blocked(true)
	player.set_movement_enabled(false)
	player.collect_ctrl.cancel_current("睡眠过渡已取消采集。", false)
	player_interactor.set_detection_enabled(false)
	var fade_color := transition_fade.color
	fade_color.a = 1.0
	transition_fade.color = fade_color
	transition_fade.show()
	GameClockService.set_session_active(false)


# 恢复进入睡眠前的场景输入和遮罩状态。形参：无。
func _finish_transition() -> void:
	transition_fade.color = _previous_fade_color
	transition_fade.visible = _previous_fade_visible
	player_interactor.set_detection_enabled(_previous_detection_enabled)
	player.set_movement_enabled(_previous_movement_enabled)
	game_input_ctrl.set_input_blocked(_previous_input_blocked)
	game_input_ctrl.suppress_interact_until_release()
	if _clock_was_active:
		var clock_result := GameClockService.set_session_active(true)
		assert(clock_result.succeeded, "SleepTransitionCtrl：恢复正式时钟失败。")
	_transition_locked = false


# 提交区意外失败时终止本次会话的后续睡眠重放并恢复玩家控制。
# reason/preparation/message：失败的过渡原因、夜晚计划和技术说明。
func _fail_after_commit_started(reason: Reason, preparation: Dictionary, message: String) -> SystemResult:
	NightService.cancel_prepared_night(preparation)
	_commit_faulted = true
	GameLog.error(GameLog.SYSTEM, "睡眠提交区发生未被预检覆盖的错误。", {
		"reason": reason,
		"message": message,
	})
	_finish_transition()
	var result := SystemResult.failure("睡眠过渡提交失败，已阻止重复补算。")
	transition_finished.emit(reason, result)
	return result


# 把过渡原因映射为 NightService 的稳定领域原因。
# reason：SleepTransitionCtrl 原因。
func _to_night_reason(reason: Reason) -> NightService.SleepReason:
	if reason == Reason.FORCED_FAINT:
		return NightService.SleepReason.FORCED_FAINT
	return NightService.SleepReason.ACTIVE_SLEEP


# 02:00 请求到达时延后退出时钟回调栈，再进入统一过渡。
# _day：请求发生时的玩法日。
func _on_forced_faint_requested(_day: int) -> void:
	call_deferred(&"_request_forced_faint")


# 执行延后的强制昏倒请求并发布可诊断失败反馈。形参：无。
func _request_forced_faint() -> void:
	if region_host_ctrl.is_traveling():
		_wait_for_travel_before_forced_faint()
		return
	var result := request_sleep(Reason.FORCED_FAINT)
	if not result.succeeded:
		FeedbackService.set_message(result.message)


# 旅行跨过 02:00 时合并强制昏倒请求，等待旅行终结后再执行。形参：无。
func _wait_for_travel_before_forced_faint() -> void:
	if _forced_faint_waiting_for_travel:
		return
	_forced_faint_waiting_for_travel = true
	region_host_ctrl.travel_completed.connect(_on_forced_faint_travel_completed)
	region_host_ctrl.travel_failed.connect(_on_forced_faint_travel_failed)


# 正式旅行完成后恢复被合并的强制昏倒请求。
# _source/_destination/_spawn：本次旅行信号参数。
func _on_forced_faint_travel_completed(
	_source: StringName,
	_destination: StringName,
	_spawn: StringName
) -> void:
	_resume_forced_faint_after_travel()


# 正式旅行失败回滚后同样恢复被合并的强制昏倒请求。
# _destination/_spawn/_reason：本次失败信号参数。
func _on_forced_faint_travel_failed(
	_destination: StringName,
	_spawn: StringName,
	_reason: String
) -> void:
	_resume_forced_faint_after_travel()


# 清理旅行监听并延后重试强制昏倒。形参：无。
func _resume_forced_faint_after_travel() -> void:
	_disconnect_forced_faint_travel_wait()
	call_deferred(&"_request_forced_faint")


# 解除强制昏倒等待旅行终结的临时监听。形参：无。
func _disconnect_forced_faint_travel_wait() -> void:
	_forced_faint_waiting_for_travel = false
	if region_host_ctrl.travel_completed.is_connected(_on_forced_faint_travel_completed):
		region_host_ctrl.travel_completed.disconnect(_on_forced_faint_travel_completed)
	if region_host_ctrl.travel_failed.is_connected(_on_forced_faint_travel_failed):
		region_host_ctrl.travel_failed.disconnect(_on_forced_faint_travel_failed)
