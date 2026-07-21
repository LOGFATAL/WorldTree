extends Node
class_name PlayerCollectCtrl

# 玩家采集控制器：负责单轮计时、目标锁定、取消、产物分配和连续采集。
# 它不读取原始输入、不解析交互配置，也不负责绘制采集进度条。

# 采集控制器的长期状态。
enum State {
	IDLE,
	COLLECTING,
}

# 一轮采集开始后发出。
# ctx：当前轮交互上下文；duration：当前轮总耗时。
signal collection_started(ctx: InteractionCtx, duration: float)

# 当前轮采集进度变化后发出。
# progress：范围固定为 0.0 到 1.0 的归一化进度。
signal collection_progress_changed(progress: float)

# 全部产物在玩家背包和当前区域地面之间安全分配后发出。
# ctx：已完成轮次的上下文；result：包含入包、掉地和最终数量的成功结果。
signal collection_completed(ctx: InteractionCtx, result: SystemResult)

# 当前轮未产出并被取消后发出。
# ctx：被取消轮次的上下文；reason：可直接显示给玩家的取消原因。
signal collection_cancelled(ctx: InteractionCtx, reason: String)

# 玩家用于判断锁定目标是否仍在交互范围内的检测器。
@export var player_interactor: PlayerInteractor = null

# 当前采集状态。
var state: State = State.IDLE

# 当前控制器所属的玩家。
var _player: PlayerCtrl = null

# 当前轮使用的交互上下文。
var _ctx: InteractionCtx = null

# 当前轮锁定的原始交互目标。
var _locked_target: Area2D = null

# 当前轮按物品 ID 汇总并排序后的稳定产物快照。
var _outputs_snapshot: Array[ItemStack] = []

# 当前轮总耗时，单位为秒。
var _duration := 0.0

# 当前轮已经经过的时间，单位为秒。
var _elapsed := 0.0

# 当前轮持有采集预留的资源点。
var _resource_point: ResourcePointComp = null

# 当前活动区域负责产物分配和 overflow 的掉落控制器。
var _region_drop_ctrl: RegionDropCtrl = null


# 节点就绪后取得所属玩家、验证交互器并关闭空闲物理处理。
# 形参：无。
func _ready() -> void:
	_player = get_parent() as PlayerCtrl
	assert(_player != null, "PlayerCollectCtrl：父节点必须是 PlayerCtrl。")
	assert(player_interactor != null, "PlayerCollectCtrl：缺少 PlayerInteractor。")

	_player.movement_started.connect(_on_movement_started)
	UiStateService.active_modal_changed.connect(_on_active_modal_changed)
	set_physics_process(false)


# 判断当前是否正在执行一轮采集。
# 形参：无。
func is_collecting() -> bool:
	return state == State.COLLECTING


# 绑定区域旅行完成后当前玩家使用的活动掉落控制器。
# region_drop_ctrl：当前活动区域的唯一 RegionDropCtrl。
func bind_region_drop_ctrl(region_drop_ctrl: RegionDropCtrl) -> void:
	assert(is_instance_valid(region_drop_ctrl), "PlayerCollectCtrl：不能绑定无效 RegionDropCtrl。")
	_region_drop_ctrl = region_drop_ctrl


# 由区域旅行等外部事务取消当前采集轮次。
# reason：取消时显示和发送的原因。
# notify_player：是否显示反馈并屏蔽持续交互输入。
func cancel_current(reason: String, notify_player: bool) -> void:
	if state == State.COLLECTING:
		_cancel_round(reason, notify_player)


# 无副作用检查当前采集请求能否开始。
# ctx：已经解析为 COLLECT 的交互上下文。
# info：资源点类型的采集配置。
func can_start(ctx: InteractionCtx, info: GlobalConfig.ResourcePoint) -> SystemResult:
	if info == null:
		return SystemResult.failure("找不到资源点采集配置。")

	var outputs := _make_output_snapshot(info.outputs)
	return _validate_start(ctx, info, outputs)


# 再次完成预检并保存当前轮的稳定快照。
# ctx：已经解析为 COLLECT 的交互上下文。
# info：资源点类型的采集配置。
func try_start(ctx: InteractionCtx, info: GlobalConfig.ResourcePoint) -> SystemResult:
	if info == null:
		return SystemResult.failure("找不到资源点采集配置。")

	var outputs := _make_output_snapshot(info.outputs)
	var validation := _validate_start(ctx, info, outputs)
	if not validation.succeeded:
		return validation
	var resource_point := ctx.action_target as ResourcePointComp
	var reservation := resource_point.try_reserve_harvest(_player)
	if not reservation.succeeded:
		return reservation

	_ctx = ctx
	_resource_point = resource_point
	_locked_target = ctx.target as Area2D
	_outputs_snapshot = outputs
	_duration = info.time_cost
	_elapsed = 0.0
	state = State.COLLECTING
	set_physics_process(true)

	collection_started.emit(_ctx, _duration)
	collection_progress_changed.emit(0.0)
	return SystemResult.success("采集已开始。")


# 使用已经构建的产物快照验证开始条件，不修改运行时状态。
# ctx：准备开始的交互上下文。
# info：资源点类型的采集配置。
# outputs：当前请求按确定顺序构建的产物快照。
func _validate_start(
	ctx: InteractionCtx,
	info: GlobalConfig.ResourcePoint,
	outputs: Array[ItemStack]
) -> SystemResult:
	if state != State.IDLE:
		return SystemResult.failure("正在采集中。")
	if ctx == null or ctx.actor != _player:
		return SystemResult.failure("采集请求不属于当前玩家。")
	var resource_point := ctx.action_target as ResourcePointComp
	if resource_point == null or ctx.source_comp != resource_point:
		return SystemResult.failure("采集目标缺少资源点能力。")
	if not is_instance_valid(_player.item_container):
		return SystemResult.failure("玩家缺少物品容器。")
	if _player.is_movement_input_active():
		return SystemResult.failure("移动中无法采集。")

	var target := ctx.target as Area2D
	if target == null:
		return SystemResult.failure("采集目标不可用。")
	if not player_interactor.is_interactable_available(target):
		return SystemResult.failure("采集目标不可用。")
	if info.time_cost <= 0.0 or outputs.is_empty():
		return SystemResult.failure("采集配置不可用。")
	var reservation := resource_point.can_reserve_harvest(_player)
	if not reservation.succeeded:
		return reservation
	if not is_instance_valid(_region_drop_ctrl) or not _region_drop_ctrl.is_runtime_ready():
		return SystemResult.failure("当前区域无法接收采集产物。")

	var distribution := _region_drop_ctrl.can_distribute_items(_player.item_container, _player.global_position, outputs)
	if not distribution.succeeded:
		return distribution
	if _get_planned_amount(distribution.changes.get("accepted")) <= 0:
		return SystemResult.failure("背包空间不足。")

	return SystemResult.success()


# 汇总相同物品并按 item_id 升序生成当前轮产物快照。
# outputs：Luban 生成的采集产出配置。
func _make_output_snapshot(outputs: Array[GlobalConfig.ItemPair]) -> Array[ItemStack]:
	var totals: Dictionary[int, int] = {}
	for output: GlobalConfig.ItemPair in outputs:
		totals[output.id] = totals.get(output.id, 0) + output.amount

	var item_ids: Array[int] = []
	for item_id: int in totals:
		item_ids.append(item_id)
	item_ids.sort()

	var snapshot: Array[ItemStack] = []
	for item_id: int in item_ids:
		snapshot.append(ItemStack.new(item_id, totals[item_id]))
	return snapshot


# 每个物理帧检查取消条件、推进时间并尝试完成当前轮。
# delta：当前物理帧经过的秒数。
func _physics_process(delta: float) -> void:
	if state != State.COLLECTING:
		return
	if _player.is_movement_input_active():
		_cancel_round("采集已取消。")
		return
	if UiStateService.is_modal_open():
		_cancel_round("采集已取消。")
		return
	if not _is_locked_target_available():
		_cancel_round("采集目标已失效。")
		return

	_elapsed = minf(_elapsed + delta, _duration)
	collection_progress_changed.emit(clampf(_elapsed / _duration, 0.0, 1.0))

	if _elapsed >= _duration:
		_complete_round()


# PlayerCollectCtrl 退出场景时终止未完成轮次且不产生物品。
# 形参：无。
func _exit_tree() -> void:
	if state == State.COLLECTING:
		_cancel_round("采集已取消。", false)


# 玩家开始输入移动方向时立即取消当前轮。
# 形参：无。
func _on_movement_started() -> void:
	if state == State.COLLECTING:
		_cancel_round("采集已取消。")


# 模态面板打开时立即取消当前轮。
# _previous：变化前的模态状态；当前逻辑不读取。
# current：变化后的模态状态。
func _on_active_modal_changed(_previous: UiStateService.ModalUi, current: UiStateService.ModalUi) -> void:
	if state == State.COLLECTING and current != UiStateService.ModalUi.NONE:
		_cancel_round("采集已取消。")


# 判断当前锁定目标是否仍在原交互范围内且可以使用。
# 形参：无。
func _is_locked_target_available() -> bool:
	return is_instance_valid(_locked_target) and player_interactor.is_interactable_available(_locked_target)


# 在背包和当前区域地面之间提交全部产物，并决定是否尝试连续下一轮。
# 形参：无。
func _complete_round() -> void:
	if state != State.COLLECTING:
		return
	if not is_instance_valid(_region_drop_ctrl) or not _region_drop_ctrl.is_runtime_ready():
		GameLog.error(GameLog.COLLECTION, "采集完成时活动 RegionDropCtrl 已失效。")
		_cancel_round("采集目标所在区域已失效。")
		return
	if not is_instance_valid(_resource_point):
		_cancel_round("采集目标已失效。")
		return
	var distribution := _resource_point.try_complete_harvest(_player, Callable(self, "_commit_outputs"))
	if not distribution.succeeded:
		_cancel_round("采集产物提交失败。")
		return

	var completed_ctx := _ctx
	var completed_target := _locked_target
	var completed_cmd := _ctx.cmd
	var changes := distribution.changes.duplicate(true)
	changes.merge({
		"object_kind": completed_ctx.get_object_kind(),
		"object_id": completed_ctx.object_id,
		"instance_id": String(completed_ctx.instance_id),
		"time_cost": _duration,
	}, true)
	var result := SystemResult.success("采集完成。", changes)

	_clear_round()
	collection_completed.emit(completed_ctx, result)

	if _player.is_world_interact_held():
		call_deferred(&"_try_continue_collection", completed_target, completed_cmd)


# 清理当前轮状态，并按需通知玩家和屏蔽持续交互输入。
# reason：可直接显示给玩家的取消原因。
# notify_player：是否写入反馈并屏蔽输入；节点退出时为 false。
func _cancel_round(reason: String, notify_player: bool = true) -> void:
	if state != State.COLLECTING:
		return

	var cancelled_ctx := _ctx
	if is_instance_valid(_resource_point):
		_resource_point.cancel_harvest(_player)
	_clear_round()

	if notify_player and is_instance_valid(_player):
		_player.suppress_interact_until_release()
		FeedbackService.set_message(reason)

	collection_cancelled.emit(cancelled_ctx, reason)


# 清空当前轮全部临时状态并回到 IDLE。
# 形参：无。
func _clear_round() -> void:
	state = State.IDLE
	set_physics_process(false)
	_ctx = null
	_locked_target = null
	_outputs_snapshot = []
	_resource_point = null
	_duration = 0.0
	_elapsed = 0.0


# 下一帧重新对原锁定目标发起完整交互请求。
# target：上一轮锁定的原始交互目标。
# cmd：上一轮使用的玩家指令。
func _try_continue_collection(target: Area2D, cmd: int) -> void:
	if state != State.IDLE or not _player.is_world_interact_held():
		return
	if not is_instance_valid(target) or not player_interactor.is_interactable_available(target):
		_stop_continuous_attempt("采集目标已失效。")
		return

	var interactable := target as InteractableComp
	if interactable == null:
		_stop_continuous_attempt("采集目标已失效。")
		return

	var result := interactable.request_interaction(_player, cmd)
	if not result.succeeded:
		_player.suppress_interact_until_release()


# 停止尚未开始的连续下一轮，并要求玩家松开交互键。
# reason：停止连续尝试时显示给玩家的原因。
func _stop_continuous_attempt(reason: String) -> void:
	_player.suppress_interact_until_release()
	FeedbackService.set_message(reason)


# 汇总计划 changes 中 ItemStack 数组的数量。
# raw_items：RegionDropCtrl 返回的 accepted 或 overflow Variant。
func _get_planned_amount(raw_items: Variant) -> int:
	if not raw_items is Array:
		return 0
	var total := 0
	for raw_item: Variant in raw_items as Array:
		if raw_item is ItemStack:
			total += (raw_item as ItemStack).amount
	return total


# 同步提交当前轮稳定产物；由 ResourcePointComp 在提交锁内调用。
func _commit_outputs() -> SystemResult:
	return _region_drop_ctrl.try_distribute_items(
		_player.item_container,
		_player.global_position,
		_outputs_snapshot
	)
