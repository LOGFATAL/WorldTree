extends Node
class_name NpcRosterCtrl

# 动态 NPC 名册：独占永久回归集合、唯一实例、区域同步和严格存档数据。

signal npc_returned(npc_id: int)
signal npc_instance_ready(npc_id: int, actor: RegionActorCtrl)

@export var region_host_ctrl: RegionHostCtrl = null
@export var game_condition_ctrl: GameConditionCtrl = null

var _returned_npc_ids: Dictionary[int, bool] = {}
var _actors: Dictionary[int, RegionActorCtrl] = {}
var _prepared_plans: Dictionary[int, Dictionary] = {}
var _bound_regions: Dictionary[int, RegionCtrl] = {}
var _next_plan_id: int = 1
var _shutting_down := false
var _replacing_state := false


func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "NpcRosterCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(game_condition_ctrl), "NpcRosterCtrl：缺少 GameConditionCtrl。")
	var main := get_parent().get_parent()
	assert(is_instance_valid(main), "NpcRosterCtrl：必须位于 Main/ServicesRoot。")
	main.tree_exiting.connect(_on_main_tree_exiting, CONNECT_ONE_SHOT)
	assert(NightService.register_npc_roster(self), "NpcRosterCtrl：注册到 NightService 失败。")


func _exit_tree() -> void:
	_shutting_down = true
	for plan: Dictionary in _prepared_plans.values():
		_free_plan_instances(plan)
	_prepared_plans.clear()
	NightService.unregister_npc_roster(self)


func validate_startup_contract() -> SystemResult:
	var runtime_validation := _validate_runtime_contract()
	if not runtime_validation.succeeded:
		return runtime_validation
	var catalog_validation := ConfigDb.npc_scene_catalog.call("validate_catalog", ConfigDb.npc) as SystemResult
	if not catalog_validation.succeeded:
		return catalog_validation
	for npc_id: int in ConfigDb.npc.get_unlock_ids():
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		var region_id := StringName(unlock.region_id)
		if not region_host_ctrl.has_region_definition(region_id):
			return SystemResult.failure("NPC %d 引用了未知区域：%s。" % [npc_id, region_id])
		var region := _get_available_region(region_id)
		if region != null and region.get_spawn(StringName(unlock.spawn_id)) == null:
			return SystemResult.failure("NPC %d 的首次 Spawn 不存在：%s。" % [npc_id, unlock.spawn_id])
	return SystemResult.success("NPC 回归启动合同有效。")


func is_returned(npc_id: int) -> bool:
	return _returned_npc_ids.has(npc_id)


func get_returned_npc_ids() -> Array[int]:
	var result: Array[int] = []
	for npc_id: int in _returned_npc_ids:
		result.append(npc_id)
	result.sort()
	return result


func get_npc_actor(npc_id: int) -> RegionActorCtrl:
	var value: Variant = _actors.get(npc_id)
	return value as RegionActorCtrl if is_instance_valid(value) else null

func build_condition_change_plan(
	condition_type: int,
	target_id: int,
	prospective_value: int,
	emit_feedback: bool
) -> SystemResult:
	if prospective_value < 0:
		return SystemResult.failure("NPC 回归条件预期值无效。")
	var candidate_ids := ConfigDb.npc.get_unlock_ids_by_dependency(condition_type, target_id)
	var overrides := {Vector2i(condition_type, target_id): prospective_value}
	return _build_plan(candidate_ids, overrides, emit_feedback)


func commit_return_plan(plan: Dictionary) -> SystemResult:
	var plan_id := int(plan.get("plan_id", 0))
	if plan_id <= 0 or not _prepared_plans.has(plan_id):
		return SystemResult.failure("NPC 回归计划已经失效。")
	var stored := _prepared_plans[plan_id] as Dictionary
	var instances := stored["instances"] as Dictionary
	var npc_ids: Array[int] = []
	npc_ids.assign(stored["npc_ids"])

	for npc_id: int in npc_ids:
		if is_returned(npc_id):
			_free_plan_instances(stored)
			_prepared_plans.erase(plan_id)
			return SystemResult.failure("NPC 回归计划与当前名册冲突。")
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		var condition_result := game_condition_ctrl.evaluate_all(unlock.conds)
		if not condition_result.succeeded or not bool(condition_result.changes.get("satisfied", false)):
			_free_plan_instances(stored)
			_prepared_plans.erase(plan_id)
			return SystemResult.failure("NPC %d 的正式回归条件未满足。" % npc_id)
		var region := _get_available_region(StringName(unlock.region_id))
		if region != null and not instances.has(npc_id):
			var actor_result := _prepare_actor(npc_id, region)
			if not actor_result.succeeded:
				_free_plan_instances(stored)
				_prepared_plans.erase(plan_id)
				return actor_result
			instances[npc_id] = actor_result.changes["actor"]

	for npc_id: int in npc_ids:
		_returned_npc_ids[npc_id] = true
	for npc_id: int in npc_ids:
		var actor := instances.get(npc_id) as RegionActorCtrl
		if is_instance_valid(actor):
			var unlock := ConfigDb.npc.get_unlock(npc_id)
			var region := _get_available_region(StringName(unlock.region_id))
			_attach_actor(npc_id, actor, region, StringName(unlock.spawn_id))

	_prepared_plans.erase(plan_id)
	var feedback_messages: Array[String] = []
	for npc_id: int in npc_ids:
		npc_returned.emit(npc_id)
		var actor := get_npc_actor(npc_id)
		if actor != null:
			npc_instance_ready.emit(npc_id, actor)
		if bool(stored["emit_feedback"]):
			feedback_messages.append(String(ConfigDb.npc.get_unlock(npc_id).feedback))
	return SystemResult.success("NPC 回归计划已经提交。", {
		"returned_npc_ids": npc_ids,
		"feedback_messages": feedback_messages,
	})


func cancel_return_plan(plan: Dictionary) -> void:
	var plan_id := int(plan.get("plan_id", 0))
	if not _prepared_plans.has(plan_id):
		return
	_free_plan_instances(_prepared_plans[plan_id] as Dictionary)
	_prepared_plans.erase(plan_id)


func reconcile_from_conditions(emit_feedback: bool) -> SystemResult:
	var plan_result := _build_plan(ConfigDb.npc.get_unlock_ids(), {}, emit_feedback)
	if not plan_result.succeeded:
		return plan_result
	return commit_return_plan(plan_result.changes["plan"] as Dictionary)


func sync_region(region: RegionCtrl) -> SystemResult:
	if not is_instance_valid(region) or not is_instance_valid(region.actors):
		return SystemResult.failure("NPC 同步缺少有效区域或 Actors。")
	_bind_region_lifecycle(region)
	var prepared: Dictionary[int, RegionActorCtrl] = {}
	for npc_id: int in ConfigDb.npc.get_unlock_ids_by_region(region.region_id):
		if not is_returned(npc_id):
			continue
		var actor := get_npc_actor(npc_id)
		if actor != null:
			var actor_region := actor.get_region_ctrl()
			if not is_instance_valid(actor_region) or actor.get_parent() != actor_region.actors:
				return SystemResult.failure("NPC %d 当前没有合法区域归属。" % npc_id)
			if actor_region == region:
				actor.set_high_fidelity_active(region.is_region_active())
			continue
		if _find_untracked_actor(region, npc_id) != null:
			return SystemResult.failure("区域包含不受名册所有的动态 NPC：%d。" % npc_id)
		var actor_result := _prepare_actor(npc_id, region)
		if not actor_result.succeeded:
			_free_actor_dictionary(prepared)
			return actor_result
		prepared[npc_id] = actor_result.changes["actor"] as RegionActorCtrl

	for npc_id: int in prepared:
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		_attach_actor(npc_id, prepared[npc_id], region, StringName(unlock.spawn_id))
		npc_instance_ready.emit(npc_id, prepared[npc_id])
	return SystemResult.success("NPC 区域同步完成。")

func get_save_data() -> Dictionary:
	return {"returned_npc_ids": get_returned_npc_ids()}


func build_restore_plan(data: Dictionary) -> SystemResult:
	if data.size() != 1 or not data.has("returned_npc_ids") or not data["returned_npc_ids"] is Array:
		return SystemResult.failure("NPC 名册存档字段无效。")
	var result: Array[int] = []
	var previous_id := 0
	for raw_id: Variant in data["returned_npc_ids"] as Array:
		if not _is_integer_value(raw_id) or int(raw_id) <= previous_id:
			return SystemResult.failure("NPC 名册 ID 必须为严格升序正整数。")
		var npc_id := int(raw_id)
		if ConfigDb.ids.get_object_kind(npc_id) != GlobalConfig.ObjectKind.NPC:
			return SystemResult.failure("NPC 名册包含非 NPC 段 ID：%d。" % npc_id)
		if ConfigDb.npc.get_unlock(npc_id) == null or ConfigDb.npc_scene_catalog.call("get_scene", npc_id) == null:
			return SystemResult.failure("NPC 名册包含未知或固定 NPC：%d。" % npc_id)
		result.append(npc_id)
		previous_id = npc_id
	return SystemResult.success("NPC 名册恢复计划有效。", {
		"data": {"returned_npc_ids": result},
	})


func load_save_data(data: Dictionary) -> SystemResult:
	var plan_result := build_restore_plan(data)
	if not plan_result.succeeded:
		return plan_result
	_replacing_state = true
	for actor: RegionActorCtrl in _actors.values():
		if is_instance_valid(actor):
			actor.free()
	_actors.clear()
	_replacing_state = false
	_returned_npc_ids.clear()
	var restored_data := plan_result.changes["data"] as Dictionary
	for raw_id: Variant in restored_data["returned_npc_ids"] as Array:
		var npc_id := int(raw_id)
		_returned_npc_ids[npc_id] = true
	return SystemResult.success("NPC 名册已经静默恢复。")


func _build_plan(candidate_ids: Array[int], overrides: Dictionary, emit_feedback: bool) -> SystemResult:
	var runtime_validation := _validate_runtime_contract()
	if not runtime_validation.succeeded:
		return runtime_validation
	if not _prepared_plans.is_empty():
		return SystemResult.failure("已经存在尚未结束的 NPC 回归计划。")
	var matched_ids: Array[int] = []
	var instances: Dictionary[int, RegionActorCtrl] = {}
	for npc_id: int in candidate_ids:
		if is_returned(npc_id):
			continue
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		if unlock == null:
			_free_actor_dictionary(instances)
			return SystemResult.failure("NPC 回归候选缺少 unlock：%d。" % npc_id)
		var condition_result := game_condition_ctrl.evaluate_all(unlock.conds, overrides)
		if not condition_result.succeeded:
			_free_actor_dictionary(instances)
			return condition_result
		if not bool(condition_result.changes.get("satisfied", false)):
			continue
		var region := _get_available_region(StringName(unlock.region_id))
		if region != null:
			var actor_result := _prepare_actor(npc_id, region)
			if not actor_result.succeeded:
				_free_actor_dictionary(instances)
				return actor_result
			instances[npc_id] = actor_result.changes["actor"] as RegionActorCtrl
		matched_ids.append(npc_id)
	matched_ids.sort()

	var plan := {
		"plan_id": _next_plan_id,
		"npc_ids": matched_ids,
		"instances": instances,
		"emit_feedback": emit_feedback,
	}
	_next_plan_id += 1
	_prepared_plans[int(plan["plan_id"])] = plan
	return SystemResult.success("NPC 回归计划已经建立。", {"plan": plan})


func _prepare_actor(npc_id: int, region: RegionCtrl) -> SystemResult:
	var unlock := ConfigDb.npc.get_unlock(npc_id)
	if unlock == null or StringName(unlock.region_id) != region.region_id:
		return SystemResult.failure("NPC %d 的区域配置无效。" % npc_id)
	var spawn_id := StringName(unlock.spawn_id)
	if region.get_spawn(spawn_id) == null:
		return SystemResult.failure("NPC %d 的首次 Spawn 不存在：%s。" % [npc_id, spawn_id])
	var scene := ConfigDb.npc_scene_catalog.call("get_scene", npc_id) as PackedScene
	if scene == null:
		return SystemResult.failure("NPC %d 缺少 PackedScene 映射。" % npc_id)
	var actor := scene.instantiate() as NpcActorCtrl
	if actor == null:
		return SystemResult.failure("NPC %d 场景根节点必须是 NpcActorCtrl。" % npc_id)
	actor.actor_instance_id = StringName("npc_%d_0001" % npc_id)
	var sources := actor.find_children("*", "NpcInteractionSourceComp", true, false)
	if sources.size() != 1 or (sources[0] as NpcInteractionSourceComp).npc_id != npc_id:
		actor.free()
		return SystemResult.failure("NPC %d 场景身份无效。" % npc_id)
	return SystemResult.success("NPC 实例预检完成。", {"actor": actor})


func _attach_actor(
	npc_id: int,
	actor: RegionActorCtrl,
	region: RegionCtrl,
	spawn_id: StringName
) -> void:
	var spawn := region.get_spawn(spawn_id)
	actor.position = region.actors.to_local(spawn.global_position)
	region.actors.add_child(actor)
	actor.set_region_actor_facing(Vector2.RIGHT.rotated(spawn.global_rotation).normalized())
	actor.set_high_fidelity_active(region.is_region_active())
	_actors[npc_id] = actor
	actor.tree_exiting.connect(_on_actor_tree_exiting.bind(npc_id, actor), CONNECT_ONE_SHOT)


func _get_available_region(region_id: StringName) -> RegionCtrl:
	var region := region_host_ctrl.get_registered_region(region_id)
	if region == null and region_id == RegionHostCtrl.ROOT_SURFACE_REGION_ID:
		region = region_host_ctrl.initial_region
	return region if is_instance_valid(region) and region.is_inside_tree() else null


func _find_untracked_actor(region: RegionCtrl, npc_id: int) -> RegionActorCtrl:
	for child: Node in region.actors.get_children():
		var actor := child as RegionActorCtrl
		if actor == null:
			continue
		var sources := actor.find_children("*", "NpcInteractionSourceComp", true, false)
		if sources.size() == 1 and (sources[0] as NpcInteractionSourceComp).npc_id == npc_id:
			return actor
	return null


func _on_actor_tree_exiting(npc_id: int, actor: RegionActorCtrl) -> void:
	call_deferred("_verify_actor_after_tree_exit", npc_id, actor.get_instance_id())

func _verify_actor_after_tree_exit(npc_id: int, actor_instance_id: int) -> void:
	var value: Variant = _actors.get(npc_id)
	var actor := value as RegionActorCtrl if is_instance_valid(value) else null
	if is_instance_valid(actor) and actor.get_instance_id() != actor_instance_id:
		return
	if is_instance_valid(actor) and actor.is_inside_tree():
		var callback := _on_actor_tree_exiting.bind(npc_id, actor)
		if not actor.tree_exiting.is_connected(callback):
			actor.tree_exiting.connect(callback, CONNECT_ONE_SHOT)
		return
	_actors.erase(npc_id)
	var main := region_host_ctrl.get_parent().get_parent() if is_instance_valid(region_host_ctrl) else null
	var main_exiting := (
		not is_instance_valid(region_host_ctrl)
		or region_host_ctrl.is_queued_for_deletion()
		or (is_instance_valid(main) and main.is_queued_for_deletion())
	)
	if not _shutting_down and not _replacing_state and not main_exiting:
		GameLog.error(GameLog.SYSTEM, "动态 NPC 实例在名册生命周期外退出。", {"npc_id": npc_id})
func _on_main_tree_exiting() -> void:
	_shutting_down = true


func _bind_region_lifecycle(region: RegionCtrl) -> void:
	var instance_id := region.get_instance_id()
	if _bound_regions.has(instance_id):
		return
	_bound_regions[instance_id] = region
	region.region_active_changed.connect(_on_region_active_changed.bind(region))
	region.tree_exiting.connect(_on_region_tree_exiting.bind(instance_id), CONNECT_ONE_SHOT)


func _on_region_active_changed(active: bool, region: RegionCtrl) -> void:
	for actor: RegionActorCtrl in _actors.values():
		if is_instance_valid(actor) and actor.get_parent() == region.actors:
			actor.set_high_fidelity_active(active)


func _on_region_tree_exiting(instance_id: int) -> void:
	_bound_regions.erase(instance_id)


func _free_plan_instances(plan: Dictionary) -> void:
	_free_actor_dictionary(plan.get("instances", {}) as Dictionary)


func _free_actor_dictionary(instances: Dictionary) -> void:
	for actor: RegionActorCtrl in instances.values():
		if is_instance_valid(actor) and not actor.is_inside_tree():
			actor.free()


func _validate_runtime_contract() -> SystemResult:
	if not ConfigDb.is_loaded() or ConfigDb.npc == null or ConfigDb.ids == null:
		return SystemResult.failure("NPC 回归配置尚未完成加载。")
	if ConfigDb.npc_scene_catalog == null:
		return SystemResult.failure("NPC 场景目录尚未完成加载。")
	if not is_instance_valid(region_host_ctrl) or not is_instance_valid(game_condition_ctrl):
		return SystemResult.failure("NPC 名册运行时装配无效。")
	return SystemResult.success()


func _is_integer_value(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number)
