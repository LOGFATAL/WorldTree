extends Node
class_name TwiglingTaskCtrl

# 只读活动摘要使用的 UI 归一化主状态，不进入任务存档或调度真相。
enum ActivityMainState {
	IDLE,
	FOLLOW_LEARNING,
	WORKING,
	WAITING,
	WINDING_DOWN,
}

# 小人任务控制器：独占需求、订单、分配、交接、领域锁、稳定 ID 和任务存档。

# 需求加入、进度、生命周期或可编辑配置完整提交后发出。
# request_id：发生变化的稳定需求 ID。
signal request_changed(request_id: StringName)

# 一次性需求完成或需求删除后只发出一次。
# request_id：已经移出活动索引的需求 ID；cancelled：true 表示玩家删除。
signal request_finished(request_id: StringName, cancelled: bool)

# 订单创建、分配、阶段、等待或释放状态完整提交后发出。
# order_id：发生变化的稳定订单 ID。
signal order_changed(order_id: StringName)

# 订单进入完成或取消终态并移出活动索引后只发出一次。
# order_id：已经终结的稳定订单 ID；outcome：COMPLETED 或 CANCELLED。
signal order_finished(order_id: StringName, outcome: int)

# 活动需求列表或其派生显示状态完成一次领域提交后发出；同帧重复变化合并。
signal requests_changed

# 需求与订单使用不同且永久不复用的稳定 ID 命名空间。
const REQUEST_ID_PREFIX: String = "twigling_work_request_"
const ORDER_ID_PREFIX: String = "twigling_work_order_"

# 非当前区域任务使用的固定低频步长；不进入配置或存档。
const INACTIVE_STEP_SECONDS := 0.5

# 当前 Main 的永久区域宿主。
@export var region_host_ctrl: RegionHostCtrl = null

# 当前 Main 的唯一嫩枝名册。
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null

# 当前唯一搬运执行控制器。
@export var transfer_work_ctrl: Node = null

# 当前唯一采集执行控制器。
@export var harvest_work_ctrl: Node = null

# 当前唯一制作执行控制器。
@export var craft_work_ctrl: Node = null

# request_id 到活动需求的唯一索引；具体类型在业务入口收窄。
var _requests: Dictionary[StringName, RefCounted] = {}

# order_id 到活动订单的唯一索引；WT-083 当前只包含 TwiglingTransferOrder。
# 使用 RefCounted 避免 Godot 4.7 同一脚本静态持有订单基类和子类时形成资源引用环。
var _orders: Dictionary[StringName, RefCounted] = {}

# twigling instance_id 到唯一活动 order_id 的归属索引。
var _twigling_order_ids: Dictionary[StringName, StringName] = {}

# twigling instance_id 到唯一安全交接三元组。
var _handoffs: Dictionary[StringName, Dictionary] = {}

# 等待下一次稳定调度的需求 ID 集合。
var _dirty_request_ids: Dictionary[StringName, bool] = {}

# 已经绑定区域事件的 region_id 集合。
var _connected_region_ids: Dictionary[StringName, bool] = {}

# 已经绑定退出事件的嫩枝 instance_id 集合。
var _connected_twigling_ids: Dictionary[StringName, bool] = {}

# 下一个可分配的稳定需求和订单编号；终态移除后不回退。
var _next_request_index: int = 1
var _next_order_index: int = 1

# 长期需求每轮开始位置；不进入存档，恢复后重新从稳定顺序开始。
var _standing_cursor: int = 0

# 当前是否正在提交一次不可重入任务事务。
var _transaction_locked: bool = false

# 当前是否已经安排一次 deferred dirty pass。
var _dirty_pass_scheduled: bool = false

# 当前帧是否已经安排一次面向查询消费者的高层刷新。
var _requests_changed_scheduled: bool = false

# 隐藏读档期间禁止调度、导航和任务领域信号。
var _restoring: bool = false

# Main 整体退出期间不处理节点退出恢复流程。
var _shutting_down: bool = false

# 尚未消费的非当前区域固定步时间；区域交接和读档时清零。
var _inactive_accumulator: float = 0.0


# 节点就绪时验证唯一依赖，并绑定区域、名册和当前已有运行时对象。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "TwiglingTaskCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "TwiglingTaskCtrl：缺少 TwiglingRosterCtrl。")
	assert(is_instance_valid(transfer_work_ctrl), "TwiglingTaskCtrl：缺少 TwiglingTransferWorkCtrl。")
	assert(is_instance_valid(harvest_work_ctrl), "TwiglingTaskCtrl：缺少 TwiglingHarvestWorkCtrl。")
	assert(is_instance_valid(craft_work_ctrl), "TwiglingTaskCtrl：缺少 TwiglingCraftWorkCtrl。")
	assert(transfer_work_ctrl.get_parent() == self, "TwiglingTransferWorkCtrl 必须是 TwiglingTaskCtrl 的直接子节点。")
	assert(harvest_work_ctrl.get_parent() == self, "TwiglingHarvestWorkCtrl 必须是 TwiglingTaskCtrl 的直接子节点。")
	assert(craft_work_ctrl.get_parent() == self, "TwiglingCraftWorkCtrl 必须是 TwiglingTaskCtrl 的直接子节点。")
	request_changed.connect(_on_domain_request_changed)
	request_finished.connect(_on_domain_request_finished)
	order_changed.connect(_on_domain_order_changed)
	order_finished.connect(_on_domain_order_finished)
	region_host_ctrl.region_registered.connect(_on_region_registered)
	region_host_ctrl.region_routes_changed.connect(_on_region_routes_changed)
	twigling_roster_ctrl.twigling_created.connect(_on_twigling_created)
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		_on_region_registered(region)
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		_connect_twigling(twigling)


# Main 整体销毁时停止任务取消、掉地和日志恢复。
# 形参：无。
func _exit_tree() -> void:
	_shutting_down = true


# 按固定步推进所有非当前区域活动订单；SceneTree 暂停时本节点不会收到 process。
# delta：Godot 传入的普通帧间隔。
func _process(delta: float) -> void:
	if _restoring or _shutting_down or region_host_ctrl.is_traveling():
		return
	if delta <= 0.0 or is_nan(delta) or is_inf(delta):
		return
	_inactive_accumulator += delta
	while _inactive_accumulator >= INACTIVE_STEP_SECONDS:
		if _transaction_locked:
			return
		_advance_inactive_orders(INACTIVE_STEP_SECONDS)
		_inactive_accumulator -= INACTIVE_STEP_SECONDS


# 按需求模式、需求索引、订单索引和小人 ID 的稳定顺序推进一轮离屏任务。
# step_seconds：当前固定步时长。
func _advance_inactive_orders(step_seconds: float) -> void:
	var orders := get_orders()
	orders.sort_custom(func(left: TwiglingTransferOrder, right: TwiglingTransferOrder) -> bool:
		var left_request := get_request(left.request_id)
		var right_request := get_request(right.request_id)
		if left_request.mode != right_request.mode:
			return left_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT
		if left_request.created_index != right_request.created_index:
			return left_request.created_index < right_request.created_index
		if left.created_index != right.created_index:
			return left.created_index < right.created_index
		return String(left.assigned_twigling_id) < String(right.assigned_twigling_id)
	)
	for order: TwiglingTransferOrder in orders:
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if not is_instance_valid(twigling) or twigling.is_high_fidelity_active():
			continue
		if order.status == TwiglingWorkOrder.Status.WAITING and order.wait_reason in [
			TwiglingTransferOrder.WaitReason.LOCAL_ROUTE_BLOCKED,
			TwiglingTransferOrder.WaitReason.REGION_ROUTE_BLOCKED,
			TwiglingTransferOrder.WaitReason.TRAVEL_BUSY,
		]:
			if begin_transfer_transaction(order.order_id):
				transfer_work_ctrl.resume_waiting_order(order)
				end_transfer_transaction()
			continue
		if order.status != TwiglingWorkOrder.Status.ACTIVE:
			continue
		var result: SystemResult = transfer_work_ctrl.advance_inactive_order(order, step_seconds)
		if result.succeeded or order.status != TwiglingWorkOrder.Status.ACTIVE:
			continue
		var reason := result.changes.get("reason", &"") as StringName
		if not begin_transfer_transaction(order.order_id):
			continue
		if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE and order.cargo_amount == 0:
			release_transfer_order(order, TwiglingTransferOrder.WaitReason.LOCAL_ROUTE_BLOCKED)
		elif reason == &"TRAVEL_BUSY":
			set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.TRAVEL_BUSY)
		elif reason == &"REGION_ROUTE_BLOCKED":
			set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.REGION_ROUTE_BLOCKED)
		else:
			set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.LOCAL_ROUTE_BLOCKED)
		if is_transaction_locked():
			end_transfer_transaction()
	for order: TwiglingHarvestOrder in get_harvest_orders():
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if not is_instance_valid(twigling) or twigling.is_high_fidelity_active():
			continue
		if order.status == TwiglingWorkOrder.Status.WAITING:
			if begin_order_transaction(order.order_id):
				harvest_work_ctrl.resume_waiting_order(order)
				end_order_transaction()
			continue
		if order.status != TwiglingWorkOrder.Status.ACTIVE:
			continue
		var result: SystemResult = harvest_work_ctrl.advance_inactive_order(order, step_seconds)
		if not result.succeeded and begin_order_transaction(order.order_id):
			set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.NO_PATH)
			end_order_transaction()


# 发布一份尚无稳定 ID 的具体需求候选。
# candidate_request：合法的具体工作需求候选。
func try_post_request(candidate_request: RefCounted) -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务系统正忙。")
	if not candidate_request is TwiglingTransferRequest and not candidate_request is TwiglingHarvestRequest \
		and not candidate_request is TwiglingCraftRequest:
		return SystemResult.failure("当前不支持该工作需求类型。")
	var candidate := candidate_request as TwiglingWorkRequest
	var validation := candidate.call("validate_request", false) as SystemResult
	if not validation.succeeded:
		return validation
	var domain_validation := _validate_request_domain(candidate)
	if not domain_validation.succeeded:
		return domain_validation
	if _next_request_index <= 0 or _next_request_index == 9223372036854775807:
		return SystemResult.failure("小人工作需求 ID 已耗尽。")

	_transaction_locked = true
	var request := candidate.call("duplicate_request") as TwiglingWorkRequest
	var request_id := _build_request_id(_next_request_index)
	request.assign_identity(request_id, _next_request_index)
	_requests[request_id] = request
	_next_request_index += 1
	_connect_request_dependencies(request)
	request_changed.emit(request_id)
	_transaction_locked = false
	mark_request_dirty(request_id)
	return SystemResult.success("工作需求已经发布。", {"request_id": request_id, "request": request})


# 无副作用验证一份暂停需求能否由 replacement_candidate 原子更新。
# request_id：现有需求 ID；replacement_candidate：尚无稳定身份的同类型候选。
func can_update_request(request_id: StringName, replacement_candidate: RefCounted) -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务系统正忙。")
	var current := get_request(request_id) as TwiglingWorkRequest
	if not is_instance_valid(current):
		return SystemResult.failure("工作需求不存在。")
	if current.lifecycle != TwiglingWorkRequest.Lifecycle.PAUSED:
		return SystemResult.failure("只有 PAUSED 工作需求可以更新。")
	if _count_orders_for_request(request_id) > 0 or _request_has_handoff(request_id):
		return SystemResult.failure("存在活动订单或交接的工作需求不能更新。")
	if replacement_candidate == null or replacement_candidate.get_script() != current.get_script():
		return SystemResult.failure("工作需求具体类型不匹配。")
	var replacement := replacement_candidate as TwiglingWorkRequest
	var validation := replacement.call("validate_request", false) as SystemResult
	if not validation.succeeded:
		return validation
	var domain_validation := _validate_request_update_domain(current, replacement)
	if not domain_validation.succeeded:
		return domain_validation
	if replacement.mode != current.mode or replacement.order_kind != current.order_kind:
		return SystemResult.failure("更新不能改变需求模式或订单种类。")
	var completed_amount := int(current.call("get_completed_amount"))
	if completed_amount > 0 and _get_progress_item_id(replacement) != _get_progress_item_id(current):
		return SystemResult.failure("已有完成进度后不能改变计数物品。")
	if replacement.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		if int(replacement.get("requested_amount")) < completed_amount:
			return SystemResult.failure("一次性需求新总量不能低于已完成量。")
	return SystemResult.success("工作需求可以更新。")


# 原子更新暂停需求的可编辑字段，并保留身份、模式、生命周期和完成进度。
# request_id/replacement_candidate：与 can_update_request() 相同。
func try_update_request(request_id: StringName, replacement_candidate: RefCounted) -> SystemResult:
	var validation := can_update_request(request_id, replacement_candidate)
	if not validation.succeeded:
		return validation
	var current := get_request(request_id) as TwiglingWorkRequest
	var replacement := replacement_candidate.call("duplicate_request") as TwiglingWorkRequest
	replacement.request_id = current.request_id
	replacement.created_index = current.created_index
	replacement.mode = current.mode
	replacement.order_kind = current.order_kind
	replacement.lifecycle = current.lifecycle
	replacement.set("delivered_amount", current.get("delivered_amount"))
	if current is TwiglingCraftRequest:
		replacement.set("produced_amount", current.get("produced_amount"))
	var replacement_validation := replacement.call("validate_request", true) as SystemResult
	if not replacement_validation.succeeded:
		return replacement_validation
	if bool(current.call("is_equivalent_to", replacement)):
		return SystemResult.success("工作需求内容没有变化。", {"request_id": request_id})

	_transaction_locked = true
	_requests[request_id] = replacement
	_connect_request_dependencies(replacement)
	request_changed.emit(request_id)
	_transaction_locked = false
	return SystemResult.success("工作需求已经更新。", {"request_id": request_id, "request": replacement})


# 幂等请求暂停需求；已有订单按安全边界完成交货、退回或掉落。
# request_id：准备暂停的稳定需求 ID。
func request_pause(request_id: StringName) -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务系统正忙。")
	var request := get_request(request_id) as TwiglingWorkRequest
	if not is_instance_valid(request):
		return SystemResult.failure("工作需求不存在。")
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.PAUSED:
		return SystemResult.success("工作需求已经暂停。")
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.CANCELLING:
		return SystemResult.failure("正在删除的工作需求不能暂停。")
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.PAUSING:
		return SystemResult.success("工作需求正在安全暂停。")

	_transaction_locked = true
	request.lifecycle = TwiglingWorkRequest.Lifecycle.PAUSING
	_remove_handoffs_targeting_request(request_id)
	request_changed.emit(request_id)
	_cancel_request_orders(request_id)
	_maybe_finalize_stopping_request(request)
	_transaction_locked = false
	mark_request_dirty(request_id)
	return SystemResult.success("工作需求暂停请求已经受理。")


# 恢复一份已经完全进入 PAUSED 的需求。
# request_id：准备恢复的稳定需求 ID。
func request_resume(request_id: StringName) -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务系统正忙。")
	var request := get_request(request_id) as TwiglingWorkRequest
	if not is_instance_valid(request):
		return SystemResult.failure("工作需求不存在。")
	if request.lifecycle != TwiglingWorkRequest.Lifecycle.PAUSED:
		return SystemResult.failure("只有 PAUSED 工作需求可以恢复。")
	_transaction_locked = true
	request.lifecycle = TwiglingWorkRequest.Lifecycle.ACTIVE
	request_changed.emit(request_id)
	_transaction_locked = false
	mark_request_dirty(request_id)
	return SystemResult.success("工作需求已经恢复。")


# 幂等请求删除需求；PAUSING 可以提升为 CANCELLING，删除不能逆转。
# request_id：准备删除的稳定需求 ID。
func request_cancel(request_id: StringName) -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务系统正忙。")
	var request := get_request(request_id) as TwiglingWorkRequest
	if not is_instance_valid(request):
		return SystemResult.success("工作需求已经不存在。")
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.CANCELLING:
		return SystemResult.success("工作需求正在安全删除。")

	_transaction_locked = true
	request.lifecycle = TwiglingWorkRequest.Lifecycle.CANCELLING
	_remove_handoffs_targeting_request(request_id)
	request_changed.emit(request_id)
	_cancel_request_orders(request_id)
	_maybe_finalize_stopping_request(request)
	_transaction_locked = false
	mark_all_requests_dirty()
	return SystemResult.success("工作需求删除请求已经受理。")


# 按稳定 ID 返回当前活动需求；完成或删除后返回 null。
# request_id：准备查询的需求 ID。
func get_request(request_id: StringName) -> RefCounted:
	var candidate: Variant = _requests.get(request_id)
	return candidate as RefCounted if candidate is RefCounted else null


# 按创建编号返回全部活动需求副本。
# 形参：无。
func get_active_requests() -> Array[RefCounted]:
	var result: Array[RefCounted] = []
	for request: RefCounted in _requests.values():
		if is_instance_valid(request):
			result.append(request)
	result.sort_custom(func(left: RefCounted, right: RefCounted) -> bool:
		return int(left.get("created_index")) < int(right.get("created_index"))
	)
	return result


# 按稳定 ID 返回当前活动订单；终态移除后返回 null。
# order_id：准备查询的订单 ID。
func get_order(order_id: StringName) -> RefCounted:
	var candidate: Variant = _orders.get(order_id)
	return candidate as RefCounted if candidate is RefCounted else null


# 按创建编号返回全部活动订单副本。
# 形参：无。
func get_active_orders() -> Array[RefCounted]:
	var result: Array[RefCounted] = []
	for order: RefCounted in _orders.values():
		if is_instance_valid(order):
			result.append(order)
	result.sort_custom(func(left: RefCounted, right: RefCounted) -> bool:
		return int(left.get("created_index")) < int(right.get("created_index"))
	)
	return result


# 返回全部活动搬运订单；供当前唯一具体 WorkCtrl 计算承诺。
# 形参：无。
func get_orders() -> Array[TwiglingTransferOrder]:
	var result: Array[TwiglingTransferOrder] = []
	for order: RefCounted in get_active_orders():
		if order is TwiglingTransferOrder:
			result.append(order as TwiglingTransferOrder)
	return result


# 返回全部活动采集订单。
func get_harvest_orders() -> Array[TwiglingHarvestOrder]:
	var result: Array[TwiglingHarvestOrder] = []
	for order: RefCounted in get_active_orders():
		if order is TwiglingHarvestOrder:
			result.append(order as TwiglingHarvestOrder)
	return result


# 返回全部活动制作订单。
# 形参：无。
func get_craft_orders() -> Array[TwiglingCraftOrder]:
	var result: Array[TwiglingCraftOrder] = []
	for order: RefCounted in get_active_orders():
		if order is TwiglingCraftOrder:
			result.append(order as TwiglingCraftOrder)
	return result


# 返回指定区域内由合法 HARVESTING 订单证明的资源预留计数。
func get_harvest_reservation_counts(region_id: StringName) -> Dictionary:
	var result: Dictionary[String, int] = {}
	for order: TwiglingHarvestOrder in get_harvest_orders():
		if order.source_region_id != region_id or order.phase != TwiglingHarvestOrder.Phase.HARVESTING:
			continue
		if order.status not in [TwiglingWorkOrder.Status.ACTIVE, TwiglingWorkOrder.Status.WAITING]:
			continue
		result[String(order.selected_resource_instance_id)] = result.get(String(order.selected_resource_instance_id), 0) + 1
	return result


# 返回指定嫩枝当前持有的唯一订单 ID；空闲时为空。
# twigling_id：名册中的稳定嫩枝 ID。
func get_twigling_order_id(twigling_id: StringName) -> StringName:
	return _twigling_order_ids.get(twigling_id, &"") as StringName


# 返回一只小人的纯值活动摘要，避免 UI 读取具体订单私有字段。
# twigling_id：稳定小人实例 ID；不存在时返回合法空摘要。
func get_twigling_activity_snapshot(twigling_id: StringName) -> Dictionary:
	var snapshot := {
		"twigling_id": String(twigling_id), "main_state": ActivityMainState.IDLE, "request_id": "",
		"order_id": "", "order_kind": -1, "order_status": -1, "order_phase": -1, "wait_reason": -1,
		"progress_current": 0, "progress_target": 0,
	}
	var twigling := twigling_roster_ctrl.get_twigling(twigling_id) if is_instance_valid(twigling_roster_ctrl) else null
	if not is_instance_valid(twigling):
		return snapshot
	var order_id := get_twigling_order_id(twigling_id)
	if order_id.is_empty():
		if is_instance_valid(craft_work_ctrl) and craft_work_ctrl.is_follow_learning(twigling_id):
			snapshot["main_state"] = ActivityMainState.FOLLOW_LEARNING
		return snapshot
	var order := get_order(order_id)
	if not is_instance_valid(order):
		return snapshot
	var request := get_request(order.request_id)
	var main_state := ActivityMainState.WORKING
	if is_instance_valid(request) and request.lifecycle in [
		TwiglingWorkRequest.Lifecycle.PAUSING, TwiglingWorkRequest.Lifecycle.CANCELLING
	]:
		main_state = ActivityMainState.WINDING_DOWN
	elif bool(order.call("is_in_cleanup_phase")):
		main_state = ActivityMainState.WINDING_DOWN
	elif order.status == TwiglingWorkOrder.Status.WAITING:
		main_state = ActivityMainState.WAITING
	if is_instance_valid(request):
		snapshot["progress_current"] = int(request.call("get_completed_amount"))
		snapshot["progress_target"] = int(request.call("get_target_amount"))
	snapshot["request_id"] = String(order.request_id)
	snapshot["order_kind"] = int(order.order_kind)
	snapshot["order_status"] = int(order.status)
	snapshot["order_phase"] = int(order.get("phase"))
	snapshot["wait_reason"] = int(order.get("wait_reason"))
	snapshot["order_id"] = String(order.order_id)
	snapshot["main_state"] = main_state
	return snapshot


# 返回脱离内部可变索引的全部活动需求快照，按模式和 created_index 稳定排序。
# 形参：无。
func get_request_snapshots() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for raw_request: RefCounted in get_active_requests():
		if raw_request is TwiglingTransferRequest:
			result.append(_build_transfer_request_snapshot(raw_request as TwiglingTransferRequest))
		elif raw_request is TwiglingHarvestRequest:
			result.append(_build_harvest_request_snapshot(raw_request as TwiglingHarvestRequest))
		elif raw_request is TwiglingCraftRequest:
			result.append(_build_craft_request_snapshot(raw_request as TwiglingCraftRequest))
	result.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		if int(left["mode"]) != int(right["mode"]):
			return int(left["mode"]) < int(right["mode"])
		return int(left["created_index"]) < int(right["created_index"])
	)
	return result


# 按稳定 ID 返回一份脱离内部对象的需求快照；不存在时返回空字典。
# request_id：活动需求 ID。
func get_request_snapshot(request_id: StringName) -> Dictionary:
	var request := get_request(request_id)
	if request is TwiglingTransferRequest:
		return _build_transfer_request_snapshot(request as TwiglingTransferRequest)
	if request is TwiglingHarvestRequest:
		return _build_harvest_request_snapshot(request as TwiglingHarvestRequest)
	if request is TwiglingCraftRequest:
		return _build_craft_request_snapshot(request as TwiglingCraftRequest)
	return {}


# 返回制作编辑器使用的存储、设施与配方稳定候选。
# 形参：无。
func get_craft_storage_candidates(access: int) -> Array[Dictionary]:
	return craft_work_ctrl.get_storage_candidates(access)


func get_craft_facility_candidates(recipe_id: int = 0) -> Array[Dictionary]:
	return craft_work_ctrl.get_facility_candidates(recipe_id)


func get_craft_recipe_candidates(target_item_id: int = 0) -> Array[Dictionary]:
	return craft_work_ctrl.get_recipe_candidates(target_item_id)


# 返回全部允许搬运取出的稳定端点候选。
# 形参：无。
func get_transfer_pickup_candidates() -> Array[Dictionary]:
	return transfer_work_ctrl.get_endpoint_candidates(TwiglingTransferWorkCtrl.EndpointAccess.PICKUP)


# 返回全部允许搬运交付的稳定端点候选。
# 形参：无。
func get_transfer_delivery_candidates() -> Array[Dictionary]:
	return transfer_work_ctrl.get_endpoint_candidates(TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY)


# 返回当前已访问区域的稳定候选。
func get_harvest_region_candidates() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if is_instance_valid(region) and region.region_resource_ctrl.is_initialized():
			result.append({"region_id": String(region.region_id), "label": String(region.region_id)})
	return result


# 返回至少存在一个有效产物的资源点类型候选。
func get_resource_point_candidates() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for info: GlobalConfig.ResourcePoint in ConfigDb.resource_point.get_points():
		if not info.outputs.is_empty():
			result.append({"resource_point_id": info.id, "label": info.display_name})
	return result


# 返回完整有效物品目录，不按当前来源库存裁剪。
# 形参：无。
func get_item_candidates() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: GlobalConfig.CommonItem in ConfigDb.item.get_items():
		result.append({"item_id": item.id, "label": item.desc})
	return result


# 返回当前名册中可用于指定分配的稳定小人目录。
# 形参：无。
func get_twigling_candidates(work_kind: int = -1) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		if work_kind >= 0 and twigling.get_work_kind() != work_kind:
			continue
		var info := ConfigDb.twigling.get_type(twigling.type_id)
		var type_name := info.name if info != null else "小人"
		result.append({
			"instance_id": String(twigling.actor_instance_id),
			"label": "%s / %s" % [type_name, twigling.actor_instance_id],
		})
	return result


# 返回当前是否持有任务领域事务锁或隐藏恢复锁。
# 形参：无。
func is_transaction_locked() -> bool:
	return _transaction_locked or _restoring


# 返回订单是否正在等待一次安全交接；WorkCtrl 据此避免无限等待目标容量。
# order_id：当前长期订单 ID。
func has_handoff_for_order(order_id: StringName) -> bool:
	for handoff: Dictionary in _handoffs.values():
		if StringName(handoff.get("from_order_id", "")) == order_id:
			return true
	return false


# 立即执行当前 dirty pass，供启动编排和专项测试使用。
# 形参：无。
func refresh_now() -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务事务中不能立即刷新。")
	_flush_dirty_requests()
	return SystemResult.success("小人工作需求已经刷新。")


# 把一份需求标记为等待稳定调度；底层同步信号不会直接创建订单。
# request_id：活动需求 ID。
func mark_request_dirty(request_id: StringName) -> void:
	if request_id.is_empty() or _restoring or _shutting_down or not _requests.has(request_id):
		return
	_dirty_request_ids[request_id] = true
	_schedule_dirty_pass()


# 把全部活动需求标记为 dirty。
# 形参：无。
func mark_all_requests_dirty() -> void:
	if _restoring or _shutting_down or _requests.is_empty():
		return
	for request_id: StringName in _requests:
		_dirty_request_ids[request_id] = true
	_schedule_dirty_pass()


# 无副作用检查当前任务状态是否可以进入完整 Main 快照。
# 形参：无。
func can_build_save_data() -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("小人任务事务中不能保存。")
	return _validate_runtime_state()


# 导出需求、活动订单、交接和两个独立 allocator。
# 形参：无。
func get_save_data() -> Dictionary:
	var requests: Array[Dictionary] = []
	for request: RefCounted in get_active_requests():
		requests.append(request.call("get_save_data") as Dictionary)
	var active_orders: Array[Dictionary] = []
	for order: RefCounted in get_active_orders():
		active_orders.append(order.call("get_save_data") as Dictionary)
	var handoffs: Array[Dictionary] = []
	var twigling_ids: Array[StringName] = []
	for twigling_id: StringName in _handoffs:
		twigling_ids.append(twigling_id)
	twigling_ids.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	for twigling_id: StringName in twigling_ids:
		handoffs.append(_handoffs[twigling_id].duplicate(true))
	return {
		"next_request_index": _next_request_index,
		"next_order_index": _next_order_index,
		"requests": requests,
		"active_orders": active_orders,
		"handoffs": handoffs,
	}


# 验证任务分区、双 allocator、跨对象身份、执行者、cargo 和 handoff 不变量。
# data：twigling_tasks 存档分区；twigling_save_data：可选完整 twiglings 候选分区。
func can_load_save_data(
	data: Dictionary,
	twigling_save_data: Dictionary = {},
	regions_save_data: Dictionary = {}
) -> SystemResult:
	var keys: Array[String] = ["next_request_index", "next_order_index", "requests", "active_orders", "handoffs"]
	if not TwiglingWorkRequest.has_exact_keys(data, keys):
		return SystemResult.failure("小人任务存档字段无效。")
	if not _is_saved_positive_integer(data["next_request_index"]):
		return SystemResult.failure("小人任务 next_request_index 无效。")
	if not _is_saved_positive_integer(data["next_order_index"]):
		return SystemResult.failure("小人任务 next_order_index 无效。")
	if not data["requests"] is Array or not data["active_orders"] is Array or not data["handoffs"] is Array:
		return SystemResult.failure("小人任务集合字段必须是 Array。")

	var parsed_requests: Dictionary[StringName, RefCounted] = {}
	var max_request_index := 0
	for raw_request: Variant in data["requests"] as Array:
		if not raw_request is Dictionary:
			return SystemResult.failure("小人工作需求存档必须是 Dictionary。")
		var result := _parse_request_save_data(raw_request as Dictionary)
		if not result.succeeded:
			return result
		var request := result.changes["request"] as TwiglingWorkRequest
		var domain_validation := _validate_saved_request_domain(request, regions_save_data)
		if not domain_validation.succeeded:
			return domain_validation
		var index := _parse_stable_index(request.request_id, REQUEST_ID_PREFIX)
		if index <= 0 or parsed_requests.has(request.request_id):
			return SystemResult.failure("小人任务包含重复或非法 request_id。")
		if request.created_index != index:
			return SystemResult.failure("工作需求 created_index 与稳定 ID 不一致。")
		parsed_requests[request.request_id] = request
		max_request_index = maxi(max_request_index, index)
	if int(data["next_request_index"]) <= max_request_index:
		return SystemResult.failure("next_request_index 必须大于历史需求编号。")

	var parsed_orders: Dictionary[StringName, RefCounted] = {}
	var assigned_twiglings: Dictionary[StringName, bool] = {}
	var request_order_counts: Dictionary[StringName, int] = {}
	var max_order_index := 0
	for raw_order: Variant in data["active_orders"] as Array:
		if not raw_order is Dictionary:
			return SystemResult.failure("小人工作订单存档必须是 Dictionary。")
		var result := _parse_order_save_data(raw_order as Dictionary)
		if not result.succeeded:
			return result
		var order := result.changes["order"] as TwiglingWorkOrder
		var index := _parse_stable_index(order.order_id, ORDER_ID_PREFIX)
		if index <= 0 or parsed_orders.has(order.order_id):
			return SystemResult.failure("小人任务包含重复或非法 order_id。")
		if order.created_index != index:
			return SystemResult.failure("工作订单 created_index 与稳定 ID 不一致。")
		var request := parsed_requests.get(order.request_id) as TwiglingWorkRequest
		if not is_instance_valid(request) or not _order_matches_request(order, request):
			return SystemResult.failure("工作订单引用的需求不存在或字段不一致。")
		if not order.assigned_twigling_id.is_empty():
			if assigned_twiglings.has(order.assigned_twigling_id):
				return SystemResult.failure("一只小人不能恢复多张活动订单。")
			var actor_validation := _validate_saved_order_actor(order, twigling_save_data)
			if not actor_validation.succeeded:
				return actor_validation
			assigned_twiglings[order.assigned_twigling_id] = true
		parsed_orders[order.order_id] = order
		request_order_counts[order.request_id] = request_order_counts.get(order.request_id, 0) + 1
		if request_order_counts[order.request_id] > request.worker_limit:
			return SystemResult.failure("工作需求活动订单数超过 worker_limit。")
		max_order_index = maxi(max_order_index, index)
	if int(data["next_order_index"]) <= max_order_index:
		return SystemResult.failure("next_order_index 必须大于历史订单编号。")

	var handoff_twiglings: Dictionary[StringName, bool] = {}
	for raw_handoff: Variant in data["handoffs"] as Array:
		var handoff_validation := _validate_saved_handoff(
			raw_handoff, parsed_requests, parsed_orders, handoff_twiglings
		)
		if not handoff_validation.succeeded:
			return handoff_validation
	for request: TwiglingWorkRequest in parsed_requests.values():
		var order_count := int(request_order_counts.get(request.request_id, 0))
		if request.lifecycle == TwiglingWorkRequest.Lifecycle.PAUSED and order_count > 0:
			return SystemResult.failure("PAUSED 工作需求不能保存活动订单。")
	var commitment_validation := _validate_request_commitments(parsed_requests, parsed_orders)
	if not commitment_validation.succeeded:
		return commitment_validation
	var transfer_orders: Array[TwiglingTransferOrder] = []
	for order: RefCounted in parsed_orders.values():
		if order is TwiglingTransferOrder:
			transfer_orders.append(order as TwiglingTransferOrder)
	var reservation_validation: SystemResult = transfer_work_ctrl.validate_order_reservations(
		transfer_orders, regions_save_data
	)
	if not reservation_validation.succeeded:
		return reservation_validation
	return SystemResult.success("小人任务存档有效。")


# 静默恢复需求、订单、执行者归属和 handoff；导航在 finish_restore() 后下达。
# data：已经通过 can_load_save_data() 的任务分区。
func load_save_data(data: Dictionary) -> SystemResult:
	if is_transaction_locked() or not _requests.is_empty() or not _orders.is_empty():
		return SystemResult.failure("当前不能恢复小人任务。")
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation
	_restoring = true
	_next_request_index = int(data["next_request_index"])
	_next_order_index = int(data["next_order_index"])
	for raw_request: Variant in data["requests"] as Array:
		var result := _parse_request_save_data(raw_request as Dictionary)
		var request := result.changes["request"] as TwiglingWorkRequest
		_requests[request.request_id] = request
		_connect_request_dependencies(request)
	for raw_order: Variant in data["active_orders"] as Array:
		var result := _parse_order_save_data(raw_order as Dictionary)
		var order := result.changes["order"] as TwiglingWorkOrder
		_orders[order.order_id] = order
		if not order.assigned_twigling_id.is_empty():
			_twigling_order_ids[order.assigned_twigling_id] = order.order_id
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		_connect_twigling(twigling)
	for raw_handoff: Variant in data["handoffs"] as Array:
		var handoff := (raw_handoff as Dictionary).duplicate(true)
		_handoffs[StringName(handoff["twigling_id"])] = handoff
	return SystemResult.success("小人任务已经静默恢复。")


# Main 完成全部领域交付后解除恢复锁，重建活动导航并恢复稳定调度。
# 形参：无。
func finish_restore() -> void:
	if not _restoring:
		return
	_restoring = false
	_inactive_accumulator = 0.0
	_transaction_locked = true
	var restore_orders := get_active_orders()
	restore_orders.sort_custom(func(left: RefCounted, right: RefCounted) -> bool:
		var left_request := get_request(left.request_id)
		var right_request := get_request(right.request_id)
		if left_request.created_index != right_request.created_index:
			return left_request.created_index < right_request.created_index
		return left.created_index < right.created_index
	)
	for raw_order: RefCounted in restore_orders:
		if raw_order is TwiglingTransferOrder:
			var transfer_order := raw_order as TwiglingTransferOrder
			if transfer_order.status == TwiglingWorkOrder.Status.ACTIVE:
				var result: SystemResult = transfer_work_ctrl.claim_order_work_point(transfer_order)
				if result.succeeded:
					result = transfer_work_ctrl.start_order_navigation(transfer_order)
				if not result.succeeded:
					transfer_order.status = TwiglingWorkOrder.Status.WAITING
					transfer_order.wait_reason = _get_work_point_wait_reason(result)
			elif transfer_order.status == TwiglingWorkOrder.Status.WAITING:
				transfer_work_ctrl.resume_waiting_order(transfer_order)
		elif raw_order is TwiglingHarvestOrder:
			var harvest_order := raw_order as TwiglingHarvestOrder
			var restore_result: SystemResult = harvest_work_ctrl.restore_order_runtime(harvest_order)
			if not restore_result.succeeded:
				harvest_order.status = TwiglingWorkOrder.Status.WAITING
				harvest_order.wait_reason = TwiglingHarvestOrder.WaitReason.RESOURCE_INVALID
			elif harvest_order.status == TwiglingWorkOrder.Status.ACTIVE \
				and harvest_order.phase != TwiglingHarvestOrder.Phase.HARVESTING:
				harvest_work_ctrl.start_order_navigation(harvest_order)
			elif harvest_order.status == TwiglingWorkOrder.Status.WAITING:
				harvest_work_ctrl.resume_waiting_order(harvest_order)
		elif raw_order is TwiglingCraftOrder:
			var craft_order := raw_order as TwiglingCraftOrder
			var craft_restore: SystemResult = craft_work_ctrl.restore_order_runtime(craft_order)
			if not craft_restore.succeeded:
				craft_order.status = TwiglingWorkOrder.Status.WAITING
				craft_order.wait_reason = TwiglingCraftOrder.WaitReason.FACILITY_INVALID
			elif craft_order.status == TwiglingWorkOrder.Status.ACTIVE:
				craft_work_ctrl.resume_active_order(craft_order)
			elif craft_order.status == TwiglingWorkOrder.Status.WAITING:
				craft_work_ctrl.resume_waiting_order(craft_order)
	_transaction_locked = false
	mark_all_requests_dirty()


# WorkCtrl 导航回调进入任务领域前取得唯一全局锁。
# order_id：仍应存在的活动订单 ID。
func begin_transfer_transaction(order_id: StringName) -> bool:
	return begin_order_transaction(order_id)


# WorkCtrl 完成一个同步步骤后释放唯一全局锁并安排 dirty pass。
# 形参：无。
func end_transfer_transaction() -> void:
	end_order_transaction()


# 具体 WorkCtrl 导航或计时回调进入任务领域前取得唯一全局锁。
func begin_order_transaction(order_id: StringName) -> bool:
	if is_transaction_locked() or not _orders.has(order_id):
		return false
	_transaction_locked = true
	return true


# 具体 WorkCtrl 完成同步步骤后释放唯一全局锁并安排调度。
func end_order_transaction() -> void:
	if not _transaction_locked or _restoring:
		return
	_transaction_locked = false
	_schedule_dirty_pass()


# WorkCtrl 完整提交搬运阶段后发布订单变化信号。
# order_id：当前活动订单 ID。
func notify_transfer_order_changed(order_id: StringName) -> void:
	if _transaction_locked and _orders.has(order_id):
		order_changed.emit(order_id)


# WorkCtrl 让携货订单保留执行者进入等待。
# order：当前活动订单；reason：具体搬运等待原因。
func set_transfer_order_waiting(order: TwiglingTransferOrder, reason: TwiglingTransferOrder.WaitReason) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	order.status = TwiglingWorkOrder.Status.WAITING
	order.wait_reason = reason
	order_changed.emit(order.order_id)
	mark_request_dirty(order.request_id)


# WorkCtrl 释放未取货订单的执行者，使订单成为零占用 PENDING。
# order：TO_SOURCE 订单；reason：本次释放诊断原因，不写入 PENDING 状态。
func release_transfer_order(order: TwiglingTransferOrder, reason: TwiglingTransferOrder.WaitReason) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = TwiglingWorkOrder.Status.PENDING
	order.cargo_amount = 0
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	transfer_work_ctrl.clear_order_runtime(order.order_id)
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"ORDER_RELEASED")
	order_changed.emit(order.order_id)
	GameLog.debug(GameLog.SYSTEM, "搬运订单已经释放为 PENDING。", {
		"order_id": order.order_id,
		"reason": reason,
	})
	mark_request_dirty(order.request_id)


# WorkCtrl 终结搬运订单，并原子更新需求进度、归属、handoff 和活动索引。
# order/outcome/delivered_amount：已经完成容器或掉落提交后的最终结果。
func finish_transfer_order(order: TwiglingTransferOrder, outcome: int, delivered_amount: int) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	if outcome not in [TwiglingWorkOrder.Status.COMPLETED, TwiglingWorkOrder.Status.CANCELLED]:
		return
	var order_id := order.order_id
	var request_id := order.request_id
	var twigling_id := order.assigned_twigling_id
	var twigling := twigling_roster_ctrl.get_twigling(twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = outcome
	order.cargo_amount = 0
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	_orders.erase(order_id)
	transfer_work_ctrl.clear_order_runtime(order_id)
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"ORDER_FINISHED")
	var handoff_value: Variant = _handoffs.get(twigling_id)
	var handoff := handoff_value as Dictionary if handoff_value is Dictionary else {}
	if not handoff.is_empty() and StringName(handoff.get("from_order_id", "")) == order_id:
		_handoffs.erase(twigling_id)
		mark_request_dirty(StringName(handoff.get("to_request_id", "")))
	var request := get_request(request_id)
	if outcome == TwiglingWorkOrder.Status.COMPLETED and request is TwiglingTransferRequest:
		var transfer_request := request as TwiglingTransferRequest
		if transfer_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
			transfer_request.delivered_amount += delivered_amount
	order_finished.emit(order_id, outcome)
	if is_instance_valid(request):
		_finish_or_refresh_request(request)


# HarvestWorkCtrl 完整提交阶段后发布订单变化信号。
func notify_harvest_order_changed(order: TwiglingHarvestOrder) -> void:
	if _transaction_locked and _orders.has(order.order_id):
		order_changed.emit(order.order_id)


# 让采集订单保留执行者和当前阶段进入等待。
func set_harvest_order_waiting(order: TwiglingHarvestOrder, reason: TwiglingHarvestOrder.WaitReason) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	order.status = TwiglingWorkOrder.Status.WAITING
	order.wait_reason = reason
	order_changed.emit(order.order_id)
	mark_request_dirty(order.request_id)


# 释放尚未开始采集的订单，使其恢复为零占用 PENDING。
func release_harvest_order(order: TwiglingHarvestOrder, reason: Variant) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingHarvestOrder.Phase.NONE
	order.status = TwiglingWorkOrder.Status.PENDING
	order.selected_resource_instance_id = &""
	order.round_remaining_time = 0.0
	order.cargo_manifest.clear()
	order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
	harvest_work_ctrl.clear_order_runtime(order.order_id)
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"ORDER_RELEASED")
	order_changed.emit(order.order_id)
	GameLog.debug(GameLog.SYSTEM, "采集订单已经释放为 PENDING。", {"order_id": order.order_id, "reason": reason})
	mark_request_dirty(order.request_id)


# 终结采集订单并原子更新需求进度、执行者归属和活动索引。
func finish_harvest_order(order: TwiglingHarvestOrder, outcome: int, delivered_amount: int) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	if outcome not in [TwiglingWorkOrder.Status.COMPLETED, TwiglingWorkOrder.Status.CANCELLED]:
		return
	var order_id := order.order_id
	var request_id := order.request_id
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingHarvestOrder.Phase.NONE
	order.status = outcome
	order.selected_resource_instance_id = &""
	order.round_remaining_time = 0.0
	order.cargo_manifest.clear()
	order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
	_orders.erase(order_id)
	harvest_work_ctrl.clear_order_runtime(order_id)
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"ORDER_FINISHED")
	var request := get_request(request_id)
	if outcome == TwiglingWorkOrder.Status.COMPLETED and request is TwiglingHarvestRequest:
		var harvest_request := request as TwiglingHarvestRequest
		if harvest_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
			harvest_request.delivered_amount += delivered_amount
	order_finished.emit(order_id, outcome)
	if is_instance_valid(request):
		_finish_or_refresh_request(request)


# CraftWorkCtrl 完整提交阶段后发布订单变化信号。
# order：仍在活动索引中的制作订单。
func notify_craft_order_changed(order: TwiglingCraftOrder) -> void:
	if _transaction_locked and _orders.has(order.order_id):
		order_changed.emit(order.order_id)


# 让制作订单保留执行者和真实阶段进入等待。
# order/reason：当前制作订单和具体等待原因。
func set_craft_order_waiting(order: TwiglingCraftOrder, reason: TwiglingCraftOrder.WaitReason) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	order.status = TwiglingWorkOrder.Status.WAITING
	order.wait_reason = reason
	order_changed.emit(order.order_id)
	mark_request_dirty(order.request_id)


# 释放尚未取得加工 owner 且没有携货的制作订单，使其恢复零占用 PENDING。
# order/reason：准备释放的订单与诊断原因。
func release_craft_order(order: TwiglingCraftOrder, reason: TwiglingCraftOrder.WaitReason) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingCraftOrder.Phase.PLANNING
	order.status = TwiglingWorkOrder.Status.PENDING
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	order.selected_final_recipe_id = 0
	order.current_recipe_id = 0
	order.current_step_item_id = 0
	order.current_step_target_amount = 0
	order.current_step_completed_amount = 0
	order.current_batch_cycles_total = 0
	order.current_batch_cycles_completed = 0
	order.source_selector.clear()
	order.catalyst_selector.clear()
	order.facility_selector.clear()
	order.input_manifest.clear()
	order.catalyst_manifest.clear()
	order.output_credit.clear()
	order.cargo_manifest.clear()
	order.plan_steps.clear()
	order.current_step_index = 0
	craft_work_ctrl.clear_order_runtime(order.order_id)
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"ORDER_RELEASED")
	order_changed.emit(order.order_id)
	GameLog.debug(GameLog.SYSTEM, "制作订单已经释放为 PENDING。", {"order_id": order.order_id, "reason": reason})
	mark_request_dirty(order.request_id)


# 记录 ProcessingComp 已经真实写入 output 的目标产物量。
# order/produced_amount：当前订单和本轮目标物品实际产出量。
func record_craft_output(order: TwiglingCraftOrder, produced_amount: int) -> void:
	if not _transaction_locked or not _orders.has(order.order_id) or produced_amount <= 0:
		return
	order.produced_for_order += produced_amount
	var request := get_request(order.request_id) as TwiglingCraftRequest
	if is_instance_valid(request) and request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		request.produced_amount += produced_amount
	request_changed.emit(order.request_id)
	order_changed.emit(order.order_id)


# 记录目标物品真实进入订单目的仓库的数量，不改变生产完成真相。
# order/delivered_amount：当前订单和本次仓库提交量。
func record_craft_delivery(order: TwiglingCraftOrder, delivered_amount: int) -> void:
	if not _transaction_locked or not _orders.has(order.order_id) or delivered_amount <= 0:
		return
	order.delivered_for_order += delivered_amount
	var request := get_request(order.request_id) as TwiglingCraftRequest
	if is_instance_valid(request) and request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		request.delivered_amount += delivered_amount
	request_changed.emit(order.request_id)
	order_changed.emit(order.order_id)


# 终结已经清空背包和加工 owner 的制作订单。
# order/outcome：当前活动订单与 COMPLETED/CANCELLED 结果。
func finish_craft_order(order: TwiglingCraftOrder, outcome: int) -> void:
	if not _transaction_locked or not _orders.has(order.order_id):
		return
	if outcome not in [TwiglingWorkOrder.Status.COMPLETED, TwiglingWorkOrder.Status.CANCELLED]:
		return
	var order_id := order.order_id
	var request_id := order.request_id
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.status = outcome
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	order.cargo_manifest.clear()
	_orders.erase(order_id)
	craft_work_ctrl.clear_order_runtime(order_id)
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"ORDER_FINISHED")
	order_finished.emit(order_id, outcome)
	var request := get_request(request_id)
	if is_instance_valid(request):
		_finish_or_refresh_request(request)


# 连接需求当前精确端点的容器和设施变化信号；旧连接仅产生无害 dirty 标记。
# request：刚发布、更新或恢复的具体需求。
func _connect_request_dependencies(request: TwiglingWorkRequest) -> void:
	var endpoints: Array[Dictionary] = []
	if request is TwiglingTransferRequest:
		endpoints = [request.source_selector, request.destination_selector]
	elif request is TwiglingHarvestRequest:
		endpoints = [request.destination_selector]
	elif request is TwiglingCraftRequest:
		craft_work_ctrl.connect_request_dependencies(
			request,
			_on_dependency_item_changed.bind(request.request_id),
			_on_dependency_slot_changed.bind(request.request_id),
			_on_dependency_level_changed.bind(request.request_id),
			_on_dependency_availability_changed.bind(request.request_id)
		)
		return
	for endpoint: Dictionary in endpoints:
		var result: SystemResult = transfer_work_ctrl.resolve_endpoint(endpoint)
		if not result.succeeded:
			continue
		var binder := result.changes["binder"] as FacilityStorageBinder
		var item_callback := _on_dependency_item_changed.bind(request.request_id)
		if not binder.container.item_amount_changed.is_connected(item_callback):
			binder.container.item_amount_changed.connect(item_callback)
		var slot_callback := _on_dependency_slot_changed.bind(request.request_id)
		if not binder.container.slot_count_changed.is_connected(slot_callback):
			binder.container.slot_count_changed.connect(slot_callback)
		var level_callback := _on_dependency_level_changed.bind(request.request_id)
		if not binder.facility_comp.level_changed.is_connected(level_callback):
			binder.facility_comp.level_changed.connect(level_callback)
		var availability_callback := _on_dependency_availability_changed.bind(request.request_id)
		if not binder.facility_comp.interaction_state_changed.is_connected(availability_callback):
			binder.facility_comp.interaction_state_changed.connect(availability_callback)


# 绑定区域 active 和导航 revision 变化。
# region：RegionHostCtrl 已经完成缓存登记的区域。
func _on_region_registered(region: RegionCtrl) -> void:
	if not is_instance_valid(region) or _connected_region_ids.has(region.region_id):
		return
	_connected_region_ids[region.region_id] = true
	region.region_active_changed.connect(_on_region_active_changed.bind(region.region_id))
	region.region_navigation_ctrl.grid_changed.connect(_on_navigation_grid_changed.bind(region.region_id))
	region.region_resource_ctrl.resource_availability_changed.connect(
		_on_resource_availability_changed.bind(region.region_id)
	)
	for request: RefCounted in _requests.values():
		if request is TwiglingWorkRequest:
			_connect_request_dependencies(request as TwiglingWorkRequest)
	mark_all_requests_dirty()


# 绑定嫩枝退出事件；导航事件由唯一 TransferWorkCtrl 消费。
# twigling：已经登记到名册的正式嫩枝。
func _connect_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or _connected_twigling_ids.has(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	_connected_twigling_ids[twigling_id] = true
	twigling.tree_exiting.connect(_on_twigling_exiting.bind(twigling_id), CONNECT_ONE_SHOT)
	transfer_work_ctrl.bind_twigling(twigling)
	harvest_work_ctrl.bind_twigling(twigling)


# 新嫩枝进入名册后参与下一轮调度。
# twigling：刚完成正式登记的小人。
func _on_twigling_created(twigling: TwiglingCtrl) -> void:
	_connect_twigling(twigling)
	mark_all_requests_dirty()


# 合并同帧 dirty 事件并执行稳定调度、等待恢复和生命周期收尾。
# 形参：无。
func _flush_dirty_requests() -> void:
	_dirty_pass_scheduled = false
	if _restoring or _shutting_down:
		return
	if _transaction_locked:
		_schedule_dirty_pass()
		return
	_transaction_locked = true
	_dirty_request_ids.clear()
	_prune_handoffs()
	_resume_waiting_orders()
	_assign_pending_orders()
	_schedule_one_shot_requests()
	_schedule_standing_requests()
	_assign_pending_orders()
	for request: RefCounted in get_active_requests():
		_maybe_finalize_stopping_request(request as TwiglingWorkRequest)
	_transaction_locked = false
	if not _dirty_request_ids.is_empty():
		_schedule_dirty_pass()


# 一次性需求按 created_index FIFO 生成并分配订单；阻塞需求不会挡住后续需求。
# 形参：无。
func _schedule_one_shot_requests() -> void:
	for raw_request: RefCounted in get_active_requests():
		if not raw_request is TwiglingWorkRequest:
			continue
		var request := raw_request as TwiglingWorkRequest
		if request.lifecycle != TwiglingWorkRequest.Lifecycle.ACTIVE:
			continue
		if request.mode != TwiglingWorkRequest.Mode.ONE_SHOT:
			continue
		if _is_request_target_reached(request):
			continue
		while _count_orders_for_request(request.request_id) < request.worker_limit:
			var order := _create_order(request)
			if not is_instance_valid(order) and request is TwiglingTransferRequest:
				_preempt_unloaded_standing_orders(request as TwiglingTransferRequest)
				order = _create_order(request)
			if not is_instance_valid(order):
				if request is TwiglingTransferRequest:
					_prepare_cargo_handoff(request as TwiglingTransferRequest)
				break
			_try_assign_order(order)
			if order.status == TwiglingWorkOrder.Status.PENDING:
				if request is TwiglingTransferRequest and order is TwiglingTransferOrder:
					_maybe_prepare_handoff(request as TwiglingTransferRequest, order as TwiglingTransferOrder)
				break


# 一次性需求缺少目标容量时，先安全释放尚未取货的长期订单承诺。
# request：当前获得优先级的一次性需求。
func _preempt_unloaded_standing_orders(request: TwiglingTransferRequest) -> void:
	for order: TwiglingTransferOrder in get_orders():
		if order.cargo_amount > 0 or order.phase != TwiglingTransferOrder.Phase.TO_SOURCE:
			continue
		var source_request := get_request(order.request_id)
		if not is_instance_valid(source_request) or source_request.mode != TwiglingWorkRequest.Mode.STANDING:
			continue
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if not is_instance_valid(twigling) or not _is_twigling_qualified(request, twigling):
			continue
		transfer_work_ctrl.request_cancel_order(order)
		if transfer_work_ctrl.calculate_assignable_amount(request, get_orders()) > 0:
			return


# 一次性需求被携货长期订单的真实承诺阻塞时，保存一条无资源安全交接意向。
# request：等待当前安全步骤结束的一次性需求。
func _prepare_cargo_handoff(request: TwiglingTransferRequest) -> void:
	for source_order: TwiglingTransferOrder in get_orders():
		if source_order.cargo_amount <= 0 or source_order.assigned_twigling_id.is_empty():
			continue
		var source_request := get_request(source_order.request_id)
		if not is_instance_valid(source_request) or source_request.mode != TwiglingWorkRequest.Mode.STANDING:
			continue
		var twigling := twigling_roster_ctrl.get_twigling(source_order.assigned_twigling_id)
		if not is_instance_valid(twigling) or not _is_twigling_qualified(request, twigling):
			continue
		if _handoffs.has(twigling.actor_instance_id):
			continue
		_handoffs[twigling.actor_instance_id] = {
			"twigling_id": String(twigling.actor_instance_id),
			"from_order_id": String(source_order.order_id),
			"to_request_id": String(request.request_id),
		}
		return


# 长期需求按轮转顺序每轮最多先获得一张订单，再进入下一轮。
# 形参：无。
func _schedule_standing_requests() -> void:
	var requests: Array[TwiglingWorkRequest] = []
	for raw_request: RefCounted in get_active_requests():
		if raw_request is TwiglingWorkRequest:
			var request := raw_request as TwiglingWorkRequest
			if request.lifecycle == TwiglingWorkRequest.Lifecycle.ACTIVE \
				and request.mode == TwiglingWorkRequest.Mode.STANDING:
				requests.append(request)
	if requests.is_empty():
		_standing_cursor = 0
		return
	_standing_cursor %= requests.size()
	var made_progress := true
	while made_progress:
		made_progress = false
		for offset: int in requests.size():
			var index := (_standing_cursor + offset) % requests.size()
			var request := requests[index]
			if _count_orders_for_request(request.request_id) >= request.worker_limit:
				continue
			var order := _create_order(request)
			if not is_instance_valid(order):
				continue
			_try_assign_order(order)
			made_progress = true
		_standing_cursor = (_standing_cursor + 1) % requests.size()
		if not made_progress:
			break


# 按具体需求类型创建一张零占用 PENDING 订单。
func _create_order(request: TwiglingWorkRequest) -> TwiglingWorkOrder:
	if request is TwiglingTransferRequest:
		return _create_transfer_order(request as TwiglingTransferRequest)
	if request is TwiglingHarvestRequest:
		return _create_harvest_order(request as TwiglingHarvestRequest)
	if request is TwiglingCraftRequest:
		return _create_craft_order(request as TwiglingCraftRequest)
	return null


# 为有真实缺口的搬运需求创建一张零占用 PENDING 订单。
# request：当前 ACTIVE 需求。
func _create_transfer_order(request: TwiglingTransferRequest) -> TwiglingTransferOrder:
	if _next_order_index <= 0 or _next_order_index == 9223372036854775807:
		GameLog.error(GameLog.SYSTEM, "小人工作订单 ID 已耗尽。")
		return null
	var amount: int = transfer_work_ctrl.calculate_assignable_amount(request, get_orders())
	if amount <= 0:
		return null
	var order_id := _build_order_id(_next_order_index)
	var order := TwiglingTransferOrder.new().setup(
		order_id,
		request.request_id,
		_next_order_index,
		request.source_selector,
		request.destination_selector,
		request.item_id,
		amount
	)
	_orders[order_id] = order
	_next_order_index += 1
	order_changed.emit(order_id)
	return order


# 为有真实缺口的采集需求创建一张完整单轮采集订单。
func _create_harvest_order(request: TwiglingHarvestRequest) -> TwiglingHarvestOrder:
	if _next_order_index <= 0 or _next_order_index == 9223372036854775807:
		GameLog.error(GameLog.SYSTEM, "小人工作订单 ID 已耗尽。")
		return null
	var amount: int = harvest_work_ctrl.calculate_assignable_progress(request, get_active_orders())
	if amount <= 0:
		return null
	var info := ConfigDb.resource_point.get_point(request.resource_point_id)
	var outputs := HarvestRound.build_output_snapshot(info.outputs)
	var order_id := _build_order_id(_next_order_index)
	var order := TwiglingHarvestOrder.new().setup(
		order_id, request.request_id, _next_order_index, request, outputs, amount
	)
	_orders[order_id] = order
	_next_order_index += 1
	order_changed.emit(order_id)
	return order


# 为真实生产或维持缺口创建一张有限制作订单。
# request：当前 ACTIVE 制作需求。
func _create_craft_order(request: TwiglingCraftRequest) -> TwiglingCraftOrder:
	if _next_order_index <= 0 or _next_order_index == 9223372036854775807:
		GameLog.error(GameLog.SYSTEM, "小人工作订单 ID 已耗尽。")
		return null
	var amount: int = craft_work_ctrl.calculate_assignable_amount(request, get_craft_orders())
	if amount <= 0:
		return null
	var order_id := _build_order_id(_next_order_index)
	var order := TwiglingCraftOrder.new().setup_from_request(order_id, request, _next_order_index, amount)
	_orders[order_id] = order
	_next_order_index += 1
	order_changed.emit(order_id)
	return order


# 按需求等级和订单 created_index 尝试认领全部 PENDING 订单。
# 形参：无。
func _assign_pending_orders() -> void:
	var orders := get_active_orders()
	orders.sort_custom(func(left: RefCounted, right: RefCounted) -> bool:
		var left_request := get_request(left.request_id)
		var right_request := get_request(right.request_id)
		if left_request.mode != right_request.mode:
			return left_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT
		if left_request.created_index != right_request.created_index:
			return left_request.created_index < right_request.created_index
		return left.created_index < right.created_index
	)
	for order: TwiglingWorkOrder in orders:
		if order.status == TwiglingWorkOrder.Status.PENDING:
			_try_assign_order(order)


# 选择最近可达的合格空闲小人，并原子建立唯一归属和来源导航。
# order：当前 PENDING 具体订单。
func _try_assign_order(order: TwiglingWorkOrder) -> bool:
	var request := get_request(order.request_id)
	if not is_instance_valid(request) or request.lifecycle != TwiglingWorkRequest.Lifecycle.ACTIVE:
		return false
	var amount := _calculate_assignable_amount(request, order.order_id)
	if amount <= 0:
		return false
	var candidate := _select_twigling(request, order)
	if not is_instance_valid(candidate):
		return false
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.assigned_twigling_id = candidate.actor_instance_id
	if order is TwiglingTransferOrder:
		order.planned_amount = amount
		order.phase = TwiglingTransferOrder.Phase.TO_SOURCE
		order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	elif order is TwiglingHarvestOrder:
		order.planned_progress_amount = amount
		order.phase = TwiglingHarvestOrder.Phase.TO_SOURCE
		order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
	elif order is TwiglingCraftOrder:
		order.planned_final_amount = amount
		order.phase = TwiglingCraftOrder.Phase.PLANNING
		order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	_twigling_order_ids[candidate.actor_instance_id] = order.order_id
	var navigation_result := _claim_and_start_order(order)
	if not navigation_result.succeeded:
		_twigling_order_ids.erase(candidate.actor_instance_id)
		order.status = TwiglingWorkOrder.Status.PENDING
		order.set("phase", 0)
		if order is TwiglingHarvestOrder:
			(order as TwiglingHarvestOrder).selected_resource_instance_id = &""
		order.assigned_twigling_id = &""
		_clear_order_runtime(order)
		return false
	order_changed.emit(order.order_id)
	return true


# 把 WorkCtrl 失败原因映射为可保存的等待原因。
# result：WorkPoint 认领或导航失败结果。
func _get_work_point_wait_reason(result: SystemResult) -> TwiglingTransferOrder.WaitReason:
	return TwiglingTransferOrder.WaitReason.ACCESS_BUSY \
		if result.changes.get("reason", &"") == &"ACCESS_BUSY" \
		else TwiglingTransferOrder.WaitReason.NO_PATH


# 从全部合格空闲小人中按路径距离和稳定 ID 选择执行者。
# request：订单所属需求；order：准备分配的具体订单。
func _select_twigling(request: TwiglingWorkRequest, order: TwiglingWorkOrder) -> TwiglingCtrl:
	var candidates: Array[Dictionary] = []
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		if _twigling_order_ids.has(twigling.actor_instance_id) or _handoffs.has(twigling.actor_instance_id):
			continue
		if not _is_twigling_qualified(request, twigling):
			continue
		var result := _can_assign_order(order, twigling)
		if result.succeeded:
			candidates.append({"twigling": twigling, "distance": float(result.changes["distance"])})
	candidates.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var left_distance := float(left["distance"])
		var right_distance := float(right["distance"])
		if not is_equal_approx(left_distance, right_distance):
			return left_distance < right_distance
		var left_id := String((left["twigling"] as TwiglingCtrl).actor_instance_id)
		var right_id := String((right["twigling"] as TwiglingCtrl).actor_instance_id)
		return left_id < right_id
	)
	return candidates[0]["twigling"] as TwiglingCtrl if not candidates.is_empty() else null


# 一次性订单没有空闲执行者时，建立或立即完成一个长期订单安全交接。
# request：目标一次性需求；pending_order：尚未持有资源的目标订单。
func _maybe_prepare_handoff(request: TwiglingTransferRequest, pending_order: TwiglingTransferOrder) -> void:
	if request.mode != TwiglingWorkRequest.Mode.ONE_SHOT or pending_order.status != TwiglingWorkOrder.Status.PENDING:
		return
	for source_order: TwiglingTransferOrder in get_orders():
		if source_order.order_id == pending_order.order_id or source_order.assigned_twigling_id.is_empty():
			continue
		var source_request := get_request(source_order.request_id)
		if not is_instance_valid(source_request) or source_request.mode != TwiglingWorkRequest.Mode.STANDING:
			continue
		var twigling := twigling_roster_ctrl.get_twigling(source_order.assigned_twigling_id)
		if not is_instance_valid(twigling) or not _is_twigling_qualified(request, twigling):
			continue
		if _handoffs.has(twigling.actor_instance_id):
			continue
		if source_order.phase == TwiglingTransferOrder.Phase.TO_SOURCE and source_order.cargo_amount == 0:
			transfer_work_ctrl.request_cancel_order(source_order)
			_try_assign_order(pending_order)
			return
		_handoffs[twigling.actor_instance_id] = {
			"twigling_id": String(twigling.actor_instance_id),
			"from_order_id": String(source_order.order_id),
			"to_request_id": String(request.request_id),
		}
		return


# 恢复当前可以继续的 WAITING 订单；WorkCtrl 决定等待、退回或掉落。
# 形参：无。
func _resume_waiting_orders() -> void:
	for order: TwiglingTransferOrder in get_orders():
		if order.status == TwiglingWorkOrder.Status.WAITING:
			transfer_work_ctrl.resume_waiting_order(order)
	for order: TwiglingHarvestOrder in get_harvest_orders():
		if order.status == TwiglingWorkOrder.Status.WAITING:
			harvest_work_ctrl.resume_waiting_order(order)
	for order: TwiglingCraftOrder in get_craft_orders():
		if order.status == TwiglingWorkOrder.Status.WAITING:
			craft_work_ctrl.resume_waiting_order(order)


# 暂停或删除需求时让全部订单进入有界安全终结。
# request_id：目标需求 ID。
func _cancel_request_orders(request_id: StringName) -> void:
	for order: TwiglingTransferOrder in get_orders():
		if order.request_id == request_id:
			transfer_work_ctrl.request_cancel_order(order)
	for order: TwiglingHarvestOrder in get_harvest_orders():
		if order.request_id == request_id:
			harvest_work_ctrl.request_cancel_order(order)
	for order: TwiglingCraftOrder in get_craft_orders():
		if order.request_id == request_id:
			craft_work_ctrl.request_cancel_order(order)


# 订单终结后完成一次性进度、PAUSING、CANCELLING 或普通重新调度。
# request：仍在活动索引中的需求。
func _finish_or_refresh_request(request: TwiglingWorkRequest) -> void:
	if _is_request_target_reached(request):
		if _count_orders_for_request(request.request_id) == 0 and not _request_has_handoff(request.request_id):
			_remove_request(request.request_id, false)
		else:
			request_changed.emit(request.request_id)
		return
	if request.lifecycle in [
		TwiglingWorkRequest.Lifecycle.PAUSING,
		TwiglingWorkRequest.Lifecycle.CANCELLING,
	]:
		_maybe_finalize_stopping_request(request)
		return
	request_changed.emit(request.request_id)
	mark_request_dirty(request.request_id)


# 没有活动订单后把 PAUSING 转为 PAUSED，或把 CANCELLING 需求删除。
# request：当前停止中的活动需求。
func _maybe_finalize_stopping_request(request: TwiglingWorkRequest) -> void:
	if _count_orders_for_request(request.request_id) > 0 or _request_has_handoff(request.request_id):
		return
	if _is_request_target_reached(request):
		_remove_request(request.request_id, false)
	elif request.lifecycle == TwiglingWorkRequest.Lifecycle.PAUSING:
		request.lifecycle = TwiglingWorkRequest.Lifecycle.PAUSED
		request_changed.emit(request.request_id)
	elif request.lifecycle == TwiglingWorkRequest.Lifecycle.CANCELLING:
		_remove_request(request.request_id, true)


# 从活动索引移除完成或删除的需求，并清理关联 handoff/dirty 状态。
# request_id：目标需求；cancelled：true 表示玩家删除。
func _remove_request(request_id: StringName, cancelled: bool) -> void:
	if not _requests.has(request_id):
		return
	_remove_handoffs_targeting_request(request_id)
	_requests.erase(request_id)
	_dirty_request_ids.erase(request_id)
	request_finished.emit(request_id, cancelled)


# 清理目标需求不存在、来源订单结束或身份不再匹配的 handoff。
# 形参：无。
func _prune_handoffs() -> void:
	var stale_ids: Array[StringName] = []
	for twigling_id: StringName in _handoffs:
		var handoff := _handoffs[twigling_id]
		var source_order := get_order(StringName(handoff.get("from_order_id", "")))
		var target_request := get_request(StringName(handoff.get("to_request_id", "")))
		if not is_instance_valid(source_order) or not is_instance_valid(target_request):
			stale_ids.append(twigling_id)
		elif source_order.assigned_twigling_id != twigling_id:
			stale_ids.append(twigling_id)
		elif target_request.lifecycle != TwiglingWorkRequest.Lifecycle.ACTIVE:
			stale_ids.append(twigling_id)
	for twigling_id: StringName in stale_ids:
		_handoffs.erase(twigling_id)


# 移除所有指向指定目标需求的 handoff。
# request_id：即将暂停、删除或完成的需求 ID。
func _remove_handoffs_targeting_request(request_id: StringName) -> void:
	var stale_ids: Array[StringName] = []
	for twigling_id: StringName in _handoffs:
		if StringName(_handoffs[twigling_id].get("to_request_id", "")) == request_id:
			stale_ids.append(twigling_id)
	for twigling_id: StringName in stale_ids:
		_handoffs.erase(twigling_id)


# 返回需求是否作为任一 handoff 的来源或目标。
# request_id：活动需求 ID。
func _request_has_handoff(request_id: StringName) -> bool:
	for handoff: Dictionary in _handoffs.values():
		if StringName(handoff.get("to_request_id", "")) == request_id:
			return true
		var source_order := get_order(StringName(handoff.get("from_order_id", "")))
		if is_instance_valid(source_order) and source_order.request_id == request_id:
			return true
	return false


# 返回需求当前拥有的 PENDING、ACTIVE 和 WAITING 订单数量。
# request_id：活动需求 ID。
func _count_orders_for_request(request_id: StringName) -> int:
	var count := 0
	for order: RefCounted in _orders.values():
		if StringName(order.get("request_id")) == request_id:
			count += 1
	return count


# 返回小人是否满足需求的指定集合和订单工种资格。
# request：目标需求；twigling：候选执行者。
func _is_twigling_qualified(request: TwiglingWorkRequest, twigling: TwiglingCtrl) -> bool:
	if not is_instance_valid(twigling) or not request.accepts_assignee(twigling.actor_instance_id):
		return false
	match request.order_kind:
		TwiglingWorkOrder.OrderKind.TRANSFER:
			return true
		TwiglingWorkOrder.OrderKind.HARVEST:
			return twigling.get_work_kind() == GlobalConfig.WorkKind.GATHER
		TwiglingWorkOrder.OrderKind.CRAFT:
			return twigling.get_work_kind() == GlobalConfig.WorkKind.CRAFT
	return false


# 验证订单端点、物品和种类与所属具体需求完全一致。
# order/request：候选恢复对象。
func _order_matches_request(order: TwiglingWorkOrder, request: TwiglingWorkRequest) -> bool:
	if order.order_kind != request.order_kind:
		return false
	if order is TwiglingTransferOrder and request is TwiglingTransferRequest:
		return order.item_id == request.item_id and order.source_endpoint == request.source_selector \
			and order.target_endpoint == request.destination_selector
	if order is TwiglingHarvestOrder and request is TwiglingHarvestRequest:
		return order.source_region_id == request.source_region_id and order.resource_point_id == request.resource_point_id \
			and order.progress_item_id == request.progress_item_id \
			and order.destination_endpoint == request.destination_selector
	if order is TwiglingCraftOrder and request is TwiglingCraftRequest:
		return order.planned_final_amount > 0
	return false


# 从订单归属索引释放当前执行者。
# order：准备进入 PENDING 或终态的订单。
func _clear_order_assignment(order: TwiglingWorkOrder) -> void:
	if not order.assigned_twigling_id.is_empty():
		_twigling_order_ids.erase(order.assigned_twigling_id)
	order.assigned_twigling_id = &""


# 验证当前内存中的全部需求、订单、归属和 handoff 不变量。
# 形参：无。
func _validate_runtime_state() -> SystemResult:
	for request: RefCounted in _requests.values():
		if not request is TwiglingTransferRequest and not request is TwiglingHarvestRequest \
			and not request is TwiglingCraftRequest:
			return SystemResult.failure("任务索引包含未知需求类型。")
		var validation := request.call("validate_request", true) as SystemResult
		if not validation.succeeded:
			return validation
	for order: RefCounted in _orders.values():
		if not order is TwiglingTransferOrder and not order is TwiglingHarvestOrder \
			and not order is TwiglingCraftOrder:
			return SystemResult.failure("任务索引包含未知订单类型。")
		var work_order := order as TwiglingWorkOrder
		var validation := order.call("validate_invariants", false) as SystemResult
		if not validation.succeeded:
			return validation
		var has_work_point := _has_order_work_point_ticket(work_order)
		if work_order.status == TwiglingWorkOrder.Status.PENDING and has_work_point:
			return SystemResult.failure("PENDING 订单持有了 WorkPoint 软票据。")
		var requires_work_point: bool = work_order.status == TwiglingWorkOrder.Status.ACTIVE \
			and not work_order.call("is_in_cleanup_phase")
		if requires_work_point and not has_work_point:
			return SystemResult.failure("ACTIVE 订单缺少 WorkPoint 软票据。")
		var request := get_request(work_order.request_id) as TwiglingWorkRequest
		if not is_instance_valid(request) or not _order_matches_request(work_order, request):
			return SystemResult.failure("活动订单与所属需求不一致。")
		if not work_order.assigned_twigling_id.is_empty():
			if get_twigling_order_id(work_order.assigned_twigling_id) != work_order.order_id:
				return SystemResult.failure("订单与小人归属索引不一致。")
			var actor_validation := _validate_saved_order_actor(work_order)
			if not actor_validation.succeeded:
				return actor_validation
	for twigling_id: StringName in _twigling_order_ids:
		var order := get_order(_twigling_order_ids[twigling_id])
		if not is_instance_valid(order) or order.assigned_twigling_id != twigling_id:
			return SystemResult.failure("小人订单归属索引包含悬空引用。")
	var commitment_validation := _validate_request_commitments(_requests, _orders)
	if not commitment_validation.succeeded:
		return commitment_validation
	var handoff_ids: Dictionary[StringName, bool] = {}
	for handoff: Dictionary in _handoffs.values():
		var validation := _validate_saved_handoff(handoff, _requests, _orders, handoff_ids)
		if not validation.succeeded:
			return validation
	var reservation_validation: SystemResult = transfer_work_ctrl.validate_order_reservations(get_orders())
	if not reservation_validation.succeeded:
		return reservation_validation
	var harvest_validation: SystemResult = harvest_work_ctrl.validate_order_reservations(get_harvest_orders())
	if not harvest_validation.succeeded:
		return harvest_validation
	var craft_validation: SystemResult = craft_work_ctrl.validate_runtime(get_craft_orders())
	if not craft_validation.succeeded:
		return craft_validation
	return SystemResult.success("小人任务运行时状态有效。")


# 验证一次性需求的具体完成量与全部活动订单未完成承诺不会共同超过目标。
# requests/orders：当前运行时索引或候选存档解析索引。
func _validate_request_commitments(requests: Dictionary, orders: Dictionary) -> SystemResult:
	var commitments: Dictionary[StringName, int] = {}
	for raw_order: RefCounted in orders.values():
		if not raw_order is TwiglingTransferOrder and not raw_order is TwiglingHarvestOrder \
			and not raw_order is TwiglingCraftOrder:
			return SystemResult.failure("任务承诺校验遇到未知订单类型。")
		var order := raw_order as TwiglingWorkOrder
		if bool(order.call("is_in_cleanup_phase")) and order.assigned_twigling_id.is_empty():
			return SystemResult.failure("结束清包阶段的订单必须继续持有原执行者。")
		commitments[order.request_id] = commitments.get(order.request_id, 0) \
			+ int(order.call("get_unfinished_commitment_amount"))
	for raw_request: RefCounted in requests.values():
		if not raw_request is TwiglingTransferRequest and not raw_request is TwiglingHarvestRequest \
			and not raw_request is TwiglingCraftRequest:
			return SystemResult.failure("任务承诺校验遇到未知需求类型。")
		var request := raw_request as TwiglingWorkRequest
		if request.mode != TwiglingWorkRequest.Mode.ONE_SHOT:
			continue
		var total := int(request.call("get_completed_amount")) + int(commitments.get(request.request_id, 0))
		var allowed_overshoot := _get_allowed_commitment_overshoot(request)
		if total > int(request.call("get_target_amount")) + allowed_overshoot:
			return SystemResult.failure("一次性需求已完成量与活动未完成承诺超过目标总量。")
	return SystemResult.success()


# 返回具体一次性需求是否已经达到自己的领域目标；长期需求永不由该查询自动完成。
# request：当前具体需求。
func _is_request_target_reached(request: RefCounted) -> bool:
	if request is TwiglingTransferRequest:
		var transfer_request := request as TwiglingTransferRequest
		return transfer_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT \
			and transfer_request.get_completed_amount() >= transfer_request.get_target_amount()
	if request is TwiglingHarvestRequest:
		var harvest_request := request as TwiglingHarvestRequest
		return harvest_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT \
			and harvest_request.get_completed_amount() >= harvest_request.get_target_amount()
	if request is TwiglingCraftRequest:
		var craft_request := request as TwiglingCraftRequest
		return craft_request.mode == TwiglingWorkRequest.Mode.ONE_SHOT \
			and craft_request.get_completed_amount() >= craft_request.get_target_amount()
	return false


# 验证一条 handoff 三元组及其来源订单、目标需求和执行者关系。
# raw_handoff/requests/orders/seen_twiglings：候选值和本次唯一性集合。
func _validate_saved_handoff(
	raw_handoff: Variant,
	requests: Dictionary,
	orders: Dictionary,
	seen_twiglings: Dictionary[StringName, bool]
) -> SystemResult:
	if not raw_handoff is Dictionary:
		return SystemResult.failure("小人任务 handoff 必须是 Dictionary。")
	var handoff := raw_handoff as Dictionary
	if not TwiglingWorkRequest.has_exact_keys(handoff, ["twigling_id", "from_order_id", "to_request_id"]):
		return SystemResult.failure("小人任务 handoff 字段无效。")
	for key: String in ["twigling_id", "from_order_id", "to_request_id"]:
		if not handoff[key] is String or String(handoff[key]).is_empty():
			return SystemResult.failure("小人任务 handoff 包含空身份。")
	var twigling_id := StringName(handoff["twigling_id"])
	var source_order := orders.get(StringName(handoff["from_order_id"])) as TwiglingTransferOrder
	var target_request := requests.get(StringName(handoff["to_request_id"])) as TwiglingTransferRequest
	if seen_twiglings.has(twigling_id):
		return SystemResult.failure("一只小人最多保存一条 handoff。")
	if not is_instance_valid(source_order) or source_order.assigned_twigling_id != twigling_id:
		return SystemResult.failure("handoff 来源订单与小人归属不一致。")
	var source_request := requests.get(source_order.request_id) as TwiglingTransferRequest
	if not is_instance_valid(source_request) or source_request.mode != TwiglingWorkRequest.Mode.STANDING:
		return SystemResult.failure("handoff 来源必须是长期需求订单。")
	if not is_instance_valid(target_request) or target_request.mode != TwiglingWorkRequest.Mode.ONE_SHOT:
		return SystemResult.failure("handoff 目标必须是一次性需求。")
	if target_request.lifecycle != TwiglingWorkRequest.Lifecycle.ACTIVE:
		return SystemResult.failure("handoff 目标需求必须仍处于 ACTIVE。")
	if source_order.cargo_amount <= 0:
		return SystemResult.failure("搬运 handoff 来源订单必须已经携货。")
	seen_twiglings[twigling_id] = true
	return SystemResult.success()


# 嫩枝异常退出时安全终结其订单；Main 销毁期间不做业务恢复。
# twigling_id：即将退出的稳定 ID。
func _on_twigling_exiting(twigling_id: StringName) -> void:
	_finalize_twigling_exit.call_deferred(twigling_id)


# 延迟区分区域旅行重挂和真正退出；只有真正退出才安全终结订单。
# twigling_id：准备确认生命周期结果的稳定小人 ID。
func _finalize_twigling_exit(twigling_id: StringName) -> void:
	var current := twigling_roster_ctrl.get_twigling(twigling_id)
	if is_instance_valid(current) and current.is_inside_tree():
		_connected_twigling_ids.erase(twigling_id)
		_connect_twigling(current)
		return
	_connected_twigling_ids.erase(twigling_id)
	if _shutting_down:
		return
	var order_id := get_twigling_order_id(twigling_id)
	var order := get_order(order_id) as TwiglingWorkOrder
	if not is_instance_valid(order):
		return
	if begin_order_transaction(order_id):
		if order is TwiglingTransferOrder:
			transfer_work_ctrl.request_cancel_order(order as TwiglingTransferOrder)
		elif order is TwiglingHarvestOrder:
			harvest_work_ctrl.request_cancel_order(order as TwiglingHarvestOrder)
		elif order is TwiglingCraftOrder:
			craft_work_ctrl.request_cancel_order(order as TwiglingCraftOrder)
		end_order_transaction()


# 区域恢复 active 后重试订单并重新评估需求；停用时只保留领域状态。
# active：区域最终状态；_region_id：所属区域 ID。
func _on_region_active_changed(active: bool, _region_id: StringName) -> void:
	_inactive_accumulator = 0.0
	if active:
		mark_all_requests_dirty()


# 区域入口索引变化后重新评估等待路线和跨区域候选。
# 形参：无。
func _on_region_routes_changed() -> void:
	mark_all_requests_dirty()


# 区域导航 revision 变化后重新评估等待订单和可达执行者。
# _revision：新网格版本；_region_id：所属区域 ID。
func _on_navigation_grid_changed(_revision: int, _region_id: StringName) -> void:
	mark_all_requests_dirty()


# 容器物品变化只标记需求 dirty，不在同步信号栈中创建订单。
# 前三个参数来自 ItemContainerComp；request_id：所属需求。
func _on_dependency_item_changed(_item_id: int, _previous: int, _current: int, request_id: StringName) -> void:
	mark_request_dirty(request_id)


# 容器槽位变化只标记需求 dirty。
# 前两个参数来自 ItemContainerComp；request_id：所属需求。
func _on_dependency_slot_changed(_previous: int, _current: int, request_id: StringName) -> void:
	mark_request_dirty(request_id)


# 设施等级变化只标记需求 dirty。
# 前两个参数来自 FacilityComp；request_id：所属需求。
func _on_dependency_level_changed(_previous: int, _current: int, request_id: StringName) -> void:
	mark_request_dirty(request_id)


# 设施交互可用性变化只标记需求 dirty。
# request_id：所属需求。
func _on_dependency_availability_changed(request_id: StringName) -> void:
	mark_request_dirty(request_id)


# 资源类型可用性变化只唤醒匹配来源区域和类型的采集需求。
func _on_resource_availability_changed(resource_point_id: int, region_id: StringName) -> void:
	for raw_request: RefCounted in get_active_requests():
		var request := raw_request as TwiglingHarvestRequest
		if is_instance_valid(request) and request.source_region_id == region_id \
			and request.resource_point_id == resource_point_id:
			mark_request_dirty(request.request_id)


# 构造搬运需求及其活动订单派生状态的只读字典快照。
# request：内部索引中的当前搬运需求。
func _build_transfer_request_snapshot(request: TwiglingTransferRequest) -> Dictionary:
	var snapshot := request.get_save_data().duplicate(true)
	var active_order_count := 0
	var pending_order_count := 0
	var waiting_reason := TwiglingTransferOrder.WaitReason.NONE
	for order: TwiglingTransferOrder in get_orders():
		if order.request_id != request.request_id:
			continue
		active_order_count += 1
		if order.status == TwiglingWorkOrder.Status.PENDING:
			pending_order_count += 1
		elif order.status == TwiglingWorkOrder.Status.WAITING and waiting_reason == TwiglingTransferOrder.WaitReason.NONE:
			waiting_reason = order.wait_reason
	var blocked := waiting_reason != TwiglingTransferOrder.WaitReason.NONE
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.ACTIVE and active_order_count == 0:
		blocked = transfer_work_ctrl.calculate_assignable_amount(request, get_orders()) <= 0
	snapshot["active_order_count"] = active_order_count
	snapshot["pending_order_count"] = pending_order_count
	snapshot["blocked"] = blocked
	snapshot["waiting_reason"] = waiting_reason
	return snapshot


# 构造采集需求及其活动订单派生状态的只读字典快照。
func _build_harvest_request_snapshot(request: TwiglingHarvestRequest) -> Dictionary:
	var snapshot := request.get_save_data().duplicate(true)
	var active_order_count := 0
	var pending_order_count := 0
	var waiting_reason := TwiglingHarvestOrder.WaitReason.NONE
	for order: TwiglingHarvestOrder in get_harvest_orders():
		if order.request_id != request.request_id:
			continue
		active_order_count += 1
		if order.status == TwiglingWorkOrder.Status.PENDING:
			pending_order_count += 1
		elif order.status == TwiglingWorkOrder.Status.WAITING and waiting_reason == TwiglingHarvestOrder.WaitReason.NONE:
			waiting_reason = order.wait_reason
	var blocked := waiting_reason != TwiglingHarvestOrder.WaitReason.NONE
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.ACTIVE and active_order_count == 0:
		blocked = harvest_work_ctrl.calculate_assignable_progress(request, get_active_orders()) <= 0
	snapshot["active_order_count"] = active_order_count
	snapshot["pending_order_count"] = pending_order_count
	snapshot["blocked"] = blocked
	snapshot["waiting_reason"] = waiting_reason
	return snapshot


# 构造制作需求及其活动订单派生状态的只读字典快照。
# request：当前活动制作需求。
func _build_craft_request_snapshot(request: TwiglingCraftRequest) -> Dictionary:
	var snapshot := request.get_save_data().duplicate(true)
	var active_order_count := 0
	var pending_order_count := 0
	var waiting_reason := TwiglingCraftOrder.WaitReason.NONE
	for order: TwiglingCraftOrder in get_craft_orders():
		if order.request_id != request.request_id:
			continue
		active_order_count += 1
		if order.status == TwiglingWorkOrder.Status.PENDING:
			pending_order_count += 1
		elif order.status == TwiglingWorkOrder.Status.WAITING \
			and waiting_reason == TwiglingCraftOrder.WaitReason.NONE:
			waiting_reason = order.wait_reason
	var blocked := waiting_reason != TwiglingCraftOrder.WaitReason.NONE
	if request.lifecycle == TwiglingWorkRequest.Lifecycle.ACTIVE and active_order_count == 0:
		blocked = craft_work_ctrl.calculate_assignable_amount(request, get_craft_orders()) <= 0
	snapshot["active_order_count"] = active_order_count
	snapshot["pending_order_count"] = pending_order_count
	snapshot["blocked"] = blocked
	snapshot["waiting_reason"] = waiting_reason
	return snapshot


func _validate_request_domain(request: TwiglingWorkRequest) -> SystemResult:
	if request is TwiglingTransferRequest:
		return transfer_work_ctrl.validate_request_endpoints(request as TwiglingTransferRequest)
	if request is TwiglingHarvestRequest:
		return harvest_work_ctrl.validate_request(request as TwiglingHarvestRequest)
	if request is TwiglingCraftRequest:
		return craft_work_ctrl.validate_request(request as TwiglingCraftRequest)
	return SystemResult.failure("当前不支持该工作需求类型。")


func _validate_saved_request_domain(request: TwiglingWorkRequest, regions_save_data: Dictionary) -> SystemResult:
	if regions_save_data.is_empty() or request is TwiglingTransferRequest or request is TwiglingCraftRequest:
		return _validate_request_domain(request)
	if not request is TwiglingHarvestRequest:
		return SystemResult.failure("当前不支持该工作需求类型。")
	var harvest_request := request as TwiglingHarvestRequest
	var region_value: Variant = regions_save_data.get(String(harvest_request.source_region_id))
	if not region_value is Dictionary or not (region_value as Dictionary).get("resources") is Dictionary:
		return SystemResult.failure("采集来源区域不在候选存档中。")
	return transfer_work_ctrl.validate_endpoint_candidate(
		harvest_request.destination_selector, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)


func _validate_request_update_domain(current: TwiglingWorkRequest, replacement: TwiglingWorkRequest) -> SystemResult:
	if replacement is TwiglingTransferRequest and current is TwiglingTransferRequest:
		var current_transfer := current as TwiglingTransferRequest
		var next_transfer := replacement as TwiglingTransferRequest
		if next_transfer.source_selector != current_transfer.source_selector:
			var source_validation: SystemResult = transfer_work_ctrl.validate_transfer_request_endpoint_candidate(
				next_transfer.source_selector, TwiglingTransferWorkCtrl.EndpointAccess.PICKUP
			)
			if not source_validation.succeeded:
				return source_validation
		if next_transfer.destination_selector != current_transfer.destination_selector:
			return transfer_work_ctrl.validate_transfer_request_endpoint_candidate(
				next_transfer.destination_selector, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
			)
		return SystemResult.success()
	if replacement is TwiglingHarvestRequest and current is TwiglingHarvestRequest:
		var current_harvest := current as TwiglingHarvestRequest
		var next_harvest := replacement as TwiglingHarvestRequest
		if next_harvest.source_region_id != current_harvest.source_region_id \
			or next_harvest.resource_point_id != current_harvest.resource_point_id \
			or next_harvest.progress_item_id != current_harvest.progress_item_id:
			var config_validation: SystemResult = harvest_work_ctrl.validate_request(next_harvest)
			if not config_validation.succeeded:
				return config_validation
		if next_harvest.destination_selector != current_harvest.destination_selector:
			return transfer_work_ctrl.validate_endpoint_candidate(
				next_harvest.destination_selector, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
			)
		return SystemResult.success()
	if replacement is TwiglingCraftRequest and current is TwiglingCraftRequest:
		return craft_work_ctrl.validate_request(replacement as TwiglingCraftRequest)
	return SystemResult.failure("工作需求具体类型不匹配。")


func _parse_request_save_data(data: Dictionary) -> SystemResult:
	if not TwiglingWorkRequest._is_enum_value(data.get("order_kind"), TwiglingWorkOrder.OrderKind.size()):
		return SystemResult.failure("工作需求存档缺少合法订单种类。")
	match int(data["order_kind"]):
		TwiglingWorkOrder.OrderKind.TRANSFER:
			return TwiglingTransferRequest.from_save_data(data)
		TwiglingWorkOrder.OrderKind.HARVEST:
			return TwiglingHarvestRequest.from_save_data(data)
		TwiglingWorkOrder.OrderKind.CRAFT:
			return TwiglingCraftRequest.from_save_data(data)
	return SystemResult.failure("当前不支持该工作需求存档类型。")


func _parse_order_save_data(data: Dictionary) -> SystemResult:
	if not TwiglingWorkRequest._is_enum_value(data.get("order_kind"), TwiglingWorkOrder.OrderKind.size()):
		return SystemResult.failure("工作订单存档缺少合法订单种类。")
	match int(data["order_kind"]):
		TwiglingWorkOrder.OrderKind.TRANSFER:
			return TwiglingTransferOrder.from_save_data(data)
		TwiglingWorkOrder.OrderKind.HARVEST:
			return TwiglingHarvestOrder.from_save_data(data)
		TwiglingWorkOrder.OrderKind.CRAFT:
			return TwiglingCraftOrder.from_save_data(data)
	return SystemResult.failure("当前不支持该工作订单存档类型。")


func _get_progress_item_id(request: TwiglingWorkRequest) -> int:
	if request is TwiglingTransferRequest:
		return (request as TwiglingTransferRequest).item_id
	if request is TwiglingHarvestRequest:
		return (request as TwiglingHarvestRequest).progress_item_id
	if request is TwiglingCraftRequest:
		return (request as TwiglingCraftRequest).target_item_id
	return 0


func _calculate_assignable_amount(request: TwiglingWorkRequest, exclude_order_id: StringName) -> int:
	if request is TwiglingTransferRequest:
		return transfer_work_ctrl.calculate_assignable_amount(request, get_orders(), exclude_order_id)
	if request is TwiglingHarvestRequest:
		var filtered: Array[RefCounted] = []
		for order: RefCounted in get_active_orders():
			if StringName(order.get("order_id")) != exclude_order_id:
				filtered.append(order)
		return harvest_work_ctrl.calculate_assignable_progress(request, filtered)
	if request is TwiglingCraftRequest:
		var filtered: Array[TwiglingCraftOrder] = []
		for craft_order: TwiglingCraftOrder in get_craft_orders():
			if craft_order.order_id != exclude_order_id:
				filtered.append(craft_order)
		return craft_work_ctrl.calculate_assignable_amount(request, filtered)
	return 0


func _claim_and_start_order(order: TwiglingWorkOrder) -> SystemResult:
	if order is TwiglingTransferOrder:
		var result: SystemResult = transfer_work_ctrl.claim_order_work_point(order)
		return transfer_work_ctrl.start_order_navigation(order) if result.succeeded else result
	if order is TwiglingHarvestOrder:
		var result: SystemResult = harvest_work_ctrl.claim_order_work_point(order)
		return harvest_work_ctrl.start_order_navigation(order) if result.succeeded else result
	if order is TwiglingCraftOrder:
		var result: SystemResult = craft_work_ctrl.claim_order_work_point(order)
		return craft_work_ctrl.start_order_navigation(order) if result.succeeded else result
	return SystemResult.failure("当前不支持该工作订单类型。")


func _can_assign_order(order: TwiglingWorkOrder, twigling: TwiglingCtrl) -> SystemResult:
	if order is TwiglingTransferOrder:
		return transfer_work_ctrl.can_assign_order(order, twigling)
	if order is TwiglingHarvestOrder:
		return harvest_work_ctrl.can_assign_order(order, twigling)
	if order is TwiglingCraftOrder:
		return craft_work_ctrl.can_assign_order(order, twigling)
	return SystemResult.failure("当前不支持该工作订单类型。")


func _clear_order_runtime(order: TwiglingWorkOrder) -> void:
	if order is TwiglingTransferOrder:
		transfer_work_ctrl.clear_order_runtime(order.order_id)
	elif order is TwiglingHarvestOrder:
		harvest_work_ctrl.clear_order_runtime(order.order_id)
	elif order is TwiglingCraftOrder:
		craft_work_ctrl.clear_order_runtime(order.order_id)


func _has_order_work_point_ticket(order: TwiglingWorkOrder) -> bool:
	if order is TwiglingTransferOrder:
		return transfer_work_ctrl.has_order_work_point_ticket(order.order_id)
	if order is TwiglingHarvestOrder:
		return harvest_work_ctrl.has_order_work_point_ticket(order.order_id)
	if order is TwiglingCraftOrder:
		return craft_work_ctrl.has_order_work_point_ticket(order.order_id)
	return false


func _validate_saved_order_actor(order: TwiglingWorkOrder, twigling_save_data: Dictionary = {}) -> SystemResult:
	if order is TwiglingTransferOrder:
		return transfer_work_ctrl.validate_saved_order_actor(order, twigling_save_data)
	if order is TwiglingHarvestOrder:
		return harvest_work_ctrl.validate_saved_order_actor(order, twigling_save_data)
	if order is TwiglingCraftOrder:
		return craft_work_ctrl.validate_saved_order_actor(order, twigling_save_data)
	return SystemResult.failure("当前不支持该工作订单类型。")


func _get_allowed_commitment_overshoot(request: TwiglingWorkRequest) -> int:
	if request is TwiglingHarvestRequest:
		var harvest_request := request as TwiglingHarvestRequest
		var info := ConfigDb.resource_point.get_point(harvest_request.resource_point_id)
		var outputs := HarvestRound.build_output_snapshot(info.outputs) if info != null else []
		return maxi(_count_stack_item(outputs, harvest_request.progress_item_id) - 1, 0)
	if request is TwiglingCraftRequest:
		return craft_work_ctrl.get_maximum_cycle_overshoot(request)
	return 0


func _count_stack_item(stacks: Array[ItemStack], item_id: int) -> int:
	var amount := 0
	for stack: ItemStack in stacks:
		if stack.item_id == item_id:
			amount += stack.amount
	return amount


# 需求变化后合并安排高层查询刷新。
# _request_id：发生变化的需求 ID。
func _on_domain_request_changed(_request_id: StringName) -> void:
	_queue_requests_changed()


# 需求终结后合并安排高层查询刷新。
# _request_id/cancelled：已经终结的需求身份和结果。
func _on_domain_request_finished(_request_id: StringName, _cancelled: bool) -> void:
	_queue_requests_changed()


# 订单派生显示状态变化后合并安排高层查询刷新。
# _order_id：发生变化的订单 ID。
func _on_domain_order_changed(_order_id: StringName) -> void:
	_queue_requests_changed()


# 订单终结后合并安排高层查询刷新。
# _order_id/_outcome：已经终结的订单身份和结果。
func _on_domain_order_finished(_order_id: StringName, _outcome: int) -> void:
	_queue_requests_changed()


# 同帧合并底层需求和订单信号，避免查询消费者观察半提交状态。
# 形参：无。
func _queue_requests_changed() -> void:
	if _restoring or _shutting_down or _requests_changed_scheduled:
		return
	_requests_changed_scheduled = true
	_emit_requests_changed.call_deferred()


# 在领域锁释放后发送唯一高层刷新；事务仍忙时继续等待下一帧。
# 形参：无。
func _emit_requests_changed() -> void:
	if not _requests_changed_scheduled:
		return
	if _restoring or _shutting_down:
		_requests_changed_scheduled = false
		return
	if _transaction_locked:
		_emit_requests_changed.call_deferred()
		return
	_requests_changed_scheduled = false
	requests_changed.emit()


# 合并安排一次 deferred dirty pass。
# 形参：无。
func _schedule_dirty_pass() -> void:
	if _restoring or _shutting_down or _dirty_pass_scheduled:
		return
	_dirty_pass_scheduled = true
	_flush_dirty_requests.call_deferred()


# 构造下一个无固定宽度的稳定需求 ID。
# index：正数 allocator 值。
func _build_request_id(index: int) -> StringName:
	return StringName("%s%d" % [REQUEST_ID_PREFIX, index])


# 构造下一个无固定宽度的稳定订单 ID。
# index：正数 allocator 值。
func _build_order_id(index: int) -> StringName:
	return StringName("%s%d" % [ORDER_ID_PREFIX, index])


# 解析无前导零、无固定宽度的稳定 ID；非法返回 -1。
# stable_id：候选 ID；prefix：需求或订单命名空间前缀。
func _parse_stable_index(stable_id: StringName, prefix: String) -> int:
	var text := String(stable_id)
	if not text.begins_with(prefix):
		return -1
	var suffix := text.trim_prefix(prefix)
	if suffix.is_empty() or not suffix.is_valid_int():
		return -1
	var index := int(suffix)
	return index if index > 0 and "%s%d" % [prefix, index] == text else -1


# 判断存档值是否为大于零的有限整数。
# value：候选 JSON 数值。
func _is_saved_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0
