extends Node
class_name TwiglingRosterCtrl

# 嫩枝小人名册：独占实例索引、创建事务、区域挂载和批量存档恢复。

# 一只嫩枝小人完成创建并登记后发出。
# twigling：已经挂入所属 RegionCtrl/Actors 的完整小人实例。
signal twigling_created(twigling: TwiglingCtrl)

# 一只正式小人被确认永久移出名册后发出。
signal twigling_removed(twigling_id: StringName)

# Main 会话级区域宿主。
@export var region_host_ctrl: RegionHostCtrl = null

# 所有基础嫩枝共用的正式场景。
@export var twigling_scene: PackedScene = null

# 稳定 ID 到实际小人节点的唯一索引。
var _twiglings: Dictionary[StringName, TwiglingCtrl] = {}

# 下一个可分配的稳定编号；删除和异常退出都不回退。
var _next_twigling_index: int = 1

# 已完成创建但等待上层领域事务发布的实例 ID。
var _unpublished_creation_ids: Dictionary[StringName, bool] = {}

# 创建事务锁。
var _creating: bool = false

# 恢复事务锁。
var _restoring: bool = false

# Main 整体销毁期间不把逐节点退出当成业务异常。
var _shutting_down: bool = false


# 节点进入场景树后验证依赖，并监听区域注册通知。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "TwiglingRosterCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(twigling_scene), "TwiglingRosterCtrl：缺少 Twigling 场景。")
	assert(not region_host_ctrl.region_registered.is_connected(_on_region_registered))
	region_host_ctrl.region_registered.connect(_on_region_registered)
	region_host_ctrl.region_actor_travel_completed.connect(_on_region_actor_travel_completed)
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if is_instance_valid(region):
			_on_region_registered(region)


# Main 整体销毁时停止逐实例退出日志和业务清理。
# 形参：无。
func _exit_tree() -> void:
	_shutting_down = true


# 无副作用预检一只嫩枝能否在指定出生点创建。
# type_id：配置中的嫩枝类型 ID。
# spawn_point：必须属于已注册 RegionCtrl 的专用出生点 Marker2D。
func can_create_twigling(type_id: int, spawn_point: Marker2D) -> SystemResult:
	if _creating or _restoring:
		return SystemResult.failure("嫩枝名册事务中不能创建。")
	return _validate_creation(type_id, spawn_point)


# 原子创建并登记一只嫩枝；成功后 changes 带回实例 ID 和节点。
# type_id：配置中的嫩枝类型 ID。
# spawn_point：必须属于已注册 RegionCtrl 的专用出生点 Marker2D。
# publish_immediately：false 允许上层先提交关联领域状态，再显式发布创建信号。
func try_create_twigling(type_id: int, spawn_point: Marker2D, publish_immediately: bool = true) -> SystemResult:
	if _creating or _restoring:
		return SystemResult.failure("嫩枝名册事务中不能创建。")
	var initial_validation := _validate_creation(type_id, spawn_point)
	if not initial_validation.succeeded:
		return initial_validation

	_creating = true
	var validation := _validate_creation(type_id, spawn_point)
	if not validation.succeeded:
		_creating = false
		return validation

	var region := _get_region_for_spawn(spawn_point)
	var instance_id := _build_next_instance_id()
	var candidate := twigling_scene.instantiate() as TwiglingCtrl
	if candidate == null:
		_creating = false
		return SystemResult.failure("嫩枝场景根节点类型无效。")
	var prepare_result := candidate.prepare_instance(type_id, instance_id)
	if not prepare_result.succeeded:
		candidate.free()
		_creating = false
		return prepare_result

	region.actors.add_child(candidate)
	candidate.position = region.actors.to_local(spawn_point.global_position)
	candidate.set_high_fidelity_active(region.is_region_active())
	_register_twigling(candidate)
	_next_twigling_index += 1
	_creating = false
	if publish_immediately:
		twigling_created.emit(candidate)
	else:
		_unpublished_creation_ids[instance_id] = true
	return SystemResult.success("嫩枝已经创建。", {
		"instance_id": String(instance_id),
		"twigling": candidate,
	})


# 发布一次由延迟模式完整创建且仍在名册中的嫩枝。
# twigling：try_create_twigling(..., false) 返回的完整实例。
func publish_twigling_created(twigling: TwiglingCtrl) -> bool:
	if not is_instance_valid(twigling) or not _unpublished_creation_ids.has(twigling.actor_instance_id):
		return false
	if get_twigling(twigling.actor_instance_id) != twigling:
		return false
	_unpublished_creation_ids.erase(twigling.actor_instance_id)
	twigling_created.emit(twigling)
	return true


# 按稳定实例 ID 查询一只嫩枝。
# instance_id：名册中的稳定小人 ID。
func get_twigling(instance_id: StringName) -> TwiglingCtrl:
	var candidate: Variant = _twiglings.get(instance_id)
	return candidate as TwiglingCtrl if is_instance_valid(candidate) else null


# 按稳定实例 ID 文本升序返回全部嫩枝。
# 形参：无。
func get_twiglings() -> Array[TwiglingCtrl]:
	var ids: Array[StringName] = []
	for instance_id: StringName in _twiglings:
		ids.append(instance_id)
	ids.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	var result: Array[TwiglingCtrl] = []
	for instance_id: StringName in ids:
		var twigling := get_twigling(instance_id)
		if is_instance_valid(twigling):
			result.append(twigling)
	return result


# 返回是否存在创建或恢复事务锁。
# 形参：无。
func is_transaction_locked() -> bool:
	return _creating or _restoring


# 无副作用检查名册是否可以纳入一次完整 Main 快照。
# 形参：无。
func can_build_save_data() -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("嫩枝名册事务中不能保存。")
	for twigling: TwiglingCtrl in _twiglings.values():
		if not is_instance_valid(twigling) or not is_instance_valid(twigling.get_region_ctrl()):
			return SystemResult.failure("嫩枝名册包含失效区域归属。")
	return SystemResult.success("嫩枝名册可以保存。")


# 导出全部嫩枝和下一个编号，不保存 Node 或运行时速度。
# 形参：无。
func get_save_data() -> Dictionary:
	var units: Dictionary = {}
	for twigling: TwiglingCtrl in get_twiglings():
		var region := twigling.get_region_ctrl()
		if not is_instance_valid(region):
			continue
		var unit_data := twigling.get_save_data()
		unit_data["region_id"] = String(region.region_id)
		units[String(twigling.actor_instance_id)] = unit_data
	return {"next_twigling_index": _next_twigling_index, "units": units}


# 无副作用验证全部嫩枝存档和当前已准备区域、类型及容器配置。
# data：SaveService 已完成文件层检查的 twiglings 分区。
func can_load_save_data(data: Dictionary) -> SystemResult:
	if data.size() != 2 or not data.has_all(["next_twigling_index", "units"]):
		return SystemResult.failure("嫩枝名册存档字段无效。")
	if not _is_saved_positive_integer(data["next_twigling_index"]):
		return SystemResult.failure("嫩枝名册 next_twigling_index 无效。")
	if not data["units"] is Dictionary:
		return SystemResult.failure("嫩枝名册 units 必须是 Dictionary。")
	var max_index := 0
	for raw_instance_id: Variant in (data["units"] as Dictionary).keys():
		if not raw_instance_id is String:
			return SystemResult.failure("嫩枝实例 ID 必须是 String。")
		var instance_id := StringName(String(raw_instance_id))
		var numeric_index := _parse_instance_index(instance_id)
		if numeric_index <= 0 or numeric_index > max_index:
			max_index = maxi(max_index, numeric_index)
		if numeric_index <= 0:
			return SystemResult.failure("嫩枝实例 ID 格式无效。")
		var unit_data: Variant = (data["units"] as Dictionary)[raw_instance_id]
		var validation := _validate_unit_data(unit_data, instance_id)
		if not validation.succeeded:
			return validation
	if int(data["next_twigling_index"]) <= max_index:
		return SystemResult.failure("嫩枝名册 next_twigling_index 必须大于历史编号。")
	return SystemResult.success("嫩枝名册存档有效。")


# 在最终导航和资源恢复后，为全部嫩枝建立稳定且无重叠的位置计划。
# data：已经通过 can_load_save_data() 的嫩枝名册快照。
# player_region：玩家最终所属区域。
# player_position：玩家最终世界坐标。
func build_restore_plan(data: Dictionary, player_region: RegionCtrl, player_position: Vector2) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation
	if not is_instance_valid(player_region) or not player_region.region_navigation_ctrl.is_initialized():
		return SystemResult.failure("嫩枝回退缺少玩家最终区域导航。")
	var adjusted := data.duplicate(true)
	var adjusted_units := adjusted["units"] as Dictionary
	var excluded_by_region: Dictionary[StringName, Dictionary] = {}
	var player_excluded: Dictionary[Vector2i, bool] = {}
	player_excluded[player_region.region_navigation_ctrl.world_to_cell(player_position)] = true
	excluded_by_region[player_region.region_id] = player_excluded
	var fallback_count := 0
	var ids: Array[String] = []
	for raw_instance_id: String in adjusted_units:
		ids.append(raw_instance_id)
	ids.sort()
	for instance_id: String in ids:
		var unit_data := adjusted_units[instance_id] as Dictionary
		var saved_region := region_host_ctrl.get_registered_region(StringName(unit_data["region_id"]))
		var saved_position := _vector_from_data(unit_data["position"])
		var saved_world_position := Vector2.INF
		var saved_valid := is_instance_valid(saved_region) and saved_region.region_navigation_ctrl.is_initialized()
		if saved_valid:
			saved_world_position = saved_region.actors.to_global(saved_position)
			var saved_cell := saved_region.region_navigation_ctrl.world_to_cell(saved_world_position)
			var excluded := excluded_by_region.get(saved_region.region_id, {}) as Dictionary
			saved_valid = saved_region.region_navigation_ctrl.can_use_spawn_position(saved_world_position)
			saved_valid = saved_valid and not excluded.has(saved_cell)
			if saved_valid:
				excluded[saved_cell] = true
				excluded_by_region[saved_region.region_id] = excluded
				continue
		var fallback_excluded := excluded_by_region[player_region.region_id] as Dictionary
		var fallback := player_region.region_navigation_ctrl.find_available_position(player_position, fallback_excluded)
		if not fallback.succeeded:
			return SystemResult.failure("玩家区域没有足够的嫩枝回退格。")
		var fallback_cell := fallback.changes["cell"] as Vector2i
		var fallback_world := fallback.changes["position"] as Vector2
		fallback_excluded[fallback_cell] = true
		excluded_by_region[player_region.region_id] = fallback_excluded
		unit_data["region_id"] = String(player_region.region_id)
		var fallback_local := player_region.actors.to_local(fallback_world)
		unit_data["position"] = {"x": fallback_local.x, "y": fallback_local.y}
		fallback_count += 1
		GameLog.warn(GameLog.SAVE, "嫩枝保存位置不可走，已规划到玩家附近。", {"instance_id": instance_id})
	return SystemResult.success("嫩枝恢复位置计划已经建立。", {
		"data": adjusted,
		"fallback_count": fallback_count,
	})


# 恢复存档中的全部嫩枝，使用存档 ID 而不是正常编号分配器。
# data：已经通过 can_load_save_data() 的 twiglings 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	if _creating or _restoring or not _twiglings.is_empty():
		return SystemResult.failure("当前嫩枝名册不能开始恢复。")
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	_restoring = true
	var created: Array[TwiglingCtrl] = []
	var units: Dictionary = data["units"]
	var ids: Array[String] = []
	for raw_instance_id: String in units:
		ids.append(raw_instance_id)
	ids.sort()
	for instance_id_text: String in ids:
		var instance_id := StringName(instance_id_text)
		var unit_data: Dictionary = units[instance_id_text]
		var region := region_host_ctrl.get_registered_region(StringName(unit_data["region_id"]))
		var candidate := twigling_scene.instantiate() as TwiglingCtrl
		if candidate == null:
			_clear_created_twiglings(created)
			_restoring = false
			return SystemResult.failure("嫩枝场景根节点类型无效。")
		var prepare_result := candidate.prepare_instance(int(unit_data["type_id"]), instance_id, int(unit_data["level"]))
		if not prepare_result.succeeded:
			candidate.free()
			_clear_created_twiglings(created)
			_restoring = false
			return prepare_result
		region.actors.add_child(candidate)
		candidate.position = _vector_from_data(unit_data["position"])
		var twigling_data := unit_data.duplicate(true)
		twigling_data.erase("region_id")
		if not candidate.load_save_data(twigling_data).succeeded:
			candidate.free()
			_clear_created_twiglings(created)
			_restoring = false
			return SystemResult.failure("嫩枝 %s 恢复失败。" % instance_id)
		candidate.set_high_fidelity_active(region.is_region_active())
		_register_twigling(candidate)
		created.append(candidate)

	_next_twigling_index = int(data["next_twigling_index"])
	_restoring = false
	return SystemResult.success("嫩枝名册已经恢复。")


# 让区域切换或读档完成后立即同步全部嫩枝的高精度状态。
# 形参：无。
func sync_region_activity() -> void:
	for twigling: TwiglingCtrl in get_twiglings():
		var region := twigling.get_region_ctrl()
		if is_instance_valid(region):
			twigling.set_high_fidelity_active(region.is_region_active())


# 校验创建请求对应的配置、出生点、区域和动态占用。
# type_id：配置中的嫩枝类型 ID。
# spawn_point：准备使用的专用出生点。
func _validate_creation(type_id: int, spawn_point: Marker2D) -> SystemResult:
	if not is_instance_valid(spawn_point):
		return SystemResult.failure("嫩枝出生点无效。")
	if ConfigDb.twigling == null:
		return SystemResult.failure("嫩枝类型配置尚未准备。")
	var type_validation := ConfigDb.twigling.validate_type(type_id)
	if not type_validation.succeeded:
		return type_validation
	if not is_instance_valid(twigling_scene) or not twigling_scene.can_instantiate():
		return SystemResult.failure("嫩枝场景无法实例化。")
	var region := _get_region_for_spawn(spawn_point)
	if not is_instance_valid(region) or region_host_ctrl.get_registered_region(region.region_id) != region:
		return SystemResult.failure("嫩枝出生点不属于已注册区域。")
	var local_position := region.to_local(spawn_point.global_position)
	if not _is_finite_vector(local_position) or not region.contains_local_position(local_position):
		return SystemResult.failure("嫩枝出生点超出区域边界。")
	if _next_twigling_index <= 0 or _next_twigling_index >= 2147483647:
		return SystemResult.failure("嫩枝实例编号已经耗尽。")
	if _twiglings.has(_build_next_instance_id()):
		return SystemResult.failure("嫩枝实例编号已经被占用。")
	var type_info := ConfigDb.twigling.get_type(type_id)
	if _spawn_is_occupied(region, local_position, type_info.radius):
		return SystemResult.failure("嫩枝出生点当前没有足够空间。")
	return SystemResult.success("嫩枝创建预检通过。")


# 返回出生点所属的唯一 RegionCtrl。
# spawn_point：准备检查祖先节点的 Marker2D。
func _get_region_for_spawn(spawn_point: Marker2D) -> RegionCtrl:
	var cursor: Node = spawn_point.get_parent()
	var found: RegionCtrl = null
	while cursor != null:
		if cursor is RegionCtrl:
			if found != null:
				return null
			found = cursor as RegionCtrl
		cursor = cursor.get_parent()
	return found


# 判断出生点是否与既有区域角色的个人空间或身体占位重叠。
# region：出生点所属区域。
# local_position：出生点在区域内的局部位置。
# personal_radius：新建嫩枝的个人空间半径。
func _spawn_is_occupied(region: RegionCtrl, local_position: Vector2, personal_radius: float) -> bool:
	var global_spawn_position := region.to_global(local_position)
	for child: Node in region.actors.get_children():
		var actor := child as RegionActorCtrl
		if not is_instance_valid(actor):
			continue
		var occupied_radius := personal_radius
		if actor is TwiglingCtrl:
			occupied_radius = maxf(occupied_radius, (actor as TwiglingCtrl).get_personal_space_radius())
		if actor.global_position.distance_to(global_spawn_position) < occupied_radius:
			return true
	return false


# 将新分配器编号转换为稳定实例 ID。
# 形参：无。
func _build_next_instance_id() -> StringName:
	return StringName("twigling_%04d" % _next_twigling_index)


# 从稳定实例 ID 解析不可复用的数字编号。
# instance_id：准备验证的稳定小人 ID。
func _parse_instance_index(instance_id: StringName) -> int:
	var text := String(instance_id)
	if not text.begins_with("twigling_"):
		return -1
	var suffix := text.substr(9)
	if suffix.length() < 4 or not suffix.is_valid_int() or ("twigling_%04d" % int(suffix)) != text:
		return -1
	return int(suffix)


# 验证一个小人存档并检查其区域、位置、朝向和携带槽位。
# raw_data：待验证的单体存档。
# instance_id：当前单体稳定 ID。
func _validate_unit_data(raw_data: Variant, instance_id: StringName) -> SystemResult:
	if not raw_data is Dictionary:
		return SystemResult.failure("嫩枝 %s 存档必须是 Dictionary。" % instance_id)
	var data := raw_data as Dictionary
	var keys := [
		"type_id", "level", "current_exp", "region_id", "position", "facing", "inventory_slots",
		"learned_recipe_ids",
	]
	if data.size() != keys.size() or not data.has_all(keys):
		return SystemResult.failure("嫩枝 %s 存档字段无效。" % instance_id)
	if not _is_saved_positive_integer(data["type_id"]):
		return SystemResult.failure("嫩枝 %s type_id 必须是整数。" % instance_id)
	var type_validation := ConfigDb.twigling.validate_type(int(data["type_id"]))
	if not type_validation.succeeded:
		return type_validation
	if not _is_saved_positive_integer(data["level"]):
		return SystemResult.failure("嫩枝 %s level 必须是正整数。" % instance_id)
	if not _is_saved_nonnegative_integer(data["current_exp"]):
		return SystemResult.failure("嫩枝 %s current_exp 必须是非负整数。" % instance_id)
	var level_info := ConfigDb.twigling.get_level_info(int(data["type_id"]), int(data["level"]))
	if level_info == null:
		return SystemResult.failure("嫩枝 %s 等级配置不存在。" % instance_id)
	var current_exp := int(data["current_exp"])
	if level_info.upgrade_exp == 0 and current_exp != 0:
		return SystemResult.failure("嫩枝 %s 最高等级经验必须为 0。" % instance_id)
	if level_info.upgrade_exp > 0 and current_exp >= level_info.upgrade_exp:
		return SystemResult.failure("嫩枝 %s 当前经验必须低于升级门槛。" % instance_id)
	if not data["region_id"] is String:
		return SystemResult.failure("嫩枝 %s region_id 必须是 String。" % instance_id)
	if String(data["region_id"]).is_empty():
		return SystemResult.failure("嫩枝 %s region_id 不能为空。" % instance_id)
	if not _is_saved_vector_valid(data["position"], true) or not _is_saved_vector_valid(data["facing"], false):
		return SystemResult.failure("嫩枝 %s 位置或朝向无效。" % instance_id)
	if not data["inventory_slots"] is Array:
		return SystemResult.failure("嫩枝 %s 携带物存档必须是 Array。" % instance_id)
	if not data["learned_recipe_ids"] is Array:
		return SystemResult.failure("嫩枝 %s 已学配方必须是 Array。" % instance_id)
	var previous_recipe_id := 0
	for raw_recipe_id: Variant in data["learned_recipe_ids"] as Array:
		if not _is_saved_positive_integer(raw_recipe_id):
			return SystemResult.failure("嫩枝 %s 已学配方 ID 无效。" % instance_id)
		var recipe_id := int(raw_recipe_id)
		if recipe_id <= previous_recipe_id or ConfigDb.recipe.get_recipe(recipe_id) == null:
			return SystemResult.failure("嫩枝 %s 已学配方必须唯一升序且引用有效。" % instance_id)
		previous_recipe_id = recipe_id
	var work_kind := ConfigDb.twigling.get_work_kind(int(data["type_id"]))
	if work_kind != GlobalConfig.WorkKind.CRAFT and not (data["learned_recipe_ids"] as Array).is_empty():
		return SystemResult.failure("非制作小人不能保存已学配方。")
	var inventory_probe := ItemContainerComp.new()
	inventory_probe.setup_default_slots(level_info.slot_count, false)
	var inventory_valid := inventory_probe.can_restore_slot_save_data(data["inventory_slots"])
	inventory_probe.free()
	if not inventory_valid:
		return SystemResult.failure("嫩枝 %s 携带物与当前配置不兼容。" % instance_id)
	return SystemResult.success("嫩枝单体存档有效。")


# 把已创建小人挂入名册并连接失效清理。
# twigling：已经完成场景挂载和类型准备的小人。
func _register_twigling(twigling: TwiglingCtrl) -> void:
	_twiglings[twigling.actor_instance_id] = twigling
	_bind_progression_feedback(twigling)
	_bind_twigling_exit(twigling)


# 区域旅行重挂会短暂触发 tree_exiting；重新建立名册索引和生命周期监听。
# twigling：已经完成 RegionHost 重挂的正式小人。
func rebind_twigling_after_region_travel(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or twigling.actor_instance_id.is_empty():
		return
	_twiglings[twigling.actor_instance_id] = twigling
	_bind_progression_feedback(twigling)
	_bind_twigling_exit(twigling)


# 绑定一次性退出监听，避免区域重挂后丢失真正销毁清理。
# twigling：需要绑定退出监听的正式小人。
func _bind_twigling_exit(twigling: TwiglingCtrl) -> void:
	var callback := _on_twigling_exiting.bind(twigling.actor_instance_id)
	if not twigling.tree_exiting.is_connected(callback):
		twigling.tree_exiting.connect(callback, CONNECT_ONE_SHOT)


# 为一只正式小人连接一次升级反馈。
# twigling：已经登记进名册的有效小人。
func _bind_progression_feedback(twigling: TwiglingCtrl) -> void:
	var callback := _on_twigling_progression_changed.bind(twigling.actor_instance_id)
	if not twigling.progression_changed.is_connected(callback):
		twigling.progression_changed.connect(callback)


# 仅在真实升级时发布一次最终等级反馈；普通经验增加不覆盖玩家反馈。
# previous/current/current_exp/required_exp：TwiglingCtrl 已提交的最终成长状态。
# instance_id：发出成长信号的小人稳定实例 ID。
func _on_twigling_progression_changed(
	previous_level: int,
	current_level: int,
	_current_exp: int,
	_required_exp: int,
	instance_id: StringName
) -> void:
	var twigling := get_twigling(instance_id)
	if current_level <= previous_level or not is_instance_valid(twigling):
		return
	var type_info := ConfigDb.twigling.get_type(twigling.type_id)
	var display_name := type_info.name if type_info != null else String(instance_id)
	FeedbackService.set_message("嫩枝「%s」升到了 Lv%d。" % [display_name, current_level])


# 小人离开场景树后移除失效索引。
# instance_id：正在退出的稳定实例 ID。
func _on_twigling_exiting(instance_id: StringName) -> void:
	call_deferred("_finalize_twigling_exit", instance_id)


# 延迟区分区域重挂和真正节点销毁。
# instance_id：准备确认生命周期结果的稳定小人 ID。
func _finalize_twigling_exit(instance_id: StringName) -> void:
	var twigling := get_twigling(instance_id)
	if is_instance_valid(twigling) and twigling.is_inside_tree():
		_bind_twigling_exit(twigling)
		return
	_unpublished_creation_ids.erase(instance_id)
	if not _shutting_down:
		_twiglings.erase(instance_id)
		twigling_removed.emit(instance_id)


# RegionHost 完成重挂后立即恢复名册索引，避免后续任务回调观察到空索引。
# actor：已经完成正式区域旅行的区域角色。
func _on_region_actor_travel_completed(
	actor: RegionActorCtrl,
	_source_region: StringName,
	_destination_region: StringName
) -> void:
	if actor is TwiglingCtrl:
		rebind_twigling_after_region_travel(actor as TwiglingCtrl)


# 新区域注册后连接高精度状态变化并同步已有小人。
# region：刚完成区域注册的 RegionCtrl。
func _on_region_registered(region: RegionCtrl) -> void:
	var callback := _on_region_active_changed.bind(region)
	if not region.region_active_changed.is_connected(callback):
		region.region_active_changed.connect(callback)
	for twigling: TwiglingCtrl in get_twiglings():
		if twigling.get_region_ctrl() == region:
			twigling.set_high_fidelity_active(region.is_region_active())


# 区域高精度状态变化时同步该区域的小人。
# active：区域是否恢复高精度运行。
# region：发出通知的区域。
func _on_region_active_changed(active: bool, region: RegionCtrl) -> void:
	for twigling: TwiglingCtrl in get_twiglings():
		if twigling.get_region_ctrl() == region:
			twigling.set_high_fidelity_active(active)


# 失败恢复时释放本次事务已经挂载的候选节点。
# created：本次恢复事务已创建的小人列表。
func _clear_created_twiglings(created: Array[TwiglingCtrl]) -> void:
	for twigling: TwiglingCtrl in created:
		_twiglings.erase(twigling.actor_instance_id)
		if is_instance_valid(twigling):
			twigling.free()


# 验证向量的有限性，并按需允许零向量。
# raw_data：存档中的 position 或 facing 字典。
# allow_zero：true 允许零向量；false 要求非零朝向。
func _is_saved_vector_valid(raw_data: Variant, allow_zero: bool) -> bool:
	if not raw_data is Dictionary:
		return false
	var data := raw_data as Dictionary
	if data.size() != 2 or not data.has_all(["x", "y"]):
		return false
	if (not data["x"] is int and not data["x"] is float) or (not data["y"] is int and not data["y"] is float):
		return false
	var value := _vector_from_data(data)
	return _is_finite_vector(value) and (allow_zero or value != Vector2.ZERO)


# 从存档字典读取已经通过字段验证的二维向量。
# data：包含 x 和 y 的位置或朝向字典。
func _vector_from_data(data: Dictionary) -> Vector2:
	return Vector2(float(data["x"]), float(data["y"]))


# 验证二维向量两个分量均为有限数。
# value：准备检查的二维向量。
func _is_finite_vector(value: Vector2) -> bool:
	return not is_nan(value.x) and not is_inf(value.x) and not is_nan(value.y) and not is_inf(value.y)


# 判断 JSON 数字能否无损转换为正整数。
# value：准备检查的存档数值。
func _is_saved_positive_integer(value: Variant) -> bool:
	return _is_saved_nonnegative_integer(value) and float(value) > 0.0


# 判断 JSON 数字能否无损转换为非负整数。
# value：准备检查的存档数值。
func _is_saved_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0
