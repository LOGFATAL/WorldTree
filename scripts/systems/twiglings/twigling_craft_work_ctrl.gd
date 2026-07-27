extends Node
class_name TwiglingCraftWorkCtrl

# 制作执行器：独占跟学会话，并执行 CraftOrder 的导航、供给、加工、收取和交付。

enum StorageAccess {
	PICKUP,
	DELIVERY,
}

const FOLLOW_DISTANCE := 64.0
const TEACHING_DISTANCE := 112.0
const WATER_ITEM_ID: int = 1001
const WATER_NETWORK_CTRL_SCRIPT: Script = preload("res://scripts/systems/water/water_network_ctrl.gd")

# 跟学会话最终改变后发出，供只读 UI 刷新。
signal follow_learning_changed(twigling_id: StringName, active: bool)

@export var region_host_ctrl: RegionHostCtrl = null
@export var facility_registry_ctrl: FacilityRegistryCtrl = null
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null
@export var player: PlayerCtrl = null
@export var water_network_ctrl: Node = null

var _followers: Dictionary[StringName, PlayerCtrl] = {}
var _follow_targets: Dictionary[StringName, Marker2D] = {}
var _order_work_points: Dictionary[StringName, WorkPointComp] = {}
var _connected_twigling_ids: Dictionary[StringName, bool] = {}
var _connected_processing_ids: Dictionary[int, bool] = {}
var _task_ctrl: TwiglingTaskCtrl = null
var _shutting_down: bool = false


func _ready() -> void:
	_task_ctrl = get_parent() as TwiglingTaskCtrl
	assert(is_instance_valid(_task_ctrl), "TwiglingCraftWorkCtrl：必须直属 TwiglingTaskCtrl。")
	assert(is_instance_valid(region_host_ctrl), "TwiglingCraftWorkCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(facility_registry_ctrl), "TwiglingCraftWorkCtrl：缺少 FacilityRegistryCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "TwiglingCraftWorkCtrl：缺少 TwiglingRosterCtrl。")
	assert(is_instance_valid(player), "TwiglingCraftWorkCtrl：缺少 Player。")
	NightService.night_started.connect(_on_night_started)
	twigling_roster_ctrl.twigling_created.connect(_on_twigling_created)
	facility_registry_ctrl.facility_registered.connect(_on_facility_registered)
	if is_instance_valid(water_network_ctrl):
		water_network_ctrl.supply_changed.connect(_on_water_supply_changed)
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		bind_twigling(twigling)
	_connect_all_processing()


func _exit_tree() -> void:
	_shutting_down = true
	if is_instance_valid(water_network_ctrl):
		if water_network_ctrl.supply_changed.is_connected(_on_water_supply_changed):
			water_network_ctrl.supply_changed.disconnect(_on_water_supply_changed)
	stop_all_follow_learning()
	for order_id: StringName in _order_work_points.keys():
		_release_order_work_point(order_id)


func _process(_delta: float) -> void:
	if _shutting_down:
		return
	if region_host_ctrl.is_traveling():
		stop_all_follow_learning()
		return
	for twigling_id: StringName in _followers.keys():
		var twigling := twigling_roster_ctrl.get_twigling(twigling_id)
		var session_player := _followers.get(twigling_id) as PlayerCtrl
		if not can_follow_learning(twigling, session_player).succeeded:
			_stop_follow_learning(twigling_id)
			continue
		if twigling.global_position.distance_to(session_player.global_position) <= FOLLOW_DISTANCE:
			continue
		if twigling.nav_ctrl.is_navigating():
			continue
		var target := _follow_targets.get(twigling_id) as Marker2D
		if not is_instance_valid(target):
			target = Marker2D.new()
			target.name = "CraftLearningFollowTarget"
			twigling.get_parent().add_child(target)
			_follow_targets[twigling_id] = target
		target.global_position = session_player.global_position
		twigling.nav_ctrl.try_navigate_to(target)


func validate_request(request: TwiglingCraftRequest) -> SystemResult:
	if not is_instance_valid(request):
		return SystemResult.failure("制作需求无效。")
	var validation := request.validate_request(not request.request_id.is_empty())
	if not validation.succeeded:
		return validation
	if request.final_recipe_mode == TwiglingCraftRequest.SelectorMode.SPECIFIC:
		var recipe := ConfigDb.recipe.get_recipe(request.final_recipe_id)
		if recipe == null or not _recipe_produces_item(recipe, request.target_item_id):
			return SystemResult.failure("指定制作配方不能产出目标物品。")
	return SystemResult.success("制作需求有效。")


func calculate_assignable_amount(
	request: TwiglingCraftRequest,
	orders: Array[TwiglingCraftOrder]
) -> int:
	if not is_instance_valid(request):
		return 0
	var committed := 0
	for order: TwiglingCraftOrder in orders:
		if order.request_id == request.request_id:
			committed += order.get_unfinished_commitment_amount()
	if request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		return mini(maxi(request.requested_amount - request.produced_amount - committed, 0), request.batch_limit)
	var destination := _resolve_storage_selector(
		request.destination_default_selector, request.target_item_id, StorageAccess.DELIVERY
	)
	if not destination.succeeded:
		return 0
	var current := (destination.changes["binder"] as FacilityStorageBinder).container.get_amount(request.target_item_id)
	return mini(maxi(request.maintain_amount - current - committed, 0), request.batch_limit)


func get_maximum_cycle_overshoot(request: TwiglingCraftRequest) -> int:
	var maximum := 1
	for recipe: GlobalConfig.CommonRecipe in ConfigDb.recipe.get_recipes_producing(request.target_item_id):
		for facility: Dictionary in _get_facility_records(recipe.id):
			var info := ConfigDb.facility.get_processing_recipe(
				int(facility["facility_id"]), int(facility["level"]), recipe.id
			)
			if info == null:
				continue
			for output: GlobalConfig.ItemPair in recipe.outputs:
				if output.id == request.target_item_id:
					maximum = maxi(maximum, output.amount * info.batch_size)
	return maximum - 1


func can_assign_order(order: TwiglingCraftOrder, twigling: TwiglingCtrl) -> SystemResult:
	if not is_instance_valid(order) or not is_instance_valid(twigling):
		return SystemResult.failure("制作订单或候选小人无效。")
	if twigling.get_work_kind() != GlobalConfig.WorkKind.CRAFT:
		return SystemResult.failure("只有制作小人可以领取制作订单。")
	if twigling.inventory.get_total_amount() != 0 or twigling.nav_ctrl.is_navigating():
		return SystemResult.failure("候选制作小人当前不空闲。")
	var prepared := _build_assignment_plan(order, twigling)
	if not prepared.succeeded:
		return prepared
	var work_point := prepared.changes["work_point"] as WorkPointComp
	var enqueue := work_point.can_enqueue(order.order_id)
	if not enqueue.succeeded:
		return enqueue
	var target_region := prepared.changes["region"] as RegionCtrl
	var route := region_host_ctrl.can_route_region_actor(twigling, target_region.region_id)
	if not route.succeeded:
		return route
	var distance := float((route.changes.get("route", []) as Array).size()) * 100000.0
	if twigling.get_region_ctrl() == target_region:
		var path := target_region.region_navigation_ctrl.build_path(twigling, work_point.get_entry_target())
		if not path.succeeded:
			return path
		distance += _calculate_path_distance(twigling.global_position, path.changes["path"])
	return SystemResult.success("候选小人可以执行制作订单。", {"distance": distance})


func claim_order_work_point(order: TwiglingCraftOrder) -> SystemResult:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.ACTIVE:
		return SystemResult.failure("制作订单尚未进入可认领状态。")
	if _order_work_points.has(order.order_id):
		return SystemResult.success("制作订单已经持有 WorkPoint 软票。")
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		return SystemResult.failure("制作订单执行者不存在。")
	if order.phase == TwiglingCraftOrder.Phase.PLANNING:
		var prepared := _build_assignment_plan(order, twigling)
		if not prepared.succeeded:
			return prepared
		_apply_assignment_plan(order, prepared.changes)
	var target := _resolve_phase_target(order)
	if not target.succeeded:
		return target
	var work_point := target.changes["work_point"] as WorkPointComp
	var enqueue := work_point.try_enqueue(order.order_id)
	if not enqueue.succeeded:
		return SystemResult.failure(enqueue.message, {"reason": &"ACCESS_BUSY"})
	_order_work_points[order.order_id] = work_point
	return SystemResult.success("制作订单已经取得 WorkPoint 软票。")


func start_order_navigation(order: TwiglingCraftOrder) -> SystemResult:
	if not is_instance_valid(order) or order.assigned_twigling_id.is_empty():
		return SystemResult.failure("制作订单缺少执行者。")
	if order.phase == TwiglingCraftOrder.Phase.PROCESSING:
		return SystemResult.success("制作订单正在由 ProcessingComp 推进。")
	var claim := claim_order_work_point(order)
	if not claim.succeeded:
		return claim
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var target_result := _resolve_phase_target(order)
	if not is_instance_valid(twigling) or not target_result.succeeded:
		return SystemResult.failure("制作订单导航目标无效。")
	var region := target_result.changes["region"] as RegionCtrl
	var target := (_order_work_points[order.order_id] as WorkPointComp).get_navigation_target(order.order_id)
	if not is_instance_valid(target):
		return SystemResult.failure("制作 WorkPoint 没有可用导航目标。", {"reason": &"ACCESS_BUSY"})
	if twigling.get_region_ctrl() != region:
		var route: Array[TravelComp] = region_host_ctrl.get_region_route(twigling.get_region_id(), region.region_id)
		if route.is_empty():
			return SystemResult.failure("制作订单没有可用区域路线。", {"reason": &"NAVIGATION_UNAVAILABLE"})
		var passage := route[0].get_interactable() as InteractableComp
		if not is_instance_valid(passage):
			return SystemResult.failure("制作订单旅行入口无效。", {"reason": &"NAVIGATION_UNAVAILABLE"})
		return twigling.nav_ctrl.try_travel_via(passage)
	if twigling.global_position.distance_to(target.global_position) <= 1.0:
		_on_navigation_completed.call_deferred(target, twigling.actor_instance_id)
		return SystemResult.success("制作订单已经位于操作点。")
	return twigling.nav_ctrl.try_navigate_to(target)


func resume_active_order(order: TwiglingCraftOrder) -> void:
	if order.phase == TwiglingCraftOrder.Phase.PROCESSING:
		var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
		if facility.succeeded:
			var processing := facility.changes["processing"] as ProcessingComp
			processing.set_craft_water_priority(order.order_id, _get_water_request_priority(order))
			_connect_processing(processing)
		return
	var navigation := start_order_navigation(order)
	if not navigation.succeeded:
		set_order_waiting_from_result(order, navigation)


func resume_waiting_order(order: TwiglingCraftOrder) -> void:
	if not is_instance_valid(order) or order.status != TwiglingWorkOrder.Status.WAITING:
		return
	if _is_stopping(order):
		request_cancel_order(order)
		return
	if order.wait_reason == TwiglingCraftOrder.WaitReason.NETWORK_SHORTAGE:
		var network_facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
		if not network_facility.succeeded:
			return
		var network_processing := network_facility.changes["processing"] as ProcessingComp
		var water_supply := network_processing.get_water_supply_snapshot(order.current_recipe_id)
		if not bool(water_supply.get("succeeded", false)):
			return
	if order.wait_reason in [
		TwiglingCraftOrder.WaitReason.NO_SOURCE_MATERIAL,
		TwiglingCraftOrder.WaitReason.SOURCE_INVALID,
		TwiglingCraftOrder.WaitReason.INPUT_SHORTAGE,
		TwiglingCraftOrder.WaitReason.CATALYST_SHORTAGE,
		TwiglingCraftOrder.WaitReason.INPUT_AND_CATALYST_SHORTAGE,
	]:
		_release_order_work_point(order.order_id)
		var prepared := _prepare_next_supply_or_facility(order)
		if not prepared.succeeded:
			return
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	if order.phase == TwiglingCraftOrder.Phase.PROCESSING:
		var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
		if not facility.succeeded:
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.FACILITY_INVALID)
			return
		var processing := facility.changes["processing"] as ProcessingComp
		processing.set_craft_water_priority(order.order_id, _get_water_request_priority(order))
		_connect_processing(processing)
		processing.try_resume_craft_batch(order.order_id)
		return
	var navigation := start_order_navigation(order)
	if not navigation.succeeded:
		set_order_waiting_from_result(order, navigation)


func request_cancel_order(order: TwiglingCraftOrder) -> void:
	if not is_instance_valid(order):
		return
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if facility.succeeded:
		var processing := facility.changes["processing"] as ProcessingComp
		if processing.is_controlled_by_craft_order(order.order_id):
			if processing.state == ProcessingComp.State.BLOCKED_OUTPUT:
				var preview := processing.peek_blocked_outputs_for_craft_stop(order.order_id)
				var drop_validation := _can_drop_forced_outputs(
					processing, preview.changes.get("outputs", []) as Array[ItemStack]
				) if preview.succeeded else preview
				if not drop_validation.succeeded:
					_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.OUTPUT_FULL)
					return
				var pending := processing.take_blocked_outputs_for_craft_stop(order.order_id)
				if pending.succeeded:
					var recorded := _record_forced_outputs(
						order, pending.changes["outputs"] as Array[ItemStack], processing
					)
					assert(recorded.succeeded, "制作 pending 产物通过预检后必须能够完整落地。")
				_finish_processing_step(order, processing)
				return
			processing.request_stop_craft_batch(order.order_id)
			if processing.state == ProcessingComp.State.AWAITING_RELEASE:
				_finish_processing_step(order, processing)
			return
	_start_bounded_cleanup(order)


func validate_saved_order_actor(order: TwiglingCraftOrder, twigling_save_data: Dictionary = {}) -> SystemResult:
	if not twigling_save_data.is_empty():
		var units := twigling_save_data.get("units") as Dictionary
		if units == null or not units.get(String(order.assigned_twigling_id)) is Dictionary:
			return SystemResult.failure("制作订单执行者不在候选名册中。")
		var unit := units[String(order.assigned_twigling_id)] as Dictionary
		if int(unit.get("type_id", 0)) <= 0 or not unit.get("inventory_slots") is Array:
			return SystemResult.failure("制作订单执行者存档无效。")
		if ConfigDb.twigling.get_work_kind(int(unit["type_id"])) != GlobalConfig.WorkKind.CRAFT:
			return SystemResult.failure("制作订单执行者工种不符。")
		return SystemResult.success()
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or twigling.get_work_kind() != GlobalConfig.WorkKind.CRAFT:
		return SystemResult.failure("制作订单执行者不存在或工种不符。")
	return SystemResult.success()


func validate_runtime(orders: Array[TwiglingCraftOrder]) -> SystemResult:
	for order: TwiglingCraftOrder in orders:
		if order.status == TwiglingWorkOrder.Status.PENDING and has_order_work_point_ticket(order.order_id):
			return SystemResult.failure("PENDING 制作订单持有 WorkPoint 票据。")
		if order.phase == TwiglingCraftOrder.Phase.PROCESSING:
			var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
			if not facility.succeeded:
				return facility
			var processing := facility.changes["processing"] as ProcessingComp
			if not processing.is_controlled_by_craft_order(order.order_id):
				return SystemResult.failure("制作订单与 ProcessingComp owner 不一致。")
	return SystemResult.success("制作订单运行时有效。")


func validate_saved_runtime(orders: Array[TwiglingCraftOrder], _regions_save_data: Dictionary) -> SystemResult:
	for order: TwiglingCraftOrder in orders:
		if order.status == TwiglingWorkOrder.Status.PENDING and not order.assigned_twigling_id.is_empty():
			return SystemResult.failure("PENDING 制作订单不能保存执行者。")
	return SystemResult.success("制作订单候选存档运行时字段有效。")


func restore_order_runtime(order: TwiglingCraftOrder) -> SystemResult:
	if not is_instance_valid(order) or order.status == TwiglingWorkOrder.Status.PENDING:
		return SystemResult.success()
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	bind_twigling(twigling)
	var rebuilt := _rebuild_saved_plan(order, twigling)
	if not rebuilt.succeeded:
		return rebuilt
	if order.phase == TwiglingCraftOrder.Phase.PROCESSING:
		var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
		if not facility.succeeded:
			return facility
		var processing := facility.changes["processing"] as ProcessingComp
		if not processing.is_controlled_by_craft_order(order.order_id):
			return SystemResult.failure("恢复制作订单时加工 owner 不一致。")
		var priority_result: SystemResult = processing.set_craft_water_priority(
			order.order_id,
			_get_water_request_priority(order)
		)
		if not priority_result.succeeded:
			return priority_result
		_connect_processing(processing)
		var work_point := facility.changes["work_point"] as WorkPointComp
		var queued := work_point.try_enqueue(order.order_id)
		if not queued.succeeded:
			return queued
		work_point.mark_arrived(order.order_id)
		var access := work_point.try_acquire_access(order.order_id, twigling)
		if not access.succeeded:
			work_point.release(order.order_id)
			return access
		_order_work_points[order.order_id] = work_point
		return SystemResult.success("制作加工运行时已经恢复。")
	var target := _resolve_phase_target(order)
	if target.succeeded:
		var work_point := target.changes["work_point"] as WorkPointComp
		var queued := work_point.try_enqueue(order.order_id)
		if not queued.succeeded:
			return queued
		_order_work_points[order.order_id] = work_point
	return SystemResult.success("制作订单运行时已经恢复。")


func clear_order_runtime(order_id: StringName) -> void:
	_release_order_work_point(order_id)


func has_order_work_point_ticket(order_id: StringName) -> bool:
	return _order_work_points.has(order_id)


func get_storage_candidates(access: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record: Dictionary in _get_storage_records(access):
		var endpoint := _record_endpoint(record)
		result.append({"endpoint": endpoint, "label": record["label"]})
	return result


func get_facility_candidates(recipe_id: int = 0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record: Dictionary in _get_facility_records(recipe_id):
		result.append({"facility": _record_facility_selector(record), "label": record["label"]})
	return result


func get_recipe_candidates(target_item_id: int = 0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for recipe_id: int in ConfigDb.recipe.get_recipe_ids():
		var recipe := ConfigDb.recipe.get_recipe(recipe_id)
		if target_item_id > 0 and not _recipe_produces_item(recipe, target_item_id):
			continue
		result.append({"recipe_id": recipe_id, "label": recipe.name if not recipe.name.is_empty() else "配方 %d" % recipe_id})
	return result


func connect_request_dependencies(
	request: TwiglingCraftRequest,
	item_callback: Callable,
	slot_callback: Callable,
	level_callback: Callable,
	availability_callback: Callable
) -> void:
	var binders: Dictionary[int, FacilityStorageBinder] = {}
	for record: Dictionary in _get_storage_records(StorageAccess.PICKUP) + _get_storage_records(StorageAccess.DELIVERY):
		var binder := record["binder"] as FacilityStorageBinder
		binders[binder.get_instance_id()] = binder
	for binder: FacilityStorageBinder in binders.values():
		if not binder.container.item_amount_changed.is_connected(item_callback):
			binder.container.item_amount_changed.connect(item_callback)
		if not binder.container.slot_count_changed.is_connected(slot_callback):
			binder.container.slot_count_changed.connect(slot_callback)
		if not binder.facility_comp.level_changed.is_connected(level_callback):
			binder.facility_comp.level_changed.connect(level_callback)
		if not binder.facility_comp.interaction_state_changed.is_connected(availability_callback):
			binder.facility_comp.interaction_state_changed.connect(availability_callback)


func can_follow_learning(twigling: TwiglingCtrl, session_player: PlayerCtrl) -> SystemResult:
	if not is_instance_valid(twigling) or not is_instance_valid(session_player):
		return SystemResult.failure("跟学目标或玩家无效。")
	if twigling.get_work_kind() != GlobalConfig.WorkKind.CRAFT:
		return SystemResult.failure("只有制作小人可以跟学。")
	var same_region := is_instance_valid(twigling.get_region_ctrl()) \
		and twigling.get_region_ctrl().region_id == region_host_ctrl.get_active_region_id()
	if not twigling.is_high_fidelity_active() or not same_region:
		return SystemResult.failure("小人与玩家必须处于同一当前区域。")
	if not _task_ctrl.get_twigling_order_id(twigling.actor_instance_id).is_empty():
		return SystemResult.failure("正在执行订单的小人不能跟学。")
	if not twigling.inventory.get_all_item_amounts().is_empty():
		return SystemResult.failure("携带订单物品的小人不能跟学。")
	return SystemResult.success("小人可以开始跟学。")


func request_follow_learning(twigling: TwiglingCtrl, session_player: PlayerCtrl, enabled: bool) -> SystemResult:
	if not is_instance_valid(twigling):
		return SystemResult.failure("跟学小人无效。")
	if not enabled:
		_stop_follow_learning(twigling.actor_instance_id)
		return SystemResult.success("已经停止跟学。")
	var validation := can_follow_learning(twigling, session_player)
	if not validation.succeeded:
		return validation
	if _followers.has(twigling.actor_instance_id):
		return SystemResult.success("小人已经在跟学。")
	_followers[twigling.actor_instance_id] = session_player
	twigling.tree_exiting.connect(_on_twigling_tree_exiting.bind(twigling.actor_instance_id), CONNECT_ONE_SHOT)
	follow_learning_changed.emit(twigling.actor_instance_id, true)
	return SystemResult.success("小人开始跟学。")


func is_follow_learning(twigling_id: StringName) -> bool:
	return _followers.has(twigling_id)


func _teach_followers_at_processing(recipe_id: int, processing: ProcessingComp) -> void:
	if not is_instance_valid(player) or not is_instance_valid(processing):
		return
	var facility_node := processing.get_parent() as Node2D
	if not is_instance_valid(facility_node):
		return
	var facility_region_id := _find_processing_region_id(processing)
	if facility_region_id.is_empty() or facility_region_id != region_host_ctrl.get_active_region_id():
		return
	if player.global_position.distance_to(facility_node.global_position) > TEACHING_DISTANCE:
		return
	for twigling_id: StringName in _followers.keys():
		var twigling := twigling_roster_ctrl.get_twigling(twigling_id)
		if not is_instance_valid(twigling) or _followers.get(twigling_id) != player:
			continue
		if not can_follow_learning(twigling, player).succeeded:
			continue
		if twigling.global_position.distance_to(facility_node.global_position) > TEACHING_DISTANCE:
			continue
		twigling.try_learn_recipe(recipe_id)


# 返回加工组件所属正式区域，不依赖制作端点候选资格。
# processing：刚提交普通自动轮的加工组件。
func _find_processing_region_id(processing: ProcessingComp) -> StringName:
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if is_instance_valid(region) and region.is_ancestor_of(processing):
			return region.region_id
	return &""


func stop_all_follow_learning() -> void:
	for twigling_id: StringName in _followers.keys():
		_stop_follow_learning(twigling_id)


func bind_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or _connected_twigling_ids.has(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	_connected_twigling_ids[twigling_id] = true
	twigling.nav_ctrl.navigation_completed.connect(_on_navigation_completed.bind(twigling_id))
	twigling.nav_ctrl.navigation_failed.connect(_on_navigation_failed.bind(twigling_id))
	twigling.nav_ctrl.actor_travel_completed.connect(_on_actor_travel_completed.bind(twigling_id))


func set_order_waiting_from_result(order: TwiglingCraftOrder, result: SystemResult) -> void:
	var reason := TwiglingCraftOrder.WaitReason.NAVIGATION_UNAVAILABLE
	if result.changes.get("reason", &"") == &"ACCESS_BUSY":
		reason = TwiglingCraftOrder.WaitReason.FACILITY_BUSY
	_task_ctrl.set_craft_order_waiting(order, reason)


func _build_assignment_plan(order: TwiglingCraftOrder, twigling: TwiglingCtrl) -> SystemResult:
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	if not is_instance_valid(request):
		return SystemResult.failure("制作订单所属需求不存在。")
	var plan_result := TwiglingCraftPlan.build(request, twigling, order.planned_final_amount)
	if not plan_result.succeeded:
		return SystemResult.failure(plan_result.message, {"reason": &"NO_LEARNED_RECIPE"})
	var plan := plan_result.changes["plan"] as TwiglingCraftPlan
	if plan.steps.is_empty():
		return SystemResult.failure("制作计划没有可执行步骤。")
	var start_index := _find_first_required_step(plan.steps, request, twigling)
	var step := plan.steps[start_index] as Dictionary
	var prepared := _build_step_plan(request, twigling, step)
	if not prepared.succeeded:
		return prepared
	prepared.changes["plan_steps"] = plan.steps.duplicate(true)
	prepared.changes["selected_final_recipe_id"] = plan.final_recipe_id
	prepared.changes["current_step_index"] = start_index
	return prepared


func _build_step_plan(
	request: TwiglingCraftRequest,
	twigling: TwiglingCtrl,
	step: Dictionary
) -> SystemResult:
	var recipe_id := int(step["recipe_id"])
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	var facility_result := _resolve_facility_selector(_get_facility_selector(request, recipe_id), recipe_id)
	if recipe == null or not facility_result.succeeded:
		return SystemResult.failure("制作步骤没有合法加工设施。", {"reason": &"FACILITY_INVALID"})
	var processing := facility_result.changes["processing"] as ProcessingComp
	var facility_id := int(facility_result.changes["facility_id"])
	var level := int(facility_result.changes["level"])
	var recipe_info := ConfigDb.facility.get_processing_recipe(facility_id, level, recipe_id)
	var target_item_id := int(step["target_item_id"])
	var target_amount := int(step["target_amount"])
	var output_per_cycle := _get_output_amount(recipe, target_item_id) * recipe_info.batch_size
	if output_per_cycle <= 0:
		return SystemResult.failure("制作步骤目标产量无效。")
	var cycles := maxi(ceili(float(target_amount) / float(output_per_cycle)), 1)
	var input_manifest := _pairs_to_manifest(recipe.inputs, recipe_info.batch_size * cycles)
	var catalyst_manifest := TwiglingCraftOrder.items_to_manifest(
		_multiply_items(ConfigDb.recipe.get_cycle_catalysts(recipe_id), cycles)
	)
	var missing := _get_missing_supply(input_manifest, catalyst_manifest, twigling, processing)
	var phase := TwiglingCraftOrder.Phase.TO_FACILITY
	var source_selector: Dictionary = {}
	var target_record := facility_result.changes
	if not missing.is_empty():
		var item_id := int(missing.keys()[0])
		var selector := _get_supply_selector(request, item_id, catalyst_manifest.has(str(item_id)))
		var source := _resolve_storage_selector(selector, item_id, StorageAccess.PICKUP)
		if not source.succeeded:
			return SystemResult.failure("制作步骤缺少可用原料来源。", {"reason": &"NO_SOURCE_MATERIAL"})
		phase = TwiglingCraftOrder.Phase.TO_SOURCE
		source_selector = _record_storage_selector(source.changes)
		target_record = source.changes
	return SystemResult.success("制作步骤计划已经建立。", {
		"recipe_id": recipe_id,
		"target_item_id": target_item_id,
		"target_amount": target_amount,
		"cycles": cycles,
		"input_manifest": input_manifest,
		"catalyst_manifest": catalyst_manifest,
		"facility_selector": _record_facility_selector(facility_result.changes),
		"destination_selector": request.destination_default_selector.duplicate(true),
		"source_selector": source_selector,
		"phase": phase,
		"work_point": target_record["work_point"],
		"region": target_record["region"],
	})


func _apply_assignment_plan(order: TwiglingCraftOrder, plan: Dictionary) -> void:
	order.plan_steps.assign(plan["plan_steps"])
	order.current_step_index = int(plan["current_step_index"])
	order.selected_final_recipe_id = int(plan["selected_final_recipe_id"])
	_apply_step_plan(order, plan)


func _apply_step_plan(order: TwiglingCraftOrder, plan: Dictionary) -> void:
	order.current_recipe_id = int(plan["recipe_id"])
	order.current_step_item_id = int(plan["target_item_id"])
	order.current_step_target_amount = int(plan["target_amount"])
	order.current_step_completed_amount = 0
	order.current_batch_cycles_total = int(plan["cycles"])
	order.current_batch_cycles_completed = 0
	order.input_manifest = (plan["input_manifest"] as Dictionary).duplicate(true)
	order.catalyst_manifest = (plan["catalyst_manifest"] as Dictionary).duplicate(true)
	order.facility_selector = (plan["facility_selector"] as Dictionary).duplicate(true)
	order.destination_selector = (plan["destination_selector"] as Dictionary).duplicate(true)
	order.source_selector = (plan["source_selector"] as Dictionary).duplicate(true)
	order.phase = int(plan["phase"])
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE


func _prepare_next_supply_or_facility(order: TwiglingCraftOrder) -> SystemResult:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if not is_instance_valid(twigling) or not is_instance_valid(request) or not facility.succeeded:
		return SystemResult.failure("制作订单当前步骤已经失效。")
	var processing := facility.changes["processing"] as ProcessingComp
	var missing := _get_missing_supply(order.input_manifest, order.catalyst_manifest, twigling, processing)
	if missing.is_empty():
		order.phase = TwiglingCraftOrder.Phase.TO_FACILITY
		order.source_selector.clear()
		return SystemResult.success()
	var item_id := int(missing.keys()[0])
	var selector := _get_supply_selector(request, item_id, order.catalyst_manifest.has(str(item_id)))
	var source := _resolve_storage_selector(selector, item_id, StorageAccess.PICKUP)
	if not source.succeeded:
		return source
	order.source_selector = _record_storage_selector(source.changes)
	order.phase = TwiglingCraftOrder.Phase.TO_SOURCE
	return SystemResult.success()


func _resolve_phase_target(order: TwiglingCraftOrder) -> SystemResult:
	match order.phase:
		TwiglingCraftOrder.Phase.TO_SOURCE, TwiglingCraftOrder.Phase.LOADING_CARGO:
			var item_id := _first_missing_cargo_item(order)
			return _resolve_storage_selector(order.source_selector, item_id, StorageAccess.PICKUP)
		TwiglingCraftOrder.Phase.TO_FACILITY, TwiglingCraftOrder.Phase.STAGING_INPUT, \
		TwiglingCraftOrder.Phase.WAITING_ACCESS, TwiglingCraftOrder.Phase.PROCESSING, \
		TwiglingCraftOrder.Phase.COLLECTING_OUTPUT:
			return _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
		TwiglingCraftOrder.Phase.TO_DESTINATION, TwiglingCraftOrder.Phase.CLEANUP, \
		TwiglingCraftOrder.Phase.DROP_CARGO:
			return _resolve_storage_selector(
				order.destination_selector, _first_inventory_item(order), StorageAccess.DELIVERY
			)
	return SystemResult.failure("制作订单阶段没有空间目标。")


func _on_navigation_completed(target: Node2D, twigling_id: StringName) -> void:
	if _shutting_down:
		return
	var order := _task_ctrl.get_order(_task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _order_work_points.has(order.order_id):
		return
	var work_point := _order_work_points[order.order_id] as WorkPointComp
	if work_point.get_navigation_target(order.order_id) != target:
		return
	if not _task_ctrl.begin_order_transaction(order.order_id):
		_on_navigation_completed.call_deferred(target, twigling_id)
		return
	var twigling := twigling_roster_ctrl.get_twigling(twigling_id)
	var arrived := work_point.mark_arrived(order.order_id)
	var access := work_point.try_acquire_access(order.order_id, twigling) if arrived.succeeded else arrived
	if not access.succeeded:
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.FACILITY_BUSY)
	elif order.phase == TwiglingCraftOrder.Phase.TO_SOURCE:
		_pickup_supply(order)
	elif order.phase == TwiglingCraftOrder.Phase.TO_FACILITY:
		_stage_and_start_processing(order)
	elif order.phase == TwiglingCraftOrder.Phase.TO_DESTINATION:
		_deliver_order_inventory(order)
	if _task_ctrl.is_transaction_locked():
		_task_ctrl.end_order_transaction()


func _on_navigation_failed(_target: Variant, _reason: StringName, twigling_id: StringName) -> void:
	var order := _task_ctrl.get_order(_task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _task_ctrl.begin_order_transaction(order.order_id):
		return
	_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.NAVIGATION_UNAVAILABLE)
	_task_ctrl.end_order_transaction()


func _on_actor_travel_completed(
	_source_region: StringName,
	_destination_region: StringName,
	twigling_id: StringName
) -> void:
	var order := _task_ctrl.get_order(_task_ctrl.get_twigling_order_id(twigling_id)) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _task_ctrl.begin_order_transaction(order.order_id):
		return
	var navigation := start_order_navigation(order)
	if not navigation.succeeded:
		set_order_waiting_from_result(order, navigation)
	_task_ctrl.end_order_transaction()


func _pickup_supply(order: TwiglingCraftOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var item_id := _first_missing_cargo_item(order)
	var source := _resolve_storage_selector(order.source_selector, item_id, StorageAccess.PICKUP)
	if not is_instance_valid(twigling) or not source.succeeded or item_id <= 0:
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.SOURCE_INVALID)
		return
	var required := _required_supply_amount(order, item_id)
	var carried := twigling.inventory.get_amount(item_id)
	var source_container := (source.changes["binder"] as FacilityStorageBinder).container
	var amount := mini(maxi(required - carried, 0), source_container.get_amount(item_id))
	if amount <= 0:
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.NO_SOURCE_MATERIAL)
		return
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	if not source_container.try_transfer_items_to(twigling.inventory, items):
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.CAPACITY_SHORTAGE)
		return
	order.cargo_manifest = _inventory_manifest(twigling)
	_release_order_work_point(order.order_id)
	var next := _prepare_next_supply_or_facility(order)
	if not next.succeeded:
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.NO_SOURCE_MATERIAL)
		return
	_task_ctrl.notify_craft_order_changed(order)
	var navigation := start_order_navigation(order)
	if not navigation.succeeded:
		set_order_waiting_from_result(order, navigation)


func _stage_and_start_processing(order: TwiglingCraftOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if not is_instance_valid(twigling) or not facility.succeeded:
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.FACILITY_INVALID)
		return
	var processing := facility.changes["processing"] as ProcessingComp
	if not processing.is_controlled_by_craft_order(order.order_id):
		var acquired := processing.try_acquire_craft_batch(
			order.current_recipe_id,
			order.order_id,
			order.current_batch_cycles_total,
			_get_water_request_priority(order)
		)
		if not acquired.succeeded:
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.FACILITY_BUSY)
			return
	var input_items := _manifest_missing_from_container(order.input_manifest, processing.input_container)
	var physical_catalysts := order.catalyst_manifest.duplicate(true)
	if _uses_network_water():
		physical_catalysts.erase(str(WATER_ITEM_ID))
	var catalyst_items := _manifest_missing_from_container(physical_catalysts, processing.catalyst_container)
	if not input_items.is_empty() \
		and not twigling.inventory.try_transfer_items_to(processing.input_container, input_items):
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.INPUT_SHORTAGE)
		return
	if not catalyst_items.is_empty() and not is_instance_valid(processing.catalyst_container):
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.CATALYST_SHORTAGE)
		return
	if not catalyst_items.is_empty() \
		and not twigling.inventory.try_transfer_items_to(processing.catalyst_container, catalyst_items):
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.CATALYST_SHORTAGE)
		return
	_deposit_carried_network_water(order, twigling, processing)
	order.cargo_manifest = _inventory_manifest(twigling)
	_connect_processing(processing)
	order.phase = TwiglingCraftOrder.Phase.PROCESSING
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	_task_ctrl.notify_craft_order_changed(order)
	processing.request_auto_check()


func _connect_processing(processing: ProcessingComp) -> void:
	if not is_instance_valid(processing) or _connected_processing_ids.has(processing.get_instance_id()):
		return
	_connected_processing_ids[processing.get_instance_id()] = true
	processing.cycle_committed.connect(_on_cycle_committed.bind(processing))
	processing.state_changed.connect(_on_processing_state_changed.bind(processing))


func _connect_all_processing() -> void:
	for record: Dictionary in _get_facility_records(0):
		_connect_processing(record["processing"] as ProcessingComp)


func _on_cycle_committed(
	recipe_id: int,
	owner_kind: int,
	owner_id: StringName,
	outputs: Array[ItemStack],
	processing: ProcessingComp
) -> void:
	if owner_kind == ProcessingComp.ControlOwnerKind.AUTO:
		_teach_followers_at_processing(recipe_id, processing)
		return
	if owner_kind != ProcessingComp.ControlOwnerKind.CRAFT_BATCH:
		return
	var order := _task_ctrl.get_order(owner_id) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _task_ctrl.begin_order_transaction(order.order_id):
		return
	_add_manifest(order.output_credit, outputs)
	order.current_batch_cycles_completed = processing.get_craft_cycles_completed()
	_decrement_remaining_supply(order)
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	var step_amount := _count_item(outputs, order.current_step_item_id)
	order.current_step_completed_amount += step_amount
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	if is_instance_valid(request) and order.current_step_item_id == request.target_item_id:
		_task_ctrl.record_craft_output(order, step_amount)
	else:
		_task_ctrl.notify_craft_order_changed(order)
	_award_cycle_experience(order)
	_task_ctrl.end_order_transaction()
	_continue_after_processing_signal.call_deferred(order.order_id)


# 为真实写入设施 output 的一轮制作结算一次经验。
# order：持有本轮 ProcessingComp 控制权的制作订单。
func _award_cycle_experience(order: TwiglingCraftOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		GameLog.error(GameLog.SYSTEM, "制作产物已经提交但经验结算缺少执行者。", {
			"order_id": String(order.order_id),
		})
		return
	var progression := twigling.try_add_exp(1)
	if progression.succeeded:
		return
	GameLog.error(GameLog.SYSTEM, "制作产物已经提交但小人经验结算失败。", {
		"twigling_id": String(twigling.actor_instance_id),
		"order_id": String(order.order_id),
		"reason": progression.message,
	})


func _on_processing_state_changed(
	_previous: ProcessingComp.State,
	current: ProcessingComp.State,
	processing: ProcessingComp
) -> void:
	if processing.get_control_owner_kind() != ProcessingComp.ControlOwnerKind.CRAFT_BATCH:
		if current == ProcessingComp.State.IDLE:
			_task_ctrl.mark_all_requests_dirty()
		return
	var order_id := processing.get_control_owner_id()
	if current == ProcessingComp.State.AWAITING_RELEASE:
		_continue_after_processing_signal.call_deferred(order_id)
	elif current == ProcessingComp.State.WAITING_SUPPLY:
		_handle_processing_supply_wait.call_deferred(order_id)
	elif current == ProcessingComp.State.WAITING_OUTPUT:
		_set_processing_wait.call_deferred(order_id, current)
	elif current == ProcessingComp.State.RUNNING:
		_set_processing_active.call_deferred(order_id)


func _set_processing_active(order_id: StringName) -> void:
	var order := _task_ctrl.get_order(order_id) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _task_ctrl.begin_order_transaction(order_id):
		return
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	_task_ctrl.notify_craft_order_changed(order)
	_task_ctrl.end_order_transaction()


func _handle_processing_supply_wait(order_id: StringName) -> void:
	var order := _task_ctrl.get_order(order_id) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _task_ctrl.begin_order_transaction(order_id):
		return
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if facility.succeeded:
		var processing := facility.changes["processing"] as ProcessingComp
		if processing.last_stop_reason == ProcessingComp.StopReason.NETWORK_SHORTAGE:
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.NETWORK_SHORTAGE)
			_task_ctrl.end_order_transaction()
			return
	_release_order_work_point(order.order_id)
	var prepared := _prepare_next_supply_or_facility(order)
	if not prepared.succeeded:
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.NO_SOURCE_MATERIAL)
		_task_ctrl.end_order_transaction()
		return
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	_task_ctrl.notify_craft_order_changed(order)
	var navigation := start_order_navigation(order)
	if not navigation.succeeded:
		set_order_waiting_from_result(order, navigation)
	_task_ctrl.end_order_transaction()


func _set_processing_wait(order_id: StringName, state: ProcessingComp.State) -> void:
	var order := _task_ctrl.get_order(order_id) as TwiglingCraftOrder
	if not is_instance_valid(order) or not _task_ctrl.begin_order_transaction(order_id):
		return
	var reason := TwiglingCraftOrder.WaitReason.OUTPUT_FULL \
		if state == ProcessingComp.State.WAITING_OUTPUT else TwiglingCraftOrder.WaitReason.INPUT_SHORTAGE
	_task_ctrl.set_craft_order_waiting(order, reason)
	_task_ctrl.end_order_transaction()


func _continue_after_processing_signal(order_id: StringName) -> void:
	var order := _task_ctrl.get_order(order_id) as TwiglingCraftOrder
	if not is_instance_valid(order):
		return
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if not facility.succeeded:
		return
	var processing := facility.changes["processing"] as ProcessingComp
	if processing.state != ProcessingComp.State.AWAITING_RELEASE:
		return
	if not _task_ctrl.begin_order_transaction(order_id):
		_continue_after_processing_signal.call_deferred(order_id)
		return
	_finish_processing_step(order, processing)
	if _task_ctrl.is_transaction_locked():
		_task_ctrl.end_order_transaction()


func _finish_processing_step(order: TwiglingCraftOrder, processing: ProcessingComp) -> void:
	order.phase = TwiglingCraftOrder.Phase.COLLECTING_OUTPUT
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		order.output_credit.clear()
		processing.release_craft_batch(order.order_id)
		_release_order_work_point(order.order_id)
		_task_ctrl.finish_craft_order(order, TwiglingWorkOrder.Status.CANCELLED)
		return
	var available := _cap_manifest_to_container(order.output_credit, processing.output_container)
	var items := TwiglingCraftOrder.manifest_to_items(available)
	if not items.is_empty() and not processing.output_container.try_transfer_items_to(twigling.inventory, items):
		_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.CAPACITY_SHORTAGE)
		return
	order.output_credit.clear()
	order.cargo_manifest = _inventory_manifest(twigling)
	processing.release_craft_batch(order.order_id)
	_release_order_work_point(order.order_id)
	if _is_stopping(order):
		_start_bounded_cleanup(order)
		return
	if order.current_step_index + 1 < order.plan_steps.size():
		order.current_step_index += 1
		var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
		var step := order.plan_steps[order.current_step_index] as Dictionary
		var next := _build_step_plan(request, twigling, step)
		if not next.succeeded:
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.NO_RECIPE_SOURCE)
			return
		_apply_step_plan(order, next.changes)
		_task_ctrl.notify_craft_order_changed(order)
		var navigation := start_order_navigation(order)
		if not navigation.succeeded:
			set_order_waiting_from_result(order, navigation)
		return
	order.phase = TwiglingCraftOrder.Phase.TO_DESTINATION
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.wait_reason = TwiglingCraftOrder.WaitReason.NONE
	_update_destination_selector(order, twigling)
	_task_ctrl.notify_craft_order_changed(order)
	var navigation := start_order_navigation(order)
	if not navigation.succeeded:
		set_order_waiting_from_result(order, navigation)


func _deliver_order_inventory(order: TwiglingCraftOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	if not is_instance_valid(twigling) or not is_instance_valid(request):
		_start_bounded_cleanup(order)
		return
	var item_id := _first_inventory_item(order)
	if item_id <= 0:
		_release_order_work_point(order.order_id)
		order.cargo_manifest.clear()
		_task_ctrl.finish_craft_order(order, TwiglingWorkOrder.Status.COMPLETED)
		return
	var destination := _resolve_storage_selector(order.destination_selector, item_id, StorageAccess.DELIVERY)
	if not destination.succeeded:
		if _is_stopping(order):
			_start_bounded_cleanup(order)
		else:
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.DESTINATION_INVALID)
		return
	var target := (destination.changes["binder"] as FacilityStorageBinder).container
	var target_amount := twigling.inventory.get_amount(item_id)
	if target_amount > 0:
		var items: Array[ItemStack] = [ItemStack.new(item_id, target_amount)]
		if not twigling.inventory.try_transfer_items_to(target, items):
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.DESTINATION_FULL)
			return
		if item_id == request.target_item_id:
			_task_ctrl.record_craft_delivery(order, target_amount)
	_release_order_work_point(order.order_id)
	if twigling.inventory.get_total_amount() > 0:
		_update_destination_selector(order, twigling)
		_task_ctrl.notify_craft_order_changed(order)
		var navigation := start_order_navigation(order)
		if not navigation.succeeded:
			set_order_waiting_from_result(order, navigation)
		return
	order.cargo_manifest.clear()
	_task_ctrl.finish_craft_order(order, TwiglingWorkOrder.Status.COMPLETED)


func _start_bounded_cleanup(order: TwiglingCraftOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_release_order_work_point(order.order_id)
	if not is_instance_valid(twigling):
		_task_ctrl.finish_craft_order(order, TwiglingWorkOrder.Status.CANCELLED)
		return
	if twigling.inventory.get_total_amount() > 0:
		if not _drop_inventory(twigling).succeeded:
			order.phase = TwiglingCraftOrder.Phase.DROP_CARGO
			_task_ctrl.set_craft_order_waiting(order, TwiglingCraftOrder.WaitReason.DESTINATION_INVALID)
			return
	order.cargo_manifest.clear()
	_task_ctrl.finish_craft_order(order, TwiglingWorkOrder.Status.CANCELLED)


func _record_forced_outputs(
	order: TwiglingCraftOrder,
	outputs: Array[ItemStack],
	processing: ProcessingComp
) -> SystemResult:
	var dropped := _drop_forced_outputs(processing, outputs)
	if not dropped.succeeded:
		return dropped
	var step_amount := _count_item(outputs, order.current_step_item_id)
	order.current_step_completed_amount += step_amount
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	if is_instance_valid(request) and order.current_step_item_id == request.target_item_id:
		_task_ctrl.record_craft_output(order, step_amount)
	return SystemResult.success("制作 pending 产物已经落地并记入真实产出。")


func _can_drop_forced_outputs(processing: ProcessingComp, outputs: Array[ItemStack]) -> SystemResult:
	var context := _get_processing_drop_context(processing)
	if not context.succeeded:
		return context
	var region := context.changes["region"] as RegionCtrl
	return region.region_drop_ctrl.can_drop_items(context.changes["origin"] as Vector2, outputs)


func _drop_forced_outputs(processing: ProcessingComp, outputs: Array[ItemStack]) -> SystemResult:
	var context := _get_processing_drop_context(processing)
	if not context.succeeded:
		return context
	var region := context.changes["region"] as RegionCtrl
	return region.region_drop_ctrl.try_drop_items(context.changes["origin"] as Vector2, outputs)


func _get_processing_drop_context(processing: ProcessingComp) -> SystemResult:
	if not is_instance_valid(processing) or not processing.get_parent() is Node2D:
		return SystemResult.failure("制作加工设施没有有效掉落来源。")
	for record: Dictionary in _get_facility_records(processing.active_recipe_id):
		if record["processing"] == processing:
			return SystemResult.success("制作加工掉落区域已经定位。", {
				"region": record["region"],
				"origin": (processing.get_parent() as Node2D).global_position,
			})
	return SystemResult.failure("制作加工设施不属于已注册区域。")


func _get_storage_records(access: int) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not is_instance_valid(region):
			continue
		for facility_comp: FacilityComp in facility_registry_ctrl.get_facilities_by_region(region_id):
			var assembly := _get_facility_assembly(facility_comp)
			for binder: FacilityStorageBinder in assembly.get("binders", []):
				_append_storage_record(records, region, facility_comp, binder, access)
	records.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return String(left["sort_key"]) < String(right["sort_key"])
	)
	return records


func _append_storage_record(
	records: Array[Dictionary],
	region: RegionCtrl,
	facility_comp: FacilityComp,
	binder: FacilityStorageBinder,
	access: int
) -> void:
	if not is_instance_valid(binder) or not binder.is_storage_available() or not binder.can_serve_transfer():
		return
	if access == StorageAccess.PICKUP and not binder.can_transfer_pickup():
		return
	if access == StorageAccess.DELIVERY and not binder.can_transfer_delivery():
		return
	var info := ConfigDb.facility.get_facility(facility_comp.facility_id)
	var sort_key := "%s|%s|%s" % [region.region_id, facility_comp.instance_id, binder.storage_key]
	records.append({
		"region": region,
		"region_id": region.region_id,
		"facility_comp": facility_comp,
		"facility_instance_id": facility_comp.instance_id,
		"binder": binder,
		"work_point": binder.work_point,
		"label": "%s / %s / %s" % [region.region_id, info.name, binder.storage_key],
		"sort_key": sort_key,
	})


func _get_facility_records(recipe_id: int) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not is_instance_valid(region):
			continue
		for facility_comp: FacilityComp in facility_registry_ctrl.get_facilities_by_region(region_id):
			var assembly := _get_facility_assembly(facility_comp)
			_append_facility_record(
				records,
				region,
				facility_comp,
				assembly.get("processing") as ProcessingComp,
				assembly.get("binders", []),
				recipe_id
			)
	records.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return String(left["sort_key"]) < String(right["sort_key"])
	)
	return records


# 返回制作域需要的现有设施装配，不把能力判断放入注册表。
# facility_comp：注册表返回的设施身份组件。
func _get_facility_assembly(facility_comp: FacilityComp) -> Dictionary:
	if not is_instance_valid(facility_comp) or not is_instance_valid(facility_comp.get_parent()):
		return {}
	for child: Node in facility_comp.get_parent().get_children():
		if child is FacilitySaveComp:
			var facility_save := child as FacilitySaveComp
			if facility_save.facility_comp == facility_comp:
				return {"processing": facility_save.processing_comp, "binders": facility_save.storage_binders}
		elif child is WorldTreeCtrl:
			var world_tree := child as WorldTreeCtrl
			if world_tree.facility_comp == facility_comp:
				return {
					"processing": world_tree.processing_comp,
					"binders": [world_tree.input_storage_binder, world_tree.water_storage_binder],
				}
	return {}


func _append_facility_record(
	records: Array[Dictionary],
	region: RegionCtrl,
	facility_comp: FacilityComp,
	processing: ProcessingComp,
	binders: Array,
	recipe_id: int
) -> void:
	if not is_instance_valid(facility_comp) or not is_instance_valid(processing) or facility_comp.level <= 0:
		return
	if recipe_id > 0 \
		and ConfigDb.facility.get_processing_recipe(facility_comp.facility_id, facility_comp.level, recipe_id) == null:
		return
	var input_binder: FacilityStorageBinder = null
	var output_binder: FacilityStorageBinder = null
	var catalyst_binder: FacilityStorageBinder = null
	for binder: FacilityStorageBinder in binders:
		if binder.container == processing.input_container:
			input_binder = binder
		elif binder.container == processing.output_container:
			output_binder = binder
		elif binder.container == processing.catalyst_container:
			catalyst_binder = binder
	if not is_instance_valid(input_binder) or not is_instance_valid(output_binder):
		return
	if not input_binder.can_serve_transfer() or not output_binder.can_serve_transfer():
		return
	var info := ConfigDb.facility.get_facility(facility_comp.facility_id)
	records.append({
		"region": region,
		"region_id": region.region_id,
		"facility_comp": facility_comp,
		"facility_id": facility_comp.facility_id,
		"facility_instance_id": facility_comp.instance_id,
		"level": facility_comp.level,
		"processing": processing,
		"input_binder": input_binder,
		"output_binder": output_binder,
		"catalyst_binder": catalyst_binder,
		"work_point": input_binder.work_point,
		"label": "%s / %s" % [region.region_id, info.name],
		"sort_key": "%s|%s" % [region.region_id, facility_comp.instance_id],
	})


func _resolve_storage_selector(selector: Dictionary, item_id: int, access: int) -> SystemResult:
	if item_id <= 0:
		return SystemResult.failure("制作存储目标物品无效。")
	var records := _get_storage_records(access)
	if selector.get("mode") == TwiglingCraftRequest.SelectorMode.SPECIFIC:
		for record: Dictionary in records:
			if _record_storage_selector(record) == selector:
				return SystemResult.success("指定制作存储端点有效。", record)
		return SystemResult.failure("指定制作存储端点失效。")
	for record: Dictionary in records:
		var container := (record["binder"] as FacilityStorageBinder).container
		if access == StorageAccess.PICKUP and container.get_amount(item_id) <= 0:
			continue
		if access == StorageAccess.DELIVERY and not container.can_add_item(item_id, 1):
			continue
		return SystemResult.success("自动制作存储端点有效。", record)
	return SystemResult.failure("没有可用制作存储端点。")


func _resolve_facility_selector(selector: Dictionary, recipe_id: int) -> SystemResult:
	var records := _get_facility_records(recipe_id)
	if selector.get("mode") == TwiglingCraftRequest.SelectorMode.SPECIFIC:
		for record: Dictionary in records:
			if _record_facility_selector(record) == selector:
				return SystemResult.success("指定制作设施有效。", record)
		return SystemResult.failure("指定制作设施失效。")
	if not records.is_empty():
		return SystemResult.success("自动制作设施有效。", records[0])
	return SystemResult.failure("没有支持当前配方的制作设施。")


func _get_facility_selector(request: TwiglingCraftRequest, recipe_id: int) -> Dictionary:
	var selector := request.facility_overrides.get(str(recipe_id), request.facility_default_selector) as Dictionary
	return selector.duplicate(true)


func _drop_inventory(twigling: TwiglingCtrl) -> SystemResult:
	var region := twigling.get_region_ctrl()
	var items := _inventory_items(twigling)
	if not is_instance_valid(region) or items.is_empty():
		return SystemResult.success()
	var plan := region.region_drop_ctrl.build_container_drop_plan(twigling.inventory, twigling.global_position, items)
	if not plan.succeeded:
		return plan
	if not region.region_drop_ctrl.commit_container_drop_plan(plan.changes):
		return SystemResult.failure("制作订单背包掉落提交失败。")
	if not region.region_drop_ctrl.publish_container_drop_plan(plan.changes):
		return SystemResult.failure("制作订单背包掉落发布失败。")
	return SystemResult.success("制作订单背包已经掉地。")


func _get_supply_selector(request: TwiglingCraftRequest, item_id: int, catalyst: bool) -> Dictionary:
	var overrides := request.catalyst_overrides if catalyst else request.ingredient_overrides
	var fallback := request.catalyst_default_selector if catalyst else request.ingredient_default_selector
	return (overrides.get(str(item_id), fallback) as Dictionary).duplicate(true)


func _update_destination_selector(order: TwiglingCraftOrder, twigling: TwiglingCtrl) -> void:
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	var item_id := _first_inventory_item(order)
	if not is_instance_valid(request) or not is_instance_valid(twigling) or item_id <= 0:
		return
	var selector := request.destination_overrides.get(str(item_id), request.destination_default_selector) as Dictionary
	order.destination_selector = selector.duplicate(true)


func _find_first_required_step(
	steps: Array[Dictionary],
	request: TwiglingCraftRequest,
	twigling: TwiglingCtrl
) -> int:
	for index: int in range(maxi(steps.size() - 1, 0)):
		var step := steps[index]
		var item_id := int(step["target_item_id"])
		var amount := int(step["target_amount"])
		if twigling.inventory.get_amount(item_id) >= amount:
			continue
		var selector := _get_supply_selector(request, item_id, false)
		var source := _resolve_storage_selector(selector, item_id, StorageAccess.PICKUP)
		if source.succeeded:
			var container := (source.changes["binder"] as FacilityStorageBinder).container
			if container.get_amount(item_id) >= amount:
				continue
		return index
	return maxi(steps.size() - 1, 0)


func _rebuild_saved_plan(order: TwiglingCraftOrder, twigling: TwiglingCtrl) -> SystemResult:
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	if not is_instance_valid(request) or not is_instance_valid(twigling):
		return SystemResult.failure("恢复制作计划时需求或执行者不存在。")
	var plan_result := TwiglingCraftPlan.build(request, twigling, order.planned_final_amount)
	if not plan_result.succeeded:
		return plan_result
	var plan := plan_result.changes["plan"] as TwiglingCraftPlan
	var step_index := -1
	for index: int in plan.steps.size():
		var step := plan.steps[index]
		if int(step["recipe_id"]) == order.current_recipe_id \
			and int(step["target_item_id"]) == order.current_step_item_id:
			step_index = index
			break
	if step_index < 0:
		return SystemResult.failure("恢复制作订单时当前步骤不在可重算计划中。")
	order.plan_steps.assign(plan.steps)
	order.current_step_index = step_index
	return SystemResult.success("制作订单计划已经重建。")


func _decrement_remaining_supply(order: TwiglingCraftOrder) -> void:
	var recipe := ConfigDb.recipe.get_recipe(order.current_recipe_id)
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if recipe == null or not facility.succeeded:
		return
	var recipe_info := ConfigDb.facility.get_processing_recipe(
		int(facility.changes["facility_id"]), int(facility.changes["level"]), order.current_recipe_id
	)
	_subtract_manifest(order.input_manifest, _pairs_to_manifest(recipe.inputs, recipe_info.batch_size))
	_subtract_manifest(
		order.catalyst_manifest,
		TwiglingCraftOrder.items_to_manifest(ConfigDb.recipe.get_cycle_catalysts(order.current_recipe_id))
	)


func _record_endpoint(record: Dictionary) -> Dictionary:
	return {
		"region_id": String(record["region_id"]),
		"facility_instance_id": String(record["facility_instance_id"]),
		"storage_key": String((record["binder"] as FacilityStorageBinder).storage_key),
	}


func _record_storage_selector(record: Dictionary) -> Dictionary:
	var selector := _record_endpoint(record)
	selector["mode"] = TwiglingCraftRequest.SelectorMode.SPECIFIC
	return selector


func _record_facility_selector(record: Dictionary) -> Dictionary:
	return {
		"mode": TwiglingCraftRequest.SelectorMode.SPECIFIC,
		"region_id": String(record["region_id"]),
		"facility_instance_id": String(record["facility_instance_id"]),
	}


func _get_missing_supply(
	input_manifest: Dictionary,
	catalyst_manifest: Dictionary,
	twigling: TwiglingCtrl,
	processing: ProcessingComp
) -> Dictionary:
	var missing := {}
	for raw_id: Variant in input_manifest:
		var item_id := int(raw_id)
		var have := twigling.inventory.get_amount(item_id) + processing.input_container.get_amount(item_id)
		if have < int(input_manifest[raw_id]):
			missing[str(item_id)] = int(input_manifest[raw_id]) - have
	for raw_id: Variant in catalyst_manifest:
		var item_id := int(raw_id)
		if item_id == WATER_ITEM_ID and _uses_network_water():
			continue
		var have := twigling.inventory.get_amount(item_id)
		if is_instance_valid(processing.catalyst_container):
			have += processing.catalyst_container.get_amount(item_id)
		if have < int(catalyst_manifest[raw_id]):
			missing[str(item_id)] = int(catalyst_manifest[raw_id]) - have
	return _sort_manifest(missing)


func _first_missing_cargo_item(order: TwiglingCraftOrder) -> int:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	var facility := _resolve_facility_selector(order.facility_selector, order.current_recipe_id)
	if not is_instance_valid(twigling) or not facility.succeeded:
		return 0
	var missing := _get_missing_supply(
		order.input_manifest,
		order.catalyst_manifest,
		twigling,
		facility.changes["processing"] as ProcessingComp
	)
	return int(missing.keys()[0]) if not missing.is_empty() else 0


func _required_supply_amount(order: TwiglingCraftOrder, item_id: int) -> int:
	var catalyst_amount := int(order.catalyst_manifest.get(str(item_id), 0))
	if item_id == WATER_ITEM_ID and _uses_network_water():
		catalyst_amount = 0
	return int(order.input_manifest.get(str(item_id), 0)) + catalyst_amount


func _uses_network_water() -> bool:
	return is_instance_valid(water_network_ctrl) and water_network_ctrl.is_network_enabled()


func _deposit_carried_network_water(
	order: TwiglingCraftOrder,
	twigling: TwiglingCtrl,
	processing: ProcessingComp
) -> void:
	if not _uses_network_water() or not is_instance_valid(processing.catalyst_container):
		return
	var required := int(order.catalyst_manifest.get(str(WATER_ITEM_ID), 0))
	var missing := maxi(required - processing.catalyst_container.get_amount(WATER_ITEM_ID), 0)
	var amount := mini(twigling.inventory.get_amount(WATER_ITEM_ID), missing)
	if amount <= 0:
		return
	var items: Array[ItemStack] = [ItemStack.new(WATER_ITEM_ID, amount)]
	twigling.inventory.try_transfer_items_to(processing.catalyst_container, items)


func _on_water_supply_changed() -> void:
	if is_instance_valid(_task_ctrl):
		_task_ctrl.mark_all_requests_dirty()


func _first_inventory_item(order: TwiglingCraftOrder) -> int:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		return 0
	var amounts := twigling.inventory.get_all_item_amounts()
	var ids: Array[int] = []
	ids.assign(amounts.keys())
	ids.sort()
	return ids[0] if not ids.is_empty() else 0


func _manifest_missing_from_container(manifest: Dictionary, container: ItemContainerComp) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	if manifest.is_empty():
		return result
	if not is_instance_valid(container):
		return TwiglingCraftOrder.manifest_to_items(manifest)
	for item: ItemStack in TwiglingCraftOrder.manifest_to_items(manifest):
		var amount := maxi(item.amount - container.get_amount(item.item_id), 0)
		if amount > 0:
			result.append(ItemStack.new(item.item_id, amount))
	return result


func _cap_manifest_to_container(manifest: Dictionary, container: ItemContainerComp) -> Dictionary:
	var result := {}
	for raw_id: Variant in manifest:
		var amount := mini(int(manifest[raw_id]), container.get_amount(int(raw_id)))
		if amount > 0:
			result[String(raw_id)] = amount
	return result


func _pairs_to_manifest(pairs: Array[GlobalConfig.ItemPair], multiplier: int) -> Dictionary:
	var result := {}
	for pair: GlobalConfig.ItemPair in pairs:
		result[str(pair.id)] = int(result.get(str(pair.id), 0)) + pair.amount * multiplier
	return result


func _multiply_items(items: Array[ItemStack], multiplier: int) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: ItemStack in items:
		result.append(ItemStack.new(item.item_id, item.amount * multiplier))
	return result


func _inventory_manifest(twigling: TwiglingCtrl) -> Dictionary:
	var result := {}
	for item_id: int in twigling.inventory.get_all_item_amounts():
		result[str(item_id)] = twigling.inventory.get_amount(item_id)
	return result


func _inventory_items(twigling: TwiglingCtrl) -> Array[ItemStack]:
	return TwiglingCraftOrder.manifest_to_items(_inventory_manifest(twigling))


func _add_manifest(target: Dictionary, items: Array[ItemStack]) -> void:
	for item: ItemStack in items:
		target[str(item.item_id)] = int(target.get(str(item.item_id), 0)) + item.amount


func _subtract_manifest(target: Dictionary, removed: Dictionary) -> void:
	for raw_id: Variant in removed:
		var next := int(target.get(raw_id, 0)) - int(removed[raw_id])
		if next > 0:
			target[raw_id] = next
		else:
			target.erase(raw_id)


func _sort_manifest(source: Dictionary) -> Dictionary:
	var ids: Array[int] = []
	for raw_id: Variant in source:
		ids.append(int(raw_id))
	ids.sort()
	var result := {}
	for item_id: int in ids:
		result[str(item_id)] = int(source[str(item_id)])
	return result


func _count_item(items: Array[ItemStack], item_id: int) -> int:
	var result := 0
	for item: ItemStack in items:
		if item.item_id == item_id:
			result += item.amount
	return result


func _get_output_amount(recipe: GlobalConfig.CommonRecipe, item_id: int) -> int:
	for output: GlobalConfig.ItemPair in recipe.outputs:
		if output.id == item_id:
			return output.amount
	return 0


func _recipe_produces_item(recipe: GlobalConfig.CommonRecipe, item_id: int) -> bool:
	return recipe != null and _get_output_amount(recipe, item_id) > 0


func _processing_wait_reason(message: String) -> TwiglingCraftOrder.WaitReason:
	if "输出" in message:
		return TwiglingCraftOrder.WaitReason.OUTPUT_FULL
	if "水网" in message or "淡水" in message:
		return TwiglingCraftOrder.WaitReason.NETWORK_SHORTAGE
	if "触媒" in message:
		return TwiglingCraftOrder.WaitReason.CATALYST_SHORTAGE
	return TwiglingCraftOrder.WaitReason.INPUT_SHORTAGE


func _get_water_request_priority(order: TwiglingCraftOrder) -> int:
	var request := _task_ctrl.get_request(order.request_id) as TwiglingCraftRequest
	if is_instance_valid(request) and request.mode == TwiglingWorkRequest.Mode.ONE_SHOT:
		return WATER_NETWORK_CTRL_SCRIPT.RequestPriority.ONCE_ORDER
	return WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND


func _is_stopping(order: TwiglingCraftOrder) -> bool:
	var request := _task_ctrl.get_request(order.request_id) as TwiglingWorkRequest
	return not is_instance_valid(request) or request.lifecycle != TwiglingWorkRequest.Lifecycle.ACTIVE


func _release_order_work_point(order_id: StringName) -> void:
	var work_point := _order_work_points.get(order_id) as WorkPointComp
	if is_instance_valid(work_point):
		work_point.release(order_id)
	_order_work_points.erase(order_id)


func _calculate_path_distance(origin: Vector2, path: PackedVector2Array) -> float:
	var distance := 0.0
	var previous := origin
	for point: Vector2 in path:
		distance += previous.distance_to(point)
		previous = point
	return distance


func _stop_follow_learning(twigling_id: StringName) -> void:
	var was_following := _followers.erase(twigling_id)
	var target := _follow_targets.get(twigling_id) as Marker2D
	var twigling := twigling_roster_ctrl.get_twigling(twigling_id) if is_instance_valid(twigling_roster_ctrl) else null
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"CRAFT_LEARNING_ENDED")
	if is_instance_valid(target):
		target.queue_free()
	_follow_targets.erase(twigling_id)
	if was_following:
		follow_learning_changed.emit(twigling_id, false)


func _on_twigling_created(twigling: TwiglingCtrl) -> void:
	bind_twigling(twigling)


func _on_facility_registered(facility: FacilityComp, _region_id: StringName) -> void:
	var processing := _get_facility_assembly(facility).get("processing") as ProcessingComp
	_connect_processing(processing)


func _on_twigling_tree_exiting(twigling_id: StringName) -> void:
	_stop_follow_learning(twigling_id)


func _on_night_started(_day: int) -> void:
	stop_all_follow_learning()
