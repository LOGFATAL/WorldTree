extends Node
class_name RegionDropCtrl

# 区域地面掉落控制器：独占掉落索引、落点、拾取、组合事务和存档状态。

# 新地面物品完成创建后发出。
# drop：已经进入区域索引的地面物品。
signal drop_created(drop: WorldItemDrop)

# 地面物品被完整拾取或恢复计划移除后发出。
# drop_id：已经退出区域索引的稳定 ID。
signal drop_removed(drop_id: StringName)

# 新掉落与同类合并时使用的最大距离。
const MERGE_DISTANCE := 16.0

# 来源附近和保底点使用的固定搜索半径。
const SEARCH_RADII: Array[float] = [0.0, 12.0, 24.0, 32.0]

# 每个非零半径使用的固定候选方向。
const SEARCH_DIRECTIONS: Array[Vector2] = [
	Vector2.DOWN,
	Vector2.RIGHT,
	Vector2.LEFT,
	Vector2.UP,
	Vector2(1.0, 1.0),
	Vector2(-1.0, 1.0),
	Vector2(1.0, -1.0),
	Vector2(-1.0, -1.0),
]

# 外部容器掉落计划刚建立、尚未写入真实状态。
const CONTAINER_DROP_PLAN_PREPARED: StringName = &"prepared"

# 外部容器掉落计划已经静默提交、尚未发布普通信号。
const CONTAINER_DROP_PLAN_COMMITTED: StringName = &"committed"

# 外部容器掉落计划已经完成信号发布。
const CONTAINER_DROP_PLAN_PUBLISHED: StringName = &"published"

# 当前掉落控制器所属区域。
@export var region_ctrl: RegionCtrl = null

# 当前区域动态地面物品的唯一父节点。
@export var drops_root: Node2D = null

# 来源附近没有安全位置时使用的区域保底点。
@export var drop_fallback: Marker2D = null

# 创建地面物品使用的统一场景。
@export var world_item_drop_scene: PackedScene = null

# drop_id 到真实 WorldItemDrop 节点的唯一索引。
var _drops: Dictionary[StringName, WorldItemDrop] = {}

# 当前正式玩家仍然重叠的掉落 ID 集合。
var _overlapping_drop_ids: Dictionary[StringName, bool] = {}

# 下一次创建新掉落时使用且永不回退的区域序号。
var _next_drop_index: int = 1

# 当前区域是否允许显示和拾取地面物品。
var _region_active: bool = true

# 当前是否正在执行一个不可重入的短时组合物品事务。
var _transaction_locked: bool = false

# 区域启停代次，用于淘汰旅行前遗留的 deferred 请求。
var _activation_generation: int = 0

# 当前是否已经安排一次稳定顺序拾取处理。
var _pickup_pass_scheduled: bool = false

# 当前绑定的唯一正式玩家。
var _player: PlayerCtrl = null

# 玩家背包变化监听当前是否已经连接。
var _inventory_listener_connected: bool = false


# 节点就绪时验证区域装配和空 DropsRoot 合同。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_ctrl), "RegionDropCtrl：缺少 RegionCtrl。")
	assert(region_ctrl.region_drop_ctrl == self, "RegionDropCtrl：RegionCtrl 没有反向关联当前控制器。")
	assert(is_instance_valid(drops_root), "RegionDropCtrl：缺少 DropsRoot。")
	assert(drops_root.get_parent() == region_ctrl, "RegionDropCtrl：DropsRoot 必须是区域根节点的直接子节点。")
	assert(is_instance_valid(drop_fallback), "RegionDropCtrl：缺少 DropFallback。")
	assert(drop_fallback.get_parent() == region_ctrl, "RegionDropCtrl：DropFallback 必须是区域根节点的直接子节点。")
	assert(world_item_drop_scene != null, "RegionDropCtrl：缺少 WorldItemDrop 场景。")
	assert(drops_root.get_child_count() == 0, "RegionDropCtrl：正式区域初始 DropsRoot 必须为空。")


# 绑定 Main 永久持有的唯一正式玩家。
# player：区域宿主提供的永久玩家。
func bind_player(player: PlayerCtrl) -> void:
	assert(is_instance_valid(player), "RegionDropCtrl：不能绑定无效玩家。")
	if _player == player:
		return
	_disconnect_inventory_listener()
	_player = player
	_refresh_inventory_listener()
	if _region_active:
		_set_all_pickups_enabled(true)
		_schedule_overlap_scan()


# 切换区域地面物品显示、拾取和背包变化监听。
# active：true 恢复当前区域掉落，false 保留数据并完全关闭检测。
func set_region_active(active: bool) -> void:
	_activation_generation += 1
	_region_active = active
	drops_root.visible = active
	_pickup_pass_scheduled = false

	if not active:
		_overlapping_drop_ids.clear()
		_disconnect_inventory_listener()
		_set_all_pickups_enabled(false)
		return

	_set_all_pickups_enabled(is_instance_valid(_player))
	_schedule_overlap_scan()


# 返回当前区域掉落系统是否可以接受运行时产物。
# 形参：无。
func is_runtime_ready() -> bool:
	return (
		_region_active
		and is_instance_valid(region_ctrl)
		and is_instance_valid(drops_root)
		and is_instance_valid(drop_fallback)
		and world_item_drop_scene != null
		and is_instance_valid(_player)
	)


# 无副作用地验证一批物品的背包接收和地面 overflow 计划。
# target：优先接收物品的目标容器。
# origin：运行时产物来源的全局坐标。
# items：准备按 item_id 升序分配的物品堆。
func can_distribute_items(target: ItemContainerComp, origin: Vector2, items: Array[ItemStack]) -> SystemResult:
	return _build_distribution_plan(target, origin, items)


# 把一批物品尽量放入目标容器，并把剩余数量安全放到所属区域地面。
# target：优先接收物品的目标容器。
# origin：运行时产物来源的全局坐标。
# items：准备按 item_id 升序分配的物品堆。
func try_distribute_items(target: ItemContainerComp, origin: Vector2, items: Array[ItemStack]) -> SystemResult:
	var plan_result := _build_distribution_plan(target, origin, items)
	if not plan_result.succeeded:
		return plan_result
	if _transaction_locked:
		return SystemResult.failure("区域物品事务正在执行。")

	_transaction_locked = true
	var ground_plan := plan_result.changes["ground_plan"] as Dictionary
	var container_plan := plan_result.changes["container_plan"] as Dictionary
	var new_drops := _commit_ground_plan(ground_plan, false)
	var container_committed := target.commit_slot_plan(container_plan)
	if not container_committed:
		GameLog.error(GameLog.INVENTORY, "地面状态建立后容器计划意外过期。", {"region_id": region_ctrl.region_id})
		assert(false, "RegionDropCtrl：同步容器计划不能在提交阶段过期。")
		_transaction_locked = false
		return SystemResult.failure("物品分配提交失败。")

	_enable_new_drops(new_drops)
	_transaction_locked = false
	return _build_distribution_success(items, target, plan_result.changes)


# 无副作用地验证一批物品能否完整落到区域地面。
# origin/items：运行时来源坐标和必须完整落地的物品堆。
func can_drop_items(origin: Vector2, items: Array[ItemStack]) -> SystemResult:
	if _transaction_locked or not is_runtime_ready() or not _is_finite_vector(origin):
		return SystemResult.failure("当前不能建立地面物品计划。")
	return _build_runtime_ground_plan(region_ctrl.to_local(origin), items)


# 把一批不属于任何容器的物品完整提交到区域地面。
# origin/items：运行时来源坐标和必须完整落地的物品堆。
func try_drop_items(origin: Vector2, items: Array[ItemStack]) -> SystemResult:
	var plan_result := can_drop_items(origin, items)
	if not plan_result.succeeded:
		return plan_result
	_transaction_locked = true
	var new_drops := _commit_ground_plan(plan_result.changes, false)
	_enable_new_drops(new_drops)
	_transaction_locked = false
	return SystemResult.success("物品已经完整放到区域地面。")


# 尝试把一个掉落的可接收部分转移到指定容器。
# drop_id：准备拾取的稳定地面 ID。
# target：接收物品的目标容器。
func try_pickup(drop_id: StringName, target: ItemContainerComp) -> SystemResult:
	if _transaction_locked:
		return SystemResult.failure("区域物品事务正在执行。")
	var drop := _drops.get(drop_id) as WorldItemDrop
	if not _region_active or not is_instance_valid(drop) or not is_instance_valid(target):
		return SystemResult.failure("地面物品或目标容器不可用。")

	var item := ItemStack.new(drop.item_id, drop.amount)
	var plan_result := target.build_partial_add_plan([item])
	if not plan_result.succeeded:
		return plan_result
	var accepted := _copy_item_stacks_from(plan_result.changes.get("accepted"))
	if accepted.is_empty():
		_refresh_inventory_listener()
		return SystemResult.success("背包当前没有拾取空间。", {"amount_picked": 0})

	var picked_amount := accepted[0].amount
	_transaction_locked = true
	if picked_amount == drop.amount:
		_overlapping_drop_ids.erase(drop_id)
		_drops.erase(drop_id)
		drop.set_pickup_enabled(false)
	else:
		drop.set_amount(drop.amount - picked_amount)

	var committed := target.commit_slot_plan(plan_result.changes)
	if not committed:
		GameLog.error(GameLog.INVENTORY, "拾取地面状态提交后容器计划意外过期。", {"drop_id": drop_id})
		assert(false, "RegionDropCtrl：同步拾取计划不能在提交阶段过期。")
		_transaction_locked = false
		return SystemResult.failure("拾取提交失败。")

	if picked_amount == item.amount:
		drop_removed.emit(drop_id)
		drop.queue_free()
	_transaction_locked = false
	_refresh_inventory_listener()
	return SystemResult.success("地面物品已经拾取。", {
		"drop_id": String(drop_id),
		"item_id": item.item_id,
		"amount_picked": picked_amount,
		"amount_remaining": item.amount - picked_amount,
	})


# 先建立地面最终状态，再从指定源槽移除精确数量。
# source：保存待掉地物品的源容器。
# source_slot_id：必须精确扣除的源槽位。
# item_id：准备掉地的物品 ID。
# amount：准备掉地的精确数量。
# origin：运行时来源的全局坐标。
func try_drop_from_container(
	source: ItemContainerComp,
	source_slot_id: int,
	item_id: int,
	amount: int,
	origin: Vector2
) -> SystemResult:
	if _transaction_locked or not is_runtime_ready() or not is_instance_valid(source):
		return SystemResult.failure("当前不能把容器物品放到地面。")
	var stack := source.get_stack(source_slot_id)
	if stack == null or stack.item_id != item_id or stack.amount < amount or amount <= 0:
		return SystemResult.failure("源槽位没有足够的指定物品。")
	if ConfigDb.item.get_item(item_id) == null:
		return SystemResult.failure("准备掉地的物品配置不存在。")

	var ground_result := _build_runtime_ground_plan(region_ctrl.to_local(origin), [ItemStack.new(item_id, amount)])
	if not ground_result.succeeded:
		return ground_result

	_transaction_locked = true
	var new_drops := _commit_ground_plan(ground_result.changes, false)
	var removed := source.try_remove_from_slot(source_slot_id, item_id, amount)
	if not removed:
		GameLog.error(GameLog.INVENTORY, "地面状态建立后源槽位扣除意外失败。", {"item_id": item_id, "amount": amount})
		assert(false, "RegionDropCtrl：同步源槽位计划不能在提交阶段过期。")
		_transaction_locked = false
		return SystemResult.failure("容器掉地提交失败。")

	_enable_new_drops(new_drops)
	_transaction_locked = false
	return SystemResult.success("剩余鼠标物品已经放到地面。", {"item_id": item_id, "amount": amount})


# 无副作用地建立从任意容器扣除指定物品并投放到区域地面的组合计划。
# source：保存待掉地物品的源容器。
# origin：运行时货物来源的全局坐标。
# items：必须从源容器完整扣除并落地的物品堆。
func build_container_drop_plan(
	source: ItemContainerComp,
	origin: Vector2,
	items: Array[ItemStack]
) -> SystemResult:
	if _transaction_locked or not is_runtime_ready() or not is_instance_valid(source):
		return SystemResult.failure("当前不能建立容器掉落计划。")
	if not _is_finite_vector(origin):
		return SystemResult.failure("容器掉落来源坐标无效。")
	var source_result := source.build_remove_plan(items)
	if not source_result.succeeded:
		return source_result
	var ground_result := _build_runtime_ground_plan(region_ctrl.to_local(origin), items)
	if not ground_result.succeeded:
		return ground_result
	return SystemResult.success("容器掉落计划已经建立。", {
		"owner": self,
		"state": CONTAINER_DROP_PLAN_PREPARED,
		"source": source,
		"source_plan": source_result.changes,
		"ground_plan": ground_result.changes,
		"new_drops": [],
	})


# 静默提交仍然有效的容器掉落计划，并保持区域事务锁直到发布。
# plan：build_container_drop_plan() 返回的 changes。
func commit_container_drop_plan(plan: Dictionary) -> bool:
	if _transaction_locked or not _is_owned_container_drop_plan(plan, CONTAINER_DROP_PLAN_PREPARED):
		return false
	var source := plan.get("source") as ItemContainerComp
	var source_plan := plan.get("source_plan", {}) as Dictionary
	var ground_plan := plan.get("ground_plan", {}) as Dictionary
	if not is_instance_valid(source) or get_save_data() != ground_plan.get("expected_save_data"):
		return false

	_transaction_locked = true
	if not source.commit_slot_plan(source_plan, false):
		_transaction_locked = false
		return false
	plan["new_drops"] = _commit_ground_plan(ground_plan, false, false)
	plan["state"] = CONTAINER_DROP_PLAN_COMMITTED
	return true


# 发布已经静默提交的源容器和新掉落信号，并释放区域事务锁。
# plan：当前控制器处于 committed 状态的容器掉落计划。
func publish_container_drop_plan(plan: Dictionary) -> bool:
	if not _transaction_locked or not _is_owned_container_drop_plan(plan, CONTAINER_DROP_PLAN_COMMITTED):
		return false
	var source := plan.get("source") as ItemContainerComp
	var source_plan := plan.get("source_plan", {}) as Dictionary
	var new_drops: Array[WorldItemDrop] = []
	for raw_drop: Variant in plan.get("new_drops", []):
		if raw_drop is WorldItemDrop and is_instance_valid(raw_drop):
			new_drops.append(raw_drop as WorldItemDrop)
	if not is_instance_valid(source) or not source.publish_slot_plan(source_plan):
		GameLog.error(GameLog.INVENTORY, "容器掉落静默提交后发布源容器信号失败。")
		assert(false, "RegionDropCtrl：已提交的容器掉落计划必须能够发布。")
		_transaction_locked = false
		return false
	for drop: WorldItemDrop in new_drops:
		drop_created.emit(drop)
	_enable_new_drops(new_drops)
	plan["state"] = CONTAINER_DROP_PLAN_PUBLISHED
	_transaction_locked = false
	return true


# 导出稳定排序后的区域掉落和下一序号。
# 形参：无。
func get_save_data() -> Dictionary:
	return {"drops": _get_specs_save_data(_get_current_specs()), "next_drop_index": _next_drop_index}


# 返回当前短时组合事务是否锁定，供睡眠保存入口拒绝半状态。
# 形参：无。
func is_transaction_locked() -> bool:
	return _transaction_locked


# 返回指定稳定 ID 的真实掉落节点，供区域测试和显式未来消费者使用。
# drop_id：准备查询的稳定掉落 ID。
func get_drop(drop_id: StringName) -> WorldItemDrop:
	var candidate: Variant = _drops.get(drop_id)
	return candidate as WorldItemDrop if is_instance_valid(candidate) else null


# 返回当前区域仍然存在的掉落数量。
# 形参：无。
func get_drop_count() -> int:
	return _drops.size()


# 返回下一次新建掉落使用的递增序号。
# 形参：无。
func get_next_drop_index() -> int:
	return _next_drop_index


# 为旧地面记录和配置 overflow 建立无副作用的组合恢复计划。
# raw_drops：schema v2 当前区域保存的掉落数组。
# saved_next_drop_index：schema v2 保存的下一序号。
# overflow：当前区域正式容器无法继续容纳的合法物品。
func build_restore_plan(raw_drops: Array, saved_next_drop_index: int, overflow: Array[ItemStack]) -> SystemResult:
	if not is_instance_valid(region_ctrl) or not is_instance_valid(drops_root) or not is_instance_valid(drop_fallback):
		return SystemResult.failure("区域掉落恢复依赖无效。")
	if world_item_drop_scene == null:
		return SystemResult.failure("区域掉落场景无效。")
	if saved_next_drop_index <= 0:
		return SystemResult.failure("区域掉落 next_drop_index 无效。")

	var maximum_saved_index := 0
	for raw_drop: Variant in raw_drops:
		if raw_drop is Dictionary:
			maximum_saved_index = maxi(maximum_saved_index, _parse_drop_index(StringName(String(raw_drop.get("drop_id", "")))))
	var planned_next := maxi(saved_next_drop_index, maximum_saved_index + 1)
	var specs: Array[Dictionary] = []
	var used_ids: Dictionary[StringName, bool] = {}
	var audit_messages: Array[String] = []

	for raw_drop: Variant in raw_drops:
		var saved_result := _build_saved_drop_spec(raw_drop)
		if not saved_result.succeeded:
			audit_messages.append(saved_result.message)
			continue
		var spec := saved_result.changes["spec"] as Dictionary
		var drop_id := spec["drop_id"] as StringName
		if used_ids.has(drop_id):
			drop_id = _make_drop_id(planned_next)
			planned_next += 1
			spec["drop_id"] = drop_id
			audit_messages.append("重复 drop_id 已重新分配。")
		used_ids[drop_id] = true
		specs.append(spec)

	var corrected_next := maxi(planned_next, _get_max_spec_index(specs) + 1)
	if corrected_next != saved_next_drop_index:
		audit_messages.append("next_drop_index 已按有效掉落序号修正。")
	var overflow_result := _add_items_to_specs(specs, corrected_next, _get_fallback_local_position(), overflow)
	if not overflow_result.succeeded:
		return overflow_result

	specs = overflow_result.changes["specs"] as Array[Dictionary]
	corrected_next = int(overflow_result.changes["next_drop_index"])
	_sort_specs(specs)
	return SystemResult.success("区域掉落恢复计划已经建立。", {
		"expected_save_data": get_save_data(),
		"specs": specs,
		"next_drop_index": corrected_next,
		"audit_messages": audit_messages,
		"save_data": {"drops": _get_specs_save_data(specs), "next_drop_index": corrected_next},
	})


# 静默提交已经通过全部跨区域预检的恢复计划。
# plan：build_restore_plan 返回的 changes。
func commit_restore_plan(plan: Dictionary) -> bool:
	if _transaction_locked or get_save_data() != plan.get("expected_save_data"):
		return false
	_transaction_locked = true
	_set_all_pickups_enabled(false)
	_overlapping_drop_ids.clear()
	_disconnect_inventory_listener()
	var new_drops := _commit_ground_plan(plan, false)
	for drop: WorldItemDrop in new_drops:
		drop.set_pickup_enabled(false)
	for message: String in plan.get("audit_messages", []):
		GameLog.warn(GameLog.INVENTORY, message, {"region_id": region_ctrl.region_id})
	_transaction_locked = false
	return true


# 构建一次运行时分配需要的容器计划和地面计划。
# 形参含义与 can_distribute_items 相同。
func _build_distribution_plan(
	target: ItemContainerComp,
	origin: Vector2,
	items: Array[ItemStack]
) -> SystemResult:
	if _transaction_locked:
		return SystemResult.failure("区域物品事务正在执行。")
	if not is_runtime_ready() or not is_instance_valid(target) or not _is_finite_vector(origin):
		return SystemResult.failure("区域掉落运行时依赖无效。")
	var container_result := target.build_partial_add_plan(items)
	if not container_result.succeeded:
		return container_result
	var overflow := _copy_item_stacks_from(container_result.changes.get("overflow"))
	var ground_result := _build_runtime_ground_plan(region_ctrl.to_local(origin), overflow)
	if not ground_result.succeeded:
		return ground_result
	return SystemResult.success("物品分配计划已经建立。", {
		"container_plan": container_result.changes,
		"ground_plan": ground_result.changes,
		"accepted": _copy_item_stacks_from(container_result.changes.get("accepted")),
		"overflow": overflow,
	})


# 使用当前区域地面状态建立运行时 overflow 计划。
# origin_local：来源在区域根节点下的局部坐标。
# items：需要落地的合法物品堆。
func _build_runtime_ground_plan(origin_local: Vector2, items: Array[ItemStack]) -> SystemResult:
	var specs := _get_current_specs()
	var add_result := _add_items_to_specs(specs, _next_drop_index, origin_local, items)
	if not add_result.succeeded:
		return add_result
	return SystemResult.success("地面物品计划已经建立。", {
		"expected_save_data": get_save_data(),
		"specs": add_result.changes["specs"],
		"next_drop_index": add_result.changes["next_drop_index"],
	})


# 把物品加入掉落规格副本，优先合并并使用固定落点搜索。
# specs：当前或恢复后的掉落规格。
# next_drop_index：本次计划开始时的下一序号。
# origin_local：优先搜索的区域局部来源点。
# items：准备落地的合法物品堆。
func _add_items_to_specs(
	specs: Array[Dictionary],
	next_drop_index: int,
	origin_local: Vector2,
	items: Array[ItemStack]
) -> SystemResult:
	var normalized := _normalize_items(items)
	if not items.is_empty() and normalized.is_empty():
		return SystemResult.failure("掉地请求包含无效物品。")
	var planned_specs := specs.duplicate(true) as Array[Dictionary]
	var planned_next := next_drop_index

	for item: ItemStack in normalized:
		var position_result := _find_drop_position(origin_local, planned_specs, item.item_id)
		if not position_result.succeeded:
			return position_result
		var local_position := position_result.changes["position"] as Vector2
		var merge_index := _find_merge_spec_index(planned_specs, item.item_id, local_position)
		if merge_index >= 0:
			planned_specs[merge_index]["amount"] = int(planned_specs[merge_index]["amount"]) + item.amount
			continue

		planned_specs.append({
			"drop_id": _make_drop_id(planned_next),
			"item_id": item.item_id,
			"amount": item.amount,
			"position": local_position,
		})
		planned_next += 1

	_sort_specs(planned_specs)
	return SystemResult.success("地面物品规格已经规划。", {
		"specs": planned_specs,
		"next_drop_index": planned_next,
	})


# 按来源点、固定半径、固定方向和 DropFallback 搜索安全位置。
# origin_local：优先搜索的区域局部坐标。
# specs：用于避免本批不同物品完全重叠的计划规格。
# item_id：准备放置的物品 ID。
func _find_drop_position(origin_local: Vector2, specs: Array[Dictionary], item_id: int) -> SystemResult:
	for center: Vector2 in [origin_local, _get_fallback_local_position()]:
		for candidate: Vector2 in _get_search_candidates(center):
			if _is_position_available(candidate) and not _has_other_item_at(specs, item_id, candidate):
				return SystemResult.success("找到地面物品落点。", {"position": candidate})

	var fallback := _get_fallback_local_position()
	if _is_position_available(fallback):
		return SystemResult.success("使用允许重叠的区域保底落点。", {"position": fallback})
	return SystemResult.failure("区域 DropFallback 不可到达或被阻挡。")


# 返回一个中心点对应的固定顺序候选坐标。
# center：来源点或 DropFallback 的区域局部坐标。
func _get_search_candidates(center: Vector2) -> Array[Vector2]:
	var result: Array[Vector2] = [center]
	for radius: float in SEARCH_RADII:
		if is_zero_approx(radius):
			continue
		for direction: Vector2 in SEARCH_DIRECTIONS:
			result.append(center + direction.normalized() * radius)
	return result


# 判断局部坐标位于区域内且没有静态物理阻挡。
# local_position：准备放置掉落的区域局部坐标。
func _is_position_available(local_position: Vector2) -> bool:
	if not region_ctrl.contains_local_position(local_position):
		return false
	if not is_inside_tree() or region_ctrl.get_world_2d() == null:
		return true

	var query := PhysicsPointQueryParameters2D.new()
	query.position = region_ctrl.to_global(local_position)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	if is_instance_valid(_player):
		query.exclude = [_player.get_rid()]
	return region_ctrl.get_world_2d().direct_space_state.intersect_point(query, 1).is_empty()


# 判断计划中是否已有不同物品占据同一普通候选点。
# specs：当前计划规格；item_id：当前物品；local_position：候选坐标。
func _has_other_item_at(specs: Array[Dictionary], item_id: int, local_position: Vector2) -> bool:
	for spec: Dictionary in specs:
		if int(spec["item_id"]) != item_id and (spec["position"] as Vector2).is_equal_approx(local_position):
			return true
	return false


# 返回指定位置附近同类掉落中数值序号最小的规格下标。
# specs：当前计划规格；item_id：准备合并的物品；local_position：新落点。
func _find_merge_spec_index(specs: Array[Dictionary], item_id: int, local_position: Vector2) -> int:
	var result := -1
	var smallest_index := 0x7FFFFFFF
	for spec_index in specs.size():
		var spec := specs[spec_index]
		if int(spec["item_id"]) != item_id:
			continue
		if (spec["position"] as Vector2).distance_to(local_position) > MERGE_DISTANCE:
			continue
		var numeric_index := _parse_drop_index(spec["drop_id"] as StringName)
		if numeric_index > 0 and numeric_index < smallest_index:
			smallest_index = numeric_index
			result = spec_index
	return result


# 把完整地面计划写入节点索引，并返回本次新建且尚未开放检测的节点。
# plan：运行时或恢复阶段生成的地面计划。
# enable_new：true 立即开放新节点；组合事务中必须传 false。
func _commit_ground_plan(
	plan: Dictionary,
	enable_new: bool,
	emit_creation_signals: bool = true
) -> Array[WorldItemDrop]:
	assert(get_save_data() == plan.get("expected_save_data"), "RegionDropCtrl：地面计划已经过期。")
	var specs := plan.get("specs", []) as Array[Dictionary]
	var desired_ids: Dictionary[StringName, bool] = {}
	var new_drops: Array[WorldItemDrop] = []

	for spec: Dictionary in specs:
		var drop_id := spec["drop_id"] as StringName
		desired_ids[drop_id] = true
		var drop := _drops.get(drop_id) as WorldItemDrop
		if not is_instance_valid(drop):
			drop = world_item_drop_scene.instantiate() as WorldItemDrop
			assert(drop != null, "RegionDropCtrl：WorldItemDrop 场景根节点类型无效。")
			drops_root.add_child(drop)
			drop.setup(drop_id, int(spec["item_id"]), int(spec["amount"]))
			drop.player_entered.connect(_on_drop_player_entered)
			drop.player_exited.connect(_on_drop_player_exited)
			drop.set_pickup_enabled(false)
			_drops[drop_id] = drop
			new_drops.append(drop)
			if emit_creation_signals:
				drop_created.emit(drop)
		else:
			drop.set_amount(int(spec["amount"]))
		drop.position = spec["position"] as Vector2

	for existing_id: StringName in _drops.keys():
		if desired_ids.has(existing_id):
			continue
		var removed_drop := _drops[existing_id]
		_overlapping_drop_ids.erase(existing_id)
		_drops.erase(existing_id)
		if is_instance_valid(removed_drop):
			removed_drop.set_pickup_enabled(false)
			removed_drop.queue_free()
		drop_removed.emit(existing_id)

	_next_drop_index = int(plan.get("next_drop_index", _next_drop_index))
	if enable_new:
		_enable_new_drops(new_drops)
	return new_drops


# 判断外部容器掉落计划是否属于当前控制器并处于指定状态。
# plan：候选计划；expected_state：当前 API 接受的唯一生命周期状态。
func _is_owned_container_drop_plan(plan: Dictionary, expected_state: StringName) -> bool:
	return plan.get("owner") == self and plan.get("state", &"") == expected_state


# 在组合事务完成容器提交后开放新建掉落检测。
# drops：本次新创建且仍有效的地面物品节点。
func _enable_new_drops(drops: Array[WorldItemDrop]) -> void:
	if not _region_active:
		return
	for drop: WorldItemDrop in drops:
		if is_instance_valid(drop):
			drop.set_pickup_enabled(true)


# 统一切换全部现有掉落的检测状态。
# enabled：true 仅在玩家有效时开放，false 立即关闭。
func _set_all_pickups_enabled(enabled: bool) -> void:
	for drop: WorldItemDrop in _drops.values():
		if is_instance_valid(drop):
			drop.set_pickup_enabled(enabled)


# 处理 WorldItemDrop 上报的正式玩家进入事件。
# drop：发生重叠的掉落；player：进入范围的玩家。
func _on_drop_player_entered(drop: WorldItemDrop, player: PlayerCtrl) -> void:
	if not _region_active or player != _player or not is_instance_valid(drop):
		return
	_overlapping_drop_ids[drop.drop_id] = true
	_refresh_inventory_listener()
	_schedule_pickup_pass()


# 处理 WorldItemDrop 上报的正式玩家离开事件。
# drop：结束重叠的掉落；player：离开范围的玩家。
func _on_drop_player_exited(drop: WorldItemDrop, player: PlayerCtrl) -> void:
	if player != _player or not is_instance_valid(drop):
		return
	_overlapping_drop_ids.erase(drop.drop_id)
	_refresh_inventory_listener()


# 安排一次 deferred 稳定顺序拾取，合并同一物理批次的回调。
# 形参：无。
func _schedule_pickup_pass() -> void:
	if _pickup_pass_scheduled or not _region_active:
		return
	_pickup_pass_scheduled = true
	call_deferred(&"_process_pickup_candidates", _activation_generation)


# 按 item_id 和 drop_id 数值序号处理当前全部重叠候选。
# generation：安排请求时的区域激活代次。
func _process_pickup_candidates(generation: int) -> void:
	_pickup_pass_scheduled = false
	if generation != _activation_generation or not _region_active or _transaction_locked:
		return
	if not is_instance_valid(_player) or not is_instance_valid(_player.item_container):
		return

	var candidates: Array[WorldItemDrop] = []
	for drop_id: StringName in _overlapping_drop_ids.keys():
		var drop := get_drop(drop_id)
		if is_instance_valid(drop) and drop.is_player_overlapping(_player):
			candidates.append(drop)
		else:
			_overlapping_drop_ids.erase(drop_id)
	candidates.sort_custom(Callable(self, "_drop_precedes"))

	for drop: WorldItemDrop in candidates:
		if not _region_active or generation != _activation_generation:
			break
		try_pickup(drop.drop_id, _player.item_container)
	_refresh_inventory_listener()


# 玩家背包变化时只安排一次 deferred 重试，不在信号栈中重入。
# 三个形参对应 ItemContainerComp.slot_changed，当前逻辑不读取具体槽位。
func _on_player_inventory_changed(_slot_id: int, _previous: ItemStack, _current: ItemStack) -> void:
	_schedule_pickup_pass()


# 根据当前重叠集合连接或断开玩家背包变化监听。
# 形参：无。
func _refresh_inventory_listener() -> void:
	var should_connect := _region_active and not _overlapping_drop_ids.is_empty()
	should_connect = should_connect and is_instance_valid(_player) and is_instance_valid(_player.item_container)
	if should_connect and not _inventory_listener_connected:
		_player.item_container.slot_changed.connect(_on_player_inventory_changed)
		_inventory_listener_connected = true
	elif not should_connect:
		_disconnect_inventory_listener()


# 断开当前玩家背包变化监听。
# 形参：无。
func _disconnect_inventory_listener() -> void:
	if _inventory_listener_connected and is_instance_valid(_player) and is_instance_valid(_player.item_container):
		if _player.item_container.slot_changed.is_connected(_on_player_inventory_changed):
			_player.item_container.slot_changed.disconnect(_on_player_inventory_changed)
	_inventory_listener_connected = false


# 区域激活后等待下一物理帧，主动发现已经重叠的玩家。
# 形参：无。
func _schedule_overlap_scan() -> void:
	var generation := _activation_generation
	_scan_overlaps_after_physics(generation)


# 下一物理帧扫描全部合法掉落，避免只依赖新的 body_entered。
# generation：激活时保存的代次。
func _scan_overlaps_after_physics(generation: int) -> void:
	await get_tree().physics_frame
	if generation != _activation_generation or not _region_active or not is_instance_valid(_player):
		return
	for drop: WorldItemDrop in _drops.values():
		if is_instance_valid(drop) and drop.is_player_overlapping(_player):
			_overlapping_drop_ids[drop.drop_id] = true
	_refresh_inventory_listener()
	_schedule_pickup_pass()


# 从一条旧存档记录构建经过当前内容与地图校验的运行时规格。
# raw_drop：schema v2 drops 数组中的单条 Variant。
func _build_saved_drop_spec(raw_drop: Variant) -> SystemResult:
	if not raw_drop is Dictionary:
		return SystemResult.failure("旧地面记录不是 Dictionary，已清理。")
	var data := raw_drop as Dictionary
	if data.size() != 4 or not data.has_all(["drop_id", "item_id", "amount", "position"]):
		return SystemResult.failure("旧地面记录字段无效，已清理。")
	if not data["drop_id"] is String or _parse_drop_index(StringName(String(data["drop_id"]))) <= 0:
		return SystemResult.failure("旧地面记录 drop_id 无效，已清理。")
	if not _is_saved_positive_integer(data["item_id"]) or not _is_saved_positive_integer(data["amount"]):
		return SystemResult.failure("旧地面记录物品或数量无效，已清理。")
	var item_id := int(data["item_id"])
	if ConfigDb.item.get_item(item_id) == null:
		return SystemResult.failure("旧地面记录物品配置已失效，已清理。")
	var position_result := _parse_saved_position(data["position"])
	if not position_result.succeeded:
		return position_result

	var local_position := position_result.changes["position"] as Vector2
	if not _is_position_available(local_position):
		var relocated := _find_saved_relocation(local_position, item_id)
		if not relocated.succeeded:
			return SystemResult.failure("旧地面记录位置已失效且无法迁移，已清理。")
		local_position = relocated.changes["position"] as Vector2

	return SystemResult.success("旧地面记录有效。", {"spec": {
		"drop_id": StringName(String(data["drop_id"])),
		"item_id": item_id,
		"amount": int(data["amount"]),
		"position": local_position,
	}})


# 只在旧位置周围按固定候选搜索迁移点，不使用区域保底强制保留。
# old_position：旧档中的区域局部位置；item_id：旧掉落物品 ID。
func _find_saved_relocation(old_position: Vector2, item_id: int) -> SystemResult:
	for candidate: Vector2 in _get_search_candidates(old_position):
		if _is_position_available(candidate):
			return SystemResult.success("旧地面位置已经迁移。", {"position": candidate, "item_id": item_id})
	return SystemResult.failure("旧地面位置没有可用迁移点。")


# 解析旧存档中的有限二维局部坐标。
# raw_position：期望包含 x、y 的 Dictionary。
func _parse_saved_position(raw_position: Variant) -> SystemResult:
	if not raw_position is Dictionary:
		return SystemResult.failure("旧地面记录 position 无效，已清理。")
	var data := raw_position as Dictionary
	if data.size() != 2 or not data.has_all(["x", "y"]):
		return SystemResult.failure("旧地面记录 position 字段无效，已清理。")
	if not _is_finite_number(data["x"]) or not _is_finite_number(data["y"]):
		return SystemResult.failure("旧地面记录 position 数值无效，已清理。")
	return SystemResult.success("旧地面位置有效。", {"position": Vector2(float(data["x"]), float(data["y"]))})


# 返回当前节点索引的稳定规格副本。
# 形参：无。
func _get_current_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for drop: WorldItemDrop in _drops.values():
		if is_instance_valid(drop):
			specs.append({
				"drop_id": drop.drop_id,
				"item_id": drop.item_id,
				"amount": drop.amount,
				"position": drop.position,
			})
	_sort_specs(specs)
	return specs


# 把运行时掉落规格转换成 schema v2 基础 JSON 数据。
# specs：已经经过验证并按 drop_id 数值序号排序的规格。
func _get_specs_save_data(specs: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for spec: Dictionary in specs:
		var local_position := spec["position"] as Vector2
		result.append({
			"drop_id": String(spec["drop_id"]),
			"item_id": int(spec["item_id"]),
			"amount": int(spec["amount"]),
			"position": {"x": local_position.x, "y": local_position.y},
		})
	return result


# 按 drop_id 数值序号排序运行时规格。
# specs：准备原地排序的规格数组。
func _sort_specs(specs: Array[Dictionary]) -> void:
	specs.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return _parse_drop_index(left["drop_id"] as StringName) < _parse_drop_index(right["drop_id"] as StringName)
	)


# 按 item_id、drop_id 数值序号排序拾取候选。
# left：左侧候选；right：右侧候选。
func _drop_precedes(left: WorldItemDrop, right: WorldItemDrop) -> bool:
	if left.item_id != right.item_id:
		return left.item_id < right.item_id
	return _parse_drop_index(left.drop_id) < _parse_drop_index(right.drop_id)


# 生成当前区域下的稳定递增 drop_id。
# numeric_index：当前区域独占分配的正整数序号。
func _make_drop_id(numeric_index: int) -> StringName:
	return StringName("%s:%d" % [region_ctrl.region_id, numeric_index])


# 解析当前区域合法 drop_id 的正整数后缀，非法时返回零。
# drop_id：准备验证和排序的稳定 ID。
func _parse_drop_index(drop_id: StringName) -> int:
	var parts := String(drop_id).split(":")
	if parts.size() != 2 or parts[0] != String(region_ctrl.region_id) or not parts[1].is_valid_int():
		return 0
	var numeric_index := int(parts[1])
	return numeric_index if numeric_index > 0 and str(numeric_index) == parts[1] else 0


# 返回一组规格中的最大 drop_id 数值序号。
# specs：准备检查的掉落规格。
func _get_max_spec_index(specs: Array[Dictionary]) -> int:
	var result := 0
	for spec: Dictionary in specs:
		result = maxi(result, _parse_drop_index(spec["drop_id"] as StringName))
	return result


# 返回 DropFallback 在区域根节点下的局部坐标。
# 形参：无。
func _get_fallback_local_position() -> Vector2:
	return region_ctrl.to_local(drop_fallback.global_position)


# 汇总、排序并复制一批合法掉地物品。
# items：准备标准化的物品堆。
func _normalize_items(items: Array[ItemStack]) -> Array[ItemStack]:
	var totals: Dictionary[int, int] = {}
	for item: ItemStack in items:
		if item == null or not item.is_valid() or ConfigDb.item.get_item(item.item_id) == null:
			return []
		totals[item.item_id] = totals.get(item.item_id, 0) + item.amount
	var item_ids: Array[int] = []
	for item_id: int in totals:
		item_ids.append(item_id)
	item_ids.sort()
	var result: Array[ItemStack] = []
	for item_id: int in item_ids:
		result.append(ItemStack.new(item_id, totals[item_id]))
	return result


# 从 Variant 数组复制合法 ItemStack；非数组返回空结果。
# raw_items：计划 changes 中的 accepted 或 overflow。
func _copy_item_stacks_from(raw_items: Variant) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	if not raw_items is Array:
		return result
	for raw_item: Variant in raw_items as Array:
		if raw_item is ItemStack:
			result.append((raw_item as ItemStack).copy())
	return result


# 构造一次运行时物品分配完成结果。
# items：原始请求；target：最终容器；changes：分配计划变化。
func _build_distribution_success(
	items: Array[ItemStack],
	target: ItemContainerComp,
	changes: Dictionary
) -> SystemResult:
	var added := _stacks_to_amounts(_copy_item_stacks_from(changes.get("accepted")))
	var dropped := _stacks_to_amounts(_copy_item_stacks_from(changes.get("overflow")))
	var totals: Dictionary[int, int] = {}
	for item: ItemStack in _normalize_items(items):
		totals[item.item_id] = target.get_amount(item.item_id)
	return SystemResult.success("物品已经在背包和地面之间安全分配。", {
		"items_added": added,
		"items_dropped": dropped,
		"item_totals": totals,
	})


# 把物品堆数组转换成 item_id 到数量的稳定字典。
# items：已经按 item_id 排序的物品堆。
func _stacks_to_amounts(items: Array[ItemStack]) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for item: ItemStack in items:
		result[item.item_id] = result.get(item.item_id, 0) + item.amount
	return result


# 判断二维坐标的两个分量都是有限数。
# value：准备验证的全局或局部坐标。
func _is_finite_vector(value: Vector2) -> bool:
	return not is_nan(value.x) and not is_inf(value.x) and not is_nan(value.y) and not is_inf(value.y)


# 判断存档值是否为大于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0


# 判断存档值是否为有限数字。
# value：准备检查的 JSON 数字。
func _is_finite_number(value: Variant) -> bool:
	return (value is int or value is float) and not is_nan(float(value)) and not is_inf(float(value))
