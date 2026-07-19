extends Node
class_name TwigNestCtrl

# 唯一嫩枝巢庭领域控制器：独占容量、首次出生、培育 pending、成本事务和夜晚出生计划。

# 待出生请求的来源类型。
enum PendingKind {
	# 当前没有待出生请求。
	NONE,

	# 修复巢庭后自动排入的首次免费出生。
	FIRST_FREE,

	# 玩家已经支付完整成本的普通培育。
	PAID,
}

# 夜晚出生预检没有待处理请求。
const NIGHT_NO_PENDING: StringName = &"no_pending"

# 夜晚出生计划已经准备完成。
const NIGHT_READY: StringName = &"ready"

# 夜晚暂时没有合法释放位置。
const NIGHT_WAITING_FOR_SPACE: StringName = &"waiting_for_space"

# 淡水允许组合使用的稳定物品 ID。
const WATER_ITEM_ID: int = 1001

# 内部巢庭区域的稳定 ID。
const NEST_REGION_ID: StringName = &"twigling_nest"

# 修复参与计划刚建立、尚未写入 pending。
const REPAIR_PLAN_PREPARED: StringName = &"prepared"

# 修复参与计划已经写入 pending、尚未发布信号。
const REPAIR_PLAN_COMMITTED: StringName = &"committed"

# 修复参与计划已经完成信号发布。
const REPAIR_PLAN_PUBLISHED: StringName = &"published"

# 修复参与计划已经取消或回滚。
const REPAIR_PLAN_ROLLED_BACK: StringName = &"rolled_back"

# 培育请求完整提交后发出。
# kind：本次排入的 FIRST_FREE 或 PAID 类型。
# type_id：本次请求对应的稳定嫩枝类型 ID。
signal cultivation_submitted(kind: PendingKind, type_id: int)

# 夜晚成功创建一只嫩枝并清理 pending 后发出。
# kind：本次完成的 FIRST_FREE 或 PAID 类型。
# twigling：已经登记到正式名册的小人实例。
signal birth_completed(kind: PendingKind, twigling: TwiglingCtrl)

# 巢庭首次出生或 pending 的完整领域状态变化后发出。
signal nest_state_changed()

# 外部巢庭的设施身份和当前等级所有者。
@export var facility_comp: FacilityComp = null

# 世界树中央淡水容器的正式所有者。
var world_tree_ctrl: WorldTreeCtrl = null

# Main 会话中唯一的嫩枝名册。
var roster_ctrl: TwiglingRosterCtrl = null

# Main 启动时已经缓存并验证的内部巢庭区域。
var internal_region: RegionCtrl = null

# 内部区域中当前区域激活时使用的出生点。
var birth_spawn_point: Marker2D = null

# 内部区域中全部稳定释放点的父节点。
var release_points_root: Node2D = null

# 第一只免费嫩枝是否已经在正式名册中创建。
var first_birth_completed: bool = false

# 当前唯一待出生请求类型。
var pending_kind: PendingKind = PendingKind.NONE

# 当前待出生请求对应的稳定嫩枝类型 ID；零表示无 pending。
var pending_type_id: int = 0

# 修复、培育、夜晚出生或恢复事务正在执行。
var _transaction_locked: bool = false

# 事务发生不可恢复错误后拒绝后续修改。
var _transaction_faulted: bool = false

# prepare_night_birth() 保存到同一次同步夜晚提交的临时计划。
var _night_plan: Dictionary = {}

# 当前是否已经向 NightService 注册。
var _night_registered: bool = false


# 节点就绪时验证外部巢庭身份；跨区域引用由 RegionHostCtrl 随后绑定。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(facility_comp), "TwigNestCtrl：缺少 FacilityComp。")
	assert(facility_comp.level >= 0, "TwigNestCtrl：设施等级不能为负数。")


# 离开场景树时注销唯一巢庭并清理临时计划。
# 形参：无。
func _exit_tree() -> void:
	if _night_registered:
		NightService.unregister_twig_nest(self)
	_night_registered = false
	_night_plan.clear()


# 绑定 Main 永久所有者和预加载的内部区域，并注册夜晚阶段。
# world_tree：正式世界树控制器。
# roster：正式嫩枝名册。
# region：已经加入 RegionHostCtrl 缓存的内部巢庭区域。
func bind_runtime(world_tree: WorldTreeCtrl, roster: TwiglingRosterCtrl, region: RegionCtrl) -> SystemResult:
	if not is_instance_valid(world_tree) or not is_instance_valid(roster) or not is_instance_valid(region):
		return SystemResult.failure("巢庭运行时绑定缺少有效依赖。")
	if is_instance_valid(world_tree_ctrl) and world_tree_ctrl != world_tree:
		return SystemResult.failure("巢庭不能重复绑定不同世界树。")
	if is_instance_valid(roster_ctrl) and roster_ctrl != roster:
		return SystemResult.failure("巢庭不能重复绑定不同嫩枝名册。")
	if is_instance_valid(internal_region) and internal_region != region:
		return SystemResult.failure("巢庭不能重复绑定不同内部区域。")

	world_tree_ctrl = world_tree
	roster_ctrl = roster
	internal_region = region
	birth_spawn_point = region.spawn_points.get_node_or_null("BirthSpawnPoint") as Marker2D
	release_points_root = region.spawn_points.get_node_or_null("ReleasePoints") as Node2D
	var validation := _validate_runtime_contract(maxi(facility_comp.level, 1))
	if not validation.succeeded:
		return validation
	if not _night_registered:
		_night_registered = NightService.register_twig_nest(self)
		if not _night_registered:
			return SystemResult.failure("巢庭注册夜晚结算失败。")
	return SystemResult.success("巢庭运行时依赖已经绑定。")


# 返回当前设施等级配置的巢庭容量；Level 0 返回零。
# 形参：无。
func get_capacity() -> int:
	return ConfigDb.twig_nest.get_capacity(facility_comp.level) if facility_comp.level > 0 else 0


# 返回当前是否存在一个待出生请求。
# 形参：无。
func get_pending_count() -> int:
	return 0 if pending_kind == PendingKind.NONE else 1


# 返回当前待出生请求的类型。
# 形参：无。
func get_pending_kind() -> PendingKind:
	return pending_kind


# 返回当前待出生请求对应的嫩枝类型 ID。
# 形参：无。
func get_pending_type_id() -> int:
	return pending_type_id


# 返回第一只免费嫩枝是否已经完成出生。
# 形参：无。
func is_first_birth_completed() -> bool:
	return first_birth_completed


# 返回正式名册当前登记的小人数量。
# 形参：无。
func get_occupied_count() -> int:
	return roster_ctrl.get_twiglings().size() if is_instance_valid(roster_ctrl) else 0


# 返回当前等级扣除名册和 pending 后的剩余容量。
# 形参：无。
func get_available_capacity() -> int:
	return maxi(get_capacity() - get_occupied_count() - get_pending_count(), 0)


# 返回当前等级首个可培育类型 ID；无配置时返回零。
# 形参：无。
func get_default_type_id() -> int:
	if facility_comp.level <= 0:
		return 0
	var type_ids := ConfigDb.twig_nest.get_twigling_type_ids(facility_comp.level)
	return type_ids[0] if not type_ids.is_empty() else 0


# 返回当前默认嫩枝类型按物品汇总后的培育成本。
# 形参：无。
func get_current_cultivation_costs() -> Array[ItemStack]:
	return ConfigDb.twig_nest.get_cultivation_costs(get_default_type_id())


# 返回玩家背包和世界树中央水槽中可用于培育的淡水总量。
# player_inventory：当前玩家背包。
func get_available_water(player_inventory: ItemContainerComp) -> int:
	if not is_instance_valid(player_inventory) or not is_instance_valid(world_tree_ctrl):
		return 0
	return player_inventory.get_amount(WATER_ITEM_ID) + world_tree_ctrl.water_container.get_amount(WATER_ITEM_ID)


# 无副作用验证巢庭能否作为 Lv0 修复事务的领域参与者。
# target_level：通用修复准备提交的目标等级。
func can_prepare_facility_repair(target_level: int) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	if facility_comp.level != 0 or target_level <= 0:
		return SystemResult.failure("当前巢庭不能进入修复激活状态。")
	if first_birth_completed or pending_kind != PendingKind.NONE or pending_type_id != 0:
		return SystemResult.failure("Level 0 巢庭状态与首次出生合同冲突。")
	var contract_validation := _validate_runtime_contract(target_level)
	if not contract_validation.succeeded:
		return contract_validation
	var type_ids := ConfigDb.twig_nest.get_twigling_type_ids(target_level)
	var type_id := type_ids[0] if not type_ids.is_empty() else 0
	if type_id <= 0 or get_occupied_count() + 1 > ConfigDb.twig_nest.get_capacity(target_level):
		return SystemResult.failure("巢庭没有容量排入首次免费出生。")
	return SystemResult.success("巢庭可以随设施修复激活。", {"type_id": type_id})


# 锁定并建立巢庭参与设施修复的临时计划。
# target_level：通用修复准备提交的目标等级。
func begin_facility_repair(target_level: int) -> SystemResult:
	var validation := can_prepare_facility_repair(target_level)
	if not validation.succeeded:
		return validation
	_transaction_locked = true
	return SystemResult.success("巢庭修复参与计划已经建立。", {
		"state": REPAIR_PLAN_PREPARED,
		"target_level": target_level,
		"type_id": int(validation.changes["type_id"]),
		"previous_first_birth_completed": first_birth_completed,
		"previous_pending_kind": pending_kind,
		"previous_pending_type_id": pending_type_id,
	})


# 静默提交设施修复对应的 FIRST_FREE pending，保持事务锁直到发布。
# plan：begin_facility_repair() 返回的 changes。
func commit_facility_repair(plan: Dictionary) -> bool:
	if not _transaction_locked or plan.get("state", &"") != REPAIR_PLAN_PREPARED:
		return false
	if int(plan.get("target_level", 0)) <= 0 or int(plan.get("type_id", 0)) <= 0:
		return false
	if first_birth_completed or pending_kind != PendingKind.NONE or pending_type_id != 0:
		return false
	pending_kind = PendingKind.FIRST_FREE
	pending_type_id = int(plan["type_id"])
	plan["state"] = REPAIR_PLAN_COMMITTED
	return true


# 取消尚未发布的设施修复参与计划，并恢复巢庭旧状态。
# plan：当前处于 prepared 或 committed 的修复参与计划。
func rollback_facility_repair(plan: Dictionary) -> bool:
	if not _transaction_locked:
		return false
	var state: StringName = plan.get("state", &"")
	if state != REPAIR_PLAN_PREPARED and state != REPAIR_PLAN_COMMITTED:
		return false
	first_birth_completed = bool(plan.get("previous_first_birth_completed", false))
	pending_kind = int(plan.get("previous_pending_kind", PendingKind.NONE)) as PendingKind
	pending_type_id = int(plan.get("previous_pending_type_id", 0))
	plan["state"] = REPAIR_PLAN_ROLLED_BACK
	_transaction_locked = false
	return true


# 在设施等级、视觉和交互都完成后发布首次免费出生状态。
# plan：已经通过 commit_facility_repair() 静默提交的计划。
func publish_facility_repair(plan: Dictionary) -> bool:
	if not _transaction_locked or plan.get("state", &"") != REPAIR_PLAN_COMMITTED:
		return false
	if facility_comp.level != int(plan.get("target_level", 0)):
		return false
	if pending_kind != PendingKind.FIRST_FREE or pending_type_id != int(plan.get("type_id", 0)):
		return false
	plan["state"] = REPAIR_PLAN_PUBLISHED
	cultivation_submitted.emit(PendingKind.FIRST_FREE, pending_type_id)
	nest_state_changed.emit()
	_transaction_locked = false
	return true


# 无副作用检查玩家是否可以提交当前默认类型的付费培育。
# player_inventory：支付全部普通材料和不足淡水的玩家背包。
func can_submit_cultivation(player_inventory: ItemContainerComp) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	return _validate_cultivation(player_inventory)


# 原子扣除玩家材料与组合淡水，并排入唯一 PAID pending。
# player_inventory：支付全部普通材料和不足淡水的玩家背包。
func try_submit_cultivation(player_inventory: ItemContainerComp) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	_transaction_locked = true
	var validation := _validate_cultivation(player_inventory)
	if not validation.succeeded:
		_transaction_locked = false
		return validation

	var type_id := get_default_type_id()
	var plan_result := _build_cultivation_plans(player_inventory, get_current_cultivation_costs())
	if not plan_result.succeeded:
		_transaction_locked = false
		return plan_result
	var plans := plan_result.changes["plans"] as Array[Dictionary]
	if not _commit_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("巢庭培育成本提交失败。")

	pending_kind = PendingKind.PAID
	pending_type_id = type_id
	if not _publish_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("巢庭培育成本通知失败。")
	cultivation_submitted.emit(PendingKind.PAID, type_id)
	nest_state_changed.emit()
	_transaction_locked = false
	return SystemResult.success("嫩枝培育已经提交，将在夜晚完成。", {
		"type_id": type_id,
		"player_costs": plan_result.changes["player_costs"],
		"world_tree_water": plan_result.changes["world_tree_water"],
	})


# 无副作用准备本夜的出生计划；等待空间是成功的可重试结果。
# 形参：无。
func prepare_night_birth() -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	if pending_kind == PendingKind.NONE:
		return SystemResult.success("巢庭当前没有待出生请求。", {"status": NIGHT_NO_PENDING})
	var state_validation := _validate_runtime_state()
	if not state_validation.succeeded:
		return state_validation
	if roster_ctrl.is_transaction_locked():
		return SystemResult.failure("嫩枝名册事务中不能准备夜晚出生。")

	var release_point := _find_available_release_point(pending_type_id)
	if not is_instance_valid(release_point):
		return SystemResult.success("巢庭暂时没有可用释放位置。", {
			"status": NIGHT_WAITING_FOR_SPACE,
			"kind": pending_kind,
			"type_id": pending_type_id,
		})
	var spawn_point := birth_spawn_point if internal_region.is_region_active() else release_point
	var creation_validation := roster_ctrl.can_create_twigling(pending_type_id, spawn_point)
	if not creation_validation.succeeded:
		return creation_validation

	_transaction_locked = true
	_night_plan = {
		"status": NIGHT_READY,
		"kind": pending_kind,
		"type_id": pending_type_id,
		"spawn_point": spawn_point,
		"release_point": release_point,
		"navigate_after_creation": internal_region.is_region_active(),
	}
	return SystemResult.success("巢庭夜晚出生计划已经准备。", _night_plan)


# 提交已经准备的夜晚出生，清理 pending 后再发布名册和巢庭信号。
# 形参：无。
func commit_night_birth() -> SystemResult:
	if not _transaction_locked or _night_plan.get("status", &"") != NIGHT_READY:
		return SystemResult.failure("巢庭没有可提交的夜晚出生计划。")
	var kind: PendingKind = int(_night_plan.get("kind", PendingKind.NONE)) as PendingKind
	var type_id := int(_night_plan.get("type_id", 0))
	var spawn_point := _night_plan.get("spawn_point") as Marker2D
	var release_point := _night_plan.get("release_point") as Marker2D
	if kind != pending_kind or type_id != pending_type_id or not is_instance_valid(spawn_point):
		_cancel_night_plan()
		return SystemResult.failure("巢庭夜晚出生计划已经失效。")

	var creation_result := roster_ctrl.try_create_twigling(type_id, spawn_point, false)
	if not creation_result.succeeded:
		_cancel_night_plan()
		return creation_result
	var twigling := creation_result.changes["twigling"] as TwiglingCtrl
	if bool(_night_plan.get("navigate_after_creation", false)):
		var navigation_result := twigling.nav_ctrl.try_navigate_to(release_point)
		if not navigation_result.succeeded:
			GameLog.error(GameLog.SYSTEM, "嫩枝出生后无法导航到释放点。", {"reason": navigation_result.message})

	if kind == PendingKind.FIRST_FREE:
		first_birth_completed = true
	pending_kind = PendingKind.NONE
	pending_type_id = 0
	_night_plan.clear()
	if not roster_ctrl.publish_twigling_created(twigling):
		_transaction_faulted = true
		_transaction_locked = false
		return SystemResult.failure("嫩枝创建完成但名册信号发布失败。")
	birth_completed.emit(kind, twigling)
	nest_state_changed.emit()
	_transaction_locked = false
	return SystemResult.success("嫩枝已经在夜晚完成出生。", {
		"status": &"completed",
		"kind": kind,
		"type_id": type_id,
		"twigling": twigling,
		"twigling_instance_id": String(twigling.actor_instance_id),
	})


# 取消已经准备但尚未提交的夜晚计划，不改变 pending。
# 形参：无。
func cancel_night_birth() -> void:
	if not _night_plan.is_empty():
		_cancel_night_plan()


# 无副作用检查巢庭状态是否可以加入正式存档。
# 形参：无。
func can_build_save_data() -> SystemResult:
	if _transaction_locked or not _night_plan.is_empty():
		return SystemResult.failure("巢庭事务中不能保存。")
	return _validate_runtime_state()


# 导出首次出生和唯一 pending，不重复保存设施等级或名册。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"first_birth_completed": first_birth_completed,
		"pending_kind": _get_pending_kind_name(pending_kind),
		"pending_type_id": pending_type_id,
	}


# 无副作用验证巢庭存档与已恢复设施、名册和当前配置兼容。
# data：SaveService 已完成基础类型检查的 twig_nest 分区。
# facility_level_override：预检候选快照时使用的保存设施等级；负数读取当前节点。
# occupied_count_override：预检候选快照时使用的保存名册数量；负数读取当前名册。
func can_load_save_data(
	data: Dictionary,
	facility_level_override: int = -1,
	occupied_count_override: int = -1
) -> SystemResult:
	if data.size() != 3 or not data.has_all(["first_birth_completed", "pending_kind", "pending_type_id"]):
		return SystemResult.failure("巢庭存档字段无效。")
	if not data["first_birth_completed"] is bool or not data["pending_kind"] is String:
		return SystemResult.failure("巢庭存档状态类型无效。")
	if not _is_saved_nonnegative_integer(data["pending_type_id"]):
		return SystemResult.failure("巢庭存档 pending_type_id 无效。")
	var kind := _parse_pending_kind(String(data["pending_kind"]))
	if kind < PendingKind.NONE:
		return SystemResult.failure("巢庭存档 pending_kind 无效。")
	return _validate_state_values(
		bool(data["first_birth_completed"]),
		kind as PendingKind,
		int(data["pending_type_id"]),
		facility_level_override,
		occupied_count_override
	)


# 静默恢复已经通过预检的巢庭状态，不触发出生或普通领域信号。
# data：已经通过 can_load_save_data() 的 twig_nest 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation
	_transaction_locked = true
	first_birth_completed = bool(data["first_birth_completed"])
	pending_kind = _parse_pending_kind(String(data["pending_kind"])) as PendingKind
	pending_type_id = int(data["pending_type_id"])
	_transaction_locked = false
	return SystemResult.success("巢庭状态已经恢复。")


# 验证付费培育的领域状态、配置、容量和全部成本来源。
# player_inventory：支付普通材料和不足淡水的玩家背包。
func _validate_cultivation(player_inventory: ItemContainerComp) -> SystemResult:
	if not is_instance_valid(player_inventory):
		return SystemResult.failure("找不到玩家背包。")
	var state_validation := _validate_runtime_state()
	if not state_validation.succeeded:
		return state_validation
	if facility_comp.level <= 0 or not first_birth_completed:
		return SystemResult.failure("第一只免费嫩枝完成前不能付费培育。")
	if pending_kind != PendingKind.NONE or get_occupied_count() + 1 > get_capacity():
		return SystemResult.failure("巢庭已有待出生请求或容量已满。")
	var costs := get_current_cultivation_costs()
	if costs.is_empty():
		return SystemResult.failure("当前嫩枝类型缺少有效培育成本。")
	var player_costs: Array[ItemStack] = []
	var water_cost := 0
	for cost: ItemStack in costs:
		if cost.item_id == WATER_ITEM_ID:
			water_cost += cost.amount
		else:
			player_costs.append(cost.copy())
	if not player_costs.is_empty() and not player_inventory.can_remove_items(player_costs):
		return SystemResult.failure("玩家培育材料不足。")
	if water_cost > 0 and get_available_water(player_inventory) < water_cost:
		return SystemResult.failure("可用淡水不足。")
	return SystemResult.success("可以提交嫩枝培育。")


# 按中央水槽优先、玩家背包补足的规则建立全部成本扣除计划。
# player_inventory：当前玩家背包。
# costs：按 item_id 汇总后的完整培育成本。
func _build_cultivation_plans(player_inventory: ItemContainerComp, costs: Array[ItemStack]) -> SystemResult:
	var player_costs: Array[ItemStack] = []
	var water_cost := 0
	for cost: ItemStack in costs:
		if cost.item_id == WATER_ITEM_ID:
			water_cost += cost.amount
		else:
			player_costs.append(cost.copy())
	var world_water := mini(world_tree_ctrl.water_container.get_amount(WATER_ITEM_ID), water_cost)
	var player_water := water_cost - world_water
	if player_water > 0:
		player_costs.append(ItemStack.new(WATER_ITEM_ID, player_water))

	var plans: Array[Dictionary] = []
	if world_water > 0:
		var water_items: Array[ItemStack] = [ItemStack.new(WATER_ITEM_ID, world_water)]
		var water_plan := world_tree_ctrl.water_container.build_remove_plan(water_items)
		if not water_plan.succeeded:
			return water_plan
		plans.append({"container": world_tree_ctrl.water_container, "plan": water_plan.changes})
	if not player_costs.is_empty():
		var player_plan := player_inventory.build_remove_plan(player_costs)
		if not player_plan.succeeded:
			return player_plan
		plans.append({"container": player_inventory, "plan": player_plan.changes})
	return SystemResult.success("巢庭培育成本计划已经建立。", {
		"plans": plans,
		"player_costs": player_costs,
		"world_tree_water": world_water,
	})


# 验证绑定对象、内部区域和指定等级巢庭配置的静态合同。
# target_level：准备读取容量和可培育类型的设施等级。
func _validate_runtime_contract(target_level: int) -> SystemResult:
	if not is_instance_valid(facility_comp) or not is_instance_valid(world_tree_ctrl):
		return SystemResult.failure("巢庭缺少设施或世界树控制器。")
	if not is_instance_valid(roster_ctrl) or not is_instance_valid(internal_region):
		return SystemResult.failure("巢庭缺少名册或内部区域。")
	if internal_region.region_id != NEST_REGION_ID:
		return SystemResult.failure("巢庭内部区域 ID 无效。")
	if roster_ctrl.region_host_ctrl.get_registered_region(NEST_REGION_ID) != internal_region:
		return SystemResult.failure("巢庭内部区域没有进入正式缓存。")
	if not is_instance_valid(birth_spawn_point) or not is_instance_valid(release_points_root):
		return SystemResult.failure("巢庭内部缺少出生点或释放点。")
	if _get_release_points().is_empty():
		return SystemResult.failure("巢庭内部至少需要一个释放点。")
	var capacity := ConfigDb.twig_nest.get_capacity(target_level)
	var type_ids := ConfigDb.twig_nest.get_twigling_type_ids(target_level)
	if capacity <= 0 or type_ids.is_empty():
		return SystemResult.failure("目标等级缺少有效巢庭容量或嫩枝类型。")
	for type_id: int in type_ids:
		if ConfigDb.twigling.get_type(type_id) == null or ConfigDb.twig_nest.get_cultivation_costs(type_id).is_empty():
			return SystemResult.failure("巢庭配置包含失效嫩枝类型或培育成本。")
	return SystemResult.success("巢庭运行时合同有效。")


# 验证当前首次出生、pending、容量和绑定对象形成合法状态。
# 形参：无。
func _validate_runtime_state() -> SystemResult:
	var contract_validation := _validate_runtime_contract(maxi(facility_comp.level, 1))
	if not contract_validation.succeeded:
		return contract_validation
	return _validate_state_values(first_birth_completed, pending_kind, pending_type_id)


# 验证一组候选巢庭状态与当前设施等级、配置和名册兼容。
# first_completed：候选首次出生完成标记。
# kind：候选 pending 类型。
# type_id：候选嫩枝类型 ID。
# facility_level_override：负数读取当前设施等级，否则使用候选快照等级。
# occupied_count_override：负数读取当前名册，否则使用候选快照数量。
func _validate_state_values(
	first_completed: bool,
	kind: PendingKind,
	type_id: int,
	facility_level_override: int = -1,
	occupied_count_override: int = -1
) -> SystemResult:
	var level := facility_comp.level if facility_level_override < 0 else facility_level_override
	var occupied_count := get_occupied_count() if occupied_count_override < 0 else occupied_count_override
	if level == 0:
		if occupied_count != 0 or first_completed or kind != PendingKind.NONE or type_id != 0:
			return SystemResult.failure("Level 0 巢庭不能拥有小人、首次出生状态或 pending。")
		return SystemResult.success("Level 0 巢庭状态有效。")
	if level < 0 or ConfigDb.twig_nest.get_capacity(level) <= 0:
		return SystemResult.failure("巢庭存档设施等级缺少有效容量配置。")
	if not first_completed and kind != PendingKind.FIRST_FREE:
		return SystemResult.failure("首次出生完成前必须存在 FIRST_FREE pending。")
	if first_completed and kind == PendingKind.FIRST_FREE:
		return SystemResult.failure("首次出生完成后不能保留 FIRST_FREE pending。")
	if kind == PendingKind.NONE and type_id != 0:
		return SystemResult.failure("无 pending 时嫩枝类型必须为零。")
	if kind != PendingKind.NONE:
		var allowed_types := ConfigDb.twig_nest.get_twigling_type_ids(level)
		if type_id <= 0 or not allowed_types.has(type_id):
			return SystemResult.failure("pending 嫩枝类型不属于当前巢庭等级。")
	var pending_count := 0 if kind == PendingKind.NONE else 1
	if occupied_count + pending_count > ConfigDb.twig_nest.get_capacity(level):
		return SystemResult.failure("小人名册与 pending 超过巢庭容量。")
	return SystemResult.success("巢庭状态有效。")


# 按稳定节点名返回全部合法 ReleasePoint。
# 形参：无。
func _get_release_points() -> Array[Marker2D]:
	var result: Array[Marker2D] = []
	if not is_instance_valid(release_points_root):
		return result
	for child: Node in release_points_root.get_children():
		var marker := child as Marker2D
		if marker != null:
			result.append(marker)
	result.sort_custom(func(left: Marker2D, right: Marker2D) -> bool: return String(left.name) < String(right.name))
	return result


# 返回第一个可以完整创建指定嫩枝类型的稳定释放点。
# type_id：准备创建的稳定嫩枝类型 ID。
func _find_available_release_point(type_id: int) -> Marker2D:
	for release_point: Marker2D in _get_release_points():
		if roster_ctrl.can_create_twigling(type_id, release_point).succeeded:
			return release_point
	return null


# 验证当前巢庭是否允许开始新的修改事务。
# 形参：无。
func _validate_transaction_available() -> SystemResult:
	if _transaction_faulted:
		return SystemResult.failure("巢庭事务已经进入故障状态。")
	if _transaction_locked:
		return SystemResult.failure("巢庭事务正在执行。")
	return SystemResult.success()


# 依次静默提交全部成本计划；内部失败时逆序回滚已提交计划。
# plans：每项包含创建计划的 container 和 plan Dictionary。
func _commit_slot_plans(plans: Array[Dictionary]) -> bool:
	var committed_count := 0
	for entry: Dictionary in plans:
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if is_instance_valid(container) and container.commit_slot_plan(plan, false):
			committed_count += 1
			continue
		var rollback_succeeded := _rollback_slot_plans(plans, committed_count)
		GameLog.error(GameLog.SYSTEM, "预检通过后巢庭成本计划提交失败。", {"rollback_succeeded": rollback_succeeded})
		assert(false, "TwigNestCtrl：槽位计划提交违反预检不变量。")
		return false
	return true


# 按提交逆序静默回滚指定数量的成本计划。
# plans：包含本次事务全部计划的数组。
# committed_count：已经成功提交、需要回滚的前缀数量。
func _rollback_slot_plans(plans: Array[Dictionary], committed_count: int) -> bool:
	var succeeded := true
	for index: int in range(committed_count - 1, -1, -1):
		var entry := plans[index]
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if not is_instance_valid(container) or not container.rollback_slot_plan(plan):
			succeeded = false
	if not succeeded:
		_transaction_faulted = true
		GameLog.error(GameLog.SYSTEM, "巢庭成本计划回滚失败，控制器进入故障状态。")
	return succeeded


# 依次发布已经静默提交的成本计划信号。
# plans：每项包含创建计划的 container 和 plan Dictionary。
func _publish_slot_plans(plans: Array[Dictionary]) -> bool:
	for entry: Dictionary in plans:
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if is_instance_valid(container) and container.publish_slot_plan(plan):
			continue
		_transaction_faulted = true
		GameLog.error(GameLog.SYSTEM, "巢庭成本计划发布失败，控制器进入故障状态。")
		assert(false, "TwigNestCtrl：槽位计划发布违反预检不变量。")
		return false
	return true


# 清理夜晚临时计划并解除巢庭事务锁，保留真实 pending。
# 形参：无。
func _cancel_night_plan() -> void:
	_night_plan.clear()
	_transaction_locked = false


# 把 PendingKind 转成稳定存档字符串。
# kind：准备序列化的 pending 类型。
func _get_pending_kind_name(kind: PendingKind) -> String:
	match kind:
		PendingKind.NONE:
			return "none"
		PendingKind.FIRST_FREE:
			return "first_free"
		PendingKind.PAID:
			return "paid"
		_:
			return ""


# 把存档字符串转换成 PendingKind；非法值返回 -1。
# value：存档中的稳定 pending_kind 文本。
func _parse_pending_kind(value: String) -> int:
	match value:
		"none":
			return PendingKind.NONE
		"first_free":
			return PendingKind.FIRST_FREE
		"paid":
			return PendingKind.PAID
		_:
			return -1


# 判断存档值是否为不小于零的有限整数。
# value：准备检查的 JSON 数值。
func _is_saved_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0
