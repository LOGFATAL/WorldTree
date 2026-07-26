extends RegionActorCtrl
class_name TwiglingCtrl

# 嫩枝小人控制器：负责类型、方向意图、地图碰撞、位置约束、待机站位整理和携带容器。

# 小人的运行时移动状态；任务和工作状态由后续领域系统持有。
enum State {
	IDLE,
	MOVING,
}

# 小人当前运行时状态发生变化时发出。
# current_state：新的 IDLE 或 MOVING 状态。
signal state_changed(current_state: State)

# 小人首次学会一份有效配方后发出。
# recipe_id：新加入个体知识的稳定配方 ID。
signal recipe_learned(recipe_id: int)

# 小人等级或当前等级经验发生最终变化时发出。
# previous_level/current_level：变化前后的等级；current_exp/required_exp：最终经验和下一等级门槛。
signal progression_changed(previous_level: int, current_level: int, current_exp: int, required_exp: int)

# 类型配置中的稳定 ID；首版基础嫩枝使用配置 ID 30000。
var type_id: int = 0

# 当前小人的等级。
var level: int = 1

# 当前等级内尚未消耗的经验。
var current_exp: int = 0

# 小人最近一次非零移动方向，供动画和存档使用。
var facing_direction := Vector2.DOWN

# 小人的占位视觉节点。
@export var visual_sprite: Sprite2D = null

# 只检测其他嫩枝小人的个人空间范围。
@export var personal_space_area: Area2D = null

# 个人空间范围的碰撞形状。
@export var space_shape: CollisionShape2D = null

# 小人的脚底定位点。
@export var foot_anchor: Marker2D = null

# 小人自己的携带物品容器。
@export var inventory: ItemContainerComp = null

# 小人消费区域共享网格的导航控制器。
@export var nav_ctrl: TwiglingNavCtrl = null

# 当前配置中的类型字段缓存。
var _type_info: GlobalConfig.TwiglingType = null

# 当前正式运行使用的等级字段缓存。
var _level_info: GlobalConfig.TwiglingInfo = null

# 从类型配置缓存的稳定工种；不单独进入小人存档。
var _work_kind: int = 0

# 当前小人已经掌握的稳定配方 ID 集合；仅 CRAFT 小人允许非空。
var _learned_recipe_ids: Dictionary[int, bool] = {}

# 上层提供的命令移动方向；零向量表示没有命令移动。
var _move_intent := Vector2.ZERO

# 当前状态。
var _state: State = State.IDLE

# 禁止待机整理的运行时 owner ID 集合；领域所有者负责重建，不进入存档。
var _position_constraint_owners: Dictionary[StringName, bool] = {}

# PersonalSpaceArea 在场景中启用前的原始 monitoring 状态。
var _personal_space_monitoring: bool = true

# PersonalSpaceArea 在场景中启用前的原始 monitorable 状态。
var _personal_space_monitorable: bool = true

# 防止成长信号回调重入第二次成长事务。
var _progression_transaction_locked: bool = false

# 待机整理抵达个人空间后的容差。
const SETTLE_TOLERANCE := 1.0


# 节点进入场景树后验证小人专属节点，并保存个人空间原始状态。
# 形参：无。
func _ready() -> void:
	super._ready()
	assert(is_instance_valid(visual_sprite), "TwiglingCtrl：缺少 VisualSprite。")
	assert(is_instance_valid(personal_space_area), "TwiglingCtrl：缺少 PersonalSpaceArea。")
	assert(is_instance_valid(space_shape), "TwiglingCtrl：缺少 SpaceShape。")
	assert(is_instance_valid(foot_anchor), "TwiglingCtrl：缺少 FootAnchor。")
	assert(is_instance_valid(inventory), "TwiglingCtrl：缺少 Inventory。")
	assert(is_instance_valid(nav_ctrl), "TwiglingCtrl：缺少 TwiglingNavCtrl。")
	_personal_space_monitoring = personal_space_area.monitoring
	_personal_space_monitorable = personal_space_area.monitorable
	_sync_personal_space()


# 返回嫩枝由领域状态保存的当前朝向，不使用节点旋转。
# 形参：无。
func get_region_actor_facing() -> Vector2:
	return facing_direction


# 写入嫩枝旅行后的领域朝向，不旋转像素视觉根节点。
# facing：目标 Spawn 提供的非零方向。
func set_region_actor_facing(facing: Vector2) -> void:
	if facing != Vector2.ZERO:
		facing_direction = facing.normalized()


# 在候选节点加入区域前准备类型、稳定 ID、个人空间形状和容器容量。
# type_id_value：配置中的嫩枝类型 ID。
# instance_id_value：名册分配或存档恢复的稳定实例 ID。
# initial_level：新建或恢复时准备的初始等级。
func prepare_instance(type_id_value: int, instance_id_value: StringName, initial_level: int = 1) -> SystemResult:
	if type_id_value <= 0 or instance_id_value.is_empty():
		return SystemResult.failure("嫩枝类型或实例 ID 无效。")
	if initial_level <= 0:
		return SystemResult.failure("嫩枝初始等级无效。")
	if ConfigDb.twigling == null:
		return SystemResult.failure("嫩枝类型配置尚未准备。")
	var validation := ConfigDb.twigling.validate_type(type_id_value)
	if not validation.succeeded:
		return validation
	var type_info := ConfigDb.twigling.get_type(type_id_value)
	var level_info := ConfigDb.twigling.get_level_info(type_id_value, initial_level)
	if type_info == null or level_info == null:
		return SystemResult.failure("嫩枝类型配置不存在。")
	if not is_instance_valid(inventory):
		return SystemResult.failure("嫩枝缺少携带容器。")
	if not inventory.get_all_item_amounts().is_empty():
		return SystemResult.failure("嫩枝携带容器必须为空。")
	if is_node_ready() and inventory.get_slot_count() != level_info.slot_count:
		return SystemResult.failure("嫩枝携带容器已经初始化，无法应用类型槽位数。")
	if not is_instance_valid(space_shape) or not space_shape.shape is CircleShape2D:
		return SystemResult.failure("嫩枝个人空间必须使用 CircleShape2D。")
	var next_shape := (space_shape.shape as CircleShape2D).duplicate() as CircleShape2D
	if next_shape == null:
		return SystemResult.failure("嫩枝个人空间形状无法复制。")

	type_id = type_id_value
	actor_instance_id = instance_id_value
	level = initial_level
	current_exp = 0
	_type_info = type_info
	_level_info = level_info
	_work_kind = ConfigDb.twigling.get_work_kind(type_id_value)
	inventory.initial_slot_count = level_info.slot_count
	next_shape.radius = type_info.radius
	space_shape.shape = next_shape
	return SystemResult.success("嫩枝实例已经准备。")


# 返回类型配置决定的稳定工种。
# 形参：无。
func get_work_kind() -> int:
	return _work_kind


# 返回当前等级。
# 形参：无。
func get_level() -> int:
	return level


# 返回当前等级内尚未消耗的经验。
# 形参：无。
func get_current_exp() -> int:
	return current_exp


# 返回当前等级升至下一等级所需的经验；最高等级返回 0。
# 形参：无。
func get_required_exp() -> int:
	return _level_info.upgrade_exp if _level_info != null else 0


# 返回当前小人是否已经达到配置中的最高等级。
# 形参：无。
func is_max_level() -> bool:
	return _level_info != null and ConfigDb.twigling.get_max_level(type_id) == level


# 原子增加经验，必要时连续升级并同步扩容背包。
# amount：本次真实工作成果提供的经验数量。
func try_add_exp(amount: int) -> SystemResult:
	if _progression_transaction_locked:
		return SystemResult.failure("小人成长事务正在执行。")
	if amount <= 0:
		return SystemResult.failure("经验数量必须大于零。")
	if _type_info == null or _level_info == null or not is_instance_valid(inventory):
		return SystemResult.failure("小人成长状态尚未准备。")
	var max_level := ConfigDb.twigling.get_max_level(type_id)
	if max_level <= 0 or level <= 0 or level > max_level:
		return SystemResult.failure("小人当前等级超出配置范围。")
	if level == max_level:
		return SystemResult.success("小人已经达到最高等级。", {"changed": false})
	var next_level := level
	var next_exp := current_exp + amount
	while next_level < max_level:
		var threshold_info := ConfigDb.twigling.get_level_info(type_id, next_level)
		if threshold_info == null or threshold_info.upgrade_exp <= 0:
			return SystemResult.failure("小人升级门槛配置无效。")
		if next_exp < threshold_info.upgrade_exp:
			break
		next_exp -= threshold_info.upgrade_exp
		next_level += 1
	if next_level == max_level:
		next_exp = 0
	var next_info := ConfigDb.twigling.get_level_info(type_id, next_level)
	if next_info == null or next_info.slot_count < inventory.get_slot_count():
		return SystemResult.failure("小人升级后的背包容量配置无效。")
	var additional_slots := next_info.slot_count - inventory.get_slot_count()
	var expansion_plan: Dictionary = {}
	if additional_slots > 0:
		var plan_result := inventory.build_expand_plan(additional_slots)
		if not plan_result.succeeded:
			return SystemResult.failure("小人升级背包扩容预检失败。")
		expansion_plan = plan_result.changes
	_progression_transaction_locked = true
	if not expansion_plan.is_empty() and not inventory.commit_slot_plan(expansion_plan, false):
		_progression_transaction_locked = false
		return SystemResult.failure("小人升级背包扩容提交失败。")
	var previous_level := level
	var previous_exp := current_exp
	var previous_info := _level_info
	level = next_level
	current_exp = next_exp
	_level_info = next_info
	if not expansion_plan.is_empty() and not inventory.publish_slot_plan(expansion_plan):
		inventory.rollback_slot_plan(expansion_plan)
		level = previous_level
		current_exp = previous_exp
		_level_info = previous_info
		_progression_transaction_locked = false
		return SystemResult.failure("小人升级背包扩容发布失败。")
	progression_changed.emit(previous_level, level, current_exp, get_required_exp())
	_progression_transaction_locked = false
	return SystemResult.success("小人成长已经提交。", {
		"changed": true, "previous_level": previous_level, "level": level, "current_exp": current_exp,
	})


# 幂等学习一份有效配方；重复学习成功但不重复发信号。
# recipe_id：准备加入个体知识的稳定配方 ID。
func try_learn_recipe(recipe_id: int) -> SystemResult:
	if _work_kind != GlobalConfig.WorkKind.CRAFT:
		return SystemResult.failure("只有制作小人可以学习配方。")
	if recipe_id <= 0 or ConfigDb.recipe.get_recipe(recipe_id) == null:
		return SystemResult.failure("准备学习的配方不存在。")
	if _learned_recipe_ids.has(recipe_id):
		return SystemResult.success("小人已经学会该配方。", {"learned": false})
	_learned_recipe_ids[recipe_id] = true
	recipe_learned.emit(recipe_id)
	return SystemResult.success("小人学会了新配方。", {"learned": true})


# 返回当前小人是否已经掌握指定配方。
# recipe_id：准备查询的稳定配方 ID。
func has_learned_recipe(recipe_id: int) -> bool:
	return _learned_recipe_ids.has(recipe_id)


# 返回按 recipe_id 升序排列的配方知识副本。
# 形参：无。
func get_learned_recipe_ids() -> Array[int]:
	var result: Array[int] = []
	result.assign(_learned_recipe_ids.keys())
	result.sort()
	return result


# 返回当前等级配置中的正式移动速度。
# 形参：无。
func get_move_speed() -> float:
	return float(_level_info.move_speed) if _level_info != null else 0.0


# 提交一次非当前区域的真实位置和朝向变化。
# position_value：已经由 TwiglingNavCtrl 沿正式 A* 路径计算出的候选位置。
# facing：候选位置对应的非零朝向。
func try_commit_inactive_pose(position_value: Vector2, facing: Vector2) -> SystemResult:
	if is_high_fidelity_active():
		return SystemResult.failure("当前区域小人不能使用 inactive 位姿提交。")
	if not _is_finite_vector(position_value) or not _is_finite_vector(facing) or facing.is_zero_approx():
		return SystemResult.failure("inactive 位姿数据无效。")
	var region := get_region_ctrl()
	if not is_instance_valid(region) or not is_instance_valid(region.region_navigation_ctrl):
		return SystemResult.failure("inactive 位姿缺少所属区域导航。")
	if not region.region_navigation_ctrl.is_world_position_walkable(position_value):
		return SystemResult.failure("inactive 位姿不在可走导航格。")
	var current_cell := region.region_navigation_ctrl.world_to_cell(global_position)
	var next_cell := region.region_navigation_ctrl.world_to_cell(position_value)
	if current_cell != next_cell and not region.region_navigation_ctrl.can_use_spawn_position(position_value):
		return SystemResult.failure("inactive 位姿与其他区域角色冲突。")
	_move_intent = Vector2.ZERO
	velocity = Vector2.ZERO
	global_position = position_value
	facing_direction = facing.normalized()
	return SystemResult.success("inactive 位姿提交完成。")


# 提交一份有限的方向移动意图；实际速度和碰撞移动在物理帧执行。
# direction：上层系统提供的方向向量，不接受路径或最终目标。
func set_move_intent(direction: Vector2) -> SystemResult:
	if not _is_finite_vector(direction) or direction.is_zero_approx():
		return SystemResult.failure("嫩枝移动方向无效。")
	if not is_high_fidelity_active():
		return SystemResult.failure("非当前区域的嫩枝不能移动。")
	_move_intent = direction.normalized()
	return SystemResult.success("嫩枝移动意图已经设置。")


# 清除上层命令移动意图，使小人回到 IDLE 或待机整理。
# 形参：无。
func clear_move_intent() -> void:
	_move_intent = Vector2.ZERO
	velocity = Vector2.ZERO
	_set_state(State.IDLE)


# 返回小人当前是否处于 MOVING 状态。
# 形参：无。
func is_moving() -> bool:
	return _state == State.MOVING


# 幂等增加一个禁止待机整理的位置约束所有者。
# owner_id：释放意图或未来 WorkPoint 提供的非空稳定运行时 ID。
func add_position_constraint(owner_id: StringName) -> bool:
	if owner_id.is_empty():
		return false
	_position_constraint_owners[owner_id] = true
	return true


# 幂等移除一个位置约束所有者；其他 owner 仍存在时继续禁止待机整理。
# owner_id：准备释放的稳定运行时 ID。
func remove_position_constraint(owner_id: StringName) -> void:
	if not owner_id.is_empty():
		_position_constraint_owners.erase(owner_id)


# 返回当前是否存在至少一个禁止待机整理的位置约束。
# 形参：无。
func has_position_constraint() -> bool:
	return not _position_constraint_owners.is_empty()


# 返回个人空间半径，供其他嫩枝进行确定性站位整理。
# 形参：无。
func get_personal_space_radius() -> float:
	return _type_info.radius if _type_info != null else 0.0


# 导出当前小人的纯字典存档数据。
# 形参：无。
func get_save_data() -> Dictionary:
	assert(_type_info != null, "TwiglingCtrl：导出前必须准备类型。")
	return {
		"type_id": type_id,
		"level": level,
		"current_exp": current_exp,
		"position": {"x": position.x, "y": position.y},
		"facing": {"x": facing_direction.x, "y": facing_direction.y},
		"inventory_slots": inventory.get_slot_save_data(),
		"learned_recipe_ids": get_learned_recipe_ids(),
	}


# 无副作用验证小人存档是否匹配当前类型和携带容器配置。
# data：准备恢复的单个嫩枝存档字典。
func can_load_save_data(data: Dictionary) -> SystemResult:
	var required_keys := [
		"type_id", "level", "current_exp", "position", "facing", "inventory_slots", "learned_recipe_ids"
	]
	if not data.has_all(required_keys):
		return SystemResult.failure("嫩枝存档字段不完整。")
	if data.size() != required_keys.size() or not _is_saved_positive_integer(data["type_id"]):
		return SystemResult.failure("嫩枝类型存档与当前实例不一致。")
	if int(data["type_id"]) != type_id or not _is_saved_positive_integer(data["level"]):
		return SystemResult.failure("嫩枝等级存档与当前实例不一致。")
	var saved_level_info := ConfigDb.twigling.get_level_info(type_id, int(data["level"]))
	if saved_level_info == null or not _is_saved_nonnegative_integer(data["current_exp"]):
		return SystemResult.failure("嫩枝成长存档配置无效。")
	var saved_exp := int(data["current_exp"])
	if saved_level_info.upgrade_exp == 0 and saved_exp != 0:
		return SystemResult.failure("最高等级嫩枝的当前经验必须为 0。")
	if saved_level_info.upgrade_exp > 0 and saved_exp >= saved_level_info.upgrade_exp:
		return SystemResult.failure("嫩枝当前经验必须低于升级门槛。")
	if not _is_saved_vector_valid(data["position"], true):
		return SystemResult.failure("嫩枝存档位置无效。")
	if not _is_saved_vector_valid(data["facing"], false):
		return SystemResult.failure("嫩枝存档朝向无效。")
	if inventory.get_slot_count() != saved_level_info.slot_count:
		return SystemResult.failure("嫩枝携带容器槽位与等级配置不兼容。")
	if not data["inventory_slots"] is Array or not inventory.can_restore_slot_save_data(data["inventory_slots"]):
		return SystemResult.failure("嫩枝携带物与当前槽位配置不兼容。")
	var recipe_validation := _validate_saved_recipe_ids(data["learned_recipe_ids"])
	if not recipe_validation.succeeded:
		return recipe_validation
	return SystemResult.success("嫩枝存档有效。")


# 静默恢复位置、朝向和携带容器，不恢复速度、状态或整理方向。
# data：已经通过 can_load_save_data() 的单个嫩枝存档字典。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation
	if not inventory.restore_slot_save_data(data["inventory_slots"], false):
		return SystemResult.failure("嫩枝携带物恢复失败。")
	level = int(data["level"])
	current_exp = int(data["current_exp"])
	_level_info = ConfigDb.twigling.get_level_info(type_id, level)
	_learned_recipe_ids.clear()
	for recipe_id: Variant in data["learned_recipe_ids"]:
		_learned_recipe_ids[int(recipe_id)] = true
	var saved_position: Dictionary = data["position"]
	var saved_facing: Dictionary = data["facing"]
	position = Vector2(float(saved_position["x"]), float(saved_position["y"]))
	facing_direction = Vector2(float(saved_facing["x"]), float(saved_facing["y"]))
	_position_constraint_owners.clear()
	clear_move_intent()
	velocity = Vector2.ZERO
	_set_state(State.IDLE)
	return SystemResult.success("嫩枝状态已经恢复。")


# 按区域高精度状态同步小人的显示、实体碰撞和个人空间检测。
# active：true 恢复高精度运行；false 停止移动和检测。
func set_high_fidelity_active(active: bool) -> void:
	super.set_high_fidelity_active(active)
	if not active:
		clear_move_intent()
	if not is_instance_valid(personal_space_area):
		return
	personal_space_area.monitoring = _personal_space_monitoring if active else false
	personal_space_area.monitorable = _personal_space_monitorable if active else false


# 每个物理帧执行命令移动或确定性待机整理。
# delta：Godot 传入的物理帧间隔；移动由 CharacterBody2D 处理。
func _physics_process(_delta: float) -> void:
	if _type_info == null or _level_info == null or not is_high_fidelity_active():
		return
	if _move_intent != Vector2.ZERO:
		_apply_motion(_move_intent * _level_info.move_speed)
		return
	var settle_direction := _get_settle_direction()
	if settle_direction == Vector2.ZERO:
		_apply_motion(Vector2.ZERO)
		return
	_apply_motion(settle_direction * _type_info.idle_settle_speed)


# 根据待机个人空间重叠计算只有较大实例 ID 才执行的远离方向。
# 形参：无。
func _get_settle_direction() -> Vector2:
	if has_position_constraint() or not is_instance_valid(personal_space_area) or _type_info == null:
		return Vector2.ZERO
	var combined := Vector2.ZERO
	for area: Area2D in personal_space_area.get_overlapping_areas():
		var other := area.get_parent() as TwiglingCtrl
		if not is_instance_valid(other) or other == self or not other.is_high_fidelity_active():
			continue
		if String(actor_instance_id) <= String(other.actor_instance_id):
			continue
		var offset := global_position - other.global_position
		var distance := offset.length()
		var target_distance := maxf(get_personal_space_radius(), other.get_personal_space_radius())
		if distance >= target_distance - SETTLE_TOLERANCE:
			continue
		combined += offset.normalized() if distance > 0.001 else _stable_pair_direction(other)
	return combined.normalized() if combined.length_squared() > 0.001 else Vector2.ZERO


# 用两只稳定实例 ID 生成重叠时的确定性方向，不读取全局随机数。
# other：与当前小人位置完全重叠的另一只嫩枝。
func _stable_pair_direction(other: TwiglingCtrl) -> Vector2:
	var pair_text := String(actor_instance_id) + "|" + String(other.actor_instance_id)
	var seed_value := 0
	for byte_value: int in pair_text.to_utf8_buffer():
		seed_value = (seed_value * 31 + byte_value) % 360
	var angle := deg_to_rad(float(seed_value))
	return Vector2(cos(angle), sin(angle))


# 应用实际物理速度、朝向和 IDLE/MOVING 状态。
# next_velocity：本物理帧准备交给 CharacterBody2D 的速度。
func _apply_motion(next_velocity: Vector2) -> void:
	velocity = next_velocity
	if next_velocity.length_squared() > 0.001:
		facing_direction = next_velocity.normalized()
	move_and_slide()
	_set_state(State.MOVING if velocity.length_squared() > 0.001 else State.IDLE)


# 在状态改变时发送一次观察信号。
# next_state：新的小人运行时状态。
func _set_state(next_state: State) -> void:
	if _state == next_state:
		return
	_state = next_state
	state_changed.emit(_state)


# 同步个人空间节点当前的检测状态。
# 形参：无。
func _sync_personal_space() -> void:
	if is_instance_valid(personal_space_area):
		personal_space_area.monitoring = _personal_space_monitoring if is_high_fidelity_active() else false
		personal_space_area.monitorable = _personal_space_monitorable if is_high_fidelity_active() else false


# 验证向量两个分量均为有限数。
# value：准备检查的二维向量。
func _is_finite_vector(value: Vector2) -> bool:
	return not is_nan(value.x) and not is_inf(value.x) and not is_nan(value.y) and not is_inf(value.y)


# 验证存档向量并按需允许零向量。
# raw_data：position 或 facing 的存档字典。
# allow_zero：true 允许零向量；false 要求非零朝向。
func _is_saved_vector_valid(raw_data: Variant, allow_zero: bool) -> bool:
	if not raw_data is Dictionary:
		return false
	var data := raw_data as Dictionary
	if data.size() != 2 or not data.has_all(["x", "y"]):
		return false
	if (not data["x"] is int and not data["x"] is float) or (not data["y"] is int and not data["y"] is float):
		return false
	var value := Vector2(float(data["x"]), float(data["y"]))
	return _is_finite_vector(value) and (allow_zero or value != Vector2.ZERO)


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


# 验证已学配方数组的类型、顺序、唯一性和当前配置引用。
# raw_value：存档中的 learned_recipe_ids Variant。
func _validate_saved_recipe_ids(raw_value: Variant) -> SystemResult:
	if not raw_value is Array:
		return SystemResult.failure("嫩枝已学配方必须是数组。")
	var previous_id := 0
	for raw_id: Variant in raw_value:
		if not _is_saved_positive_integer(raw_id):
			return SystemResult.failure("嫩枝已学配方 ID 无效。")
		var recipe_id := int(raw_id)
		if recipe_id <= previous_id or ConfigDb.recipe.get_recipe(recipe_id) == null:
			return SystemResult.failure("嫩枝已学配方必须唯一升序且引用有效。")
		previous_id = recipe_id
	if _work_kind != GlobalConfig.WorkKind.CRAFT and not raw_value.is_empty():
		return SystemResult.failure("非制作小人不能拥有配方知识。")
	return SystemResult.success("嫩枝已学配方有效。")
