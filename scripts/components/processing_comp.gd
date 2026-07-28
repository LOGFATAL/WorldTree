extends Node
class_name ProcessingComp

# 设施加工组件：持有自动加工意图、单轮快照、计时和输入输出事务。

const WATER_NETWORK_CTRL_SCRIPT: Script = preload("res://scripts/systems/water/water_network_ctrl.gd")

# 加工组件当前运行状态。
enum State {
	# 设施没有活动轮次，也没有继续加工意图。
	IDLE,

# 连续加工已启动，但下一轮尚未扣料，正在等待输出空间。
	WAITING_OUTPUT,

	# 当前轮输入已经扣除，正在推进加工时间。
	RUNNING,

	# 当前轮计时已经结束，但产物尚未成功写入输出仓。
	BLOCKED_OUTPUT,

# 自动或制作批次仍有轮次，但当前 input、catalyst 或水网批准尚未就绪。
	WAITING_SUPPLY,

	# 制作批次轮次结束，等待订单收取产物并释放控制权。
	AWAITING_RELEASE,
}

# 当前 ProcessingComp 的唯一控制者类型。
enum ControlOwnerKind {
	NONE,
	AUTO,
	CRAFT_BATCH,
}

# 连续加工正式停止的原因。
enum StopReason {
	# 尚未发生停机，或新的连续加工已经成功启动。
	NONE,

	# 普通选择切换为无，或制作订单正常释放。
	MANUAL,

	# 准备下一轮时原料不足。
	INPUT_SHORTAGE,

	# 准备下一轮时触媒不足。
	CATALYST_SHORTAGE,

	# 水网已开启，但中央淡水不足以补足当前轮缺口。
	NETWORK_SHORTAGE,

	# 当前设施等级不再支持锁定的配方。
	RECIPE_UNAVAILABLE,
}

# 加工状态改变时发出。
# previous_state：改变前状态。
# current_state：改变后状态。
signal state_changed(previous_state: State, current_state: State)

# 普通自动加工选择发生变化时发出。
signal selected_recipe_changed(recipe_id: int)

# 一轮产物完整写入输出仓后发出。
# recipe_id：刚刚完成的配方 ID。
signal cycle_completed(recipe_id: int)

# 一轮产物真实写入 output 后发出带控制者上下文的快照。
# recipe_id/owner_kind/owner_id/output_snapshot：本轮配方、控制者和独立产物副本。
signal cycle_committed(
	recipe_id: int, owner_kind: ControlOwnerKind, owner_id: StringName, output_snapshot: Array[ItemStack]
)

# 连续加工正式回到空闲状态后发出。
# recipe_id：停止前锁定的配方 ID。
# reason：本次正式停止的原因。
signal processing_stopped(recipe_id: int, reason: StopReason)

# 公共设施状态摘要可能变化时发出。
signal facility_status_changed()

# 当前设施身份组件。
@export var facility_comp: FacilityComp

# 设施的 input 存储组件。
@export var input_container: ItemContainerComp

# 设施的可选 catalyst 存储组件；当前等级全部配方无触媒时允许为空。
@export var catalyst_container: ItemContainerComp

# 设施的 output 存储组件。
@export var output_container: ItemContainerComp

# 可选水网服务；未绑定时淡水触媒只允许使用本地触媒槽。
var water_network_ctrl: Node = null

# 当前加工状态。
var state: State = State.IDLE

# 当前正在处理的配方 ID。
var active_recipe_id: int = 0

# 普通自动加工持续意图；0 表示不选择配方。
var selected_recipe_id: int = 0

# 当前加工剩余秒数。
var remaining_time: float = 0.0

# 当前加工周期开始时的总持续时间。
var active_duration: float = 0.0

# 当前轮完成后必须完整写入输出仓的产物快照。
var _pending_outputs: Array[ItemStack] = []

# 最近一次正式停止加工的原因。
var last_stop_reason: StopReason = StopReason.NONE

# 当前加工控制者类型和稳定 owner ID。
var _control_owner_kind: ControlOwnerKind = ControlOwnerKind.NONE
var _control_owner_id: StringName = &""

# CRAFT_BATCH 的有限轮次上限、已完成轮次和安全停止意图。
var _cycle_limit: int = 0
var _cycles_completed: int = 0
var _craft_stop_requested: bool = false

# 自动检查只允许排队一次，避免同帧容器信号重复扣料。
var _auto_check_scheduled: bool = false

# 本轮输入与触媒联合提交正在执行，期间拒绝回调重入命令。
var _transaction_locked: bool = false

# 联合提交或信号发布违反预检不变量后保持故障状态。
var _transaction_faulted: bool = false

# 当前自动供水请求的运行时代次、优先级和批准上下文，不进入设施存档。
var _water_request_generation: int = 0
var _water_request_priority: int = WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND
var _water_capacity_exceeded: bool = false
var _active_water_grant_generation: int = 0


# 节点就绪时检查依赖、绑定供给变化，并停止空闲状态下的逐帧更新。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "ProcessingComp：缺少 FacilityComp。")
	assert(input_container != null, "ProcessingComp：缺少 input 容器。")
	assert(output_container != null, "ProcessingComp：缺少 output 容器。")
	assert(_validate_catalyst_assembly(facility_comp.level).succeeded, "ProcessingComp：触媒容器装配与当前配置不一致。")
	input_container.item_amount_changed.connect(_on_input_changed)
	input_container.slot_count_changed.connect(_on_container_slots_changed)
	output_container.item_amount_changed.connect(_on_output_changed)
	output_container.slot_count_changed.connect(_on_container_slots_changed)
	facility_comp.level_changed.connect(_on_facility_level_changed)
	if is_instance_valid(catalyst_container):
		catalyst_container.item_amount_changed.connect(_on_catalyst_changed)
		catalyst_container.slot_count_changed.connect(_on_container_slots_changed)
	if is_instance_valid(water_network_ctrl):
		bind_water_network(water_network_ctrl)
	set_process(false)
	request_auto_check()


func _exit_tree() -> void:
	_cancel_water_request()
	if is_instance_valid(water_network_ctrl):
		if water_network_ctrl.supply_changed.is_connected(_on_water_supply_changed):
			water_network_ctrl.supply_changed.disconnect(_on_water_supply_changed)
		if water_network_ctrl.requests_changed.is_connected(_on_water_requests_changed):
			water_network_ctrl.requests_changed.disconnect(_on_water_requests_changed)


# 返回普通自动加工选择。
# 形参：无。
func get_selected_recipe_id() -> int:
	return selected_recipe_id


# 绑定唯一水网服务，并把供给变化合并为一次自动检查。
func bind_water_network(controller: Node) -> void:
	if is_instance_valid(water_network_ctrl) and water_network_ctrl != controller:
		_cancel_water_request()
		if water_network_ctrl.supply_changed.is_connected(_on_water_supply_changed):
			water_network_ctrl.supply_changed.disconnect(_on_water_supply_changed)
		if water_network_ctrl.requests_changed.is_connected(_on_water_requests_changed):
			water_network_ctrl.requests_changed.disconnect(_on_water_requests_changed)
	water_network_ctrl = controller
	if is_instance_valid(water_network_ctrl):
		if not water_network_ctrl.supply_changed.is_connected(_on_water_supply_changed):
			water_network_ctrl.supply_changed.connect(_on_water_supply_changed)
		if not water_network_ctrl.requests_changed.is_connected(_on_water_requests_changed):
			water_network_ctrl.requests_changed.connect(_on_water_requests_changed)
		if is_inside_tree():
			_on_water_supply_changed()


# 返回指定配方单轮淡水触媒的本地与水网供给快照。
func get_water_supply_snapshot(recipe_id: int) -> Dictionary:
	var water_required := 0
	for catalyst: ItemStack in get_cycle_catalysts(recipe_id):
		if catalyst.item_id == WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID:
			water_required += catalyst.amount
	if water_required <= 0:
		return {"succeeded": true, "required_amount": 0, "local_amount": 0, "central_amount": 0}
	if is_instance_valid(water_network_ctrl):
		return water_network_ctrl.get_automatic_supply_snapshot(water_required, catalyst_container, {
			"consumer": "ProcessingComp",
			"facility_instance_id": facility_comp.instance_id,
		})
	var result := _build_water_supply_plan(water_required)
	var snapshot := result.changes.duplicate(true)
	snapshot.erase("plans")
	snapshot["succeeded"] = result.succeeded
	return snapshot


func get_water_wait_reason() -> int:
	if _water_capacity_exceeded:
		return WATER_NETWORK_CTRL_SCRIPT.WaitReason.CAPACITY_EXCEEDED
	if _water_request_generation > 0 and is_instance_valid(water_network_ctrl):
		return water_network_ctrl.get_request_wait_reason(facility_comp.instance_id)
	return WATER_NETWORK_CTRL_SCRIPT.WaitReason.NONE


func set_craft_water_priority(craft_order_id: StringName, priority: int) -> SystemResult:
	if not is_controlled_by_craft_order(craft_order_id):
		return SystemResult.failure("制作订单不是当前加工控制者。")
	if priority < 0 or priority >= WATER_NETWORK_CTRL_SCRIPT.RequestPriority.size():
		return SystemResult.failure("制作订单供水优先级无效。")
	if _water_request_priority == priority:
		return SystemResult.success("制作订单供水优先级未变化。")
	_cancel_water_request()
	_water_request_priority = priority
	request_auto_check()
	return SystemResult.success("制作订单供水优先级已经更新。")


# 返回当前最终加工字段对应的只读设施状态摘要。
func get_facility_status_summary() -> FacilityStatusSummary:
	if _transaction_faulted:
		return _make_status(FacilityStatusSummary.FAULTED, 130, FacilityStatusSummary.Severity.ERROR)
	if last_stop_reason == StopReason.RECIPE_UNAVAILABLE:
		return _make_status(FacilityStatusSummary.RECIPE_UNAVAILABLE, 120, FacilityStatusSummary.Severity.ERROR)
	if last_stop_reason == StopReason.NETWORK_SHORTAGE:
		return _make_status(FacilityStatusSummary.WAITING_NETWORK, 80, FacilityStatusSummary.Severity.WARNING)
	if state in [State.WAITING_OUTPUT, State.BLOCKED_OUTPUT]:
		return _make_status(FacilityStatusSummary.OUTPUT_BLOCKED, 110, FacilityStatusSummary.Severity.WARNING)
	if is_stopping():
		return _make_status(FacilityStatusSummary.AUTO_FINISHING, 90, FacilityStatusSummary.Severity.NORMAL)
	if state == State.WAITING_SUPPLY:
		return _make_status(FacilityStatusSummary.WAITING_SUPPLY, 80, FacilityStatusSummary.Severity.WARNING)
	if state == State.AWAITING_RELEASE:
		return _make_status(FacilityStatusSummary.AWAITING_RELEASE, 60, FacilityStatusSummary.Severity.NORMAL)
	if state == State.RUNNING:
		var code := FacilityStatusSummary.CRAFT_RUNNING
		if _control_owner_kind == ControlOwnerKind.AUTO:
			code = FacilityStatusSummary.AUTO_RUNNING
		return _make_status(code, 50, FacilityStatusSummary.Severity.NORMAL)
	if selected_recipe_id == 0:
		return _make_status(FacilityStatusSummary.NO_RECIPE, 10, FacilityStatusSummary.Severity.NORMAL)
	if last_stop_reason == StopReason.INPUT_SHORTAGE:
		return _make_status(FacilityStatusSummary.WAITING_INPUT, 70, FacilityStatusSummary.Severity.WARNING)
	if last_stop_reason == StopReason.CATALYST_SHORTAGE:
		return _make_status(FacilityStatusSummary.WAITING_CATALYST, 70, FacilityStatusSummary.Severity.WARNING)
	return _make_status(FacilityStatusSummary.IDLE, 10, FacilityStatusSummary.Severity.NORMAL)


# 设置普通自动加工选择；0 表示无，当前轮不会因此被取消。
# recipe_id：0 或当前设施等级支持的配方 ID。
func set_selected_recipe(recipe_id: int) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	if _control_owner_kind == ControlOwnerKind.CRAFT_BATCH:
		return SystemResult.failure("制作订单控制期间不能修改普通配方选择。")
	if state in [State.RUNNING, State.BLOCKED_OUTPUT] and recipe_id != 0:
		return SystemResult.failure("当前轮完成前只能选择无。")
	if recipe_id < 0:
		return SystemResult.failure("普通配方选择无效。")
	if recipe_id > 0 and ConfigDb.facility.get_processing_recipe(
		facility_comp.facility_id, facility_comp.level, recipe_id
	) == null:
		return SystemResult.failure("当前设施等级不支持该配方。")
	if selected_recipe_id == recipe_id:
		return SystemResult.success("普通配方选择未变化。")
	selected_recipe_id = recipe_id
	if recipe_id == 0:
		_cancel_water_request()
	if recipe_id > 0:
		last_stop_reason = StopReason.NONE
	selected_recipe_changed.emit(selected_recipe_id)
	facility_status_changed.emit()
	if recipe_id == 0 and state in [State.WAITING_OUTPUT, State.WAITING_SUPPLY]:
		_stop_processing(StopReason.MANUAL)
	else:
		request_auto_check()
	return SystemResult.success("普通配方选择已经更新。")


# 请求一次延后自动检查；同帧多次调用只执行一次。
# 形参：无。
func request_auto_check() -> void:
	if _transaction_locked or _auto_check_scheduled or not is_inside_tree():
		return
	_auto_check_scheduled = true
	_run_auto_check.call_deferred()


func _on_water_supply_changed() -> void:
	facility_status_changed.emit()
	request_auto_check()


func _on_water_requests_changed() -> void:
	facility_status_changed.emit()


# 判断设施是否正在等待当前轮结算后停止。
# 形参：无。
func is_stopping() -> bool:
	return state != State.IDLE and (
		(_control_owner_kind == ControlOwnerKind.AUTO and selected_recipe_id == 0)
		or (_control_owner_kind == ControlOwnerKind.CRAFT_BATCH and _craft_stop_requested)
	)


# 由制作订单取得有限加工批次控制权，不在此处扣除物品。
# recipe_id/craft_order_id/cycle_limit：配方、订单 owner 和正整数轮次上限。
func try_acquire_craft_batch(
	recipe_id: int,
	craft_order_id: StringName,
	cycle_limit: int,
	water_priority: int = WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND
) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	if _control_owner_kind == ControlOwnerKind.AUTO and state in [State.WAITING_OUTPUT, State.WAITING_SUPPLY]:
		_stop_processing(StopReason.MANUAL)
	if state != State.IDLE or _control_owner_kind != ControlOwnerKind.NONE:
		return SystemResult.failure("设施已经存在加工控制者。")
	if craft_order_id.is_empty() or cycle_limit <= 0:
		return SystemResult.failure("制作批次 owner 或轮次无效。")
	if water_priority < 0 or water_priority >= WATER_NETWORK_CTRL_SCRIPT.RequestPriority.size():
		return SystemResult.failure("制作批次供水优先级无效。")
	var assembly := _validate_catalyst_assembly(facility_comp.level)
	if not assembly.succeeded:
		return assembly
	var recipe_info := ConfigDb.facility.get_processing_recipe(facility_comp.facility_id, facility_comp.level, recipe_id)
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	if recipe_info == null or recipe == null:
		return SystemResult.failure("当前设施不支持制作配方。")
	active_recipe_id = recipe_id
	_control_owner_kind = ControlOwnerKind.CRAFT_BATCH
	_control_owner_id = craft_order_id
	_cycle_limit = cycle_limit
	_cycles_completed = 0
	_craft_stop_requested = false
	_water_request_priority = water_priority
	last_stop_reason = StopReason.NONE
	state = State.WAITING_SUPPLY
	set_process(false)
	facility_status_changed.emit()
	return SystemResult.success("制作批次已经取得加工控制权。")


# 请求指定制作订单在当前轮安全边界停止。
# craft_order_id：必须与当前控制 owner 完全一致。
func request_stop_craft_batch(craft_order_id: StringName) -> SystemResult:
	if not is_controlled_by_craft_order(craft_order_id):
		return SystemResult.failure("制作订单不是当前加工控制者。")
	if _craft_stop_requested:
		return SystemResult.success("制作批次已经在等待停止。")
	_craft_stop_requested = true
	if state in [State.WAITING_SUPPLY, State.WAITING_OUTPUT]:
		_enter_awaiting_release()
	else:
		facility_status_changed.emit()
	return SystemResult.success("制作批次停止请求已经受理。")


# 在补足真实 input/catalyst 后恢复当前制作批次下一轮。
# craft_order_id：必须与当前控制 owner 完全一致。
func try_resume_craft_batch(craft_order_id: StringName) -> SystemResult:
	if not is_controlled_by_craft_order(craft_order_id):
		return SystemResult.failure("制作订单不是当前加工控制者。")
	if state not in [State.WAITING_SUPPLY, State.WAITING_OUTPUT]:
		return SystemResult.failure("制作批次当前不在供给等待状态。")
	if _craft_stop_requested:
		_enter_awaiting_release()
		return SystemResult.success("制作批次已经进入收尾。")
	request_auto_check()
	return SystemResult.success("已经重新检查制作批次供给。", {"state": state})


# 在订单完成 output 收尾后释放制作控制权。
# craft_order_id：必须与当前控制 owner 完全一致。
func release_craft_batch(craft_order_id: StringName) -> SystemResult:
	if not is_controlled_by_craft_order(craft_order_id):
		return SystemResult.failure("制作订单不是当前加工控制者。")
	if state != State.AWAITING_RELEASE:
		return SystemResult.failure("制作批次尚未到达释放边界。")
	_stop_processing(StopReason.MANUAL)
	request_auto_check()
	return SystemResult.success("制作批次控制权已经释放。")


# 有界取出 BLOCKED_OUTPUT 的 pending 产物，供 CraftWorkCtrl 原子掉地。
# craft_order_id：必须与当前控制 owner 完全一致。
func take_blocked_outputs_for_craft_stop(craft_order_id: StringName) -> SystemResult:
	if not is_controlled_by_craft_order(craft_order_id) or state != State.BLOCKED_OUTPUT:
		return SystemResult.failure("当前没有可终结的制作 pending 产物。")
	var outputs := _duplicate_items(_pending_outputs)
	_clear_cycle_snapshot()
	_cycles_completed += 1
	_craft_stop_requested = true
	_enter_awaiting_release()
	return SystemResult.success("制作 pending 产物已经移交。", {"outputs": outputs})


# 返回 BLOCKED_OUTPUT 强制收尾将移交的独立产物快照，不改变加工状态。
# craft_order_id：必须与当前控制 owner 完全一致。
func peek_blocked_outputs_for_craft_stop(craft_order_id: StringName) -> SystemResult:
	if not is_controlled_by_craft_order(craft_order_id) or state != State.BLOCKED_OUTPUT:
		return SystemResult.failure("当前没有可预检的制作 pending 产物。")
	return SystemResult.success("制作 pending 产物可以预检。", {"outputs": _duplicate_items(_pending_outputs)})


# 返回当前加工控制者类型。
# 形参：无。
func get_control_owner_kind() -> ControlOwnerKind:
	return _control_owner_kind


# 返回当前制作订单 owner ID；玩家和空闲模式返回空。
# 形参：无。
func get_control_owner_id() -> StringName:
	return _control_owner_id


# 判断指定订单是否独占当前 ProcessingComp。
# craft_order_id：准备核对的稳定订单 ID。
func is_controlled_by_craft_order(craft_order_id: StringName) -> bool:
	return _control_owner_kind == ControlOwnerKind.CRAFT_BATCH and _control_owner_id == craft_order_id


# 返回当前有限制作批次已经真实完成的轮次。
# 形参：无。
func get_craft_cycles_completed() -> int:
	return _cycles_completed


# 返回当前加工周期的完成比例。
# 形参：无。
func get_progress_ratio() -> float:
	if active_duration <= 0.0:
		return 0.0

	return clampf(1.0 - remaining_time / active_duration, 0.0, 1.0)


# 无副作用验证当前加工状态能否接受一次睡眠时间跳跃。
# real_seconds：准备按现有现实秒加工语义补算的时长。
func can_apply_time_skip(real_seconds: float) -> SystemResult:
	if is_nan(real_seconds) or is_inf(real_seconds) or real_seconds < 0.0:
		return SystemResult.failure("加工时间跳跃秒数无效。")
	if _transaction_locked or _transaction_faulted:
		return SystemResult.failure("加工组件当前不能进入时间跳跃提交区。")
	var state_validation := can_load_save_data(get_save_data())
	if not state_validation.succeeded:
		return SystemResult.failure("加工时间跳跃预检失败：%s" % state_validation.message)
	return SystemResult.success("加工时间跳跃预检通过。")


# 使用普通加工状态机同步消费一次睡眠补算秒数，可完成多轮但不越过等待或阻塞状态。
# real_seconds：已经通过预检的等价现实秒数。
func apply_time_skip(real_seconds: float) -> SystemResult:
	var validation := can_apply_time_skip(real_seconds)
	if not validation.succeeded:
		return validation
	var remaining_skip := real_seconds
	var completed_cycles := 0
	while remaining_skip > 0.0 and state == State.RUNNING:
		var consumed := minf(remaining_skip, remaining_time)
		remaining_time = maxf(remaining_time - consumed, 0.0)
		remaining_skip = maxf(remaining_skip - consumed, 0.0)
		if remaining_time > 0.0:
			break
		_try_complete_cycle()
		if state == State.BLOCKED_OUTPUT:
			break
		completed_cycles += 1
		if remaining_skip <= 0.0 or not _continue_after_time_skip_cycle():
			break
	return SystemResult.success("加工时间跳跃已经提交。", {
		"completed_cycles": completed_cycles,
		"consumed_real_seconds": real_seconds - remaining_skip,
	})


# 在一轮补算提交后同步尝试现有 AUTO 或 CRAFT_BATCH 下一轮。
# 形参：无。
func _continue_after_time_skip_cycle() -> bool:
	if _control_owner_kind == ControlOwnerKind.CRAFT_BATCH and state == State.WAITING_OUTPUT:
		return _try_start_next_cycle().succeeded and state == State.RUNNING
	if state == State.IDLE and selected_recipe_id > 0:
		return _try_start_auto_cycle().succeeded and state == State.RUNNING
	return false


# 返回当前设施等级是否实际装配了触媒容器。
# 形参：无。
func has_catalyst_container() -> bool:
	return is_instance_valid(catalyst_container)


# 返回指定配方按 item_id 汇总后的单轮触媒需求。
# recipe_id：需要查询的配方 ID。
func get_cycle_catalysts(recipe_id: int) -> Array[ItemStack]:
	return ConfigDb.recipe.get_cycle_catalysts(recipe_id)


# 导出当前加工状态；当前轮输入已经扣除，因此不重复保存 inputs。
# 形参：无。
func get_save_data() -> Dictionary:
	match state:
		State.IDLE:
			return {"state": "IDLE", "selected_recipe_id": selected_recipe_id}
		State.WAITING_OUTPUT, State.WAITING_SUPPLY, State.AWAITING_RELEASE:
			var waiting_data := _get_control_save_data()
			waiting_data["state"] = State.keys()[state]
			waiting_data["selected_recipe_id"] = selected_recipe_id
			waiting_data["active_recipe_id"] = active_recipe_id
			return waiting_data
		State.RUNNING, State.BLOCKED_OUTPUT:
			var cycle_data := _get_control_save_data()
			cycle_data.merge({
				"state": "RUNNING" if state == State.RUNNING else "BLOCKED_OUTPUT",
				"selected_recipe_id": selected_recipe_id,
				"active_recipe_id": active_recipe_id,
				"active_duration": active_duration,
				"remaining_time": remaining_time,
				"pending_outputs": _get_pending_output_save_data(),
			})
			return cycle_data

	GameLog.error(GameLog.FACILITY, "加工组件包含无法保存的未知状态。", {"state": state})
	assert(false, "ProcessingComp：未知加工状态不能保存。")
	return {"state": "IDLE", "selected_recipe_id": selected_recipe_id}


# 无副作用地验证加工存档、状态特定字段和保存等级下的配方配置。
# data：准备恢复的 processing 分区。
# facility_level_override：完整快照预检使用的保存等级；负数表示使用当前设施等级。
func can_load_save_data(data: Dictionary, facility_level_override: int = -1) -> SystemResult:
	var dependencies_valid := (
		is_instance_valid(facility_comp)
		and is_instance_valid(input_container)
		and is_instance_valid(output_container)
	)
	if not dependencies_valid:
		return SystemResult.failure("加工组件运行时依赖无效。")
	var level_value := facility_comp.level if facility_level_override < 0 else facility_level_override
	var assembly := _validate_catalyst_assembly(level_value)
	if not assembly.succeeded:
		return assembly
	if not data.has("state") or not data["state"] is String:
		return SystemResult.failure("加工存档缺少有效 state。")

	var state_name := String(data["state"])
	if state_name == "IDLE":
		if not _has_exact_save_keys(data, ["state", "selected_recipe_id"]):
			return SystemResult.failure("IDLE 加工存档字段无效。")
		if not _is_saved_nonnegative_integer(data["selected_recipe_id"]):
			return SystemResult.failure("IDLE 普通加工选择无效。")
		return _validate_selected_recipe(int(data["selected_recipe_id"]), level_value)

	if level_value <= 0:
		return SystemResult.failure("未启用设施不能恢复活动加工状态。")
	var control_keys := [
		"state", "selected_recipe_id", "active_recipe_id", "control_owner_kind", "control_owner_id",
		"cycle_limit", "cycles_completed", "craft_stop_requested",
	]
	if not _has_exact_save_keys(data, control_keys, [
		"active_duration",
		"remaining_time",
		"pending_outputs",
	]):
		return SystemResult.failure("加工存档包含未知字段。")
	if not _is_saved_nonnegative_integer(data.get("selected_recipe_id")):
		return SystemResult.failure("普通加工选择无效。")
	if not _is_saved_positive_integer(data.get("active_recipe_id")):
		return SystemResult.failure("当前加工配方无效。")
	var control_validation := _validate_saved_control(data)
	if not control_validation.succeeded:
		return control_validation
	var owner_kind := int(data["control_owner_kind"])
	var selected_id := int(data["selected_recipe_id"])
	var active_id := int(data["active_recipe_id"])
	if owner_kind == ControlOwnerKind.AUTO and selected_id not in [0, active_id]:
		return SystemResult.failure("自动加工的普通选择与当前轮不一致。")
	if owner_kind == ControlOwnerKind.AUTO and state_name == "WAITING_OUTPUT" and selected_id != active_id:
		return SystemResult.failure("自动 WAITING_OUTPUT 必须保留当前普通选择。")

	var selected_validation := _validate_selected_recipe(int(data["selected_recipe_id"]), level_value)
	if not selected_validation.succeeded:
		return selected_validation
	var recipe_id := int(data["active_recipe_id"])
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	var recipe_info := ConfigDb.facility.get_processing_recipe(facility_comp.facility_id, level_value, recipe_id)
	if recipe == null or recipe_info == null:
		return SystemResult.failure("保存等级不再支持该加工配方。")
	if recipe.speed <= 0.0 or recipe_info.speed_multi <= 0.0 or recipe_info.batch_size <= 0:
		return SystemResult.failure("加工配方时间或批量配置无效。")

	if state_name in ["WAITING_OUTPUT", "WAITING_SUPPLY", "AWAITING_RELEASE"]:
		if data.size() != control_keys.size():
			return SystemResult.failure("加工等待状态包含当前轮字段。")
		if state_name == "WAITING_SUPPLY" and int(data["control_owner_kind"]) != ControlOwnerKind.CRAFT_BATCH:
			return SystemResult.failure("WAITING_SUPPLY 只允许制作批次。")
		if state_name == "AWAITING_RELEASE":
			if int(data["control_owner_kind"]) != ControlOwnerKind.CRAFT_BATCH:
				return SystemResult.failure("AWAITING_RELEASE 只允许制作批次。")
		return SystemResult.success("加工等待状态有效。")
	if state_name != "RUNNING" and state_name != "BLOCKED_OUTPUT":
		return SystemResult.failure("加工存档包含未知状态。")
	if data.size() != control_keys.size() + 3 or not data.has_all([
		"active_duration", "remaining_time", "pending_outputs",
	]):
		return SystemResult.failure("加工当前轮字段不完整。")
	if not _is_saved_positive_number(data["active_duration"]) or not _is_saved_nonnegative_number(data["remaining_time"]):
		return SystemResult.failure("加工当前轮时间无效。")

	var duration := float(data["active_duration"])
	var remaining := float(data["remaining_time"])
	if state_name == "RUNNING" and remaining > duration:
		return SystemResult.failure("RUNNING 剩余时间超过当前轮总时间。")
	if state_name == "BLOCKED_OUTPUT" and not is_zero_approx(remaining):
		return SystemResult.failure("BLOCKED_OUTPUT 剩余时间必须为 0。")
	if _build_saved_pending_outputs(data["pending_outputs"]).is_empty():
		return SystemResult.failure("加工待提交产物无效。")
	return SystemResult.success("加工当前轮状态有效。")


# 静默恢复加工状态，不扣输入、不提交输出，也不发送普通加工信号。
# data：已经通过预检的 processing 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	var state_name := String(data["state"])
	last_stop_reason = StopReason.NONE
	selected_recipe_id = int(data["selected_recipe_id"])
	active_recipe_id = 0
	active_duration = 0.0
	remaining_time = 0.0
	_reset_control_owner()
	_pending_outputs.clear()

	match state_name:
		"IDLE":
			state = State.IDLE
		"WAITING_OUTPUT", "WAITING_SUPPLY", "AWAITING_RELEASE":
			state = State.get(data["state"])
			active_recipe_id = int(data["active_recipe_id"])
		"RUNNING", "BLOCKED_OUTPUT":
			state = State.RUNNING if state_name == "RUNNING" else State.BLOCKED_OUTPUT
			active_recipe_id = int(data["active_recipe_id"])
			active_duration = float(data["active_duration"])
			remaining_time = float(data["remaining_time"])
			_pending_outputs = _build_saved_pending_outputs(data["pending_outputs"])
	if state != State.IDLE:
		_control_owner_kind = int(data["control_owner_kind"])
		_control_owner_id = StringName(data["control_owner_id"])
		_cycle_limit = int(data["cycle_limit"])
		_cycles_completed = int(data["cycles_completed"])
		_craft_stop_requested = bool(data["craft_stop_requested"])

	set_process(state == State.RUNNING)
	facility_status_changed.emit()
	return SystemResult.success("加工状态已经恢复。")


# 导出所有活动加工状态共享的控制者字段。
# 形参：无。
func _get_control_save_data() -> Dictionary:
	return {
		"control_owner_kind": _control_owner_kind,
		"control_owner_id": String(_control_owner_id),
		"cycle_limit": _cycle_limit,
		"cycles_completed": _cycles_completed,
		"craft_stop_requested": _craft_stop_requested,
	}


# 验证活动加工存档的自动或制作订单控制者不变量。
# data：包含共享控制字段的 processing 快照。
func _validate_saved_control(data: Dictionary) -> SystemResult:
	if not _is_saved_nonnegative_integer(data.get("control_owner_kind")):
		return SystemResult.failure("加工控制者类型无效。")
	if not data.get("control_owner_id") is String:
		return SystemResult.failure("加工控制者 ID 无效。")
	if not _is_saved_nonnegative_integer(data.get("cycle_limit")):
		return SystemResult.failure("加工批次轮次上限无效。")
	if not _is_saved_nonnegative_integer(data.get("cycles_completed")):
		return SystemResult.failure("加工批次完成轮次无效。")
	if not data.get("craft_stop_requested") is bool:
		return SystemResult.failure("加工批次停止意图无效。")
	var owner_kind := int(data["control_owner_kind"])
	var owner_id := String(data["control_owner_id"])
	var cycle_limit := int(data["cycle_limit"])
	var cycles_completed := int(data["cycles_completed"])
	if owner_kind == ControlOwnerKind.AUTO:
		if not owner_id.is_empty():
			return SystemResult.failure("自动加工不能保存制作订单 owner。")
		if cycle_limit != 0 or cycles_completed != 0 or bool(data["craft_stop_requested"]):
			return SystemResult.failure("自动加工不能保存有限批次字段。")
		return SystemResult.success("自动加工控制者有效。")
	if owner_kind != ControlOwnerKind.CRAFT_BATCH:
		return SystemResult.failure("活动加工必须存在自动或制作订单控制者。")
	if owner_id.is_empty():
		return SystemResult.failure("制作加工 owner 不能为空。")
	if cycle_limit <= 0 or cycles_completed < 0 or cycles_completed > cycle_limit:
		return SystemResult.failure("制作加工有限轮次无效。")
	return SystemResult.success("制作加工控制者有效。")


# 验证普通选择是 0 或保存等级支持的配方。
# recipe_id/level_value：保存的普通选择和设施等级。
func _validate_selected_recipe(recipe_id: int, level_value: int) -> SystemResult:
	if recipe_id < 0:
		return SystemResult.failure("普通加工选择不能为负数。")
	if recipe_id == 0:
		return SystemResult.success("普通加工选择为无。")
	if ConfigDb.facility.get_processing_recipe(facility_comp.facility_id, level_value, recipe_id) == null:
		return SystemResult.failure("保存等级不支持普通加工选择。")
	return SystemResult.success("普通加工选择有效。")


# 导出当前轮尚未提交到 output 容器的产物快照。
# 形参：无。
func _get_pending_output_save_data() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: ItemStack in _pending_outputs:
		result.append({"item_id": item.item_id, "amount": item.amount})
	return result


# 从存档构建独立待提交产物；非法或空数组返回空结果。
# raw_outputs：pending_outputs 存档数组。
func _build_saved_pending_outputs(raw_outputs: Variant) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	if not raw_outputs is Array or (raw_outputs as Array).is_empty():
		return result

	for raw_output: Variant in raw_outputs as Array:
		if not raw_output is Dictionary:
			return []
		var output := raw_output as Dictionary
		if output.size() != 2 or not output.has_all(["item_id", "amount"]):
			return []
		if not _is_saved_positive_integer(output["item_id"]) or not _is_saved_positive_integer(output["amount"]):
			return []

		var item_id := int(output["item_id"])
		if ConfigDb.item.get_item(item_id) == null:
			return []
		result.append(ItemStack.new(item_id, int(output["amount"])))
	return result


# 判断存档字典是否只包含全部必填键和允许的可选键。
# data：准备验证的加工存档。
# required_keys：必须存在的键。
# optional_keys：允许存在但不强制的键。
func _has_exact_save_keys(data: Dictionary, required_keys: Array, optional_keys: Array = []) -> bool:
	for key: String in required_keys:
		if not data.has(key):
			return false
	for key: Variant in data:
		if not key is String or (not required_keys.has(key) and not optional_keys.has(key)):
			return false
	return true


# 判断存档值是否为大于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_positive_integer(value: Variant) -> bool:
	if not _is_saved_positive_number(value):
		return false
	return float(value) == floorf(float(value))


# 判断存档值是否为大于等于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_nonnegative_integer(value: Variant) -> bool:
	if not _is_saved_nonnegative_number(value):
		return false
	return float(value) == floorf(float(value))


# 判断存档值是否为大于零的有限数字。
# value：准备检查的 JSON 数字。
func _is_saved_positive_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number > 0.0


# 判断存档值是否为大于等于零的有限数字。
# value：准备检查的 JSON 数字。
func _is_saved_nonnegative_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number >= 0.0


# 执行一次合并后的供给检查。
# 形参：无。
func _run_auto_check() -> void:
	_auto_check_scheduled = false
	if not is_inside_tree() or _transaction_faulted:
		return
	if _transaction_locked:
		return
	if _control_owner_kind == ControlOwnerKind.CRAFT_BATCH:
		if state in [State.WAITING_SUPPLY, State.WAITING_OUTPUT]:
			_try_start_next_cycle()
		elif state == State.BLOCKED_OUTPUT:
			_try_complete_cycle()
		else:
			_cancel_water_request()
		return
	if _control_owner_kind == ControlOwnerKind.AUTO:
		if state == State.BLOCKED_OUTPUT:
			_try_complete_cycle()
		elif state in [State.WAITING_OUTPUT, State.WAITING_SUPPLY]:
			if selected_recipe_id == 0:
				_stop_processing(StopReason.MANUAL)
			else:
				_try_start_auto_cycle()
		else:
			_cancel_water_request()
		return
	if state == State.IDLE and selected_recipe_id > 0:
		_try_start_auto_cycle()
	else:
		_cancel_water_request()


# 尝试按普通选择开始一轮自动加工。
# 形参：无。
func _try_start_auto_cycle(grant_generation: int = 0) -> SystemResult:
	if selected_recipe_id <= 0 or facility_comp.level <= 0:
		_cancel_water_request()
		return SystemResult.failure("普通自动加工意图无效。")
	var recipe_id := selected_recipe_id
	var recipe_info := ConfigDb.facility.get_processing_recipe(facility_comp.facility_id, facility_comp.level, recipe_id)
	if recipe_info == null:
		_prepare_auto_owner(recipe_id)
		_stop_processing(StopReason.RECIPE_UNAVAILABLE)
		return SystemResult.failure("当前设施等级不支持该配方。")
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	assert(recipe != null, "ProcessingComp：加工配置引用了不存在的配方。")
	assert(recipe.speed > 0.0 and recipe_info.speed_multi > 0.0, "ProcessingComp：加工时间配置必须大于零。")
	var assembly := _validate_catalyst_assembly(facility_comp.level)
	if not assembly.succeeded:
		GameLog.error(GameLog.FACILITY, assembly.message, {"facility_id": facility_comp.facility_id})
		assert(false, "ProcessingComp：自动加工触媒装配无效。")
		_prepare_auto_owner(recipe_id)
		_stop_processing(StopReason.RECIPE_UNAVAILABLE)
		return assembly
	var inputs := _build_items(recipe.inputs, recipe_info.batch_size)
	var catalysts := ConfigDb.recipe.get_cycle_catalysts(recipe_id)
	var outputs := _build_items(recipe.outputs, recipe_info.batch_size)
	_prepare_auto_owner(recipe_id)
	if not input_container.can_remove_items(inputs):
		_stop_processing(StopReason.INPUT_SHORTAGE)
		return SystemResult.failure("加工原料不足。")
	var local_catalysts := _validate_local_catalysts(catalysts)
	if not local_catalysts.succeeded:
		_stop_processing(StopReason.CATALYST_SHORTAGE)
		return local_catalysts
	if not output_container.can_add_items(outputs):
		_cancel_water_request()
		set_process(false)
		_set_state(State.WAITING_OUTPUT)
		return SystemResult.failure("输出仓空间不足。")
	var central_required := _get_required_central_water(catalysts)
	if central_required > 0 and (
		not is_instance_valid(water_network_ctrl) or not water_network_ctrl.is_network_enabled()
	):
		_stop_processing(StopReason.CATALYST_SHORTAGE)
		return SystemResult.failure("加工淡水触媒不足。")
	if central_required > 0 and grant_generation <= 0:
		var queued := _queue_water_request(central_required)
		_set_waiting_for_network()
		return queued
	_active_water_grant_generation = grant_generation
	last_stop_reason = StopReason.NONE
	var begin_result := _begin_cycle(recipe, recipe_info, inputs, catalysts, outputs)
	_active_water_grant_generation = 0
	if begin_result.succeeded:
		if grant_generation <= 0:
			_cancel_water_request()
		return begin_result
	if bool(begin_result.changes.get("network_shortage", false)):
		_set_waiting_for_network()
		return begin_result
	GameLog.error(GameLog.FACILITY, "自动加工联合提交失败。", begin_result.to_dictionary())
	assert(false, "ProcessingComp：自动加工提交违反预检不变量。")
	_stop_processing(StopReason.RECIPE_UNAVAILABLE)
	return begin_result


# 写入普通自动轮的控制上下文。
# recipe_id：即将检查或启动的普通配方。
func _prepare_auto_owner(recipe_id: int) -> void:
	active_recipe_id = recipe_id
	_control_owner_kind = ControlOwnerKind.AUTO
	_control_owner_id = &""
	_cycle_limit = 0
	_cycles_completed = 0
	_craft_stop_requested = false


# input 数量变化后请求合并检查。
func _on_input_changed(_item_id: int, _previous_amount: int, _current_amount: int) -> void:
	request_auto_check()


# catalyst 数量变化后请求合并检查。
func _on_catalyst_changed(_item_id: int, _previous_amount: int, _current_amount: int) -> void:
	request_auto_check()


# output 数量变化后请求合并检查。
func _on_output_changed(_item_id: int, _previous_amount: int, _current_amount: int) -> void:
	request_auto_check()


# 容器扩容后请求合并检查。
func _on_container_slots_changed(_previous_count: int, _current_count: int) -> void:
	request_auto_check()


# 设施等级变化后重新验证普通选择和当前供给。
func _on_facility_level_changed(_previous_level: int, _current_level: int) -> void:
	request_auto_check()


# 每帧只推进当前加工轮次。
# delta：距离上一帧经过的秒数。
func _process(delta: float) -> void:
	if state != State.RUNNING:
		return
	remaining_time = maxf(remaining_time - delta, 0.0)
	if remaining_time <= 0.0:
		_try_complete_cycle()


# 尝试提交当前轮产物，并在领域信号后进入下一安全边界。
# 形参：无。
func _try_complete_cycle() -> void:
	if not output_container.can_add_items(_pending_outputs):
		set_process(false)
		_set_state(State.BLOCKED_OUTPUT)
		return

	var committed_outputs := _duplicate_items(_pending_outputs)
	_transaction_locked = true
	var added := output_container.try_add_items(committed_outputs)
	_transaction_locked = false
	assert(added, "ProcessingComp：产出预检通过后写入失败。")

	var completed_recipe_id := active_recipe_id
	var completed_owner_kind := _control_owner_kind
	var completed_owner_id := _control_owner_id
	_clear_cycle_snapshot()
	if completed_owner_kind == ControlOwnerKind.CRAFT_BATCH:
		_cycles_completed += 1
	cycle_completed.emit(completed_recipe_id)
	cycle_committed.emit(
		completed_recipe_id, completed_owner_kind, completed_owner_id, _duplicate_items(committed_outputs)
	)

	if completed_owner_kind == ControlOwnerKind.CRAFT_BATCH:
		if _craft_stop_requested or _cycles_completed >= _cycle_limit:
			_enter_awaiting_release()
			return
		set_process(false)
		_set_state(State.WAITING_OUTPUT)
		request_auto_check()
		return

	active_recipe_id = 0
	_reset_control_owner()
	set_process(false)
	if selected_recipe_id == 0:
		last_stop_reason = StopReason.MANUAL
	else:
		last_stop_reason = StopReason.NONE
	_set_state(State.IDLE)
	if selected_recipe_id == 0:
		processing_stopped.emit(completed_recipe_id, StopReason.MANUAL)
	request_auto_check()


# 按当前设施等级重新读取锁定配方，并尝试启动下一轮。
# 形参：无。
func _try_start_next_cycle(grant_generation: int = 0) -> SystemResult:
	assert(_control_owner_kind == ControlOwnerKind.CRAFT_BATCH, "只有制作批次可以直接检查下一轮。")
	var recipe_info := ConfigDb.facility.get_processing_recipe(
		facility_comp.facility_id,
		facility_comp.level,
		active_recipe_id
	)
	if recipe_info == null:
		_craft_stop_requested = true
		_enter_awaiting_release()
		return SystemResult.failure("当前设施等级不再支持制作配方。")

	var recipe := ConfigDb.recipe.get_recipe(active_recipe_id)
	assert(recipe != null, "ProcessingComp：加工配置引用了不存在的配方。")
	assert(recipe.speed > 0.0 and recipe_info.speed_multi > 0.0, "ProcessingComp：加工时间配置必须大于零。")

	var inputs := _build_items(recipe.inputs, recipe_info.batch_size)
	var catalysts := ConfigDb.recipe.get_cycle_catalysts(active_recipe_id)
	var outputs := _build_items(recipe.outputs, recipe_info.batch_size)
	if not input_container.can_remove_items(inputs):
		_handle_next_cycle_shortage(StopReason.INPUT_SHORTAGE)
		return SystemResult.failure("加工原料不足。")
	var assembly := _validate_catalyst_assembly(facility_comp.level)
	if not assembly.succeeded:
		GameLog.error(GameLog.FACILITY, assembly.message, {"facility_id": facility_comp.facility_id})
		assert(false, "ProcessingComp：下一轮触媒装配无效。")
		_craft_stop_requested = true
		_enter_awaiting_release()
		return assembly
	var local_catalysts := _validate_local_catalysts(catalysts)
	if not local_catalysts.succeeded:
		_handle_next_cycle_shortage(StopReason.CATALYST_SHORTAGE)
		return local_catalysts
	if not output_container.can_add_items(outputs):
		_cancel_water_request()
		_clear_cycle_snapshot()
		_set_state(State.WAITING_OUTPUT)
		set_process(true)
		return SystemResult.failure("输出仓空间不足。")
	var central_required := _get_required_central_water(catalysts)
	if central_required > 0 and (
		not is_instance_valid(water_network_ctrl) or not water_network_ctrl.is_network_enabled()
	):
		_handle_next_cycle_shortage(StopReason.CATALYST_SHORTAGE)
		return SystemResult.failure("加工淡水触媒不足。")
	if central_required > 0 and grant_generation <= 0:
		var queued := _queue_water_request(central_required)
		_handle_next_cycle_shortage(StopReason.NETWORK_SHORTAGE)
		return queued

	_active_water_grant_generation = grant_generation
	var begin_result := _begin_cycle(recipe, recipe_info, inputs, catalysts, outputs)
	_active_water_grant_generation = 0
	if begin_result.succeeded:
		if grant_generation <= 0:
			_cancel_water_request()
		return begin_result
	if bool(begin_result.changes.get("network_shortage", false)):
		_handle_next_cycle_shortage(StopReason.NETWORK_SHORTAGE)
		return begin_result
	if not begin_result.succeeded:
		GameLog.error(GameLog.FACILITY, "下一轮加工联合提交失败。", begin_result.to_dictionary())
		assert(false, "ProcessingComp：下一轮加工提交违反预检不变量。")
		_stop_processing(StopReason.RECIPE_UNAVAILABLE)
	return begin_result


# 处理制作批次下一轮 input/catalyst 不足。
# reason：INPUT_SHORTAGE、CATALYST_SHORTAGE 或 NETWORK_SHORTAGE。
func _handle_next_cycle_shortage(reason: StopReason) -> void:
	assert(reason in [StopReason.INPUT_SHORTAGE, StopReason.CATALYST_SHORTAGE, StopReason.NETWORK_SHORTAGE])
	if reason != StopReason.NETWORK_SHORTAGE:
		_cancel_water_request()
	last_stop_reason = reason
	_clear_cycle_snapshot()
	set_process(false)
	_set_state(State.WAITING_SUPPLY)


# 把有限制作批次切换到等待订单收尾的稳定边界。
# 形参：无。
func _enter_awaiting_release() -> void:
	assert(_control_owner_kind == ControlOwnerKind.CRAFT_BATCH, "只有制作批次可以等待释放。")
	_cancel_water_request()
	_clear_cycle_snapshot()
	set_process(false)
	_set_state(State.AWAITING_RELEASE)


# 同步扣除已经通过预检的本轮原料，并保存当前轮快照。
# recipe：当前锁定配方的基础配置。
# recipe_info：当前设施等级对应的配方加工配置。
# inputs：本轮需要扣除的全部原料。
# catalysts：本轮固定消耗且不乘 batch_size 的触媒。
# outputs：本轮完成后必须写入的全部产物。
func _begin_cycle(
	recipe: GlobalConfig.CommonRecipe,
	recipe_info: GlobalConfig.RecipeInfo,
	inputs: Array[ItemStack],
	catalysts: Array[ItemStack],
	outputs: Array[ItemStack]
) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	_transaction_locked = true

	var plans_result := _build_cycle_remove_plans(inputs, catalysts)
	if not plans_result.succeeded:
		_transaction_locked = false
		return plans_result
	if not output_container.can_add_items(outputs):
		_transaction_locked = false
		return SystemResult.failure("输出仓空间不足。")

	var plans := plans_result.changes["plans"] as Array[Dictionary]
	if not _commit_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("加工原料与触媒提交失败。")

	var previous_state := state
	last_stop_reason = StopReason.NONE
	active_duration = recipe.speed / recipe_info.speed_multi
	remaining_time = active_duration
	_pending_outputs = outputs
	state = State.RUNNING
	set_process(true)

	if not _publish_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("加工原料与触媒通知失败。")
	state_changed.emit(previous_state, state)
	facility_status_changed.emit()
	_transaction_locked = false
	return SystemResult.success("当前加工轮次已经开始。", {
		"central_consumed": int(plans_result.changes.get("central_amount", 0)),
	})


# 建立本轮实际参与的 input 与 catalyst 移除计划。
# inputs：本轮原料；catalysts：本轮触媒，允许为空。
func _build_cycle_remove_plans(inputs: Array[ItemStack], catalysts: Array[ItemStack]) -> SystemResult:
	var plans: Array[Dictionary] = []
	var input_result := input_container.build_remove_plan(inputs)
	if not input_result.succeeded:
		return SystemResult.failure("加工原料不足。")
	plans.append({"container": input_container, "plan": input_result.changes})

	var catalyst_result := _build_catalyst_remove_plans(catalysts)
	if not catalyst_result.succeeded:
		return catalyst_result
	for entry: Dictionary in catalyst_result.changes.get("plans", []):
		plans.append(entry)
	return SystemResult.success("加工消耗计划已经建立。", {
		"plans": plans,
		"central_amount": int(catalyst_result.changes.get("central_amount", 0)),
	})


# 建立单轮触媒本地扣除与中央淡水补缺计划。
func _build_catalyst_remove_plans(catalysts: Array[ItemStack]) -> SystemResult:
	if catalysts.is_empty():
		return SystemResult.success("当前轮不消耗触媒。", {"plans": [], "central_amount": 0})
	if not is_instance_valid(catalyst_container):
		return SystemResult.failure("当前配方需要触媒，但设施没有触媒容器。")

	var local_items: Array[ItemStack] = []
	var water_required := 0
	for catalyst: ItemStack in catalysts:
		if catalyst.item_id == WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID:
			water_required += catalyst.amount
		else:
			local_items.append(catalyst.copy())

	var remote_plans: Array[Dictionary] = []
	var central_amount := 0
	if water_required > 0:
		var supply_result := _build_water_supply_plan(water_required)
		if not supply_result.succeeded:
			return supply_result
		var local_water := int(supply_result.changes.get("local_amount", 0))
		central_amount = int(supply_result.changes.get("central_amount", 0))
		if local_water > 0:
			local_items.append(ItemStack.new(WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID, local_water))
		for entry: Dictionary in supply_result.changes.get("plans", []):
			if entry.get("container") != catalyst_container:
				remote_plans.append(entry)

	var plans: Array[Dictionary] = []
	if not local_items.is_empty():
		var local_result := catalyst_container.build_remove_plan(local_items)
		if not local_result.succeeded:
			return SystemResult.failure("加工触媒不足。")
		plans.append({"container": catalyst_container, "plan": local_result.changes})
	for entry: Dictionary in remote_plans:
		plans.append(entry)
	return SystemResult.success("加工触媒计划已经建立。", {
		"plans": plans,
		"central_amount": central_amount,
	})


func _validate_local_catalysts(catalysts: Array[ItemStack]) -> SystemResult:
	if catalysts.is_empty():
		return SystemResult.success("当前轮不需要本地触媒。")
	if not is_instance_valid(catalyst_container):
		return SystemResult.failure("当前配方需要触媒，但设施没有触媒容器。")
	var local_items: Array[ItemStack] = []
	for catalyst: ItemStack in catalysts:
		if catalyst.item_id == WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID:
			var local_amount := mini(catalyst.amount, catalyst_container.get_amount(catalyst.item_id))
			if local_amount > 0:
				local_items.append(ItemStack.new(catalyst.item_id, local_amount))
		else:
			local_items.append(catalyst.copy())
	if catalyst_container.can_remove_items(local_items):
		return SystemResult.success("本地触媒前置条件有效。")
	return SystemResult.failure("加工触媒不足。")


func _get_required_central_water(catalysts: Array[ItemStack]) -> int:
	var water_required := 0
	for catalyst: ItemStack in catalysts:
		if catalyst.item_id == WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID:
			water_required += catalyst.amount
	if water_required <= 0 or not is_instance_valid(catalyst_container):
		return 0
	return maxi(water_required - catalyst_container.get_amount(WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID), 0)


func _queue_water_request(required_central_amount: int) -> SystemResult:
	if not is_instance_valid(water_network_ctrl) or not water_network_ctrl.is_network_enabled():
		_cancel_water_request()
		return SystemResult.failure("水网尚未开启。")
	var result: SystemResult = water_network_ctrl.register_automatic_request(
		facility_comp.instance_id,
		_water_request_priority,
		required_central_amount,
		Callable(self, "_on_water_request_granted")
	)
	_water_capacity_exceeded = (
		not result.succeeded
		and int(result.changes.get("wait_reason", WATER_NETWORK_CTRL_SCRIPT.WaitReason.NONE))
		== WATER_NETWORK_CTRL_SCRIPT.WaitReason.CAPACITY_EXCEEDED
	)
	_water_request_generation = int(result.changes.get("generation", 0)) if result.succeeded else 0
	facility_status_changed.emit()
	if result.succeeded:
		return SystemResult.failure("等待水网供水批准。", {
			"network_shortage": true,
			"request_queued": true,
		})
	return result


func _cancel_water_request() -> void:
	if is_instance_valid(water_network_ctrl) and is_instance_valid(facility_comp):
		water_network_ctrl.cancel_automatic_request(facility_comp.instance_id)
	_water_request_generation = 0
	_water_capacity_exceeded = false


func _set_waiting_for_network() -> void:
	last_stop_reason = StopReason.NETWORK_SHORTAGE
	_clear_cycle_snapshot()
	set_process(false)
	_set_state(State.WAITING_SUPPLY)


func _on_water_request_granted(generation: int) -> SystemResult:
	if generation <= 0 or generation != _water_request_generation:
		return SystemResult.failure("自动供水请求 generation 已失效。")
	var result: SystemResult
	if _control_owner_kind == ControlOwnerKind.CRAFT_BATCH:
		result = _try_start_next_cycle(generation)
	elif _control_owner_kind == ControlOwnerKind.AUTO:
		result = _try_start_auto_cycle(generation)
	else:
		_cancel_water_request()
		return SystemResult.failure("自动供水请求已经没有有效加工控制者。")
	if result.succeeded:
		_water_request_generation = 0
		_water_capacity_exceeded = false
	return result


# 建立淡水触媒计划；未绑定水网时保持纯本地消费。
func _build_water_supply_plan(required_amount: int) -> SystemResult:
	if is_instance_valid(water_network_ctrl):
		var context := {
			"consumer": "ProcessingComp",
			"facility_instance_id": facility_comp.instance_id,
		}
		var snapshot: Dictionary = water_network_ctrl.get_automatic_supply_snapshot(
			required_amount,
			catalyst_container,
			context
		)
		if int(snapshot.get("central_amount", 0)) > 0:
			if _active_water_grant_generation <= 0:
				snapshot["network_shortage"] = true
				return SystemResult.failure("等待水网供水批准。", snapshot)
			return water_network_ctrl.build_granted_supply_plan(
				facility_comp.instance_id,
				_active_water_grant_generation,
				required_amount,
				catalyst_container,
				context
			)
		return water_network_ctrl.build_supply_plan(required_amount, catalyst_container, context)
	var local_available := catalyst_container.get_amount(WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID)
	var diagnostics := {
		"required_amount": required_amount,
		"local_amount": mini(local_available, required_amount),
		"central_amount": 0,
		"central_available": 0,
		"network_enabled": false,
		"network_shortage": false,
	}
	if local_available < required_amount:
		return SystemResult.failure("加工淡水触媒不足。", diagnostics)
	var items: Array[ItemStack] = [ItemStack.new(WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID, required_amount)]
	var local_result := catalyst_container.build_remove_plan(items)
	if not local_result.succeeded:
		return SystemResult.failure("加工淡水触媒计划建立失败。", diagnostics)
	diagnostics["plans"] = [{"container": catalyst_container, "plan": local_result.changes}]
	return SystemResult.success("本地淡水触媒计划已经建立。", diagnostics)


# 验证当前等级触媒并集与可选容器装配。
# level_value：准备运行或恢复的设施等级。
func _validate_catalyst_assembly(level_value: int) -> SystemResult:
	if not is_instance_valid(facility_comp):
		return SystemResult.failure("加工设施身份无效。")
	if level_value <= 0:
		return SystemResult.success("未启用设施不要求触媒装配。")
	var required_ids := ConfigDb.facility.get_required_catalyst_ids(facility_comp.facility_id, level_value)
	if required_ids.is_empty():
		if is_instance_valid(catalyst_container) and catalyst_container == input_container:
			return SystemResult.failure("触媒容器不能与 input 共用。")
		return SystemResult.success("当前等级不需要触媒容器。")
	if not is_instance_valid(catalyst_container):
		return SystemResult.failure("当前设施等级需要触媒容器。")
	if catalyst_container == input_container:
		return SystemResult.failure("触媒容器不能与 input 共用。")
	return SystemResult.success("当前等级触媒容器装配有效。")


# 验证加工组件是否允许开始新的同步事务。
# 形参：无。
func _validate_transaction_available() -> SystemResult:
	if _transaction_faulted:
		return SystemResult.failure("加工组件已经进入事务故障状态。")
	if _transaction_locked:
		return SystemResult.failure("加工事务正在执行。")
	return SystemResult.success()


# 静默提交全部容器计划；失败时逆序回滚已提交前缀。
# plans：每项包含 container 和 plan。
func _commit_slot_plans(plans: Array[Dictionary]) -> bool:
	var committed_count := 0
	for entry: Dictionary in plans:
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if is_instance_valid(container) and container.commit_slot_plan(plan, false):
			committed_count += 1
			continue
		var was_faulted := _transaction_faulted
		for index: int in range(committed_count - 1, -1, -1):
			var committed_entry := plans[index]
			var committed_container := committed_entry.get("container") as ItemContainerComp
			var committed_plan := committed_entry.get("plan", {}) as Dictionary
			if not committed_container.rollback_slot_plan(committed_plan):
				_transaction_faulted = true
		if _transaction_faulted and not was_faulted:
			facility_status_changed.emit()
		GameLog.error(GameLog.FACILITY, "加工容器计划提交失败。", {"rollback_faulted": _transaction_faulted})
		assert(false, "ProcessingComp：容器计划提交违反预检不变量。")
		return false
	return true


# 发布已经静默提交的容器计划信号。
# plans：每项包含 container 和 plan。
func _publish_slot_plans(plans: Array[Dictionary]) -> bool:
	for entry: Dictionary in plans:
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if is_instance_valid(container) and container.publish_slot_plan(plan):
			continue
		_transaction_faulted = true
		facility_status_changed.emit()
		GameLog.error(GameLog.FACILITY, "加工容器计划发布失败。")
		assert(false, "ProcessingComp：容器计划发布违反预检不变量。")
		return false
	return true


# 清理当前轮快照，但保留普通自动加工选择。
# 形参：无。
func _clear_cycle_snapshot() -> void:
	active_duration = 0.0
	remaining_time = 0.0
	_pending_outputs.clear()


# 清理当前加工状态、记录原因并发出正式停机信号。
# reason：本次连续加工停止的原因。
func _stop_processing(reason: StopReason) -> void:
	var stopped_recipe_id := active_recipe_id
	_cancel_water_request()
	last_stop_reason = reason
	active_recipe_id = 0
	_clear_cycle_snapshot()
	_reset_control_owner()
	set_process(false)
	_set_state(State.IDLE)
	processing_stopped.emit(stopped_recipe_id, reason)
	facility_status_changed.emit()


# 创建当前来源返回的独立摘要快照。
func _make_status(
	code: StringName,
	priority: int,
	severity: FacilityStatusSummary.Severity
) -> FacilityStatusSummary:
	return FacilityStatusSummary.new(code, priority, severity)


# 清理 ProcessingComp 的控制者和有限批次字段。
# 形参：无。
func _reset_control_owner() -> void:
	_control_owner_kind = ControlOwnerKind.NONE
	_control_owner_id = &""
	_cycle_limit = 0
	_cycles_completed = 0
	_craft_stop_requested = false
	_water_request_priority = WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND
	_active_water_grant_generation = 0
	_water_capacity_exceeded = false


# 根据批量倍率构建本轮需要消耗或产出的物品堆。
# items：配方中的原始物品列表。
# batch_size：设施本轮同时处理的配方份数。
func _build_items(items: Array[GlobalConfig.ItemPair], batch_size: int) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: GlobalConfig.ItemPair in items:
		result.append(ItemStack.new(item.id, item.amount * batch_size))
	return result


# 构建独立 ItemStack 数组，避免信号消费者修改内部快照。
# items：准备复制的物品堆。
func _duplicate_items(items: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: ItemStack in items:
		result.append(ItemStack.new(item.item_id, item.amount))
	return result


# 修改加工状态，并统一发出状态变化信号。
# next_state：准备切换到的新状态。
func _set_state(next_state: State) -> void:
	if state == next_state:
		return

	var previous_state := state
	state = next_state
	state_changed.emit(previous_state, state)
	facility_status_changed.emit()
