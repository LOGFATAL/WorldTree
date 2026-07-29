extends Node
class_name RegionResourceCtrl

# 区域资源运行时：独占槽位、资源实例、刷新记录和当前 schema 快照。

# 指定资源类型的实例生成、耗尽或可预留次数变化后发出。
signal resource_availability_changed(resource_point_id: int)

# 资源实例与刷新记录计数器允许使用的最大 64 位整数边界。
const MAX_COUNTER_VALUE: int = 9223372036854775807

# 当前控制器所属的唯一区域。
@export var region_ctrl: RegionCtrl = null

# 地图设计者放置的全部 ResourceSpawnSlot 父节点。
@export var spawn_slots_root: Node2D = null

# 运行时动态资源实例的唯一父节点。
@export var resource_points_root: Node2D = null

# 资源点配置 ID 到 PackedScene 的公共场景目录。
@export var scene_catalog: ResourcePointSceneCatalog = null

# 下一个动态资源实例使用的区域内单调递增序号。
var next_resource_instance_index: int = 1

# 下一个刷新记录使用的区域内单调递增序号。
var next_respawn_ticket_index: int = 1

# 当前游戏会话用于确定性布局和刷新的世界种子。
var _world_seed: int = 0

# 当前区域是否已经完成首次生成或读档恢复。
var _initialized: bool = false

# 当前区域资源是否应该显示并参与碰撞和交互。
var _region_active: bool = true

# 当前区域投放规则 ID 到配置对象的索引。
var _rules: Dictionary[int, GlobalConfig.ResourcePlacement] = {}

# 稳定槽位 ID 到场景槽位节点的索引。
var _slots: Dictionary[StringName, ResourceSpawnSlot] = {}

# 已占用槽位 ID 到动态资源实例 ID 的索引。
var _slot_occupants: Dictionary[StringName, StringName] = {}

# 动态资源实例 ID 到活动领域组件的索引。
var _active_resources: Dictionary[StringName, ResourcePointComp] = {}

# 稳定刷新记录 ID 到待刷新数据的索引。
var _pending_respawns: Dictionary[StringName, Dictionary] = {}


# placement 规则 ID 到当前天气效果窗口的索引。
var _weather_effects: Dictionary[int, Dictionary] = {}
# 已完成首次生成或恢复的投放规则 ID 集合。
var _initialized_rule_ids: Dictionary[int, bool] = {}


# 节点就绪时建立静态索引、验证区域合同并监听统一日期推进。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_ctrl), "RegionResourceCtrl：缺少 RegionCtrl。")
	assert(region_ctrl == get_parent(), "RegionResourceCtrl：必须是所属 RegionCtrl 的直接子节点。")
	assert(is_instance_valid(spawn_slots_root), "RegionResourceCtrl：缺少 ResourceSpawnSlots。")
	assert(is_instance_valid(resource_points_root), "RegionResourceCtrl：缺少 ResourcePoints。")
	assert(scene_catalog != null, "RegionResourceCtrl：缺少资源点场景目录。")
	_build_indexes()
	var validation := validate_contract()
	if not validation.succeeded:
		GameLog.error(GameLog.COLLECTION, validation.message, {"region_id": String(region_ctrl.region_id)})
	assert(validation.succeeded, validation.message)
	GameClockService.day_changed.connect(_on_day_changed)


# 节点退出场景树时解除日期监听，避免失效区域继续收到刷新回调。
# 形参：无。
func _exit_tree() -> void:
	if GameClockService.day_changed.is_connected(_on_day_changed):
		GameClockService.day_changed.disconnect(_on_day_changed)


# 无副作用验证资源配置、场景目录、槽位容量和刷新区间合同。
# 形参：无。
func validate_contract() -> SystemResult:
	var catalog_result := scene_catalog.validate_catalog()
	if not catalog_result.succeeded:
		return catalog_result

	var random_capacity: Dictionary[StringName, int] = {}
	for rule_id: int in _get_sorted_rule_ids():
		var rule := _rules[rule_id]
		var point_info := ConfigDb.resource_point.get_point(rule.resource_id)
		if point_info == null:
			return SystemResult.failure("资源投放规则引用了不存在的资源点。")
		if point_info.time_cost <= 0.0 or point_info.max_harvests < 0 or point_info.outputs.is_empty():
			return SystemResult.failure("资源点玩法配置无效。")
		for output: GlobalConfig.ItemPair in point_info.outputs:
			if output.amount <= 0 or ConfigDb.item.get_item(output.id) == null:
				return SystemResult.failure("资源点产物配置无效。")
		if scene_catalog.get_scene(rule.resource_id) == null:
			return SystemResult.failure("资源点场景目录缺少配置 ID %d。" % rule.resource_id)
		if rule.cap < 0:
			return SystemResult.failure("资源投放规则 population_cap 不能为负数。")
		var permanent := rule.min_days == 0 and rule.max_days == 0
		if not permanent and (rule.min_days < 1 or rule.min_days > rule.max_days):
			return SystemResult.failure("资源投放规则刷新区间无效。")

		var group := StringName(rule.slot_group)
		if group.is_empty():
			var fixed_slots := _get_fixed_slots(rule.id)
			if fixed_slots.size() < rule.cap:
				return SystemResult.failure("固定资源规则缺少足够槽位。")
		else:
			random_capacity[group] = int(random_capacity.get(group, 0)) + rule.cap

	for group: StringName in random_capacity:
		if int(random_capacity[group]) > _get_random_slots(group).size():
			return SystemResult.failure("随机资源槽位组 %s 容量不足。" % group)
	return SystemResult.success()


# 按稳定 world_seed 首次生成当前区域全部规则的初始种群。
# world_seed：当前游戏会话的非零世界种子。
func initialize_new_region(world_seed: int) -> SystemResult:
	if _initialized:
		return SystemResult.success("区域资源已经初始化。")
	if world_seed == 0:
		return SystemResult.failure("区域资源缺少有效 world_seed。")
	_world_seed = world_seed

	for rule_id: int in _get_sorted_rule_ids():
		var rule := _rules[rule_id]
		if rule.mode == GlobalConfig.ResGenMode.WEATHER:
			_initialized_rule_ids[rule.id] = true
			continue
		var slots := _select_initial_slots(rule)
		if slots.size() < rule.cap:
			_reset_uncommitted_runtime()
			return SystemResult.failure("区域资源初始槽位不足。")
		for index in rule.cap:
			var instance_id := _allocate_resource_instance_id()
			if instance_id.is_empty():
				_reset_uncommitted_runtime()
				return SystemResult.failure("区域资源实例编号已耗尽。")
			var spawn_result := _spawn_resource(rule, slots[index], instance_id, 0)
			if not spawn_result.succeeded:
				_reset_uncommitted_runtime()
				return spawn_result
		_initialized_rule_ids[rule.id] = true

	_initialized = true
	var weather_ctrl := _get_weather_ctrl()
	if is_instance_valid(weather_ctrl) and weather_ctrl.is_initialized():
		_apply_weather_effects(GameClockService.get_day(), weather_ctrl.current_weather)
		_process_weather_refills(GameClockService.get_day(), GameClockService.get_current_season())
	return SystemResult.success("区域资源初始化完成。")


# 为读档恢复绑定 world_seed，并保持当前区域没有任何运行时资源。
# world_seed：存档 session 保存的非零世界种子。
func prepare_restore(world_seed: int) -> SystemResult:
	if _initialized or not _active_resources.is_empty() or not _pending_respawns.is_empty():
		return SystemResult.failure("区域资源已经存在运行时状态。")
	if world_seed == 0:
		return SystemResult.failure("资源存档缺少有效 world_seed。")
	_world_seed = world_seed
	return SystemResult.success()


# 为有限资源最后一轮预先构造无副作用耗尽计划和可选刷新记录。
# resource_point：即将耗尽的活动资源；rule_id：所属规则 ID；slot_id：当前占用槽位 ID。
func prepare_depletion(resource_point: ResourcePointComp, rule_id: int, slot_id: StringName) -> SystemResult:
	if not _initialized or not is_instance_valid(resource_point):
		return SystemResult.failure("区域资源尚未准备完成。")
	var instance_id := resource_point.get_interaction_instance_id()
	if _active_resources.get(instance_id) != resource_point or _slot_occupants.get(slot_id) != instance_id:
		return SystemResult.failure("资源点不属于当前活动索引。")
	var rule := _rules.get(rule_id) as GlobalConfig.ResourcePlacement
	if rule == null or resource_point.get_interaction_object_id() != rule.resource_id:
		return SystemResult.failure("资源点与投放规则不一致。")

	var ticket: Dictionary = {}
	if rule.mode == GlobalConfig.ResGenMode.RESPAWN:
		if next_respawn_ticket_index >= MAX_COUNTER_VALUE:
			return SystemResult.failure("区域资源刷新编号已耗尽。")
		var ticket_id := _format_ticket_id(next_respawn_ticket_index)
		if _pending_respawns.has(ticket_id):
			return SystemResult.failure("区域资源刷新编号重复。")
		var rng := _make_rng("respawn_wait|%s" % ticket_id)
		var depleted_day := GameClockService.get_day()
		var rolled_days := rng.randi_range(rule.min_days, rule.max_days)
		var effective_due_day := depleted_day + rolled_days
		var effect := _get_active_weather_effect(rule.id, depleted_day)
		if not effect.is_empty():
			var effect_rule := _get_effect_rule(rule, int(effect["weather"]))
			if effect_rule != null:
				effective_due_day = mini(effective_due_day, depleted_day + effect_rule.amend_days)
		ticket = {
			"ticket_id": String(ticket_id),
			"rule_id": rule.id,
			"resource_point_id": rule.resource_id,
			"depleted_day": depleted_day,
			"rolled_respawn_days": rolled_days,
			"effective_due_day": effective_due_day,
		}

	return SystemResult.success("资源耗尽计划已经准备。", {
		"instance_id": String(instance_id),
		"rule_id": rule_id,
		"slot_id": String(slot_id),
		"ticket": ticket,
	})


# 同步提交已预检的耗尽计划，更新索引并延迟释放资源节点。
# resource_point：已完成最后一轮的资源；plan：prepare_depletion() 返回的稳定计划。
func commit_depletion(resource_point: ResourcePointComp, plan: Dictionary) -> bool:
	if not is_instance_valid(resource_point) or plan.size() != 4:
		return false
	var instance_id := StringName(String(plan.get("instance_id", "")))
	var slot_id := StringName(String(plan.get("slot_id", "")))
	if _active_resources.get(instance_id) != resource_point or _slot_occupants.get(slot_id) != instance_id:
		return false

	var ticket := plan.get("ticket", {}) as Dictionary
	if not ticket.is_empty():
		var expected_ticket_id := _format_ticket_id(next_respawn_ticket_index)
		var ticket_id := StringName(String(ticket.get("ticket_id", "")))
		if ticket_id != expected_ticket_id or _pending_respawns.has(ticket_id):
			return false
		_pending_respawns[ticket_id] = ticket.duplicate(true)
		next_respawn_ticket_index += 1

	_active_resources.erase(instance_id)
	_slot_occupants.erase(slot_id)
	resource_availability_changed.emit(resource_point.resource_point_id)
	resource_point.get_parent().call_deferred(&"queue_free")
	return true


# 切换当前区域全部活动资源的画面、碰撞和 Area2D 检测状态。
# active：true 恢复场景原值，false 完全停用资源实例。
func set_region_active(active: bool) -> void:
	_region_active = active
	for resource_point: ResourcePointComp in _active_resources.values():
		if is_instance_valid(resource_point):
			resource_point.set_runtime_active(active)


# 按稳定 ID 顺序构建当前区域资源快照。
# 形参：无。
func build_save_data(allowed_reservation_counts: Dictionary = {}) -> SystemResult:
	if not _initialized:
		return SystemResult.failure("区域资源尚未初始化。")
	var active_data: Array[Dictionary] = []
	for instance_id: StringName in _get_sorted_instance_ids():
		var resource_point := _active_resources[instance_id]
		var reservation_count := resource_point.get_active_reservation_count()
		var allowed_count := int(allowed_reservation_counts.get(String(instance_id), 0))
		if reservation_count != allowed_count:
			return SystemResult.failure("存在活动采集预留，不能保存区域资源。")
		active_data.append(resource_point.get_harvest_save_data())
	for saved_instance_id: String in allowed_reservation_counts:
		if not _active_resources.has(StringName(saved_instance_id)):
			return SystemResult.failure("采集订单引用了不存在的资源实例。")

	var tickets: Array[Dictionary] = []
	for ticket_id: StringName in _get_sorted_ticket_ids():
		tickets.append((_pending_respawns[ticket_id] as Dictionary).duplicate(true))
	var weather_effects := _get_sorted_weather_effects()
	return SystemResult.success("区域资源快照已经构建。", {"resources": {
		"initialized_rule_ids": _get_sorted_initialized_rule_ids(),
		"active_resources": active_data,
		"pending_respawns": tickets,
		"weather_effects": weather_effects,
		"next_resource_instance_index": next_resource_instance_index,
		"next_respawn_ticket_index": next_respawn_ticket_index,
	}})


# 无副作用验证资源快照的字段、规则、槽位、种群和单调计数器。
# data：当前区域 resources 分区。
func can_load_save_data(data: Dictionary, saved_day: int = GameClockService.get_day()) -> SystemResult:
	if data.size() != 6 or not data.has_all([
		"initialized_rule_ids", "active_resources", "pending_respawns",
		"next_resource_instance_index", "next_respawn_ticket_index", "weather_effects"
	]):
		return SystemResult.failure("区域资源存档字段无效。")
	var arrays_valid := data["initialized_rule_ids"] is Array and data["active_resources"] is Array
	arrays_valid = arrays_valid and data["pending_respawns"] is Array
	arrays_valid = arrays_valid and data["weather_effects"] is Array
	if not arrays_valid:
		return SystemResult.failure("区域资源存档集合类型无效。")
	var counters_valid := _is_positive_integer(data["next_resource_instance_index"])
	counters_valid = counters_valid and _is_positive_integer(data["next_respawn_ticket_index"])
	if not counters_valid:
		return SystemResult.failure("区域资源存档计数器无效。")

	var known_rules: Dictionary[int, bool] = {}
	for raw_rule_id: Variant in data["initialized_rule_ids"]:
		if not _is_positive_integer(raw_rule_id) or not _rules.has(int(raw_rule_id)) or known_rules.has(int(raw_rule_id)):
			return SystemResult.failure("区域资源存档包含非法初始化规则。")
		known_rules[int(raw_rule_id)] = true
	if known_rules.size() != _rules.size():

		return SystemResult.failure("区域资源存档规则集合与当前配置不一致。")
	var effect_rule_ids: Dictionary[int, bool] = {}
	for raw_effect: Variant in data["weather_effects"]:
		var effect_validation := _validate_saved_weather_effect(raw_effect, saved_day, effect_rule_ids)
		if not effect_validation.succeeded:
			return effect_validation

		continue

	var occupied_slots: Dictionary[StringName, bool] = {}
	var instance_ids: Dictionary[StringName, bool] = {}
	var population_by_rule: Dictionary[int, int] = {}
	var max_resource_index := 0
	for raw_resource: Variant in data["active_resources"]:
		var validation := _validate_saved_resource(raw_resource, occupied_slots, instance_ids, saved_day)
		if not validation.succeeded:
			return validation
		var resource_data := raw_resource as Dictionary
		var rule_id := int(resource_data["placement_rule_id"])
		population_by_rule[rule_id] = int(population_by_rule.get(rule_id, 0)) + 1
		max_resource_index = maxi(max_resource_index, _parse_runtime_index(String(resource_data["instance_id"]), "resource"))

	var ticket_ids: Dictionary[StringName, bool] = {}
	var max_ticket_index := 0
	for raw_ticket: Variant in data["pending_respawns"]:
		var validation := _validate_saved_ticket(raw_ticket, ticket_ids, saved_day)
		if not validation.succeeded:
			return validation
		var ticket_data := raw_ticket as Dictionary
		var rule_id := int(ticket_data["rule_id"])
		population_by_rule[rule_id] = int(population_by_rule.get(rule_id, 0)) + 1
		max_ticket_index = maxi(max_ticket_index, _parse_runtime_index(String(ticket_data["ticket_id"]), "respawn"))

	for rule_id: int in _get_sorted_rule_ids():
		var rule := _rules[rule_id]
		var population := int(population_by_rule.get(rule_id, 0))
		match rule.mode:
			GlobalConfig.ResGenMode.INITIAL, GlobalConfig.ResGenMode.WEATHER:
				if population > rule.cap:
					return SystemResult.failure("区域资源存档违反种群上限。")
			GlobalConfig.ResGenMode.RESPAWN:
				if population != rule.cap:
					return SystemResult.failure("区域可刷新资源快照缺少实例或待刷新记录。")
			_:
				return SystemResult.failure("区域资源存档包含未知生成模式。")
		if rule.mode == GlobalConfig.ResGenMode.RESPAWN and population != rule.cap:
			return SystemResult.failure("区域资源存档违反种群上限。")
	if int(data["next_resource_instance_index"]) <= max_resource_index:
		return SystemResult.failure("区域资源实例计数器发生回退。")
	if int(data["next_respawn_ticket_index"]) <= max_ticket_index:
		return SystemResult.failure("区域资源刷新计数器发生回退。")
	return SystemResult.success("区域资源存档有效。")


# 在完成 prepare_restore() 后提交已验证的资源快照。
# data：已经通过 can_load_save_data() 的当前区域 resources 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	if _initialized or not _active_resources.is_empty() or _world_seed == 0:
		return SystemResult.failure("区域资源当前不能恢复存档。")
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	next_resource_instance_index = int(data["next_resource_instance_index"])
	next_respawn_ticket_index = int(data["next_respawn_ticket_index"])
	for raw_rule_id: Variant in data["initialized_rule_ids"]:
		_initialized_rule_ids[int(raw_rule_id)] = true
	for raw_effect: Variant in data["weather_effects"]:
		var effect_data := raw_effect as Dictionary
		_weather_effects[int(effect_data["rule_id"])] = {
			"weather": int(effect_data["weather"]),
			"ends_on_day": int(effect_data["ends_on_day"]),
			"next_weather_refill_day": int(effect_data["next_weather_refill_day"]),
		}
	for raw_resource: Variant in data["active_resources"]:
		var resource_data := raw_resource as Dictionary
		var rule := _rules[int(resource_data["placement_rule_id"])]
		var slot := _slots[StringName(String(resource_data["slot_id"]))]
		var spawn_result := _spawn_resource(
			rule,
			slot,
			StringName(String(resource_data["instance_id"])),
			int(resource_data["harvests_used"])
		)
		if not spawn_result.succeeded:
			_reset_uncommitted_runtime()
			return spawn_result
	for raw_ticket: Variant in data["pending_respawns"]:
		var ticket := (raw_ticket as Dictionary).duplicate(true)
		_pending_respawns[StringName(String(ticket["ticket_id"]))] = ticket
	_initialized = true
	return SystemResult.success("区域资源存档已经恢复。")


# 返回当前区域是否已经完成首次生成或读档恢复。
# 形参：无。
func is_initialized() -> bool:
	return _initialized


# 返回当前仍在活动索引中的资源实例数量。
# 形参：无。
func get_active_resource_count() -> int:
	return _active_resources.size()


# 返回当前尚未成功刷新的记录数量。
# 形参：无。
func get_pending_respawn_count() -> int:
	return _pending_respawns.size()


# 返回指定稳定实例 ID 对应的活动资源；不存在时返回 null。
# instance_id：区域内动态资源实例 ID。
func get_resource(instance_id: StringName) -> ResourcePointComp:
	return _active_resources.get(instance_id) as ResourcePointComp


# 返回指定类型的活动资源实例，按稳定 instance_id 升序排列。
func get_active_resources(resource_point_id: int) -> Array[ResourcePointComp]:
	var result: Array[ResourcePointComp] = []
	for instance_id: StringName in _get_sorted_instance_ids():
		var resource_point := _active_resources[instance_id] as ResourcePointComp
		if is_instance_valid(resource_point) and resource_point.resource_point_id == resource_point_id:
			result.append(resource_point)
	return result


# 日期推进后按到期日和 ticket ID 稳定顺序尝试刷新资源。
# day：GameClockService 已经提交的新日期。
func _on_day_changed(day: int) -> void:
	if not _initialized:
		return
	var weather_ctrl := _get_weather_ctrl()
	if is_instance_valid(weather_ctrl) and weather_ctrl.is_initialized():
		_apply_weather_effects(day, weather_ctrl.current_weather)
		_process_weather_refills(day, GameClockService.get_current_season())
	var due_tickets: Array[Dictionary] = []
	for ticket: Dictionary in _pending_respawns.values():
		if day >= int(ticket["effective_due_day"]):
			due_tickets.append(ticket)
	due_tickets.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var left_day := int(left["effective_due_day"])
		var right_day := int(right["effective_due_day"])
		return left_day < right_day or (left_day == right_day and String(left["ticket_id"]) < String(right["ticket_id"]))
	)

	for ticket: Dictionary in due_tickets:
		var rule := _rules.get(int(ticket["rule_id"])) as GlobalConfig.ResourcePlacement
		if rule == null:
			GameLog.error(GameLog.COLLECTION, "待刷新记录引用的规则已经失效。", ticket)
			continue
		var slot := _select_respawn_slot(rule, StringName(String(ticket["ticket_id"])))
		if slot == null:
			GameLog.error(GameLog.COLLECTION, "到期资源没有可用刷新槽位。", ticket)
			continue
		var instance_id := _allocate_resource_instance_id()
		if instance_id.is_empty():
			GameLog.error(GameLog.COLLECTION, "区域资源实例编号已耗尽。", {"region_id": String(region_ctrl.region_id)})
			continue
		var spawn_result := _spawn_resource(rule, slot, instance_id, 0)
		if not spawn_result.succeeded:
			GameLog.error(GameLog.COLLECTION, spawn_result.message, ticket)
			continue
		_pending_respawns.erase(StringName(String(ticket["ticket_id"])))


# 从 ConfigDb 和场景节点建立区域规则与稳定槽位索引。
# 形参：无。
# 返回当前场景中唯一已装配的天气控制器；资源夹具允许没有天气控制器。
# 形参：无。
func _get_weather_ctrl() -> WeatherCtrl:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(&"weather_ctrl") as WeatherCtrl


# 返回当前 placement 对指定天气的效果定义；不匹配时返回 null。
# rule：当前资源投放规则；weather_id：已经提交的稳定天气 ID。
func _get_effect_rule(rule: GlobalConfig.ResourcePlacement, weather_id: int) -> GlobalConfig.ResWeatherRule:
	for effect_rule: GlobalConfig.ResWeatherRule in rule.weather_gen_rule:
		if effect_rule.weather == weather_id:
			return effect_rule
	return null


# 返回尚未到期的 placement 天气效果快照；过期效果视为不存在。
# rule_id：投放规则稳定 ID；day：当前玩法日。
func _get_active_weather_effect(rule_id: int, day: int) -> Dictionary:
	var effect := _weather_effects.get(rule_id, {}) as Dictionary
	if effect.is_empty() or day > int(effect["ends_on_day"]):
		return {}
	return effect.duplicate(true)
# 按已经提交的当天天气开启或覆盖效果，并在换季时清理 WEATHER 规则。
# day：当前玩法日；current_weather_value：WeatherCtrl 已提交的天气 ID。
func _apply_weather_effects(day: int, current_weather_value: int) -> void:
	var season := GameClockService.get_season_for_day(day)
	for rule_id: int in _get_sorted_rule_ids():
		var rule := _rules[rule_id]
		if rule.mode == GlobalConfig.ResGenMode.WEATHER and (rule.season & season) == 0:
			_weather_effects.erase(rule.id)
			_remove_weather_resources_for_rule(rule.id)
			continue
		var effect_rule := _get_effect_rule(rule, current_weather_value)
		if effect_rule == null:
			continue
		_weather_effects[rule.id] = {
			"weather": current_weather_value,
			"ends_on_day": day + effect_rule.effect_days - 1,
			"next_weather_refill_day": day + effect_rule.amend_days,
		}
		if rule.mode == GlobalConfig.ResGenMode.RESPAWN:
			_shorten_pending_respawns(rule.id, day + effect_rule.amend_days)
		elif rule.mode == GlobalConfig.ResGenMode.WEATHER:
			_refill_weather_rule(rule, day)

# 对持续中的 WEATHER 效果执行按 amend_days 节流的补充。
# day：当前玩法日；season：由 day 派生的季节位标记。
func _process_weather_refills(day: int, season: int) -> void:
	for rule_id: int in _get_sorted_rule_ids():
		var rule := _rules[rule_id]
		if rule.mode != GlobalConfig.ResGenMode.WEATHER:
			continue
		if (rule.season & season) == 0:
			_weather_effects.erase(rule.id)
			_remove_weather_resources_for_rule(rule.id)
			continue
		var effect := _get_active_weather_effect(rule.id, day)
		if effect.is_empty():
			_weather_effects.erase(rule.id)
			continue
		if day >= int(effect["next_weather_refill_day"]):
			_refill_weather_rule(rule, day)


# 按当前效果窗口把 WEATHER 规则补到上限，并安排下一次补充日。
# rule：WEATHER placement；day：本次开始补充的玩法日。
func _refill_weather_rule(rule: GlobalConfig.ResourcePlacement, day: int) -> void:
	var effect := _get_active_weather_effect(rule.id, day)
	if effect.is_empty():
		return
	var effect_rule := _get_effect_rule(rule, int(effect["weather"]))
	if effect_rule == null:
		return
	var missing_count := rule.cap - _get_active_population(rule.id)
	if missing_count > 0:
		var slots := _select_weather_slots(rule, day)
		for index in range(mini(missing_count, slots.size())):
			var instance_id := _allocate_resource_instance_id()
			if instance_id.is_empty():
				GameLog.error(GameLog.COLLECTION, "区域资源实例编号已耗尽。", {"region_id": String(region_ctrl.region_id)})
				assert(false, "RegionResourceCtrl：天气资源实例编号不能耗尽。")
				return
			var spawn_result := _spawn_resource(rule, slots[index], instance_id, 0)
			if not spawn_result.succeeded:
				GameLog.error(GameLog.COLLECTION, spawn_result.message, {"rule_id": rule.id, "day": day})
				assert(false, "RegionResourceCtrl：已预检的天气资源生成不能失败。")
				return
	effect["next_weather_refill_day"] = day + effect_rule.amend_days
	_weather_effects[rule.id] = effect


# 返回指定 placement 当前活动实例数；待刷新记录不计入 WEATHER 上限。
# rule_id：投放规则稳定 ID。
func _get_active_population(rule_id: int) -> int:
	var count := 0
	for resource_point: ResourcePointComp in _active_resources.values():
		if int(resource_point.get_harvest_save_data()["placement_rule_id"]) == rule_id:
			count += 1
	return count


# 把指定 RESPAWN 规则的现有 ticket 有效到期日单向缩短。
# rule_id：投放规则稳定 ID；due_day：天气效果覆盖后的最晚到期日。
func _shorten_pending_respawns(rule_id: int, due_day: int) -> void:
	for ticket_id: StringName in _get_sorted_ticket_ids():
		var ticket := _pending_respawns[ticket_id] as Dictionary
		if int(ticket["rule_id"]) == rule_id:
			ticket["effective_due_day"] = mini(int(ticket["effective_due_day"]), due_day)
			_pending_respawns[ticket_id] = ticket


# 删除指定 WEATHER placement 的活动实例，不创建票据、掉落或补偿。
# rule_id：季节已经失配的 WEATHER 投放规则。
func _remove_weather_resources_for_rule(rule_id: int) -> void:
	var target_ids: Array[StringName] = []
	for instance_id: StringName in _get_sorted_instance_ids():
		var resource_point := _active_resources[instance_id] as ResourcePointComp
		if int(resource_point.get_harvest_save_data()["placement_rule_id"]) == rule_id:
			target_ids.append(instance_id)
	for instance_id: StringName in target_ids:
		var resource_point := _active_resources[instance_id] as ResourcePointComp
		var resource_data := resource_point.get_harvest_save_data()
		var slot_id := StringName(String(resource_data["slot_id"]))
		assert(resource_point.get_active_reservation_count() == 0, "RegionResourceCtrl：季节清理前必须释放资源预留。")
		_active_resources.erase(instance_id)
		_slot_occupants.erase(slot_id)
		resource_availability_changed.emit(resource_point.resource_point_id)
		resource_point.get_parent().call_deferred(&"queue_free")


# 按规则 ID 升序序列化当前仍有效的天气效果窗口。
# 形参：无。
func _get_sorted_weather_effects() -> Array[Dictionary]:
	var rule_ids: Array[int] = []
	rule_ids.assign(_weather_effects.keys())
	rule_ids.sort()
	var result: Array[Dictionary] = []
	for rule_id: int in rule_ids:
		var effect := (_weather_effects[rule_id] as Dictionary).duplicate(true)
		effect["rule_id"] = rule_id
		result.append(effect)
	return result


# 为一次 WEATHER 补充按规则、日期和区域种子确定性选择候选槽位。
# rule：WEATHER placement；day：本次补充的玩法日。
func _select_weather_slots(rule: GlobalConfig.ResourcePlacement, day: int) -> Array[ResourceSpawnSlot]:
	var slots := _get_candidate_slots(rule)
	var rng := _make_rng("weather_refill|%d|%d" % [rule.id, day])
	_shuffle_slots(slots, rng)
	return slots


func _build_indexes() -> void:
	var placements := ConfigDb.resource_point.get_placements_for_region(region_ctrl.region_id)
	for placement: GlobalConfig.ResourcePlacement in placements:
		assert(not _rules.has(placement.id), "RegionResourceCtrl：区域内存在重复规则 ID。")
		_rules[placement.id] = placement
	for slot: ResourceSpawnSlot in _collect_spawn_slots(spawn_slots_root):
		var slot_id := slot.get_slot_id()
		assert(not slot_id.is_empty() and not _slots.has(slot_id), "RegionResourceCtrl：存在重复或空 slot ID。")
		assert(not slot.is_fixed() or slot.slot_group.is_empty(), "RegionResourceCtrl：固定槽位不能同时属于随机组。")
		_slots[slot_id] = slot


# 递归收集槽位根节点下的全部 ResourceSpawnSlot；中间层只允许 Node2D 分组容器。
# root：当前正在检查的槽位根节点或分组容器。
func _collect_spawn_slots(root: Node) -> Array[ResourceSpawnSlot]:
	var result: Array[ResourceSpawnSlot] = []
	for child: Node in root.get_children():
		if child is ResourceSpawnSlot:
			result.append(child as ResourceSpawnSlot)
			continue
		assert(child is Node2D, "RegionResourceCtrl：ResourceSpawnSlots 只能包含槽位或 Node2D 分组。")
		result.append_array(_collect_spawn_slots(child))
	return result


# 通过唯一私有入口实例化、恢复并登记一个动态资源节点。
# rule：所属投放规则；slot：目标槽位；instance_id：稳定实例 ID；harvests_used：已使用次数。
func _spawn_resource(
	rule: GlobalConfig.ResourcePlacement,
	slot: ResourceSpawnSlot,
	instance_id: StringName,
	harvests_used: int
) -> SystemResult:
	if rule == null or not is_instance_valid(slot) or instance_id.is_empty() or _slot_occupants.has(slot.get_slot_id()):
		return SystemResult.failure("资源实例生成参数无效。")
	var packed_scene := scene_catalog.get_scene(rule.resource_id)
	if packed_scene == null:
		return SystemResult.failure("资源点场景目录缺少目标场景。")
	var resource_root := packed_scene.instantiate() as Node2D
	if resource_root == null:
		return SystemResult.failure("资源点场景根节点必须是 Node2D。")
	var components := _find_resource_components(resource_root)
	if components.size() != 1:
		resource_root.free()
		return SystemResult.failure("资源点场景必须恰好包含一个 ResourcePointComp。")
	var resource_point := components[0]
	if resource_point.resource_point_id != rule.resource_id:
		resource_root.free()
		return SystemResult.failure("资源点场景身份与目录配置不一致。")
	var navigation := region_ctrl.region_navigation_ctrl
	var world_position := slot.global_position
	var navigation_validation := _can_place_resource_candidate(resource_root, world_position)
	if not navigation_validation.succeeded:
		resource_root.free()
		return navigation_validation
	var navigation_blockers := _find_navigation_blockers(resource_root)
	for blocker: NavigationBlockerComp in navigation_blockers:
		blocker.blocking_enabled = false

	resource_point.instance_id_mode = InteractionSourceComp.InstanceIdMode.MANUAL
	resource_point.instance_id = instance_id
	if not resource_point.restore_harvests_used(harvests_used):
		resource_root.free()
		return SystemResult.failure("资源点使用次数无法恢复。")
	resource_point.bind_region_runtime(self, rule.id, slot.get_slot_id())
	resource_root.position = resource_points_root.to_local(slot.global_position)
	resource_points_root.add_child(resource_root)
	for blocker: NavigationBlockerComp in navigation_blockers:
		var registration := blocker.set_blocking(true)
		if not registration.succeeded:
			resource_root.free()
			return registration
	assert(navigation.is_initialized(), "RegionResourceCtrl：资源提交时区域导航必须保持有效。")
	_active_resources[instance_id] = resource_point
	_slot_occupants[slot.get_slot_id()] = instance_id
	resource_point.harvest_availability_changed.connect(
		_on_resource_availability_changed.bind(resource_point.resource_point_id)
	)
	resource_point.set_runtime_active(_region_active)
	resource_availability_changed.emit(resource_point.resource_point_id)
	return SystemResult.success("资源实例已经生成。")


func _on_resource_availability_changed(resource_point_id: int) -> void:
	resource_availability_changed.emit(resource_point_id)


# 递归查找资源场景中的全部 ResourcePointComp，用于验证唯一组件合同。
# root：当前递归检查的节点。
func _find_resource_components(root: Node) -> Array[ResourcePointComp]:
	var result: Array[ResourcePointComp] = []
	if root is ResourcePointComp:
		result.append(root as ResourcePointComp)
	for child: Node in root.get_children():
		result.append_array(_find_resource_components(child))
	return result


# 递归查找候选资源中的全部导航阻挡组件。
# root：当前递归检查的候选资源节点。
func _find_navigation_blockers(root: Node) -> Array[NavigationBlockerComp]:
	var result: Array[NavigationBlockerComp] = []
	if root is NavigationBlockerComp:
		result.append(root as NavigationBlockerComp)
	for child: Node in root.get_children():
		result.append_array(_find_navigation_blockers(child))
	return result


# 在候选节点进入场景树前检查槽位、RegionActor 和全部导航占地。
# resource_root：已经实例化但尚未加入树的资源根节点。
# world_position：目标 ResourceSpawnSlot 的世界坐标。
func _can_place_resource_candidate(resource_root: Node2D, world_position: Vector2) -> SystemResult:
	var navigation := region_ctrl.region_navigation_ctrl
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		return SystemResult.failure("区域资源生成前导航尚未初始化。")
	if not navigation.can_use_spawn_position(world_position):
		return SystemResult.failure("资源槽位被地形或区域角色占用。")
	for blocker: NavigationBlockerComp in _find_navigation_blockers(resource_root):
		if blocker.get_parent() != resource_root:
			return SystemResult.failure("资源点 NavigationBlockerComp 必须直属资源根节点。")
		var validation := navigation.can_register_blocker_at(blocker, world_position)
		if not validation.succeeded:
			return validation
	return SystemResult.success("资源候选导航占地有效。")


# 使用规则和 world_seed 确定性选择首次生成槽位。
# rule：准备生成初始种群的投放规则。
func _select_initial_slots(rule: GlobalConfig.ResourcePlacement) -> Array[ResourceSpawnSlot]:
	var slots := _get_candidate_slots(rule)
	var rng := _make_rng("initial|%d" % rule.id)
	_shuffle_slots(slots, rng)
	return slots.slice(0, mini(rule.cap, slots.size()))


# 使用 ticket ID 确定性选择一个当前空闲的合法刷新槽位。
# rule：待刷新记录所属规则；ticket_id：稳定刷新记录 ID。
func _select_respawn_slot(rule: GlobalConfig.ResourcePlacement, ticket_id: StringName) -> ResourceSpawnSlot:
	var slots := _get_candidate_slots(rule)
	if slots.is_empty():
		return null
	var rng := _make_rng("respawn_slot|%s" % ticket_id)
	return slots[rng.randi_range(0, slots.size() - 1)]


# 返回规则允许且当前未占用的固定槽位或随机组槽位。
# rule：准备查询候选槽位的投放规则。
func _get_candidate_slots(rule: GlobalConfig.ResourcePlacement) -> Array[ResourceSpawnSlot]:
	var result: Array[ResourceSpawnSlot]
	if String(rule.slot_group).is_empty():
		result = _get_fixed_slots(rule.id)
	else:
		result = _get_random_slots(StringName(rule.slot_group))
	return result.filter(func(slot: ResourceSpawnSlot) -> bool:
		return not _slot_occupants.has(slot.get_slot_id()) and _can_place_rule_at_slot(rule, slot)
	)


# 树外实例化规则资源并检查指定槽位，不保留任何候选运行时状态。
# rule：准备生成的投放规则。
# slot：准备检查的区域槽位。
func _can_place_rule_at_slot(rule: GlobalConfig.ResourcePlacement, slot: ResourceSpawnSlot) -> bool:
	var packed_scene := scene_catalog.get_scene(rule.resource_id)
	if packed_scene == null:
		return false
	var candidate := packed_scene.instantiate() as Node2D
	if candidate == null:
		return false
	var validation := _can_place_resource_candidate(candidate, slot.global_position)
	candidate.free()
	return validation.succeeded


# 按槽位 ID 稳定排序返回只属于指定固定规则的槽位。
# rule_id：固定投放规则 ID。
func _get_fixed_slots(rule_id: int) -> Array[ResourceSpawnSlot]:
	var result: Array[ResourceSpawnSlot] = []
	for slot: ResourceSpawnSlot in _slots.values():
		if slot.fixed_rule_id == rule_id:
			result.append(slot)
	_sort_slots(result)
	return result


# 按槽位 ID 稳定排序返回指定随机组的非固定槽位。
# group：随机槽位组 ID。
func _get_random_slots(group: StringName) -> Array[ResourceSpawnSlot]:
	var result: Array[ResourceSpawnSlot] = []
	for slot: ResourceSpawnSlot in _slots.values():
		if not slot.is_fixed() and slot.slot_group == group:
			result.append(slot)
	_sort_slots(result)
	return result


# 按稳定槽位 ID 原地排序槽位数组。
# slots：准备排序的槽位数组。
func _sort_slots(slots: Array[ResourceSpawnSlot]) -> void:
	slots.sort_custom(func(left: ResourceSpawnSlot, right: ResourceSpawnSlot) -> bool:
		return String(left.get_slot_id()) < String(right.get_slot_id())
	)


# 使用局部随机数生成器原地执行 Fisher-Yates 洗牌。
# slots：准备洗牌的槽位数组；rng：已按世界种子和盐值初始化的局部随机数生成器。
func _shuffle_slots(slots: Array[ResourceSpawnSlot], rng: RandomNumberGenerator) -> void:
	for index in range(slots.size() - 1, 0, -1):
		var swap_index := rng.randi_range(0, index)
		var value := slots[index]
		slots[index] = slots[swap_index]
		slots[swap_index] = value


# 根据 world_seed、region_id 和业务盐值创建隔离的确定性随机数生成器。
# salt：区分初始布局、刷新等待或刷新槽位的稳定文本。
func _make_rng(salt: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var seed_text := "%d|%s|%s" % [_world_seed, String(region_ctrl.region_id), salt]
	rng.seed = seed_text.hash()
	return rng


# 分配并推进下一个动态资源实例 ID；计数器耗尽时返回空 ID。
# 形参：无。
func _allocate_resource_instance_id() -> StringName:
	if next_resource_instance_index >= MAX_COUNTER_VALUE:
		assert(false, "RegionResourceCtrl：资源实例编号已耗尽。")
		return &""
	var result := StringName("resource_%s_%04d" % [region_ctrl.region_id, next_resource_instance_index])
	next_resource_instance_index += 1
	return result


# 把指定区域内序号格式化为稳定刷新记录 ID。
# index：正整数刷新记录序号。
func _format_ticket_id(index: int) -> StringName:
	return StringName("respawn_%s_%04d" % [region_ctrl.region_id, index])


# 返回当前区域全部规则 ID 的数字升序副本。
# 形参：无。
func _get_sorted_rule_ids() -> Array[int]:
	var result: Array[int] = []
	result.assign(_rules.keys())
	result.sort()
	return result


# 返回全部已初始化规则 ID 的数字升序副本。
# 形参：无。
func _get_sorted_initialized_rule_ids() -> Array[int]:
	var result: Array[int] = []
	result.assign(_initialized_rule_ids.keys())
	result.sort()
	return result


# 返回全部活动资源实例 ID 的文本升序副本。
# 形参：无。
func _get_sorted_instance_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_active_resources.keys())
	result.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return result


# 返回全部待刷新记录 ID 的文本升序副本。
# 形参：无。
func _get_sorted_ticket_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_pending_respawns.keys())
	result.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return result


# 验证单条 placement 天气效果窗口，并拒绝无法由当前配置解释的状态。
# raw_effect：保存的效果字典；saved_day：存档时的玩法日；seen_rule_ids：重复检测集合。
func _validate_saved_weather_effect(raw_effect: Variant, saved_day: int, seen_rule_ids: Dictionary) -> SystemResult:
	if not raw_effect is Dictionary:
		return SystemResult.failure("资源天气效果必须是 Dictionary。")
	var data := raw_effect as Dictionary
	var keys := ["rule_id", "weather", "ends_on_day", "next_weather_refill_day"]
	if data.size() != 4 or not data.has_all(keys):
		return SystemResult.failure("资源天气效果字段无效。")
	if not _is_positive_integer(data["rule_id"]) or seen_rule_ids.has(int(data["rule_id"])):
		return SystemResult.failure("资源天气效果规则 ID 无效或重复。")
	if not _is_nonnegative_integer(data["weather"]):
		return SystemResult.failure("资源天气效果天气 ID 无效。")
	if not _is_positive_integer(data["ends_on_day"]) or not _is_positive_integer(data["next_weather_refill_day"]):
		return SystemResult.failure("资源天气效果日期无效。")
	var rule := _rules.get(int(data["rule_id"])) as GlobalConfig.ResourcePlacement
	if rule == null or rule.mode == GlobalConfig.ResGenMode.INITIAL:
		return SystemResult.failure("资源天气效果引用了不支持的投放规则。")
	if _get_effect_rule(rule, int(data["weather"])) == null:
		return SystemResult.failure("资源天气效果与当前天气规则不一致。")
	if int(data["ends_on_day"]) < saved_day or int(data["next_weather_refill_day"]) <= saved_day:
		return SystemResult.failure("资源天气效果已过期或下次补充日无效。")
	if rule.mode == GlobalConfig.ResGenMode.WEATHER and (rule.season & GameClockService.get_season_for_day(saved_day)) == 0:
		return SystemResult.failure("存档包含已失季的 WEATHER 资源效果。")
	seen_rule_ids[int(data["rule_id"])] = true
	return SystemResult.success()


# 验证单条活动资源快照，并更新本轮重复 ID 与槽位检测集合。
# raw_resource：待验证 Variant；occupied_slots：已占用槽位集合；instance_ids：已见实例 ID 集合。
func _validate_saved_resource(
	raw_resource: Variant,
	occupied_slots: Dictionary,
	instance_ids: Dictionary,
	saved_day: int
) -> SystemResult:
	if not raw_resource is Dictionary:
		return SystemResult.failure("资源实例存档必须是 Dictionary。")
	var data := raw_resource as Dictionary
	var keys := ["resource_point_id", "instance_id", "harvests_used", "placement_rule_id", "slot_id"]
	if data.size() != 5 or not data.has_all(keys):
		return SystemResult.failure("资源实例存档字段无效。")
	if not _is_positive_integer(data["resource_point_id"]) or not _is_positive_integer(data["placement_rule_id"]):
		return SystemResult.failure("资源实例存档 ID 无效。")
	var saved_instance_id := StringName(String(data["instance_id"]))
	if not data["instance_id"] is String or saved_instance_id.is_empty() or instance_ids.has(saved_instance_id):
		return SystemResult.failure("资源实例存档 instance_id 无效或重复。")
	var saved_slot_id := StringName(String(data["slot_id"]))
	if not data["slot_id"] is String or saved_slot_id.is_empty() or occupied_slots.has(saved_slot_id):
		return SystemResult.failure("资源实例存档 slot_id 无效或重复。")
	if not _is_nonnegative_integer(data["harvests_used"]):
		return SystemResult.failure("资源实例存档使用次数无效。")
	var rule := _rules.get(int(data["placement_rule_id"])) as GlobalConfig.ResourcePlacement
	var slot := _slots.get(StringName(data["slot_id"])) as ResourceSpawnSlot
	if rule == null or slot == null or rule.resource_id != int(data["resource_point_id"]):
		return SystemResult.failure("资源实例存档与当前规则不一致。")
	if rule.mode == GlobalConfig.ResGenMode.WEATHER and (rule.season & GameClockService.get_season_for_day(saved_day)) == 0:
		return SystemResult.failure("存档包含已失季的 WEATHER 资源实例。")
	if not _is_slot_allowed_for_rule(slot, rule):
		return SystemResult.failure("资源实例存档使用了不属于当前规则的槽位。")
	if _parse_runtime_index(String(data["instance_id"]), "resource") <= 0:
		return SystemResult.failure("资源实例存档 instance_id 格式无效。")
	var point_info := ConfigDb.resource_point.get_point(rule.resource_id)
	if point_info.max_harvests > 0 and int(data["harvests_used"]) >= point_info.max_harvests:
		return SystemResult.failure("存档包含已经耗尽的活动资源。")
	instance_ids[StringName(data["instance_id"])] = true
	occupied_slots[StringName(data["slot_id"])] = true
	return SystemResult.success()


# 验证单条刷新记录，并更新本轮重复 ticket ID 检测集合。
# raw_ticket：待验证 Variant；ticket_ids：已见刷新记录 ID 集合。
func _validate_saved_ticket(raw_ticket: Variant, ticket_ids: Dictionary, _saved_day: int) -> SystemResult:
	if not raw_ticket is Dictionary:
		return SystemResult.failure("刷新记录必须是 Dictionary。")
	var data := raw_ticket as Dictionary
	var keys := ["ticket_id", "rule_id", "resource_point_id", "depleted_day", "rolled_respawn_days", "effective_due_day"]
	if data.size() != 6 or not data.has_all(keys):
		return SystemResult.failure("刷新记录字段无效。")
	var saved_ticket_id := StringName(String(data["ticket_id"]))
	if not data["ticket_id"] is String or saved_ticket_id.is_empty() or ticket_ids.has(saved_ticket_id):
		return SystemResult.failure("刷新记录 ID 无效或重复。")
	if not _is_positive_integer(data["rule_id"]) or not _is_positive_integer(data["resource_point_id"]):
		return SystemResult.failure("刷新记录规则或资源 ID 无效。")
	if not _is_positive_integer(data["depleted_day"]) or not _is_positive_integer(data["rolled_respawn_days"]) or not _is_positive_integer(data["effective_due_day"]):
		return SystemResult.failure("刷新记录日期无效。")
	var rule := _rules.get(int(data["rule_id"])) as GlobalConfig.ResourcePlacement
	if rule == null or rule.resource_id != int(data["resource_point_id"]) or rule.mode != GlobalConfig.ResGenMode.RESPAWN:
		return SystemResult.failure("刷新记录与当前规则不一致。")
	if _parse_runtime_index(String(data["ticket_id"]), "respawn") <= 0:
		return SystemResult.failure("刷新记录 ID 格式无效。")
	var respawn_days := int(data["rolled_respawn_days"])
	if respawn_days < rule.min_days or respawn_days > rule.max_days:
		return SystemResult.failure("刷新记录等待天数超出当前规则。")
	var effective_due_day := int(data["effective_due_day"])
	if effective_due_day <= int(data["depleted_day"]) or effective_due_day > int(data["depleted_day"]) + respawn_days:

		return SystemResult.failure("刷新记录有效到期日无效。")
	ticket_ids[StringName(data["ticket_id"])] = true
	return SystemResult.success()

# 判断 JSON 数值是否为可安全转成 int 的严格正整数。
# value：待验证值。
func _is_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0


# 判断 JSON 数值是否为可安全转成 int 的非负整数。
# value：待验证值。
func _is_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0


# 判断槽位是否属于指定固定规则或随机槽位组。
# slot：存档引用的区域槽位；rule：资源实例所属投放规则。
func _is_slot_allowed_for_rule(slot: ResourceSpawnSlot, rule: GlobalConfig.ResourcePlacement) -> bool:
	if String(rule.slot_group).is_empty():
		return slot.fixed_rule_id == rule.id
	return not slot.is_fixed() and slot.slot_group == StringName(rule.slot_group)


# 从当前区域的稳定资源或刷新 ID 中解析单调递增序号；格式不匹配时返回 -1。
# value：待解析的完整 ID；kind：resource 或 respawn 前缀。
func _parse_runtime_index(value: String, kind: String) -> int:
	var prefix := "%s_%s_" % [kind, region_ctrl.region_id]
	if not value.begins_with(prefix):
		return -1
	var suffix := value.trim_prefix(prefix)
	if suffix.is_empty() or not suffix.is_valid_int():
		return -1
	var index := suffix.to_int()
	return index if index > 0 else -1


# 回滚尚未完成的初始化或读档恢复，释放本轮动态节点并恢复空白计数器。
# 形参：无。
func _reset_uncommitted_runtime() -> void:
	for resource_point: ResourcePointComp in _active_resources.values():
		if is_instance_valid(resource_point) and is_instance_valid(resource_point.get_parent()):
			resource_point.get_parent().free()
	_active_resources.clear()
	_slot_occupants.clear()
	_pending_respawns.clear()
	_weather_effects.clear()
	_initialized_rule_ids.clear()
	next_resource_instance_index = 1
	next_respawn_ticket_index = 1
	_world_seed = 0
	_initialized = false
