extends Node
class_name TwiglingHarvestWorkCtrl

# 小人采集执行器：负责资源选择、导航、WorkPoint、采集轮、交付和掉落。

@export var region_host_ctrl: RegionHostCtrl = null
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null
@export var transfer_work_ctrl: TwiglingTransferWorkCtrl = null

var _order_work_points: Dictionary[StringName, WorkPointComp] = {}
var _rounds: Dictionary[StringName, HarvestRound] = {}
var _target_reservations: Dictionary[StringName, Array] = {}
var _connected_twigling_ids: Dictionary[StringName, bool] = {}
var _shutting_down: bool = false


func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "TwiglingHarvestWorkCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "TwiglingHarvestWorkCtrl：缺少 TwiglingRosterCtrl。")
	assert(is_instance_valid(transfer_work_ctrl), "TwiglingHarvestWorkCtrl：缺少 TwiglingTransferWorkCtrl。")
	twigling_roster_ctrl.twigling_created.connect(_on_twigling_created)
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		bind_twigling(twigling)


func _exit_tree() -> void:
	_shutting_down = true
	for order_id: StringName in _rounds.keys():
		var round := _rounds[order_id] as HarvestRound
		if is_instance_valid(round):
			round.cancel("采集执行器退出。")
	for order_id: StringName in _order_work_points.keys():
		clear_order_runtime(order_id)


# 当前区域的采集轮由执行器逐帧推进；非当前区域由 TaskCtrl 固定步推进。
func _process(delta: float) -> void:
	if delta <= 0.0 or _shutting_down:
		return
	var order_ids: Array[StringName] = []
	order_ids.assign(_rounds.keys())
	order_ids.sort()
	for order_id: StringName in order_ids:
		var order := _get_task_ctrl().get_order(order_id) as TwiglingHarvestOrder
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id) if order != null else null
		if not is_instance_valid(twigling) or not twigling.is_high_fidelity_active():
			continue
		advance_harvest_round(order, delta)


# 验证采集需求的来源区域、资源配置和目标存储权限。
func validate_request(request: TwiglingHarvestRequest) -> SystemResult:
	if not is_instance_valid(request):
		return SystemResult.failure("采集需求无效。")
	var request_validation := request.validate_request(not request.request_id.is_empty())
	if not request_validation.succeeded:
		return request_validation
	var region := region_host_ctrl.get_registered_region(request.source_region_id)
	if not is_instance_valid(region) or not region.region_resource_ctrl.is_initialized():
		return SystemResult.failure("采集来源区域尚未访问并初始化。")
	var endpoint := transfer_work_ctrl.resolve_endpoint(
		request.destination_selector, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	return endpoint if not endpoint.succeeded else SystemResult.success("采集需求有效。")


# 计算该需求还能生成多少计数物品承诺；返回零表示当前不应生成订单。
func calculate_assignable_progress(request: TwiglingHarvestRequest, orders: Array[RefCounted]) -> int:
	if not is_instance_valid(request):
		return 0
	var outputs := HarvestRound.build_output_snapshot(ConfigDb.resource_point.get_point(request.resource_point_id).outputs)
	var round_amount := _count_item(outputs, request.progress_item_id)
	if round_amount <= 0:
		return 0
	var committed := 0
	for raw_order: RefCounted in orders:
		var order := raw_order as TwiglingHarvestOrder
		if is_instance_valid(order) and order.request_id == request.request_id:
			committed += order.get_unfinished_commitment_amount()
	if request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		return round_amount if request.requested_amount - request.delivered_amount - committed > 0 else 0
	var endpoint := transfer_work_ctrl.resolve_endpoint(
		request.destination_selector, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	if not endpoint.succeeded:
		return 0
	var binder := endpoint.changes["binder"] as FacilityStorageBinder
	var current := binder.container.get_amount(request.progress_item_id)
	return round_amount if request.maintain_amount - current - committed > 0 else 0


# 无副作用检查候选小人能否到达至少一个匹配资源实例。
func can_assign_order(order: TwiglingHarvestOrder, twigling: TwiglingCtrl) -> SystemResult:
	if not is_instance_valid(order) or not is_instance_valid(twigling):
		return SystemResult.failure("采集订单或候选小人无效。")
	var selected := _select_resource(order, twigling)
	if not selected.succeeded:
		return selected
	return SystemResult.success("候选小人可以执行采集订单。", {"distance": selected.changes["distance"]})


# 验证订单执行者工种和 Inventory 与阶段、cargo 一致。
func validate_saved_order_actor(order: TwiglingHarvestOrder, twigling_save_data: Dictionary = {}) -> SystemResult:
	if not twigling_save_data.is_empty():
		var units := twigling_save_data.get("units") as Dictionary
		if units == null or not units.get(String(order.assigned_twigling_id)) is Dictionary:
			return SystemResult.failure("采集订单执行者不在候选嫩枝名册中。")
		var unit := units[String(order.assigned_twigling_id)] as Dictionary
		if not unit.get("inventory_slots") is Array:
			return SystemResult.failure("采集订单执行者 Inventory 存档无效。")
		return _validate_inventory_amounts(order, _sum_saved_inventory(unit["inventory_slots"] as Array))
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or twigling.get_work_kind() != GlobalConfig.WorkKind.GATHER:
		return SystemResult.failure("采集订单执行者不存在或工种不符。")
	return _validate_inventory_amounts(order, _get_runtime_inventory_amounts(twigling.inventory))


# 验证运行时采集预留、目标容量预留和 WorkPoint 票据没有孤立状态。
func validate_order_reservations(orders: Array[TwiglingHarvestOrder]) -> SystemResult:
	for order: TwiglingHarvestOrder in orders:
		if order.status == TwiglingWorkOrder.Status.PENDING:
			if has_order_work_point_ticket(order.order_id) or _rounds.has(order.order_id):
				return SystemResult.failure("PENDING 采集订单持有运行时预留。")
			continue
		if order.phase == TwiglingHarvestOrder.Phase.HARVESTING:
			var resource_point := _get_order_resource(order)
			var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
			if not is_instance_valid(resource_point) or not resource_point.has_reservation(twigling):
				return SystemResult.failure("HARVESTING 订单缺少资源预留。")
			if not _rounds.has(order.order_id) or not _target_reservations.has(order.order_id):
				return SystemResult.failure("HARVESTING 订单缺少采集轮或目标容量预留。")
		elif order.phase == TwiglingHarvestOrder.Phase.TO_TARGET \
			and not _target_reservations.has(order.order_id):
			return SystemResult.failure("携货采集订单缺少目标容量预留。")
	return SystemResult.success()


# 返回订单当前是否持有任一来源或目标 WorkPoint 软票。
func has_order_work_point_ticket(order_id: StringName) -> bool:
	return _order_work_points.has(order_id)


# 为订单选择稳定资源实例并原子取得来源 WorkPoint 软票。
func claim_order_work_point(order: TwiglingHarvestOrder) -> SystemResult:
	if not is_instance_valid(order) or order.assigned_twigling_id.is_empty():
		return SystemResult.failure("采集订单缺少执行者。")
	if _order_work_points.has(order.order_id):
		return SystemResult.success("采集订单已经持有 WorkPoint 软票。")
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var selected := _select_resource(order, twigling)
	if not selected.succeeded:
		return selected
	var resource_point := selected.changes["resource_point"] as ResourcePointComp
	var work_point := resource_point.get_work_point()
	var queued := work_point.try_enqueue(order.order_id)
	if not queued.succeeded:
		return queued
	order.selected_resource_instance_id = resource_point.instance_id
	_order_work_points[order.order_id] = work_point
	return SystemResult.success("采集订单已经取得来源 WorkPoint 软票。")


# 启动当前阶段的本地导航或正式区域旅行。
func start_order_navigation(order: TwiglingHarvestOrder) -> SystemResult:
	if not is_instance_valid(order) or order.assigned_twigling_id.is_empty():
		return SystemResult.failure("采集订单缺少执行者。")
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		return SystemResult.failure("采集订单执行者不存在。")
	var target_result := _resolve_phase_target(order)
	if not target_result.succeeded:
		return target_result
	var target := target_result.changes["target"] as Node2D
	var target_region := target_result.changes["region"] as RegionCtrl
	if twigling.get_region_ctrl() != target_region:
		var route: Array[TravelComp] = region_host_ctrl.get_region_route(twigling.get_region_id(), target_region.region_id)
		if route.is_empty():
			return SystemResult.failure("采集订单没有可用区域路线。", {"reason": &"REGION_ROUTE_BLOCKED"})
		var passage := route[0].get_interactable() as InteractableComp
		if not is_instance_valid(passage):
			return SystemResult.failure("采集订单区域路线入口无效。", {"reason": &"REGION_ROUTE_BLOCKED"})
		var travel := twigling.nav_ctrl.try_travel_via(passage)
		return travel if travel.succeeded else SystemResult.failure(travel.message, {"reason": &"TRAVEL_BUSY"})
	var navigation := twigling.nav_ctrl.try_navigate_to(target)
	return navigation if navigation.succeeded else SystemResult.failure(navigation.message, {"reason": &"NO_PATH"})


# 推进非当前区域订单；HARVESTING 只推进 HarvestRound，其余阶段推进真实导航。
func advance_inactive_order(order: TwiglingHarvestOrder, step_seconds: float) -> SystemResult:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.ACTIVE:
		return SystemResult.success("当前采集订单不需要 inactive 推进。")
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or twigling.is_high_fidelity_active():
		return SystemResult.success("当前采集订单不属于 inactive 区域。")
	if order.phase == TwiglingHarvestOrder.Phase.HARVESTING:
		advance_harvest_round(order, step_seconds)
		return SystemResult.success("inactive 采集轮已经推进。")
	if not twigling.nav_ctrl.is_navigating():
		var restart := start_order_navigation(order)
		if not restart.succeeded:
			return restart
	return twigling.nav_ctrl.advance_inactive_step(step_seconds)


# 推进并在计时结束时提交完整产物包。
func advance_harvest_round(order: TwiglingHarvestOrder, delta: float) -> void:
	var round := _rounds.get(order.order_id) as HarvestRound
	if not is_instance_valid(round) or not round.advance(delta):
		if is_instance_valid(round):
			order.round_remaining_time = round.remaining_time
		return
	var task_ctrl := _get_task_ctrl()
	if not task_ctrl.begin_order_transaction(order.order_id):
		return
	var result := round.try_complete(_commit_round_outputs.bind(order))
	if result.succeeded:
		_clear_progress_view(order.assigned_twigling_id)
		order.cargo_manifest = _copy_stacks(order.output_snapshot)
		order.round_remaining_time = 0.0
		_rounds.erase(order.order_id)
		_release_order_work_point(order.order_id)
		if _should_drop_after_round(order):
			_start_drop_flow(order)
		else:
			order.phase = TwiglingHarvestOrder.Phase.TO_TARGET
			order.status = TwiglingWorkOrder.Status.ACTIVE
			order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
			var navigation := _claim_target_and_navigate(order)
			if not navigation.succeeded:
				task_ctrl.set_harvest_order_waiting(order, _wait_reason_from_result(navigation))
	else:
		task_ctrl.set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.INVENTORY_FULL)
	if task_ctrl.is_transaction_locked():
		task_ctrl.end_order_transaction()


# 安全停止订单；已开始的采集轮必须完成，携货订单转入掉落清包。
func request_cancel_order(order: TwiglingHarvestOrder) -> void:
	if not is_instance_valid(order):
		return
	if order.phase == TwiglingHarvestOrder.Phase.HARVESTING:
		return
	if not order.cargo_manifest.is_empty():
		_start_drop_flow(order)
		return
	_get_task_ctrl().release_harvest_order(order, TwiglingWorkOrder.Status.CANCELLED)


# 重试等待订单，不改变仍然不满足的真实状态。
func resume_waiting_order(order: TwiglingHarvestOrder) -> void:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.WAITING:
		return
	if order.phase == TwiglingHarvestOrder.Phase.HARVESTING:
		order.status = TwiglingWorkOrder.Status.ACTIVE
		order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
		return
	if order.phase == TwiglingHarvestOrder.Phase.DROP_CARGO:
		_drop_order_cargo(order)
		return
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
	var result := start_order_navigation(order)
	if not result.succeeded:
		_get_task_ctrl().set_harvest_order_waiting(order, _wait_reason_from_result(result))


# 恢复活动订单的软票、资源预留、目标容量预留和采集轮。
func restore_order_runtime(order: TwiglingHarvestOrder) -> SystemResult:
	if not is_instance_valid(order) or order.status == TwiglingWorkOrder.Status.PENDING:
		return SystemResult.success()
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		return SystemResult.failure("采集订单恢复时执行者不存在。")
	if order.phase in [TwiglingHarvestOrder.Phase.TO_SOURCE, TwiglingHarvestOrder.Phase.HARVESTING]:
		var resource_point := _get_order_resource(order)
		if not is_instance_valid(resource_point) or not is_instance_valid(resource_point.get_work_point()):
			return SystemResult.failure("采集订单恢复时资源实例不存在。")
		var queued := resource_point.get_work_point().try_enqueue(order.order_id)
		if not queued.succeeded:
			return queued
		_order_work_points[order.order_id] = resource_point.get_work_point()
		if order.phase == TwiglingHarvestOrder.Phase.HARVESTING:
			var access := _restore_harvesting_runtime(order, twigling, resource_point)
			if not access.succeeded:
				return access
	elif order.phase == TwiglingHarvestOrder.Phase.TO_TARGET:
		_target_reservations[order.order_id] = _copy_stacks(order.output_snapshot)
		var target_claim := _claim_target_work_point(order)
		if not target_claim.succeeded:
			return target_claim
	return SystemResult.success("采集订单运行时已经恢复。")


func clear_order_runtime(order_id: StringName) -> void:
	var round := _rounds.get(order_id) as HarvestRound
	if is_instance_valid(round):
		round.cancel("采集订单运行时已清理。")
	_rounds.erase(order_id)
	var order := _get_task_ctrl().get_order(order_id) as TwiglingHarvestOrder
	if is_instance_valid(order):
		_clear_progress_view(order.assigned_twigling_id)
	_target_reservations.erase(order_id)
	_release_order_work_point(order_id)


func bind_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or _connected_twigling_ids.has(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	_connected_twigling_ids[twigling_id] = true
	twigling.nav_ctrl.navigation_completed.connect(_on_navigation_completed.bind(twigling_id))
	twigling.nav_ctrl.navigation_failed.connect(_on_navigation_failed.bind(twigling_id))
	twigling.nav_ctrl.actor_travel_completed.connect(_on_actor_travel_completed.bind(twigling_id))


func _on_twigling_created(twigling: TwiglingCtrl) -> void:
	bind_twigling(twigling)


func _on_navigation_completed(target: Node2D, twigling_id: StringName) -> void:
	if _shutting_down:
		return
	var task_ctrl := _get_task_ctrl()
	var order := task_ctrl.get_order(task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingHarvestOrder
	if not is_instance_valid(order) or not _is_expected_target(order, target):
		return
	if not task_ctrl.begin_order_transaction(order.order_id):
		_on_navigation_completed.call_deferred(target, twigling_id)
		return
	if _prepare_arrived_access(order):
		if order.phase == TwiglingHarvestOrder.Phase.TO_SOURCE:
			_begin_harvest(order)
		elif order.phase == TwiglingHarvestOrder.Phase.TO_TARGET:
			_deliver_order(order)
	if task_ctrl.is_transaction_locked():
		task_ctrl.end_order_transaction()


func _on_navigation_failed(_reason: StringName, twigling_id: StringName) -> void:
	var task_ctrl := _get_task_ctrl()
	var order := task_ctrl.get_order(task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingHarvestOrder
	if not is_instance_valid(order) or not task_ctrl.begin_order_transaction(order.order_id):
		return
	if order.phase == TwiglingHarvestOrder.Phase.TO_SOURCE and order.cargo_manifest.is_empty():
		task_ctrl.release_harvest_order(order, TwiglingHarvestOrder.WaitReason.NO_PATH)
	else:
		task_ctrl.set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.NO_PATH)
	if task_ctrl.is_transaction_locked():
		task_ctrl.end_order_transaction()


func _on_actor_travel_completed(_destination_region: StringName, twigling_id: StringName) -> void:
	var task_ctrl := _get_task_ctrl()
	var order := task_ctrl.get_order(task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingHarvestOrder
	if is_instance_valid(order) and order.status == TwiglingWorkOrder.Status.ACTIVE:
		start_order_navigation.call_deferred(order)


func _select_resource(order: TwiglingHarvestOrder, twigling: TwiglingCtrl) -> SystemResult:
	if not is_instance_valid(twigling):
		return SystemResult.failure("采集订单执行者不存在。")
	var region := region_host_ctrl.get_registered_region(order.source_region_id)
	if not is_instance_valid(region) or not region.region_resource_ctrl.is_initialized():
		return SystemResult.failure("采集来源区域尚未初始化。", {"reason": &"NO_RESOURCE"})
	var candidates: Array[Dictionary] = []
	for resource_point: ResourcePointComp in region.region_resource_ctrl.get_active_resources(order.resource_point_id):
		var work_point := resource_point.get_work_point()
		if not is_instance_valid(work_point) or not work_point.can_enqueue(order.order_id).succeeded:
			continue
		if not resource_point.can_reserve_harvest(twigling).succeeded:
			continue
		var route_distance := _estimate_distance(twigling, region, work_point.get_entry_target())
		if route_distance < 0.0:
			continue
		candidates.append({"resource_point": resource_point, "distance": route_distance})
	if candidates.is_empty():
		return SystemResult.failure("当前没有可用资源实例。", {"reason": &"NO_RESOURCE"})
	candidates.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var left_distance := float(left["distance"])
		var right_distance := float(right["distance"])
		if not is_equal_approx(left_distance, right_distance):
			return left_distance < right_distance
		return String((left["resource_point"] as ResourcePointComp).instance_id) \
			< String((right["resource_point"] as ResourcePointComp).instance_id)
	)
	return SystemResult.success("已经选择采集资源实例。", candidates[0])


func _estimate_distance(twigling: TwiglingCtrl, region: RegionCtrl, target: Node2D) -> float:
	if not is_instance_valid(target):
		return -1.0
	if twigling.get_region_ctrl() != region:
		return 1000000.0 \
			if not region_host_ctrl.get_region_route(twigling.get_region_id(), region.region_id).is_empty() else -1.0
	var path_result := twigling.nav_ctrl.can_navigate_to(target)
	if not path_result.succeeded:
		return -1.0
	var path := path_result.changes.get("path", PackedVector2Array()) as PackedVector2Array
	var distance := 0.0
	var previous := twigling.global_position
	for point: Vector2 in path:
		distance += previous.distance_to(point)
		previous = point
	return distance


func _prepare_arrived_access(order: TwiglingHarvestOrder) -> bool:
	var work_point := _order_work_points.get(order.order_id) as WorkPointComp
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(work_point) or not is_instance_valid(twigling):
		return false
	if not work_point.mark_arrived(order.order_id).succeeded:
		return false
	var access := work_point.try_acquire_access(order.order_id, twigling)
	if not access.succeeded:
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.ACCESS_BUSY)
		return false
	return true


func _begin_harvest(order: TwiglingHarvestOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var resource_point := _get_order_resource(order)
	var target := transfer_work_ctrl.resolve_endpoint(
		order.destination_endpoint, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	if not is_instance_valid(twigling) or not is_instance_valid(resource_point) or not target.succeeded:
		_get_task_ctrl().release_harvest_order(order, TwiglingHarvestOrder.WaitReason.RESOURCE_INVALID)
		return
	var target_container := (target.changes["binder"] as FacilityStorageBinder).container
	if not twigling.inventory.can_add_items(order.output_snapshot):
		_release_order_access(order.order_id)
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.INVENTORY_FULL)
		return
	if not _can_reserve_target(order.order_id, target_container, order.output_snapshot):
		_release_order_access(order.order_id)
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.TARGET_FULL)
		return
	var resource_validation := resource_point.can_reserve_harvest(twigling)
	if not resource_validation.succeeded:
		_get_task_ctrl().release_harvest_order(order, TwiglingHarvestOrder.WaitReason.RESOURCE_INVALID)
		return
	_target_reservations[order.order_id] = _copy_stacks(order.output_snapshot)
	var reserved := resource_point.try_reserve_harvest(twigling)
	if not reserved.succeeded:
		_target_reservations.erase(order.order_id)
		_get_task_ctrl().release_harvest_order(order, TwiglingHarvestOrder.WaitReason.RESOURCE_INVALID)
		return
	var info := ConfigDb.resource_point.get_point(order.resource_point_id)
	var round := HarvestRound.new()
	var restored := round.restore_reserved(resource_point, twigling, order.output_snapshot, info.time_cost, info.time_cost)
	if not restored.succeeded:
		resource_point.cancel_harvest(twigling)
		_target_reservations.erase(order.order_id)
		_get_task_ctrl().release_harvest_order(order, TwiglingHarvestOrder.WaitReason.RESOURCE_INVALID)
		return
	_rounds[order.order_id] = round
	_bind_progress_view(twigling, round)
	order.phase = TwiglingHarvestOrder.Phase.HARVESTING
	order.round_remaining_time = info.time_cost
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
	_get_task_ctrl().notify_harvest_order_changed(order)


func _commit_round_outputs(order: TwiglingHarvestOrder) -> SystemResult:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or not twigling.inventory.try_add_items(order.output_snapshot):
		return SystemResult.failure("小人背包无法接收完整采集产物。")
	var gained_exp := 0
	for output: ItemStack in order.output_snapshot:
		gained_exp += output.amount
	var progression := twigling.try_add_exp(gained_exp)
	if not progression.succeeded:
		GameLog.error(GameLog.COLLECTION, "采集产物已经提交但小人经验结算失败。", {
			"twigling_id": String(twigling.actor_instance_id),
			"order_id": String(order.order_id),
			"reason": progression.message,
		})
	return SystemResult.success("完整采集产物已经写入小人背包。")


func _claim_target_and_navigate(order: TwiglingHarvestOrder) -> SystemResult:
	var claim := _claim_target_work_point(order)
	return start_order_navigation(order) if claim.succeeded else claim


func _claim_target_work_point(order: TwiglingHarvestOrder) -> SystemResult:
	var endpoint := transfer_work_ctrl.resolve_endpoint(
		order.destination_endpoint, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	if not endpoint.succeeded:
		return endpoint
	var work_point := endpoint.changes["work_point"] as WorkPointComp
	var queued := work_point.try_enqueue(order.order_id)
	if not queued.succeeded:
		return queued
	_order_work_points[order.order_id] = work_point
	return SystemResult.success("采集订单已经取得目标 WorkPoint 软票。")


func _deliver_order(order: TwiglingHarvestOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var endpoint := transfer_work_ctrl.resolve_endpoint(
		order.destination_endpoint, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	if not is_instance_valid(twigling) or not endpoint.succeeded:
		_start_drop_flow(order)
		return
	var container := (endpoint.changes["binder"] as FacilityStorageBinder).container
	if not twigling.inventory.can_transfer_items_to(container, order.cargo_manifest):
		_release_order_access(order.order_id)
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.TARGET_FULL)
		return
	if not twigling.inventory.try_transfer_items_to(container, order.cargo_manifest):
		_release_order_access(order.order_id)
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.TARGET_FULL)
		return
	var delivered := _count_item(order.cargo_manifest, order.progress_item_id)
	order.cargo_manifest.clear()
	_target_reservations.erase(order.order_id)
	_release_order_work_point(order.order_id)
	_get_task_ctrl().finish_harvest_order(order, TwiglingWorkOrder.Status.COMPLETED, delivered)


func _start_drop_flow(order: TwiglingHarvestOrder) -> void:
	_release_order_work_point(order.order_id)
	_target_reservations.erase(order.order_id)
	order.phase = TwiglingHarvestOrder.Phase.DROP_CARGO
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingHarvestOrder.WaitReason.NONE
	_drop_order_cargo(order)


func _drop_order_cargo(order: TwiglingHarvestOrder) -> SystemResult:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or order.cargo_manifest.is_empty():
		return SystemResult.failure("采集订单 cargo 无法定位。")
	var region := twigling.get_region_ctrl()
	if not is_instance_valid(region) or not region.region_drop_ctrl.is_runtime_ready():
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.DROP_UNAVAILABLE)
		return SystemResult.failure("当前区域不能接收采集订单 cargo。")
	var plan := region.region_drop_ctrl.build_container_drop_plan(
		twigling.inventory, twigling.global_position, order.cargo_manifest
	)
	if not plan.succeeded or not region.region_drop_ctrl.commit_container_drop_plan(plan.changes):
		_get_task_ctrl().set_harvest_order_waiting(order, TwiglingHarvestOrder.WaitReason.DROP_UNAVAILABLE)
		return SystemResult.failure("采集订单 cargo 掉落提交失败。")
	region.region_drop_ctrl.publish_container_drop_plan(plan.changes)
	order.cargo_manifest.clear()
	_get_task_ctrl().finish_harvest_order(order, TwiglingWorkOrder.Status.CANCELLED, 0)
	return SystemResult.success("采集订单 cargo 已经掉落。")


func _restore_harvesting_runtime(
	order: TwiglingHarvestOrder, twigling: TwiglingCtrl, resource_point: ResourcePointComp
) -> SystemResult:
	var work_point := resource_point.get_work_point()
	work_point.mark_arrived(order.order_id)
	var access := work_point.try_acquire_access(order.order_id, twigling)
	if not access.succeeded:
		return access
	var endpoint := transfer_work_ctrl.resolve_endpoint(
		order.destination_endpoint, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	if not endpoint.succeeded:
		return endpoint
	var container := (endpoint.changes["binder"] as FacilityStorageBinder).container
	if not _can_reserve_target(order.order_id, container, order.output_snapshot):
		return SystemResult.failure("采集订单目标容量预留无法重建。")
	_target_reservations[order.order_id] = _copy_stacks(order.output_snapshot)
	var reserved := resource_point.try_reserve_harvest(twigling)
	if not reserved.succeeded:
		return reserved
	var info := ConfigDb.resource_point.get_point(order.resource_point_id)
	var round := HarvestRound.new()
	var restored := round.restore_reserved(
		resource_point, twigling, order.output_snapshot, info.time_cost, order.round_remaining_time
	)
	if not restored.succeeded:
		resource_point.cancel_harvest(twigling)
		return restored
	_rounds[order.order_id] = round
	_bind_progress_view(twigling, round)
	return SystemResult.success("采集中的订单运行时已经恢复。")


func _resolve_phase_target(order: TwiglingHarvestOrder) -> SystemResult:
	var work_point := _order_work_points.get(order.order_id) as WorkPointComp
	if not is_instance_valid(work_point):
		return SystemResult.failure("采集订单缺少 WorkPoint。", {"reason": &"ACCESS_BUSY"})
	var target := work_point.get_navigation_target(order.order_id)
	if not is_instance_valid(target):
		return SystemResult.failure("采集订单缺少导航目标。", {"reason": &"ACCESS_BUSY"})
	var region: RegionCtrl = null
	if order.phase == TwiglingHarvestOrder.Phase.TO_SOURCE:
		region = region_host_ctrl.get_registered_region(order.source_region_id)
	elif order.phase == TwiglingHarvestOrder.Phase.TO_TARGET:
		var endpoint := transfer_work_ctrl.resolve_endpoint(
			order.destination_endpoint, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
		)
		if not endpoint.succeeded:
			return endpoint
		region = endpoint.changes["region"] as RegionCtrl
	if not is_instance_valid(region):
		return SystemResult.failure("采集订单目标区域无效。", {"reason": &"REGION_ROUTE_BLOCKED"})
	return SystemResult.success("采集订单阶段目标有效。", {"target": target, "region": region})


func _is_expected_target(order: TwiglingHarvestOrder, target: Node2D) -> bool:
	var work_point := _order_work_points.get(order.order_id) as WorkPointComp
	return is_instance_valid(work_point) and work_point.get_navigation_target(order.order_id) == target


func _get_order_resource(order: TwiglingHarvestOrder) -> ResourcePointComp:
	var region := region_host_ctrl.get_registered_region(order.source_region_id)
	return region.region_resource_ctrl.get_resource(order.selected_resource_instance_id) \
		if is_instance_valid(region) else null


func _can_reserve_target(order_id: StringName, container: ItemContainerComp, outputs: Array[ItemStack]) -> bool:
	if not is_instance_valid(container):
		return false
	var combined: Array[ItemStack] = _copy_stacks(outputs)
	for reserved_order_id: StringName in _target_reservations:
		if reserved_order_id == order_id:
			continue
		for raw_stack: Variant in _target_reservations[reserved_order_id]:
			var stack := raw_stack as ItemStack
			combined.append(ItemStack.new(stack.item_id, stack.amount))
	return container.can_add_items(combined)


func _release_order_access(order_id: StringName) -> void:
	var work_point := _order_work_points.get(order_id) as WorkPointComp
	if is_instance_valid(work_point):
		work_point.release_access(order_id)


func _release_order_work_point(order_id: StringName) -> void:
	var work_point := _order_work_points.get(order_id) as WorkPointComp
	if is_instance_valid(work_point):
		work_point.release(order_id)
	_order_work_points.erase(order_id)


func _should_drop_after_round(order: TwiglingHarvestOrder) -> bool:
	var request := _get_task_ctrl().get_request(order.request_id)
	return not is_instance_valid(request) or request.lifecycle in [
		TwiglingWorkRequest.Lifecycle.PAUSING, TwiglingWorkRequest.Lifecycle.CANCELLING
	]


func _wait_reason_from_result(result: SystemResult) -> TwiglingHarvestOrder.WaitReason:
	var reason := result.changes.get("reason", &"") as StringName
	if reason == &"ACCESS_BUSY":
		return TwiglingHarvestOrder.WaitReason.ACCESS_BUSY
	if reason == &"TRAVEL_BUSY":
		return TwiglingHarvestOrder.WaitReason.TRAVEL_BUSY
	if reason == &"REGION_ROUTE_BLOCKED":
		return TwiglingHarvestOrder.WaitReason.REGION_ROUTE_BLOCKED
	return TwiglingHarvestOrder.WaitReason.NO_PATH


func _get_task_ctrl() -> TwiglingTaskCtrl:
	return get_parent() as TwiglingTaskCtrl


func _bind_progress_view(twigling: TwiglingCtrl, round: HarvestRound) -> void:
	var view := twigling.get_node_or_null("HarvestProgressView") as HarvestProgressView
	if is_instance_valid(view):
		view.bind_round(round)


func _clear_progress_view(twigling_id: StringName) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(twigling_id)
	if not is_instance_valid(twigling):
		return
	var view := twigling.get_node_or_null("HarvestProgressView") as HarvestProgressView
	if is_instance_valid(view):
		view.clear_round()


func _copy_stacks(stacks: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for stack: ItemStack in stacks:
		result.append(ItemStack.new(stack.item_id, stack.amount))
	return result


func _count_item(stacks: Array[ItemStack], item_id: int) -> int:
	var amount := 0
	for stack: ItemStack in stacks:
		if stack.item_id == item_id:
			amount += stack.amount
	return amount


func _get_runtime_inventory_amounts(container: ItemContainerComp) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for item: GlobalConfig.CommonItem in ConfigDb.item.get_items():
		var item_id := item.id
		var amount := container.get_amount(item_id)
		if amount > 0:
			result[item_id] = amount
	return result


func _sum_saved_inventory(slots: Array) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for raw_slot: Variant in slots:
		if not raw_slot is Dictionary:
			return {}
		var slot := raw_slot as Dictionary
		var item_id := int(slot.get("item_id", 0))
		var amount := int(slot.get("amount", 0))
		if item_id > 0 and amount > 0:
			result[item_id] = result.get(item_id, 0) + amount
	return result


func _validate_inventory_amounts(order: TwiglingHarvestOrder, actual: Dictionary) -> SystemResult:
	var expected: Dictionary[int, int] = {}
	for stack: ItemStack in order.cargo_manifest:
		expected[stack.item_id] = expected.get(stack.item_id, 0) + stack.amount
	if actual != expected:
		return SystemResult.failure("采集订单 cargo 与执行者 Inventory 不一致。")
	return SystemResult.success()
