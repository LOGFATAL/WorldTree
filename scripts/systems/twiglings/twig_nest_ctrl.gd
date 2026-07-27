extends Node
class_name TwigNestCtrl

# 唯一嫩枝巢庭领域控制器：独占容量、首次出生、培育 pending、释放意图、成本事务和夜晚出生计划。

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

# active 区域中低频重试全部释放意图的间隔秒数。
const RELEASE_RETRY_INTERVAL_SECONDS: float = 0.5

# 巢庭释放意图使用的位置约束 owner ID 前缀。
const RELEASE_CONSTRAINT_OWNER_PREFIX: String = "twig_nest_release:"

# 巢庭主动更换释放点时传给 NavCtrl 的稳定取消原因。
const RELEASE_TARGET_CHANGED: StringName = &"release_target_changed"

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

# 可选水网服务；未绑定或未开启时培育淡水只来自玩家背包。
var water_network_ctrl: Node = null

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

# 嫩枝实例 ID 到首选 ReleasePoint 节点名的持久释放意图索引。
var _release_intents: Dictionary[StringName, StringName] = {}

# 已经连接释放导航事件的嫩枝实例 ID 集合。
var _connected_release_twigling_ids: Dictionary[StringName, bool] = {}

# 修复、培育、夜晚出生或恢复事务正在执行。
var _transaction_locked: bool = false

# 事务发生不可恢复错误后拒绝后续修改。
var _transaction_faulted: bool = false

# prepare_night_birth() 保存到同一次同步夜晚提交的临时计划。
var _night_plan: Dictionary = {}

# 当前是否已经向 NightService 注册。
var _night_registered: bool = false

# 距离下一次 active 低频释放重试的累计秒数。
var _release_retry_elapsed: float = 0.0

# 当前是否已经安排一次 deferred 释放推进。
var _release_pass_scheduled: bool = false

# 隐藏恢复已载入 intents、但 Main 尚未完成交付。
var _restore_pending: bool = false

# Main 整体退出期间不把小人退出当成业务异常。
var _shutting_down: bool = false


# 节点就绪时验证外部巢庭身份；跨区域引用由 RegionHostCtrl 随后绑定。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(facility_comp), "TwigNestCtrl：缺少 FacilityComp。")
	assert(facility_comp.level >= 0, "TwigNestCtrl：设施等级不能为负数。")


# 离开场景树时注销唯一巢庭并清理临时计划。
# 形参：无。
func _exit_tree() -> void:
	_shutting_down = true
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
	if not internal_region.region_active_changed.is_connected(_on_internal_region_active_changed):
		internal_region.region_active_changed.connect(_on_internal_region_active_changed)
	var navigation := internal_region.region_navigation_ctrl
	if not navigation.grid_changed.is_connected(_on_navigation_grid_changed):
		navigation.grid_changed.connect(_on_navigation_grid_changed)
	return SystemResult.success("巢庭运行时依赖已经绑定。")


# 绑定唯一水网服务。
func bind_water_network(controller: Node) -> void:
	water_network_ctrl = controller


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


# 返回当前尚未完成的释放意图数量。
# 形参：无。
func get_release_intent_count() -> int:
	return _release_intents.size()


# 返回指定嫩枝是否仍持有巢庭释放意图。
# twigling_instance_id：名册中的稳定嫩枝实例 ID。
func has_release_intent(twigling_instance_id: StringName) -> bool:
	return _release_intents.has(twigling_instance_id)


# 返回释放意图当前首选的 ReleasePoint 节点名；不存在时返回空 ID。
# twigling_instance_id：名册中的稳定嫩枝实例 ID。
func get_preferred_release_point_id(twigling_instance_id: StringName) -> StringName:
	return _release_intents.get(twigling_instance_id, &"") as StringName


# Main 完整隐藏恢复交付后解除释放恢复锁，并优先重新下达释放导航。
# 形参：无。
func finish_restore() -> void:
	if not _restore_pending:
		return
	_restore_pending = false
	_advance_release_intents()


# 仅按低频间隔推进 active 区域中的释放意图，不逐帧扫描小人。
# delta：Godot 传入的帧间隔。
func _process(delta: float) -> void:
	if _release_intents.is_empty() or _restore_pending or not is_instance_valid(internal_region):
		_release_retry_elapsed = 0.0
		return
	if not internal_region.is_region_active():
		_release_retry_elapsed = 0.0
		return
	_release_retry_elapsed += delta
	if _release_retry_elapsed < RELEASE_RETRY_INTERVAL_SECONDS:
		return
	_release_retry_elapsed = 0.0
	_advance_release_intents()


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


# 返回当前规则下可用于培育的玩家淡水与中央淡水总量。
# player_inventory：当前玩家背包。
func get_available_water(player_inventory: ItemContainerComp) -> int:
	if not is_instance_valid(player_inventory):
		return 0
	var amount := player_inventory.get_amount(WATER_ITEM_ID)
	if is_instance_valid(water_network_ctrl) and water_network_ctrl.is_network_enabled():
		amount += water_network_ctrl.get_central_water_amount()
	return amount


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
	var plans: Array[Dictionary] = []
	plans.assign(plan_result.changes["plans"])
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
	var navigate_after_creation := bool(_night_plan.get("navigate_after_creation", false))
	var plan_invalid := kind != pending_kind or type_id != pending_type_id or not is_instance_valid(spawn_point)
	plan_invalid = plan_invalid or (navigate_after_creation and not _can_use_release_point(release_point, null, type_id))
	if plan_invalid:
		_cancel_night_plan()
		return SystemResult.failure("巢庭夜晚出生计划已经失效。")

	var creation_result := roster_ctrl.try_create_twigling(type_id, spawn_point, false)
	if not creation_result.succeeded:
		_cancel_night_plan()
		return creation_result
	var twigling := creation_result.changes["twigling"] as TwiglingCtrl
	if navigate_after_creation:
		var intent_result := _register_release_intent(twigling, StringName(release_point.name))
		if not intent_result.succeeded:
			_transaction_faulted = true
			_transaction_locked = false
			GameLog.error(GameLog.SYSTEM, "嫩枝创建后释放意图登记失败。", {"reason": intent_result.message})
			assert(false, "TwigNestCtrl：释放意图登记违反夜晚出生预检不变量。")
			return SystemResult.failure("嫩枝创建完成但释放意图登记失败。")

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
	if navigate_after_creation:
		_advance_release_intents()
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
	if _transaction_faulted:
		return SystemResult.failure("巢庭事务已经进入故障状态。")
	if _transaction_locked or not _night_plan.is_empty():
		return SystemResult.failure("巢庭事务中不能保存。")
	var state_validation := _validate_runtime_state()
	if not state_validation.succeeded:
		return state_validation
	return _validate_release_intent_data(_build_release_intent_save_data())


# 导出首次出生、唯一 pending 和稳定释放意图，不重复保存设施等级、名册或导航路径。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"first_birth_completed": first_birth_completed,
		"pending_kind": _get_pending_kind_name(pending_kind),
		"pending_type_id": pending_type_id,
		"release_intents": _build_release_intent_save_data(),
	}


# 无副作用验证巢庭存档与已恢复设施、名册和当前配置兼容。
# data：SaveService 已完成基础类型检查的 twig_nest 分区。
# facility_level_override：预检候选快照时使用的保存设施等级；负数读取当前节点。
# occupied_count_override：预检候选快照时使用的保存名册数量；负数读取当前名册。
# twigling_save_data：候选完整快照中的 twiglings 分区；空字典表示验证当前运行时名册。
func can_load_save_data(
	data: Dictionary,
	facility_level_override: int = -1,
	occupied_count_override: int = -1,
	twigling_save_data: Dictionary = {}
) -> SystemResult:
	var required_keys := ["first_birth_completed", "pending_kind", "pending_type_id", "release_intents"]
	if data.size() != 4 or not data.has_all(required_keys):
		return SystemResult.failure("巢庭存档字段无效。")
	if not data["first_birth_completed"] is bool or not data["pending_kind"] is String:
		return SystemResult.failure("巢庭存档状态类型无效。")
	if not _is_saved_nonnegative_integer(data["pending_type_id"]):
		return SystemResult.failure("巢庭存档 pending_type_id 无效。")
	if not data["release_intents"] is Array:
		return SystemResult.failure("巢庭存档 release_intents 必须是 Array。")
	var kind := _parse_pending_kind(String(data["pending_kind"]))
	if kind < PendingKind.NONE:
		return SystemResult.failure("巢庭存档 pending_kind 无效。")
	var state_validation := _validate_state_values(
		bool(data["first_birth_completed"]),
		kind as PendingKind,
		int(data["pending_type_id"]),
		facility_level_override,
		occupied_count_override
	)
	if not state_validation.succeeded:
		return state_validation
	return _validate_release_intent_data(data["release_intents"] as Array, twigling_save_data)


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
	_clear_release_intents_runtime()
	for raw_intent: Variant in data["release_intents"] as Array:
		var intent := raw_intent as Dictionary
		var twigling_id := StringName(String(intent["twigling_instance_id"]))
		var release_point_id := StringName(String(intent["preferred_release_point_id"]))
		var twigling := roster_ctrl.get_twigling(twigling_id)
		_release_intents[twigling_id] = release_point_id
		if not twigling.add_position_constraint(_get_release_constraint_owner_id(twigling_id)):
			_transaction_faulted = true
			_transaction_locked = false
			return SystemResult.failure("巢庭释放位置约束恢复失败。")
		_connect_release_twigling(twigling)
	_restore_pending = not _release_intents.is_empty()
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
	var plans_result := _build_cultivation_plans(player_inventory, costs)
	if not plans_result.succeeded:
		return plans_result
	return SystemResult.success("可以提交嫩枝培育。")


# 按玩家背包优先、水网开启后中央补缺的规则建立全部成本扣除计划。
# player_inventory：当前玩家背包。
# costs：按 item_id 汇总后的完整培育成本。
func _build_cultivation_plans(player_inventory: ItemContainerComp, costs: Array[ItemStack]) -> SystemResult:
	if not is_instance_valid(water_network_ctrl):
		var player_result := player_inventory.build_remove_plan(costs)
		if not player_result.succeeded:
			return SystemResult.failure("玩家培育材料不足。")
		var local_plans: Array[Dictionary] = [{"container": player_inventory, "plan": player_result.changes}]
		return SystemResult.success("巢庭本地培育成本计划已经建立。", {
			"plans": local_plans,
			"player_costs": costs,
			"world_tree_water": 0,
		})

	var player_costs: Array[ItemStack] = []
	var water_cost := 0
	for cost: ItemStack in costs:
		if cost.item_id == WATER_ITEM_ID:
			water_cost += cost.amount
		else:
			player_costs.append(cost.copy())
	var remote_plans: Array[Dictionary] = []
	var world_water := 0
	if water_cost > 0:
		var supply_result: SystemResult = water_network_ctrl.build_supply_plan(water_cost, player_inventory, {
			"consumer": "TwigNestCtrl",
			"facility_instance_id": facility_comp.instance_id,
		})
		if not supply_result.succeeded:
			return supply_result
		var player_water := int(supply_result.changes.get("local_amount", 0))
		world_water = int(supply_result.changes.get("central_amount", 0))
		if player_water > 0:
			player_costs.append(ItemStack.new(WATER_ITEM_ID, player_water))
		for entry: Dictionary in supply_result.changes.get("plans", []):
			if entry.get("container") != player_inventory:
				remote_plans.append(entry)

	var plans: Array[Dictionary] = []
	if not player_costs.is_empty():
		var player_plan := player_inventory.build_remove_plan(player_costs)
		if not player_plan.succeeded:
			return player_plan
		plans.append({"container": player_inventory, "plan": player_plan.changes})
	for entry: Dictionary in remote_plans:
		plans.append(entry)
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
	var reserved_point_ids := _get_reserved_release_point_ids()
	for release_point: Marker2D in _get_release_points():
		if reserved_point_ids.has(StringName(release_point.name)):
			continue
		if roster_ctrl.can_create_twigling(type_id, release_point).succeeded:
			return release_point
	return null


# 按小人稳定 ID 导出 JSON 安全的释放意图数组。
# 形参：无。
func _build_release_intent_save_data() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for twigling_id: StringName in _get_release_intent_ids():
		result.append({
			"twigling_instance_id": String(twigling_id),
			"preferred_release_point_id": String(_release_intents[twigling_id]),
		})
	return result


# 联合验证释放意图的字段、唯一性、小人区域归属和 ReleasePoint 引用。
# raw_intents：当前运行时导出或候选存档中的释放意图数组。
# twigling_save_data：候选 twiglings 分区；空字典表示读取当前名册。
func _validate_release_intent_data(raw_intents: Array, twigling_save_data: Dictionary = {}) -> SystemResult:
	var twigling_ids: Dictionary[StringName, bool] = {}
	var saved_units: Dictionary = {}
	if not twigling_save_data.is_empty():
		if not twigling_save_data.get("units") is Dictionary:
			return SystemResult.failure("释放意图预检缺少候选嫩枝名册。")
		saved_units = twigling_save_data["units"] as Dictionary

	for raw_intent: Variant in raw_intents:
		if not raw_intent is Dictionary:
			return SystemResult.failure("巢庭 release intent 必须是 Dictionary。")
		var intent := raw_intent as Dictionary
		if intent.size() != 2 or not intent.has_all(["twigling_instance_id", "preferred_release_point_id"]):
			return SystemResult.failure("巢庭 release intent 字段无效。")
		if not intent["twigling_instance_id"] is String or not intent["preferred_release_point_id"] is String:
			return SystemResult.failure("巢庭 release intent 字段类型无效。")
		var twigling_id := StringName(String(intent["twigling_instance_id"]))
		var release_point_id := StringName(String(intent["preferred_release_point_id"]))
		if twigling_id.is_empty() or release_point_id.is_empty() or twigling_ids.has(twigling_id):
			return SystemResult.failure("巢庭 release intent ID 为空或重复。")
		if not is_instance_valid(_get_release_point_by_id(release_point_id)):
			return SystemResult.failure("巢庭 release intent 引用了失效 ReleasePoint。")

		if twigling_save_data.is_empty():
			var twigling := roster_ctrl.get_twigling(twigling_id)
			if not is_instance_valid(twigling) or twigling.get_region_id() != NEST_REGION_ID:
				return SystemResult.failure("巢庭 release intent 引用了失效或跨区域嫩枝。")
		else:
			var saved_twigling: Variant = saved_units.get(String(twigling_id))
			if not saved_twigling is Dictionary:
				return SystemResult.failure("巢庭 release intent 引用了不存在的候选嫩枝。")
			if String((saved_twigling as Dictionary).get("region_id", "")) != String(NEST_REGION_ID):
				return SystemResult.failure("巢庭 release intent 引用了跨区域候选嫩枝。")
		twigling_ids[twigling_id] = true
	return SystemResult.success("巢庭释放意图有效。")


# 为 active 出生登记唯一释放意图、位置约束和导航事件。
# twigling：已经创建但尚未发布领域信号的小人。
# release_point_id：本轮预检选中的稳定 ReleasePoint 节点名。
func _register_release_intent(twigling: TwiglingCtrl, release_point_id: StringName) -> SystemResult:
	if not is_instance_valid(twigling) or twigling.get_region_id() != NEST_REGION_ID:
		return SystemResult.failure("释放意图缺少有效巢庭嫩枝。")
	var twigling_id := twigling.actor_instance_id
	if twigling_id.is_empty() or _release_intents.has(twigling_id):
		return SystemResult.failure("嫩枝释放意图已经存在或实例 ID 无效。")
	if not is_instance_valid(_get_release_point_by_id(release_point_id)):
		return SystemResult.failure("释放意图目标点无效。")
	if _get_reserved_release_point_ids().has(release_point_id):
		return SystemResult.failure("释放意图目标点已经被其他嫩枝预留。")

	_release_intents[twigling_id] = release_point_id
	if not twigling.add_position_constraint(_get_release_constraint_owner_id(twigling_id)):
		_release_intents.erase(twigling_id)
		return SystemResult.failure("嫩枝拒绝释放位置约束。")
	_connect_release_twigling(twigling)
	return SystemResult.success("嫩枝释放意图已经登记。")


# 按稳定顺序选择、预留并重试全部 active 释放意图。
# 形参：无。
func _advance_release_intents() -> void:
	if _transaction_locked or _restore_pending or _release_intents.is_empty():
		return
	if not is_instance_valid(internal_region) or not internal_region.is_region_active():
		return
	var claimed_point_ids: Dictionary[StringName, bool] = {}
	for twigling_id: StringName in _get_release_intent_ids():
		var twigling := roster_ctrl.get_twigling(twigling_id)
		if not is_instance_valid(twigling):
			_remove_orphan_release_intent(twigling_id)
			continue
		if twigling.get_region_id() != NEST_REGION_ID:
			continue

		var previous_point_id := _release_intents[twigling_id]
		var release_point := _select_release_point(twigling, previous_point_id, claimed_point_ids)
		if not is_instance_valid(release_point):
			if twigling.nav_ctrl.is_navigating():
				twigling.nav_ctrl.cancel_navigation(RELEASE_TARGET_CHANGED)
			continue
		var release_point_id := StringName(release_point.name)
		_release_intents[twigling_id] = release_point_id
		claimed_point_ids[release_point_id] = true
		if twigling.nav_ctrl.is_navigating():
			if release_point_id != previous_point_id:
				twigling.nav_ctrl.cancel_navigation(RELEASE_TARGET_CHANGED)
			continue
		twigling.nav_ctrl.try_navigate_to(release_point)


# 按首选点优先、稳定名称回退的顺序选择当前合法且未被前序 intent 预留的释放点。
# twigling：准备释放的小人。
# preferred_point_id：当前 intent 保存的首选点。
# claimed_point_ids：本轮更早小人已经选择的释放点集合。
func _select_release_point(
	twigling: TwiglingCtrl,
	preferred_point_id: StringName,
	claimed_point_ids: Dictionary[StringName, bool]
) -> Marker2D:
	var preferred := _get_release_point_by_id(preferred_point_id)
	if not claimed_point_ids.has(preferred_point_id) and _can_use_release_point(preferred, twigling):
		return preferred
	for release_point: Marker2D in _get_release_points():
		var release_point_id := StringName(release_point.name)
		if claimed_point_ids.has(release_point_id):
			continue
		if _can_use_release_point(release_point, twigling):
			return release_point
	return null


# 验证一个 ReleasePoint 当前没有与其他 RegionActor 发生非法个人空间重叠。
# release_point：准备使用的正式释放点。
# twigling：已经存在的小人；active 出生预检时为 null。
# type_id：twigling 为 null 时用于读取候选小人的个人空间半径。
func _can_use_release_point(release_point: Marker2D, twigling: TwiglingCtrl, type_id: int = 0) -> bool:
	if not is_instance_valid(release_point) or release_point.get_parent() != release_points_root:
		return false
	var personal_radius := twigling.get_personal_space_radius() if is_instance_valid(twigling) else 0.0
	if personal_radius <= 0.0 and type_id > 0:
		var type_info := ConfigDb.twigling.get_type(type_id)
		personal_radius = type_info.radius if type_info != null else 0.0
	if personal_radius <= 0.0:
		return false
	for child: Node in internal_region.actors.get_children():
		var actor := child as RegionActorCtrl
		if not is_instance_valid(actor) or actor == twigling:
			continue
		var occupied_radius := personal_radius
		if actor is TwiglingCtrl:
			occupied_radius = maxf(occupied_radius, (actor as TwiglingCtrl).get_personal_space_radius())
		if actor.global_position.distance_to(release_point.global_position) < occupied_radius:
			return false
	return true


# 连接一只有 release intent 的嫩枝导航完成、失败、取消和退出事件。
# twigling：已经登记到正式名册的小人。
func _connect_release_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or _connected_release_twigling_ids.has(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	_connected_release_twigling_ids[twigling_id] = true
	twigling.nav_ctrl.navigation_completed.connect(_on_release_navigation_completed.bind(twigling_id))
	twigling.nav_ctrl.navigation_failed.connect(_on_release_navigation_failed.bind(twigling_id))
	twigling.nav_ctrl.navigation_cancelled.connect(_on_release_navigation_cancelled.bind(twigling_id))
	twigling.tree_exiting.connect(_on_release_twigling_exiting.bind(twigling_id), CONNECT_ONE_SHOT)


# 断开已经完成释放的小人事件，避免继续观察后续普通工作导航。
# twigling：准备解除连接的小人。
func _disconnect_release_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or not _connected_release_twigling_ids.erase(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	var completed := _on_release_navigation_completed.bind(twigling_id)
	var failed := _on_release_navigation_failed.bind(twigling_id)
	var cancelled := _on_release_navigation_cancelled.bind(twigling_id)
	var exiting := _on_release_twigling_exiting.bind(twigling_id)
	if twigling.nav_ctrl.navigation_completed.is_connected(completed):
		twigling.nav_ctrl.navigation_completed.disconnect(completed)
	if twigling.nav_ctrl.navigation_failed.is_connected(failed):
		twigling.nav_ctrl.navigation_failed.disconnect(failed)
	if twigling.nav_ctrl.navigation_cancelled.is_connected(cancelled):
		twigling.nav_ctrl.navigation_cancelled.disconnect(cancelled)
	if twigling.tree_exiting.is_connected(exiting):
		twigling.tree_exiting.disconnect(exiting)


# 普通导航完成后重新验证目标和动态占用，成功才完成释放意图。
# target：NavCtrl 已经到达的固定目标。
# twigling_id：发出导航结果的小人稳定 ID。
func _on_release_navigation_completed(target: Node2D, twigling_id: StringName) -> void:
	if not _release_intents.has(twigling_id):
		return
	var twigling := roster_ctrl.get_twigling(twigling_id)
	var expected_point := _get_release_point_by_id(_release_intents[twigling_id])
	if not is_instance_valid(twigling) or target != expected_point:
		_schedule_release_pass()
		return
	if not _can_use_release_point(expected_point, twigling):
		_schedule_release_pass()
		return
	_complete_release_intent(twigling)
	_schedule_release_pass()


# 导航失败后保留 intent，并安排一次 deferred 稳定重试。
# _target：失败时的旧导航目标；_reason：NavCtrl 提供的稳定失败原因。
# twigling_id：发出导航结果的小人稳定 ID。
func _on_release_navigation_failed(_target: Variant, _reason: StringName, twigling_id: StringName) -> void:
	if _release_intents.has(twigling_id):
		_schedule_release_pass()


# 导航取消后保留 intent，并安排一次 deferred 稳定重试。
# _target：取消时的旧导航目标；_reason：调用者提供的稳定取消原因。
# twigling_id：发出导航结果的小人稳定 ID。
func _on_release_navigation_cancelled(_target: Variant, _reason: StringName, twigling_id: StringName) -> void:
	if _release_intents.has(twigling_id):
		_schedule_release_pass()


# intent 对应小人意外退出时清理运行时状态并记录技术日志，不复制替代小人。
# twigling_id：正在退出的小人稳定 ID。
func _on_release_twigling_exiting(twigling_id: StringName) -> void:
	_connected_release_twigling_ids.erase(twigling_id)
	if not _release_intents.erase(twigling_id) or _shutting_down:
		return
	_log_release_twigling_exit.call_deferred(twigling_id)


# 延迟确认巢庭仍存活后记录意外退出，避免整个 Main 正常释放时产生误报。
# twigling_id：已经从 release intent 索引清理的小人稳定 ID。
func _log_release_twigling_exit(twigling_id: StringName) -> void:
	if _shutting_down or not is_inside_tree():
		return
	GameLog.warn(GameLog.SYSTEM, "释放意图对应的嫩枝意外退出，已清理运行时意图。", {
		"twigling_instance_id": String(twigling_id),
	})


# 区域恢复 active 时立即安排释放重试；停用时只保留真实位置和 intent。
# active：内部巢庭区域是否恢复高精度运行。
func _on_internal_region_active_changed(active: bool) -> void:
	_release_retry_elapsed = 0.0
	if active:
		_schedule_release_pass()


# 导航网格 revision 改变后安排 intent 重试，不在信号栈内重入 NavCtrl。
# _revision：区域导航提交后的新版本。
func _on_navigation_grid_changed(_revision: int) -> void:
	_schedule_release_pass()


# 安排一次 deferred 释放推进，合并同一帧的多个导航或区域事件。
# 形参：无。
func _schedule_release_pass() -> void:
	if _release_pass_scheduled or _restore_pending or _shutting_down or _release_intents.is_empty():
		return
	_release_pass_scheduled = true
	_run_scheduled_release_pass.call_deferred()


# 执行已经合并的 deferred 释放推进。
# 形参：无。
func _run_scheduled_release_pass() -> void:
	_release_pass_scheduled = false
	_advance_release_intents()


# 完成一只嫩枝的释放意图并仅移除巢庭自己的位置约束。
# twigling：已经到达且通过动态占用复验的小人。
func _complete_release_intent(twigling: TwiglingCtrl) -> void:
	var twigling_id := twigling.actor_instance_id
	if not _release_intents.erase(twigling_id):
		return
	twigling.remove_position_constraint(_get_release_constraint_owner_id(twigling_id))
	_disconnect_release_twigling(twigling)


# 清理当前名册已经不存在的释放意图并记录一次技术日志。
# twigling_id：失效的小人稳定 ID。
func _remove_orphan_release_intent(twigling_id: StringName) -> void:
	_connected_release_twigling_ids.erase(twigling_id)
	if _release_intents.erase(twigling_id):
		GameLog.warn(GameLog.SYSTEM, "释放意图引用的嫩枝已经失效，已清理运行时意图。", {
			"twigling_instance_id": String(twigling_id),
		})


# 清空当前运行时释放索引、位置约束和事件连接；恢复候选随后按存档重建。
# 形参：无。
func _clear_release_intents_runtime() -> void:
	for twigling_id: StringName in _get_release_intent_ids():
		var twigling := roster_ctrl.get_twigling(twigling_id)
		if is_instance_valid(twigling):
			twigling.remove_position_constraint(_get_release_constraint_owner_id(twigling_id))
			_disconnect_release_twigling(twigling)
	_release_intents.clear()
	_connected_release_twigling_ids.clear()
	_restore_pending = false


# 按文本升序返回全部 release intent 小人 ID。
# 形参：无。
func _get_release_intent_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for twigling_id: StringName in _release_intents:
		result.append(twigling_id)
	result.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return result


# 返回全部 intent 当前保存的 ReleasePoint ID 集合。
# 形参：无。
func _get_reserved_release_point_ids() -> Dictionary[StringName, bool]:
	var result: Dictionary[StringName, bool] = {}
	for release_point_id: StringName in _release_intents.values():
		result[release_point_id] = true
	return result


# 按稳定节点名查询正式 ReleasePoint。
# release_point_id：ReleasePoints 下的 Marker2D 节点名。
func _get_release_point_by_id(release_point_id: StringName) -> Marker2D:
	if release_point_id.is_empty():
		return null
	for release_point: Marker2D in _get_release_points():
		if StringName(release_point.name) == release_point_id:
			return release_point
	return null


# 生成巢庭对指定小人持有的稳定运行时位置约束 owner ID。
# twigling_id：名册中的稳定小人 ID。
func _get_release_constraint_owner_id(twigling_id: StringName) -> StringName:
	return StringName(RELEASE_CONSTRAINT_OWNER_PREFIX + String(twigling_id))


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
