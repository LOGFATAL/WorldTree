extends Node
class_name TwiglingTransferWorkCtrl

# 搬运执行控制器：只负责端点解析、导航、取货、交货、退回和掉落。
# 需求发布、全局排序、执行者归属和订单存档由父级 TwiglingTaskCtrl 独占。

# 端点在当前搬运步骤中的物流用途。
enum EndpointAccess {
	ANY,
	PICKUP,
	DELIVERY,
}

# 当前 Main 的永久区域宿主。
@export var region_host_ctrl: RegionHostCtrl = null

# 当前 Main 的设施身份注册表。
@export var facility_registry_ctrl: FacilityRegistryCtrl = null

# 当前 Main 的唯一嫩枝名册。
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null

# 活动订单到当前阶段 WorkPoint 的临时索引；不进入存档。
var _order_work_points: Dictionary[StringName, WorkPointComp] = {}

# 已经绑定队列变化回调的 WorkPoint 运行时实例 ID。
var _connected_work_points: Dictionary[int, bool] = {}

# 已安排 deferred 重试的 WorkPoint 运行时实例 ID。
var _work_point_retry_scheduled: Dictionary[int, bool] = {}

# 已经绑定导航回调的嫩枝稳定 ID。
var _connected_twigling_ids: Dictionary[StringName, bool] = {}

# Main 整体退出期间不再处理导航回调和掉落恢复。
var _shutting_down: bool = false


# 子节点就绪时验证永久依赖并绑定当前名册中的嫩枝导航信号。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "TwiglingTransferWorkCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(facility_registry_ctrl), "TwiglingTransferWorkCtrl：缺少 FacilityRegistryCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "TwiglingTransferWorkCtrl：缺少 TwiglingRosterCtrl。")
	assert(get_parent() != null, "TwiglingTransferWorkCtrl：缺少父级任务控制器。")
	twigling_roster_ctrl.twigling_created.connect(_on_twigling_created)
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		_connect_twigling(twigling)


# Main 整体销毁时释放临时 WorkPoint 状态，不触发订单业务终结。
# 形参：无。
func _exit_tree() -> void:
	_shutting_down = true
	for order_id: StringName in _order_work_points.keys():
		_release_order_work_point(order_id)
	_order_work_points.clear()
	_connected_work_points.clear()
	_work_point_retry_scheduled.clear()


# 根据精确稳定端点解析当前区域、设施存档组件和容器。
# endpoint：region_id/facility_instance_id/storage_key 三元组；access：本次物流用途。
func resolve_endpoint(endpoint: Dictionary, access: EndpointAccess = EndpointAccess.ANY) -> SystemResult:
	if not TwiglingTransferRequest.is_endpoint_valid(endpoint):
		return SystemResult.failure("搬运端点格式无效。")
	var region_id := StringName(endpoint["region_id"])
	var region := region_host_ctrl.get_registered_region(region_id)
	if not is_instance_valid(region):
		return SystemResult.failure("搬运端点所属区域尚未准备。", {"reason": &"REGION_INACTIVE"})
	var facility_comp := facility_registry_ctrl.get_facility_in_region(
		region_id, StringName(endpoint["facility_instance_id"])
	)
	if not is_instance_valid(facility_comp):
		return SystemResult.failure("搬运端点设施不存在。", {"reason": &"SOURCE_INVALID"})
	var binder := _find_binder(facility_comp, StringName(endpoint["storage_key"]))
	if not is_instance_valid(binder) or not binder.is_storage_available():
		return SystemResult.failure("搬运端点存储当前不可用。", {"reason": &"SOURCE_INVALID"})
	var access_validation := _validate_binder_access(binder, access)
	if not access_validation.succeeded:
		return access_validation
	if not binder.can_serve_transfer():
		return SystemResult.failure("搬运端点缺少 WorkPoint。", {"reason": &"TARGET_INVALID"})
	return SystemResult.success("搬运端点有效。", {
		"region": region,
		"facility": facility_comp,
		"binder": binder,
		"work_point": binder.work_point,
	})


# 验证搬运需求的两个端点允许当前物流方向。
# request：待发布或更新的搬运需求。
func validate_request_endpoints(request: TwiglingTransferRequest) -> SystemResult:
	if not is_instance_valid(request):
		return SystemResult.failure("搬运需求无效。")
	if not request.validate_request(not request.request_id.is_empty()).succeeded:
		return SystemResult.failure("搬运需求字段无效。")
	var source_result := _find_endpoint_binder(request.source_selector)
	if not source_result.succeeded:
		return source_result
	var source_policy := _validate_transfer_request_binder(
		source_result.changes["binder"] as FacilityStorageBinder
	)
	if not source_policy.succeeded:
		return source_policy
	var source_access := _validate_binder_access(
		source_result.changes["binder"] as FacilityStorageBinder, EndpointAccess.PICKUP
	)
	if not source_access.succeeded:
		return source_access
	var target_result := _find_endpoint_binder(request.destination_selector)
	if not target_result.succeeded:
		return target_result
	var target_policy := _validate_transfer_request_binder(
		target_result.changes["binder"] as FacilityStorageBinder
	)
	if not target_policy.succeeded:
		return target_policy
	var target_access := _validate_binder_access(
		target_result.changes["binder"] as FacilityStorageBinder, EndpointAccess.DELIVERY
	)
	if not target_access.succeeded:
		return target_access
	return SystemResult.success("搬运需求端点权限有效。")


# 验证一个新选择的稳定端点存在且允许指定物流用途；不检查实时库存、容量或区域 active。
# endpoint/access：候选端点和 PICKUP/DELIVERY 用途。
func validate_endpoint_candidate(endpoint: Dictionary, access: EndpointAccess) -> SystemResult:
	if access not in [EndpointAccess.PICKUP, EndpointAccess.DELIVERY]:
		return SystemResult.failure("搬运端点用途无效。")
	var result := _find_endpoint_binder(endpoint)
	if not result.succeeded:
		return result
	return _validate_binder_access(result.changes["binder"] as FacilityStorageBinder, access)


# 验证新选择的端点符合 TransferRequest 专属候选政策。
# endpoint/access：候选端点和 PICKUP/DELIVERY 用途。
func validate_transfer_request_endpoint_candidate(endpoint: Dictionary, access: EndpointAccess) -> SystemResult:
	var result := validate_endpoint_candidate(endpoint, access)
	if not result.succeeded:
		return result
	var binder_result := _find_endpoint_binder(endpoint)
	if not binder_result.succeeded:
		return binder_result
	return _validate_transfer_request_binder(binder_result.changes["binder"] as FacilityStorageBinder)


# 按稳定身份返回允许指定物流用途的全部已登记设施存储端点。
# access：必须是 PICKUP 或 DELIVERY；返回值不包含可变容器引用。
func get_endpoint_candidates(access: EndpointAccess) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if access not in [EndpointAccess.PICKUP, EndpointAccess.DELIVERY]:
		return result
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not is_instance_valid(region):
			continue
		for facility_comp: FacilityComp in facility_registry_ctrl.get_facilities_by_region(region_id):
			if not is_instance_valid(facility_comp):
				continue
			var info := ConfigDb.facility.get_facility(facility_comp.facility_id)
			if info == null:
				continue
			for binder: FacilityStorageBinder in _get_transfer_binders(facility_comp):
				if not is_instance_valid(binder) or not binder.is_storage_available() or not binder.can_serve_transfer():
					continue
				if not _validate_transfer_request_binder(binder).succeeded:
					continue
				if not _validate_binder_access(binder, access).succeeded:
					continue
				var endpoint := {
					"region_id": String(region.region_id),
					"facility_instance_id": String(facility_comp.instance_id),
					"storage_key": String(binder.storage_key),
				}
				result.append({
					"endpoint": endpoint,
					"label": "%s / %s / %s" % [region.region_id, info.name, binder.storage_key],
					"sort_key": _endpoint_key(endpoint),
				})
	result.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return String(left["sort_key"]) < String(right["sort_key"])
	)
	for candidate: Dictionary in result:
		candidate.erase("sort_key")
	return result


# 计算某份需求在当前世界和已有订单承诺下可生成的最大搬运量。
# request：候选或活动 TransferRequest；orders：当前全部活动订单；exclude_order_id：可选排除订单。
func calculate_assignable_amount(
	request: TwiglingTransferRequest,
	orders: Array[TwiglingTransferOrder],
	exclude_order_id: StringName = &""
) -> int:
	var require_identity := not request.request_id.is_empty() if is_instance_valid(request) else false
	if not is_instance_valid(request) or not request.validate_request(require_identity).succeeded:
		return 0
	var source_result := resolve_endpoint(request.source_selector, EndpointAccess.PICKUP)
	var target_result := resolve_endpoint(request.destination_selector, EndpointAccess.DELIVERY)
	if not source_result.succeeded or not target_result.succeeded:
		return 0
	var source := (source_result.changes["binder"] as FacilityStorageBinder).container
	var target := (target_result.changes["binder"] as FacilityStorageBinder).container
	var source_reserved := _get_source_reserved(request.source_selector, request.item_id, orders, exclude_order_id)
	var target_reserved := _get_target_reserved_stacks(request.destination_selector, orders, exclude_order_id)
	var request_commitment := _get_request_unfinished_commitment(request.request_id, orders, exclude_order_id)
	var source_available := maxi(source.get_amount(request.item_id) - source_reserved, 0)
	var target_gap := _get_target_gap(request, target, request_commitment)
	var maximum := mini(mini(source_available, target_gap), request.batch_limit)
	return _get_target_capacity(target, request.item_id, maximum, target_reserved)


# 验证一个待分配订单和候选嫩枝能够在当前区域建立来源导航。
# order：PENDING 搬运订单；twigling：候选执行者。
func can_assign_order(order: TwiglingTransferOrder, twigling: TwiglingCtrl) -> SystemResult:
	if not is_instance_valid(order) or not is_instance_valid(twigling):
		return SystemResult.failure("搬运订单或执行者无效。")
	var request := _get_task_ctrl().get_request(order.request_id) as TwiglingTransferRequest
	if not is_instance_valid(request):
		return SystemResult.failure("搬运订单所属需求不存在。")
	if not request.accepts_assignee(twigling.actor_instance_id):
		return SystemResult.failure("执行者不在需求指定集合内。")
	var source_result := resolve_endpoint(order.source_endpoint, EndpointAccess.PICKUP)
	var target_result := resolve_endpoint(order.target_endpoint, EndpointAccess.DELIVERY)
	if not source_result.succeeded or not target_result.succeeded:
		return SystemResult.failure("搬运订单端点当前不可用。")
	var source_region := source_result.changes["region"] as RegionCtrl
	var target_region := target_result.changes["region"] as RegionCtrl
	if twigling.inventory.get_total_amount() != 0 or twigling.nav_ctrl.is_navigating():
		return SystemResult.failure("执行者当前不能领取搬运订单。")
	var work_point := source_result.changes["work_point"] as WorkPointComp
	var enqueue_validation := work_point.can_enqueue(order.order_id)
	if not enqueue_validation.succeeded:
		return enqueue_validation
	var route_to_source: SystemResult = region_host_ctrl.can_route_region_actor(twigling, source_region.region_id)
	if not route_to_source.succeeded:
		return route_to_source
	var route_to_target: SystemResult = region_host_ctrl.can_route_regions(
		source_region.region_id, target_region.region_id
	)
	if not route_to_target.succeeded:
		return route_to_target
	var distance := float((route_to_source.changes.get("route", []) as Array).size()) * 100000.0
	if twigling.get_region_ctrl() == source_region:
		var entry_target := work_point.get_entry_target()
		if not is_instance_valid(entry_target):
			return SystemResult.failure("来源 WorkPoint 缺少有效接近点。")
		var path_result := source_region.region_navigation_ctrl.build_path(twigling, entry_target)
		if not path_result.succeeded:
			return path_result
		distance += _calculate_path_distance(twigling.global_position, path_result.changes["path"])
	return SystemResult.success("搬运订单可以分配。", {"distance": distance})


# 在 TaskCtrl 事务内为当前阶段原子提交软票据。
# order：已经写入阶段和执行者、但尚未发布变化信号的订单。
func claim_order_work_point(order: TwiglingTransferOrder) -> SystemResult:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.ACTIVE:
		return SystemResult.failure("搬运订单尚未进入可认领状态。")
	if _order_work_points.has(order.order_id):
		return SystemResult.success("搬运订单已经持有 WorkPoint 软票据。")
	var endpoint_result := _resolve_order_phase_endpoint(order)
	if not endpoint_result.succeeded:
		return endpoint_result
	var work_point := endpoint_result.changes["work_point"] as WorkPointComp
	var enqueue_result := work_point.try_enqueue(order.order_id)
	if not enqueue_result.succeeded:
		return SystemResult.failure(enqueue_result.message, {"reason": &"ACCESS_BUSY"})
	_order_work_points[order.order_id] = work_point
	_connect_work_point(work_point)
	return SystemResult.success("搬运订单 WorkPoint 软票据已经提交。")


# 从订单当前阶段开始或重新开始导航；不修改订单公共归属。
# order：已经由 TaskCtrl 分配执行者的活动订单。
func start_order_navigation(order: TwiglingTransferOrder) -> SystemResult:
	if not is_instance_valid(order) or order.assigned_twigling_id.is_empty():
		return SystemResult.failure("搬运订单缺少执行者。")
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		return SystemResult.failure("搬运订单执行者不存在。")
	var claim_result := claim_order_work_point(order)
	if not claim_result.succeeded:
		return claim_result
	var work_point := _order_work_points[order.order_id] as WorkPointComp
	var target := work_point.get_navigation_target(order.order_id)
	if not is_instance_valid(target):
		return SystemResult.failure("搬运订单 WorkPoint 没有可用导航目标。", {"reason": &"ACCESS_BUSY"})
	var endpoint_result := _resolve_order_phase_endpoint(order)
	if not endpoint_result.succeeded:
		return endpoint_result
	var endpoint_region := endpoint_result.changes["region"] as RegionCtrl
	if twigling.get_region_ctrl() != endpoint_region:
		var route: Array[TravelComp] = region_host_ctrl.get_region_route(
			twigling.get_region_id(), endpoint_region.region_id
		)
		if route.is_empty():
			return SystemResult.failure("搬运订单没有可用的区域路线。", {"reason": &"REGION_ROUTE_BLOCKED"})
		var passage := route[0].get_interactable() as InteractableComp
		if not is_instance_valid(passage):
			return SystemResult.failure("区域路线入口缺少正式交互。", {"reason": &"REGION_ROUTE_BLOCKED"})
		var route_result := twigling.nav_ctrl.try_travel_via(passage)
		if not route_result.succeeded:
			return SystemResult.failure(route_result.message, {"reason": &"TRAVEL_BUSY"})
		return route_result
	var navigation_result := twigling.nav_ctrl.try_navigate_to(target)
	if not navigation_result.succeeded:
		return SystemResult.failure("搬运订单导航未能开始。", {"reason": &"NO_PATH"})
	return navigation_result


# 推进一张当前处于 inactive 区域的搬运订单，不替代 TwiglingNavCtrl 的位置提交。
# order：已经拥有执行者和当前阶段的活动订单；step_seconds：固定离屏步长。
func advance_inactive_order(order: TwiglingTransferOrder, step_seconds: float) -> SystemResult:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.ACTIVE:
		return SystemResult.success("当前订单不需要 inactive 推进。")
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or twigling.is_high_fidelity_active():
		return SystemResult.success("当前订单不属于 inactive 区域。")
	if not twigling.nav_ctrl.is_navigating():
		var restart := start_order_navigation(order)
		if not restart.succeeded:
			return restart
	return twigling.nav_ctrl.advance_inactive_step(step_seconds)


# 请求取消订单；携货订单只尝试一次交付，失败后退回来源或掉落。
# order：需要安全终结的活动订单。
func request_cancel_order(order: TwiglingTransferOrder) -> SystemResult:
	if not is_instance_valid(order):
		return SystemResult.success("搬运订单已经终结。")
	if order.cargo_amount <= 0:
		return _finish_unloaded_order(order)
	if order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
		var target_result := resolve_endpoint(order.target_endpoint, EndpointAccess.DELIVERY)
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if target_result.succeeded and order.status == TwiglingWorkOrder.Status.ACTIVE:
			if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
				return SystemResult.success("携货订单将在目标提交边界安全停止。")
			var navigation_result := start_order_navigation(order)
			if navigation_result.succeeded:
				return navigation_result
	if order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
		var returning_twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if is_instance_valid(returning_twigling) and returning_twigling.nav_ctrl.is_navigating():
			return SystemResult.success("携货订单正在退回来源。")
	return _start_return_flow(order)


# 尝试恢复一个 WAITING 订单；停止中的需求不会重新等待无限条件。
# order：当前 WAITING 订单。
func resume_waiting_order(order: TwiglingTransferOrder) -> SystemResult:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.WAITING:
		return SystemResult.success()
	if order.wait_reason in [
		TwiglingTransferOrder.WaitReason.ACCESS_BUSY,
		TwiglingTransferOrder.WaitReason.LOCAL_ROUTE_BLOCKED,
		TwiglingTransferOrder.WaitReason.REGION_ROUTE_BLOCKED,
		TwiglingTransferOrder.WaitReason.TRAVEL_BUSY,
	]:
		return _restart_active_navigation(order)
	if order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
		var target_result := resolve_endpoint(order.target_endpoint, EndpointAccess.DELIVERY)
		if target_result.succeeded:
			var target := (target_result.changes["binder"] as FacilityStorageBinder).container
			if target.can_add_item(order.item_id, order.cargo_amount):
				return _restart_active_navigation(order)
			return _start_return_flow(order) if _is_stopping(order) else SystemResult.success()
		return _start_return_flow(order)
	if order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
		var source_result := resolve_endpoint(order.source_endpoint, EndpointAccess.DELIVERY)
		if source_result.succeeded:
			var source := (source_result.changes["binder"] as FacilityStorageBinder).container
			if source.can_add_item(order.item_id, order.cargo_amount):
				return _restart_active_navigation(order)
		return _drop_order_cargo(order)
	return SystemResult.failure("等待中的搬运订单阶段无效。")


# 验证当前订单执行者的 Inventory 与保存阶段一致。
# order：候选恢复订单；twigling_save_data：可选的完整名册快照。
func validate_saved_order_actor(order: TwiglingTransferOrder, twigling_save_data: Dictionary = {}) -> SystemResult:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not twigling_save_data.is_empty():
		var units_value: Variant = twigling_save_data.get("units")
		if not units_value is Dictionary:
			return SystemResult.failure("搬运订单候选嫩枝名册无效。")
		var units := units_value as Dictionary
		if not units.get(String(order.assigned_twigling_id)) is Dictionary:
			return SystemResult.failure("搬运订单执行者不在候选嫩枝名册中。")
		var unit := units[String(order.assigned_twigling_id)] as Dictionary
		if not unit.get("inventory_slots") is Array:
			return SystemResult.failure("搬运订单执行者 Inventory 存档无效。")
		return _validate_inventory_slot_data(order, unit["inventory_slots"] as Array)
	if not is_instance_valid(twigling):
		return SystemResult.failure("搬运订单执行者不存在。")
	var total_amount := twigling.inventory.get_total_amount()
	var cargo_amount := twigling.inventory.get_amount(order.item_id)
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE and total_amount != 0:
		return SystemResult.failure("前往来源阶段执行者 Inventory 必须为空。")
	if order.phase != TwiglingTransferOrder.Phase.TO_SOURCE \
		and (cargo_amount != order.cargo_amount or total_amount != order.cargo_amount):
		return SystemResult.failure("搬运订单 cargo 与执行者 Inventory 不一致。")
	return SystemResult.success()


# 联合验证全部非 PENDING 搬运订单的来源数量和目标容量承诺。
# orders：候选活动订单；regions_save_data：空字典验证当前运行时，否则验证候选 regions 快照。
func validate_order_reservations(
	orders: Array[TwiglingTransferOrder],
	regions_save_data: Dictionary = {}
) -> SystemResult:
	var source_groups: Dictionary[String, Dictionary] = {}
	var target_groups: Dictionary[String, Dictionary] = {}
	for order: TwiglingTransferOrder in orders:
		if order.status == TwiglingWorkOrder.Status.PENDING:
			continue
		if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
			_add_reservation(source_groups, order.source_endpoint, order.item_id, order.planned_amount)
			_add_reservation(target_groups, order.target_endpoint, order.item_id, order.planned_amount)
		elif order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
			_add_reservation(target_groups, order.target_endpoint, order.item_id, order.cargo_amount)
	var source_validation := _validate_source_reservation_groups(source_groups, regions_save_data)
	if not source_validation.succeeded:
		return source_validation
	return _validate_target_reservation_groups(target_groups, regions_save_data)


# 导航完成后根据订单阶段提交取货、交货或退回。
# target：导航完成的临时到达目标；twigling_id：发送事件的小人 ID。
func _on_navigation_completed(target: Node2D, twigling_id: StringName) -> void:
	if _shutting_down:
		return
	var task_ctrl := _get_task_ctrl()
	var order_id: StringName = task_ctrl.get_twigling_order_id(twigling_id)
	var order := task_ctrl.get_order(order_id) as TwiglingTransferOrder
	if not is_instance_valid(order) or not _is_expected_target(order, target):
		return
	if not task_ctrl.begin_transfer_transaction(order.order_id):
		_on_navigation_completed.call_deferred(target, twigling_id)
		return
	if _prepare_arrived_access(order, target):
		match order.phase:
			TwiglingTransferOrder.Phase.TO_SOURCE:
				_pickup_order(order)
			TwiglingTransferOrder.Phase.TO_TARGET:
				_deliver_order(order)
			TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
				_return_order_to_source(order)
	if task_ctrl.is_transaction_locked():
		task_ctrl.end_transfer_transaction()


# 导航失败后释放未取货订单，或继续携货恢复流程。
# _target：失败目标；reason：导航层失败原因；twigling_id：发送事件的小人 ID。
func _on_navigation_failed(_target: Variant, reason: StringName, twigling_id: StringName) -> void:
	if _shutting_down:
		return
	var task_ctrl := _get_task_ctrl()
	var order_id: StringName = task_ctrl.get_twigling_order_id(twigling_id)
	var order := task_ctrl.get_order(order_id) as TwiglingTransferOrder
	if not is_instance_valid(order):
		return
	if not task_ctrl.begin_transfer_transaction(order.order_id):
		_on_navigation_failed.call_deferred(_target, reason, twigling_id)
		return
	_release_order_work_point(order.order_id)
	if reason == &"TRAVEL_NOT_ALLOWED" or reason == &"TRAVEL_FAILED":
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.TRAVEL_BUSY)
	elif reason == &"REGION_ROUTE_BLOCKED":
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.REGION_ROUTE_BLOCKED)
	elif order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
		task_ctrl.release_transfer_order(order, TwiglingTransferOrder.WaitReason.NO_PATH)
	elif order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
		_drop_order_cargo(order)
	elif _is_stopping(order):
		_start_return_flow(order)
	else:
		task_ctrl.set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.NO_PATH)
	GameLog.debug(GameLog.SYSTEM, "嫩枝搬运导航暂时失败。", {
		"order_id": order.order_id,
		"reason": reason,
	})
	task_ctrl.end_transfer_transaction()


# 把非业务主动取消按普通导航失败处理。
# target：取消目标；reason：稳定取消原因；twigling_id：发送事件的小人 ID。
func _on_navigation_cancelled(target: Variant, reason: StringName, twigling_id: StringName) -> void:
	_on_navigation_failed(target, reason, twigling_id)


# 正式区域旅行完成后，从新区域继续当前订单的下一段路线或 WorkPoint 导航。
# _source_region/_destination_region：本次已提交旅行的区域；twigling_id：执行者稳定 ID。
func _on_actor_travel_completed(
	_source_region: StringName,
	_destination_region: StringName,
	twigling_id: StringName
) -> void:
	if _shutting_down:
		return
	var task_ctrl := _get_task_ctrl()
	var order := task_ctrl.get_order(task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingTransferOrder
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.ACTIVE:
		return
	if not task_ctrl.begin_transfer_transaction(order.order_id):
		_on_actor_travel_completed.call_deferred(_source_region, _destination_region, twigling_id)
		return
	var result := start_order_navigation(order)
	if not result.succeeded:
		var reason := result.changes.get("reason", &"") as StringName
		if reason == &"TRAVEL_BUSY":
			task_ctrl.set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.TRAVEL_BUSY)
		elif reason == &"REGION_ROUTE_BLOCKED":
			task_ctrl.set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.REGION_ROUTE_BLOCKED)
		elif reason == &"ACCESS_BUSY":
			task_ctrl.set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.ACCESS_BUSY)
		else:
			task_ctrl.set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.LOCAL_ROUTE_BLOCKED)
		GameLog.debug(GameLog.SYSTEM, "区域旅行后搬运导航暂时无法继续。", {
			"order_id": order.order_id,
			"reason": reason,
			"message": result.message,
		})
	if task_ctrl.is_transaction_locked():
		task_ctrl.end_transfer_transaction()


# 到达来源后原子把实际可搬数量转入嫩枝 Inventory。
# order：TO_SOURCE 活动订单。
func _pickup_order(order: TwiglingTransferOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var source_result := resolve_endpoint(order.source_endpoint, EndpointAccess.PICKUP)
	var target_request := _get_task_ctrl().get_request(order.request_id) as TwiglingTransferRequest
	if not is_instance_valid(twigling) or not source_result.succeeded or not is_instance_valid(target_request):
		_get_task_ctrl().release_transfer_order(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return
	if twigling.inventory.get_total_amount() != 0:
		_get_task_ctrl().release_transfer_order(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return
	var source_binder := source_result.changes["binder"] as FacilityStorageBinder
	var available_amount := mini(order.planned_amount, source_binder.container.get_amount(order.item_id))
	available_amount = mini(
		available_amount,
		calculate_assignable_amount(target_request, _get_task_ctrl().get_orders(), order.order_id)
	)
	if available_amount <= 0:
		_get_task_ctrl().release_transfer_order(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	var source := (source_result.changes["binder"] as FacilityStorageBinder).container
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, available_amount)]
	var plan_result := source.build_transfer_plan(twigling.inventory, items)
	if not plan_result.succeeded:
		_get_task_ctrl().release_transfer_order(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	var source_plan := plan_result.changes["source_plan"] as Dictionary
	var inventory_plan := plan_result.changes["target_plan"] as Dictionary
	if not source.commit_slot_plan(source_plan, false):
		_get_task_ctrl().release_transfer_order(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	if not twigling.inventory.commit_slot_plan(inventory_plan, false):
		source.rollback_slot_plan(source_plan)
		_get_task_ctrl().release_transfer_order(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	order.planned_amount = available_amount
	order.cargo_amount = available_amount
	_release_order_work_point(order.order_id)
	order.phase = TwiglingTransferOrder.Phase.TO_TARGET
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	source.publish_slot_plan(source_plan)
	twigling.inventory.publish_slot_plan(inventory_plan)
	_get_task_ctrl().notify_transfer_order_changed(order.order_id)
	var navigation_result := start_order_navigation(order)
	if not navigation_result.succeeded:
		if navigation_result.changes.get("reason", &"") == &"ACCESS_BUSY":
			_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.ACCESS_BUSY)
		else:
			_start_return_flow(order)


# 到达目标后原子交货；目标满时，活动需求等待，停止需求立即退回。
# order：TO_TARGET 携货订单。
func _deliver_order(order: TwiglingTransferOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var target_result := resolve_endpoint(order.target_endpoint, EndpointAccess.DELIVERY)
	if not is_instance_valid(twigling):
		return
	if not target_result.succeeded:
		_start_return_flow(order)
		return
	var target := (target_result.changes["binder"] as FacilityStorageBinder).container
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, order.cargo_amount)]
	var plan_result := twigling.inventory.build_transfer_plan(target, items)
	if not plan_result.succeeded:
		_release_order_access(order.order_id)
		if _is_stopping(order):
			_start_return_flow(order)
		else:
			_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.TARGET_FULL)
		return
	var source_plan := plan_result.changes["source_plan"] as Dictionary
	var target_plan := plan_result.changes["target_plan"] as Dictionary
	if not twigling.inventory.commit_slot_plan(source_plan, false):
		_release_order_access(order.order_id)
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.TARGET_FULL)
		return
	if not target.commit_slot_plan(target_plan, false):
		twigling.inventory.rollback_slot_plan(source_plan)
		_release_order_access(order.order_id)
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.TARGET_FULL)
		return
	var delivered_amount := order.cargo_amount
	twigling.inventory.publish_slot_plan(source_plan)
	target.publish_slot_plan(target_plan)
	_release_order_work_point(order.order_id)
	_get_task_ctrl().finish_transfer_order(order, TwiglingWorkOrder.Status.COMPLETED, delivered_amount)


# 开始携货退回来源；容量或路径不足时直接进入本订单 cargo 掉地流程。
# order：已经携货的活动订单。
func _start_return_flow(order: TwiglingTransferOrder) -> SystemResult:
	_release_order_work_point(order.order_id)
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var source_result := resolve_endpoint(order.source_endpoint, EndpointAccess.DELIVERY)
	if not is_instance_valid(twigling) or not source_result.succeeded:
		return _drop_order_cargo(order)
	var source := (source_result.changes["binder"] as FacilityStorageBinder).container
	if not source.can_add_item(order.item_id, order.cargo_amount):
		return _drop_order_cargo(order)
	order.phase = TwiglingTransferOrder.Phase.RETURN_TO_SOURCE
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	_get_task_ctrl().notify_transfer_order_changed(order.order_id)
	var navigation_result := start_order_navigation(order)
	if navigation_result.succeeded:
		return navigation_result
	return _drop_order_cargo(order)


# 到达来源后原子退回订单 cargo 并以取消终态结束。
# order：RETURN_TO_SOURCE 携货订单。
func _return_order_to_source(order: TwiglingTransferOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var source_result := resolve_endpoint(order.source_endpoint, EndpointAccess.DELIVERY)
	if not is_instance_valid(twigling) or not source_result.succeeded:
		_drop_order_cargo(order)
		return
	var source := (source_result.changes["binder"] as FacilityStorageBinder).container
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, order.cargo_amount)]
	var plan_result := twigling.inventory.build_transfer_plan(source, items)
	if not plan_result.succeeded:
		_drop_order_cargo(order)
		return
	var source_plan := plan_result.changes["source_plan"] as Dictionary
	var target_plan := plan_result.changes["target_plan"] as Dictionary
	if not twigling.inventory.commit_slot_plan(source_plan, false):
		_drop_order_cargo(order)
		return
	if not source.commit_slot_plan(target_plan, false):
		twigling.inventory.rollback_slot_plan(source_plan)
		_drop_order_cargo(order)
		return
	twigling.inventory.publish_slot_plan(source_plan)
	source.publish_slot_plan(target_plan)
	_release_order_work_point(order.order_id)
	_get_task_ctrl().finish_transfer_order(order, TwiglingWorkOrder.Status.CANCELLED, 0)


# 把订单 cargo 从嫩枝 Inventory 原子投放到所属区域地面并取消订单。
# order：已经携货且无法交货或退回的订单。
func _drop_order_cargo(order: TwiglingTransferOrder) -> SystemResult:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or order.cargo_amount <= 0:
		return SystemResult.failure("搬运订单 cargo 无法定位。")
	var region := twigling.get_region_ctrl()
	if not is_instance_valid(region) or not region.is_region_active():
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.REGION_INACTIVE)
		return SystemResult.failure("订单所属区域当前未激活。")
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, order.cargo_amount)]
	var plan_result := region.region_drop_ctrl.build_container_drop_plan(
		twigling.inventory, twigling.global_position, items
	)
	if not plan_result.succeeded:
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return plan_result
	var plan := plan_result.changes
	if not region.region_drop_ctrl.commit_container_drop_plan(plan):
		_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return SystemResult.failure("搬运订单 cargo 掉落提交失败。")
	region.region_drop_ctrl.publish_container_drop_plan(plan)
	_get_task_ctrl().finish_transfer_order(order, TwiglingWorkOrder.Status.CANCELLED, 0)
	return SystemResult.success("搬运订单 cargo 已经掉落。")


# 终结未取货订单并释放执行者。
# order：PENDING 或 TO_SOURCE 订单。
func _finish_unloaded_order(order: TwiglingTransferOrder) -> SystemResult:
	_get_task_ctrl().finish_transfer_order(order, TwiglingWorkOrder.Status.CANCELLED, 0)
	return SystemResult.success("未取货搬运订单已经取消。")


# 将 WAITING 订单切换回 ACTIVE 并重新下达导航。
# order：当前等待订单。
func _restart_active_navigation(order: TwiglingTransferOrder) -> SystemResult:
	var previous_reason := order.wait_reason
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	var result := start_order_navigation(order)
	if result.succeeded:
		_get_task_ctrl().notify_transfer_order_changed(order.order_id)
		return result
	var reason := result.changes.get("reason", &"") as StringName
	if order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE and reason not in [
		&"ACCESS_BUSY",
		&"REGION_ROUTE_BLOCKED",
		&"TRAVEL_BUSY",
	]:
		return _drop_order_cargo(order)
	var next_reason := TwiglingTransferOrder.WaitReason.LOCAL_ROUTE_BLOCKED
	if reason == &"ACCESS_BUSY":
		next_reason = TwiglingTransferOrder.WaitReason.ACCESS_BUSY
	elif reason == &"REGION_ROUTE_BLOCKED":
		next_reason = TwiglingTransferOrder.WaitReason.REGION_ROUTE_BLOCKED
	elif reason == &"TRAVEL_BUSY":
		next_reason = TwiglingTransferOrder.WaitReason.TRAVEL_BUSY
	order.status = TwiglingWorkOrder.Status.WAITING
	order.wait_reason = next_reason
	if next_reason != previous_reason:
		_get_task_ctrl().notify_transfer_order_changed(order.order_id)
		_get_task_ctrl().mark_request_dirty(order.request_id)
	return result

# 返回当前需求是否正在暂停或删除。
# order：准备判断的活动搬运订单。
func _is_stopping(order: TwiglingTransferOrder) -> bool:
	var request := _get_task_ctrl().get_request(order.request_id) as TwiglingWorkRequest
	if _get_task_ctrl().has_handoff_for_order(order.order_id):
		return true
	return is_instance_valid(request) and request.lifecycle in [
		TwiglingWorkRequest.Lifecycle.PAUSING,
		TwiglingWorkRequest.Lifecycle.CANCELLING,
	]


# 判断导航完成目标是否仍是该订单当前阶段的目标。
# order：活动订单；target：导航层报告的目标节点。
func _is_expected_target(order: TwiglingTransferOrder, target: Node2D) -> bool:
	var work_point := _order_work_points.get(order.order_id) as WorkPointComp
	return is_instance_valid(work_point) and work_point.get_navigation_target(order.order_id) == target


# 到达软目标后按稳定顺序申请硬槽；等待点获槽后继续走到 AccessSlot。
# order/target：当前订单和导航层报告的 WorkPoint 锚点。
func _prepare_arrived_access(order: TwiglingTransferOrder, target: Node2D) -> bool:
	var work_point := _order_work_points.get(order.order_id) as WorkPointComp
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(work_point) or not is_instance_valid(twigling):
		return false
	if not work_point.has_access(order.order_id):
		if not work_point.mark_arrived(order.order_id).succeeded:
			return false
		if not work_point.try_acquire_access(order.order_id, twigling).succeeded:
			return false
	var access_target := work_point.get_navigation_target(order.order_id)
	if access_target == target:
		return true
	var navigation_result := twigling.nav_ctrl.try_navigate_to(access_target)
	if navigation_result.succeeded:
		return false
	_release_order_work_point(order.order_id)
	_get_task_ctrl().set_transfer_order_waiting(order, TwiglingTransferOrder.WaitReason.NO_PATH)
	return false


# 返回当前阶段对应的稳定端点和 WorkPoint。
# order：已经具有 TO_SOURCE、TO_TARGET 或 RETURN_TO_SOURCE 阶段的订单。
func _resolve_order_phase_endpoint(order: TwiglingTransferOrder) -> SystemResult:
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
		return resolve_endpoint(order.source_endpoint, EndpointAccess.PICKUP)
	if order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
		return resolve_endpoint(order.target_endpoint, EndpointAccess.DELIVERY)
	if order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
		return resolve_endpoint(order.source_endpoint, EndpointAccess.DELIVERY)
	return SystemResult.failure("搬运订单当前阶段没有 WorkPoint。")


# 绑定 WorkPoint 的队列变化，并合并安排等待订单重试。
# work_point：当前订单正在使用的空间操作点。
func _connect_work_point(work_point: WorkPointComp) -> void:
	var instance_id := work_point.get_instance_id()
	if _connected_work_points.has(instance_id):
		return
	_connected_work_points[instance_id] = true
	work_point.queue_changed.connect(_on_work_point_queue_changed.bind(work_point))
	work_point.access_changed.connect(_on_work_point_access_changed.bind(work_point))


func _on_work_point_queue_changed(work_point: WorkPointComp) -> void:
	_schedule_work_point_retry(work_point)


func _on_work_point_access_changed(_owner_id: StringName, work_point: WorkPointComp) -> void:
	_schedule_work_point_retry(work_point)


func _schedule_work_point_retry(work_point: WorkPointComp) -> void:
	if _shutting_down or not is_instance_valid(work_point):
		return
	var instance_id := work_point.get_instance_id()
	if _work_point_retry_scheduled.has(instance_id):
		return
	_work_point_retry_scheduled[instance_id] = true
	_retry_work_point_orders.call_deferred(work_point)


# 在领域事务外重试等待队列和已经到场但尚未获槽的订单。
# work_point：刚刚释放队列容量或硬槽的操作点。
func _retry_work_point_orders(work_point: WorkPointComp) -> void:
	if not is_instance_valid(work_point):
		return
	_work_point_retry_scheduled.erase(work_point.get_instance_id())
	var task_ctrl := _get_task_ctrl()
	for order: TwiglingTransferOrder in task_ctrl.get_orders():
		var endpoint_result := _resolve_order_phase_endpoint(order)
		if not endpoint_result.succeeded or endpoint_result.changes["work_point"] != work_point:
			continue
		if order.status == TwiglingWorkOrder.Status.WAITING \
			and order.wait_reason == TwiglingTransferOrder.WaitReason.ACCESS_BUSY:
			if task_ctrl.begin_transfer_transaction(order.order_id):
				resume_waiting_order(order)
				task_ctrl.end_transfer_transaction()
			return
		if order.status != TwiglingWorkOrder.Status.ACTIVE or not work_point.has_arrived(order.order_id):
			continue
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if not is_instance_valid(twigling) or twigling.nav_ctrl.is_navigating():
			continue
		if not task_ctrl.begin_transfer_transaction(order.order_id):
			_schedule_work_point_retry(work_point)
			return
		if work_point.try_acquire_access(order.order_id, twigling).succeeded:
			start_order_navigation(order)
		task_ctrl.end_transfer_transaction()
		return


# 绑定单只嫩枝的导航完成、失败、取消和退出事件。
# twigling：已经登记到名册的正式嫩枝。
func _connect_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or _connected_twigling_ids.has(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	_connected_twigling_ids[twigling_id] = true
	var completed_callback := _on_navigation_completed.bind(twigling_id)
	if not twigling.nav_ctrl.navigation_completed.is_connected(completed_callback):
		twigling.nav_ctrl.navigation_completed.connect(completed_callback)
	var failed_callback := _on_navigation_failed.bind(twigling_id)
	if not twigling.nav_ctrl.navigation_failed.is_connected(failed_callback):
		twigling.nav_ctrl.navigation_failed.connect(failed_callback)
	var cancelled_callback := _on_navigation_cancelled.bind(twigling_id)
	if not twigling.nav_ctrl.navigation_cancelled.is_connected(cancelled_callback):
		twigling.nav_ctrl.navigation_cancelled.connect(cancelled_callback)
	var travel_callback := _on_actor_travel_completed.bind(twigling_id)
	if not twigling.nav_ctrl.actor_travel_completed.is_connected(travel_callback):
		twigling.nav_ctrl.actor_travel_completed.connect(travel_callback)
	var exit_callback := _on_twigling_exiting.bind(twigling_id)
	if not twigling.tree_exiting.is_connected(exit_callback):
		twigling.tree_exiting.connect(exit_callback, CONNECT_ONE_SHOT)

# 新嫩枝加入名册后绑定导航回调。
# twigling：刚完成正式登记的小人。
func _on_twigling_created(twigling: TwiglingCtrl) -> void:
	_connect_twigling(twigling)


# 供 TaskCtrl 在读档登记小人后显式绑定导航回调。
# twigling：已经挂入名册的正式嫩枝。
func bind_twigling(twigling: TwiglingCtrl) -> void:
	_connect_twigling(twigling)


# 嫩枝退出时只清理导航连接索引；订单恢复由父级统一处理。
# twigling_id：即将退出的小人稳定 ID。
func _on_twigling_exiting(twigling_id: StringName) -> void:
	_finalize_twigling_exit.call_deferred(twigling_id)


# 延迟区分区域旅行重挂和真正退出，并恢复一次性退出监听。
# twigling_id：准备确认生命周期结果的稳定小人 ID。
func _finalize_twigling_exit(twigling_id: StringName) -> void:
	var current := twigling_roster_ctrl.get_twigling(twigling_id)
	_connected_twigling_ids.erase(twigling_id)
	if is_instance_valid(current) and current.is_inside_tree():
		_connect_twigling(current)


# 删除某张订单的临时 WorkPoint 票据和硬占用。
# order_id：订单稳定 ID。
func clear_order_runtime(order_id: StringName) -> void:
	_release_order_work_point(order_id)


# 返回订单当前是否持有 WorkPoint 软票据，供领域不变量与测试查询。
# order_id：订单稳定 ID。
func has_order_work_point_ticket(order_id: StringName) -> bool:
	var work_point := _order_work_points.get(order_id) as WorkPointComp
	return is_instance_valid(work_point) and order_id in work_point.get_ticket_owner_ids()


func _release_order_access(order_id: StringName) -> void:
	var work_point := _order_work_points.get(order_id) as WorkPointComp
	if is_instance_valid(work_point):
		work_point.release_access(order_id)


func _release_order_work_point(order_id: StringName) -> void:
	var work_point := _order_work_points.get(order_id) as WorkPointComp
	if is_instance_valid(work_point):
		work_point.release(order_id)
	_order_work_points.erase(order_id)


# 返回父级任务控制器；使用 Node 避免两个领域控制器形成脚本加载环。
# 形参：无。
func _get_task_ctrl() -> Node:
	return get_parent()


# 从设施组合根取得现有普通设施存档组件。
# facility_comp：注册表已经完成区域和实例校验的设施身份组件。
func _find_facility_save_comp(facility_comp: FacilityComp) -> FacilitySaveComp:
	if not is_instance_valid(facility_comp) or not is_instance_valid(facility_comp.get_parent()):
		return null
	for child: Node in facility_comp.get_parent().get_children():
		if child is FacilitySaveComp and (child as FacilitySaveComp).facility_comp == facility_comp:
			return child as FacilitySaveComp
	return null


# 返回已登记设施组合根上的搬运 Binder；世界树不拥有 FacilitySaveComp。
# facility_comp：注册表已经完成区域和实例校验的设施身份组件。
func _get_transfer_binders(facility_comp: FacilityComp) -> Array[FacilityStorageBinder]:
	var result: Array[FacilityStorageBinder] = []
	var facility := _find_facility_save_comp(facility_comp)
	if is_instance_valid(facility):
		result.assign(facility.storage_binders)
		return result
	if not is_instance_valid(facility_comp) or not is_instance_valid(facility_comp.get_parent()):
		return result
	for child: Node in facility_comp.get_parent().get_children():
		if child is FacilityStorageBinder and (child as FacilityStorageBinder).facility_comp == facility_comp:
			result.append(child as FacilityStorageBinder)
	return result


# 按 storage_key 查询设施存储装配器。
# facility_comp：设施身份组件；storage_key：稳定存储键。
func _find_binder(facility_comp: FacilityComp, storage_key: StringName) -> FacilityStorageBinder:
	for binder: FacilityStorageBinder in _get_transfer_binders(facility_comp):
		if is_instance_valid(binder) and binder.storage_key == storage_key:
			return binder
	return null


# 按稳定身份找到端点 Binder，不检查当前等级、库存或容量。
# endpoint：region_id/facility_instance_id/storage_key 三元组。
func _find_endpoint_binder(endpoint: Dictionary) -> SystemResult:
	if not TwiglingTransferRequest.is_endpoint_valid(endpoint):
		return SystemResult.failure("搬运端点格式无效。")
	var region := region_host_ctrl.get_registered_region(StringName(endpoint["region_id"]))
	if not is_instance_valid(region):
		return SystemResult.failure("搬运端点所属区域尚未准备。")
	var facility_comp := facility_registry_ctrl.get_facility_in_region(
		region.region_id, StringName(endpoint["facility_instance_id"])
	)
	if not is_instance_valid(facility_comp):
		return SystemResult.failure("搬运端点设施不存在。")
	var binder := _find_binder(facility_comp, StringName(endpoint["storage_key"]))
	if not is_instance_valid(binder):
		return SystemResult.failure("搬运端点存储组不存在。")
	return SystemResult.success("搬运端点 Binder 有效。", {
		"region": region,
		"facility": facility_comp,
		"binder": binder,
	})


# 验证 Binder 是否允许当前物流用途。
# binder：端点存储组；access：取出、交付或不限定用途。
func _validate_binder_access(binder: FacilityStorageBinder, access: EndpointAccess) -> SystemResult:
	if not is_instance_valid(binder) or not binder.can_serve_transfer():
		return SystemResult.failure("搬运端点缺少有效 WorkPoint。", {"reason": &"WORK_POINT_MISSING"})
	if access == EndpointAccess.PICKUP and not binder.can_transfer_pickup():
		return SystemResult.failure("搬运来源端点不允许 pickup。", {"reason": &"PICKUP_FORBIDDEN"})
	if access == EndpointAccess.DELIVERY and not binder.can_transfer_delivery():
		return SystemResult.failure("搬运目标端点不允许 delivery。", {"reason": &"DELIVERY_FORBIDDEN"})
	return SystemResult.success()


# 排除世界树中央淡水唯一真相；其他 Binder 继续服从通用物流权限。
# binder：已经按稳定身份解析的设施存储组。
func _validate_transfer_request_binder(binder: FacilityStorageBinder) -> SystemResult:
	if not is_instance_valid(binder) or not is_instance_valid(binder.get_parent()):
		return SystemResult.failure("搬运端点存储组无效。")
	for child: Node in binder.get_parent().get_children():
		if child is WorldTreeCtrl and (child as WorldTreeCtrl).water_storage_binder == binder:
			return SystemResult.failure("世界树中央水槽不属于搬运需求端点。", {"reason": &"TRANSFER_FORBIDDEN"})
	return SystemResult.success()


# 计算已有路径的实际像素距离。
# origin：执行者起点；path：导航控制器返回的压缩路径。
func _calculate_path_distance(origin: Vector2, path: PackedVector2Array) -> float:
	var total := 0.0
	var previous := origin
	for point: Vector2 in path:
		total += previous.distance_to(point)
		previous = point
	return total


# 汇总指定来源端点和物品当前由 TO_SOURCE 订单承诺的数量。
# endpoint/item_id：查询键；orders：当前活动订单；exclude_order_id：可选排除订单。
func _get_source_reserved(
	endpoint: Dictionary,
	item_id_value: int,
	orders: Array[TwiglingTransferOrder],
	exclude_order_id: StringName
) -> int:
	var total := 0
	for order: TwiglingTransferOrder in orders:
		if order.order_id == exclude_order_id or order.source_endpoint != endpoint or order.item_id != item_id_value:
			continue
		if order.status in [TwiglingWorkOrder.Status.ACTIVE, TwiglingWorkOrder.Status.WAITING] \
			and order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
			total += order.planned_amount
	return total


# 汇总目标端点全部未交付订单的容量预留。
# endpoint：目标端点；orders：当前活动订单；exclude_order_id：可选排除订单。
func _get_target_reserved_stacks(
	endpoint: Dictionary,
	orders: Array[TwiglingTransferOrder],
	exclude_order_id: StringName
) -> Array[ItemStack]:
	var totals: Dictionary[int, int] = {}
	for order: TwiglingTransferOrder in orders:
		if order.order_id == exclude_order_id or order.target_endpoint != endpoint:
			continue
		if order.status not in [TwiglingWorkOrder.Status.ACTIVE, TwiglingWorkOrder.Status.WAITING]:
			continue
		var amount := 0
		if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
			amount = order.planned_amount
		elif order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
			amount = order.cargo_amount
		if amount > 0:
			totals[order.item_id] = totals.get(order.item_id, 0) + amount
	var item_ids: Array[int] = []
	for reserved_item_id: int in totals:
		item_ids.append(reserved_item_id)
	item_ids.sort()
	var result: Array[ItemStack] = []
	for reserved_item_id: int in item_ids:
		result.append(ItemStack.new(reserved_item_id, totals[reserved_item_id]))
	return result


# 汇总同一需求全部活动订单尚未完成的逻辑承诺；PENDING 也计入，但不持有物理预留。
# request_id/orders：查询范围；exclude_order_id：重新计算当前订单时排除自己。
func _get_request_unfinished_commitment(
	request_id: StringName,
	orders: Array[TwiglingTransferOrder],
	exclude_order_id: StringName
) -> int:
	var total := 0
	for order: TwiglingTransferOrder in orders:
		if order.order_id != exclude_order_id and order.request_id == request_id:
			total += order.get_unfinished_commitment_amount()
	return total


# 计算需求扣除当前世界数量和其他活动订单逻辑承诺后仍可继续承诺的数量。
# request：目标需求；target：目标容器；unfinished_commitment：同需求其他活动订单承诺。
func _get_target_gap(request: TwiglingTransferRequest, target: ItemContainerComp, unfinished_commitment: int) -> int:
	if request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		return maxi(request.get_target_amount() - request.get_completed_amount() - unfinished_commitment, 0)
	return maxi(request.maintain_amount - target.get_amount(request.item_id) - unfinished_commitment, 0)


# 用目标真实槽位模拟指定物品还能接收的最大数量。
# target/item_id_value/maximum/reservations：容量查询输入。
func _get_target_capacity(
	target: ItemContainerComp,
	item_id_value: int,
	maximum: int,
	reservations: Array[ItemStack]
) -> int:
	if maximum <= 0:
		return 0
	var low := 0
	var high := maximum
	while low < high:
		var middle := (low + high + 1) / 2
		var items := _copy_stacks(reservations)
		items.append(ItemStack.new(item_id_value, middle))
		var plan := target.build_partial_add_plan(items)
		if plan.succeeded and (plan.changes.get("overflow", []) as Array).is_empty():
			low = middle
		else:
			high = middle - 1
	return low


# 复制 ItemStack 数组，避免外部修改容量模拟输入。
# source：准备复制的物品堆。
func _copy_stacks(source: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for stack: ItemStack in source:
		result.append(stack.copy())
	return result


# 按稳定端点和 item_id 汇总一个派生承诺。
# groups：端点分组；endpoint/item_id_value/amount：准备加入的承诺。
func _add_reservation(
	groups: Dictionary[String, Dictionary],
	endpoint: Dictionary,
	item_id_value: int,
	amount: int
) -> void:
	if amount <= 0:
		return
	var key := _endpoint_key(endpoint)
	var group: Dictionary = groups.get(key, {"endpoint": endpoint.duplicate(true), "amounts": {}})
	var amounts := group["amounts"] as Dictionary
	amounts[item_id_value] = int(amounts.get(item_id_value, 0)) + amount
	groups[key] = group


# 验证每个来源端点的联合数量承诺不超过候选容器真实数量。
# groups：来源分组；regions_save_data：可选候选 regions 快照。
func _validate_source_reservation_groups(
	groups: Dictionary[String, Dictionary],
	regions_save_data: Dictionary
) -> SystemResult:
	for key: String in groups:
		var group := groups[key]
		var endpoint := group["endpoint"] as Dictionary
		var amounts := group["amounts"] as Dictionary
		if regions_save_data.is_empty():
			var endpoint_result := resolve_endpoint(endpoint, EndpointAccess.PICKUP)
			if not endpoint_result.succeeded:
				return SystemResult.failure("活动搬运订单来源端点当前不可用。")
			var container := (endpoint_result.changes["binder"] as FacilityStorageBinder).container
			for item_id_value: int in amounts:
				if int(amounts[item_id_value]) > container.get_amount(item_id_value):
					return SystemResult.failure("活动搬运订单来源数量承诺超过真实库存。")
			continue
		var saved_result := _build_saved_endpoint_slots(endpoint, regions_save_data, EndpointAccess.PICKUP)
		if not saved_result.succeeded:
			return saved_result
		var slots := saved_result.changes["slots"] as Array[ItemSlot]
		for item_id_value: int in amounts:
			var available := 0
			for slot: ItemSlot in slots:
				available += slot.get_amount(item_id_value)
			if int(amounts[item_id_value]) > available:
				return SystemResult.failure("存档搬运订单来源数量承诺超过候选库存。")
	return SystemResult.success()


# 验证每个目标端点的联合容量承诺能够同时装入候选容器。
# groups：目标分组；regions_save_data：可选候选 regions 快照。
func _validate_target_reservation_groups(
	groups: Dictionary[String, Dictionary],
	regions_save_data: Dictionary
) -> SystemResult:
	for key: String in groups:
		var group := groups[key]
		var endpoint := group["endpoint"] as Dictionary
		var stacks := _amounts_to_stacks(group["amounts"] as Dictionary)
		if regions_save_data.is_empty():
			var endpoint_result := resolve_endpoint(endpoint, EndpointAccess.DELIVERY)
			if not endpoint_result.succeeded:
				return SystemResult.failure("活动搬运订单目标端点当前不可用。")
			var container := (endpoint_result.changes["binder"] as FacilityStorageBinder).container
			var plan := container.build_partial_add_plan(stacks)
			if not plan.succeeded or not (plan.changes.get("overflow", []) as Array).is_empty():
				return SystemResult.failure("活动搬运订单目标容量承诺超过真实容量。")
			continue
		var saved_result := _build_saved_endpoint_slots(endpoint, regions_save_data, EndpointAccess.DELIVERY)
		if not saved_result.succeeded:
			return saved_result
		var slots := saved_result.changes["slots"] as Array[ItemSlot]
		for stack: ItemStack in stacks:
			var remaining := stack.amount
			for slot: ItemSlot in slots:
				remaining -= slot.add_item(stack.item_id, remaining)
				if remaining <= 0:
					break
			if remaining > 0:
				return SystemResult.failure("存档搬运订单目标容量承诺超过候选容量。")
	return SystemResult.success()


# 从候选 regions 分区建立一个精确设施存储端点的配置化槽位副本。
# endpoint：稳定端点；regions_save_data：MainSaveCtrl 已完成容器重装的候选快照。
# access：候选订单在该端点上的物流用途。
func _build_saved_endpoint_slots(
	endpoint: Dictionary,
	regions_save_data: Dictionary,
	access: EndpointAccess
) -> SystemResult:
	var access_result := _validate_saved_endpoint_access(endpoint, access)
	if not access_result.succeeded:
		return access_result
	var region_value: Variant = regions_save_data.get(String(endpoint["region_id"]))
	if not region_value is Dictionary:
		return SystemResult.failure("存档搬运端点缺少区域设施分区。")
	var region_data := region_value as Dictionary
	if not region_data.get("facilities") is Dictionary:
		return SystemResult.failure("存档搬运端点缺少区域设施分区。")
	var facilities := region_data["facilities"] as Dictionary
	var facility_value: Variant = facilities.get(String(endpoint["facility_instance_id"]))
	if not facility_value is Dictionary:
		return SystemResult.failure("存档搬运端点设施不存在。")
	var facility_data := facility_value as Dictionary
	if not facility_data.get("containers") is Dictionary:
		return SystemResult.failure("存档搬运端点设施不存在。")
	var containers := facility_data["containers"] as Dictionary
	var storage_key := String(endpoint["storage_key"])
	if not containers.get(storage_key) is Array:
		return SystemResult.failure("存档搬运端点 storage_key 不存在。")
	var facility_id := int(facility_data.get("facility_id", 0))
	var level := int(facility_data.get("level", 0))
	if facility_id <= 0 or level <= 0:
		return SystemResult.failure("存档搬运端点设施等级无效。")
	var slot_infos := ConfigDb.facility.get_storage_slots(facility_id, level, StringName(storage_key))
	if slot_infos.is_empty():
		return SystemResult.failure("存档搬运端点槽位配置不存在。")
	var slots: Array[ItemSlot] = []
	for slot_id: int in slot_infos.size():
		var info := slot_infos[slot_id]
		if info == null or info.slot_id != slot_id:
			return SystemResult.failure("存档搬运端点槽位配置不连续。")
		slots.append(ItemSlot.from_config(info))
	var occupied_ids: Dictionary[int, bool] = {}
	for raw_slot: Variant in containers[storage_key] as Array:
		if not raw_slot is Dictionary:
			return SystemResult.failure("存档搬运端点槽位内容无效。")
		var slot_data := raw_slot as Dictionary
		var slot_id := int(slot_data.get("slot_id", -1))
		var item_id_value := int(slot_data.get("item_id", 0))
		var amount := int(slot_data.get("amount", 0))
		if slot_id < 0 or slot_id >= slots.size() or occupied_ids.has(slot_id):
			return SystemResult.failure("存档搬运端点槽位 ID 无效或重复。")
		if item_id_value <= 0 or amount <= 0 or not slots[slot_id].try_set_item(ItemStack.new(item_id_value, amount)):
			return SystemResult.failure("存档搬运端点槽位物品无效。")
		occupied_ids[slot_id] = true
	return SystemResult.success("存档搬运端点槽位有效。", {"slots": slots})


# 验证候选存档端点对应的运行时 Binder 仍允许本次物流用途。
# endpoint：稳定端点；access：候选订单在该端点上的物流用途。
func _validate_saved_endpoint_access(endpoint: Dictionary, access: EndpointAccess) -> SystemResult:
	var endpoint_result := _find_endpoint_binder(endpoint)
	if not endpoint_result.succeeded:
		return endpoint_result
	return _validate_binder_access(endpoint_result.changes["binder"] as FacilityStorageBinder, access)


# 把 item_id 到数量字典转换成稳定升序的 ItemStack 数组。
# amounts：当前端点的派生容量承诺。
func _amounts_to_stacks(amounts: Dictionary) -> Array[ItemStack]:
	var item_ids: Array[int] = []
	for item_id_value: int in amounts:
		item_ids.append(item_id_value)
	item_ids.sort()
	var result: Array[ItemStack] = []
	for item_id_value: int in item_ids:
		result.append(ItemStack.new(item_id_value, int(amounts[item_id_value])))
	return result


# 构造精确设施存储端点的稳定分组键。
# endpoint：已经通过格式验证的端点。
func _endpoint_key(endpoint: Dictionary) -> String:
	return "%s|%s|%s" % [endpoint["region_id"], endpoint["facility_instance_id"], endpoint["storage_key"]]


# 验证保存的 Inventory 槽位与订单阶段的 cargo 约束一致。
# order：候选订单；raw_slots：小人 Inventory 槽位存档。
func _validate_inventory_slot_data(order: TwiglingTransferOrder, raw_slots: Array) -> SystemResult:
	var cargo_amount := 0
	var total_amount := 0
	for raw_slot: Variant in raw_slots:
		if not raw_slot is Dictionary:
			return SystemResult.failure("搬运订单执行者槽位存档无效。")
		var slot := raw_slot as Dictionary
		var amount := int(slot.get("amount", 0))
		total_amount += amount
		if int(slot.get("item_id", 0)) == order.item_id:
			cargo_amount += amount
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE and total_amount != 0:
		return SystemResult.failure("前往来源阶段 Inventory 必须为空。")
	if order.phase != TwiglingTransferOrder.Phase.TO_SOURCE \
		and (cargo_amount != order.cargo_amount or total_amount != order.cargo_amount):
		return SystemResult.failure("订单 cargo 与 Inventory 存档不一致。")
	return SystemResult.success()
