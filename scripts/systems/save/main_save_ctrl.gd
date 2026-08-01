extends Node
class_name MainSaveCtrl

# Main 存档编排控制器：同步构建完整玩法快照、静默恢复，并独占睡眠写盘监听。

# 隐藏 Main 完成全部静默恢复后发出一次。
signal load_completed()

# 当前 Main 的永久区域宿主。
@export var region_host_ctrl: RegionHostCtrl = null

# 当前 Main 的唯一玩家。
@export var player: PlayerCtrl = null

# 当前 Main 的专属世界树控制器。
@export var world_tree_ctrl: WorldTreeCtrl = null

# 当前 Main 的唯一水网调度控制器。
@export var water_network_ctrl: WaterNetworkCtrl = null

# 当前 Main 的世界解锁控制器。
@export var world_unlock_ctrl: WorldUnlockCtrl = null

# 当前 Main 的唯一 NPC 对话进度所有者。
@export var npc_talk_progress_ctrl: NpcTalkProgressCtrl = null

# 当前 Main 的唯一动态 NPC 名册。
@export var npc_roster_ctrl: Node = null

# 当前 Main 的唯一 NPC 日程、服务、布场与位姿所有者。
@export var npc_schedule_ctrl: Node = null

# 当前 Main 的公共物品 UI 会话。
@export var item_ui_session: ItemUiSessionCtrl = null

# 当前 Main 的唯一嫩枝小人名册。
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null

# 当前 Main 的唯一嫩枝任务控制器。
@export var twigling_task_ctrl: TwiglingTaskCtrl = null

# 当前 Main 的唯一嫩枝巢庭领域控制器。
@export var twig_nest_ctrl: TwigNestCtrl = null


# 当前 Main 的唯一天气状态所有者。
@export var weather_ctrl: WeatherCtrl = null

# 可整体隐藏的世界根节点。
@export var world_root: Node2D = null

# 可整体隐藏的游戏内 UI 根节点。
@export var ui_root: CanvasLayer = null

# 当前是否正在提交一次恢复事务。
var _restoring: bool = false


# 节点就绪时验证完整快照依赖并连接唯一睡眠保存信号。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "MainSaveCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(player), "MainSaveCtrl：缺少 Player。")
	assert(is_instance_valid(world_tree_ctrl), "MainSaveCtrl：缺少 WorldTreeCtrl。")
	assert(is_instance_valid(water_network_ctrl), "MainSaveCtrl：缺少 WaterNetworkCtrl。")
	assert(is_instance_valid(world_unlock_ctrl), "MainSaveCtrl：缺少 WorldUnlockCtrl。")
	assert(is_instance_valid(npc_talk_progress_ctrl), "MainSaveCtrl：缺少 NpcTalkProgressCtrl。")
	assert(is_instance_valid(npc_roster_ctrl), "MainSaveCtrl：缺少 NpcRosterCtrl。")
	assert(is_instance_valid(npc_schedule_ctrl), "MainSaveCtrl：缺少 NpcScheduleCtrl。")
	assert(is_instance_valid(item_ui_session), "MainSaveCtrl：缺少 ItemUiSessionCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "MainSaveCtrl：缺少 TwiglingRosterCtrl。")
	assert(is_instance_valid(twigling_task_ctrl), "MainSaveCtrl：缺少 TwiglingTaskCtrl。")
	assert(is_instance_valid(twig_nest_ctrl), "MainSaveCtrl：缺少 TwigNestCtrl。")
	assert(is_instance_valid(weather_ctrl), "MainSaveCtrl：缺少 WeatherCtrl。")
	assert(NightService.register_weather_ctrl(weather_ctrl), "MainSaveCtrl：无法注册唯一 WeatherCtrl。")
	assert(is_instance_valid(world_root), "MainSaveCtrl：缺少 WorldRoot。")
	assert(is_instance_valid(ui_root), "MainSaveCtrl：缺少 UiRoot。")
	NightService.night_completed.connect(_on_night_completed)


# 离开场景树时断开睡眠保存信号。
# 形参：无。
func _exit_tree() -> void:
	if NightService.night_completed.is_connected(_on_night_completed):
		NightService.night_completed.disconnect(_on_night_completed)
	NightService.unregister_weather_ctrl(weather_ctrl)
	GameClockService.set_session_active(false)


# 设置候选 Main 的世界与游戏内 UI 是否可见。
# visible_value：false 保持读档候选不可见；true 在交付后显示。
func set_session_visible(visible_value: bool) -> void:
	world_root.visible = visible_value
	ui_root.visible = visible_value
	var clock_result := GameClockService.set_session_active(visible_value)
	assert(clock_result.succeeded, "MainSaveCtrl：无法切换正式时钟会话：%s" % clock_result.message)


# 初始化区域会话及依赖同一 world_seed 的天气状态。
# world_seed_override：测试可传入稳定非零种子；正式新游戏传 0 自动生成。
func initialize_new_session(world_seed_override: int = 0) -> SystemResult:
	var region_result := region_host_ctrl.initialize_new_session(world_seed_override)
	if not region_result.succeeded:
		return region_result
	var weather_result := weather_ctrl.initialize_new_game(region_host_ctrl.get_world_seed())
	if not weather_result.succeeded:
		return weather_result
	npc_talk_progress_ctrl.reset_session_state()
	var npc_reconcile: SystemResult = npc_roster_ctrl.call("reconcile_from_conditions", false)
	if not npc_reconcile.succeeded:
		return npc_reconcile
	var schedule_result := npc_schedule_ctrl.call("initialize_session", false) as SystemResult
	if not schedule_result.succeeded:
		return schedule_result
	return SystemResult.success("新游戏区域、天气、NPC 名册、日程与对话会话已经初始化。")

# 同步构建不含顶层版本和保存时间的完整玩法快照。
# 形参：无。
func build_gameplay_snapshot() -> SystemResult:
	var eligibility := _can_build_snapshot()
	if not eligibility.succeeded:
		return eligibility

	var session_data := region_host_ctrl.get_save_data()
	var region_data := {}
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_save_ctrl):
			return SystemResult.failure("已访问区域缺少有效存档所有者。")
		var reservation_counts := twigling_task_ctrl.get_harvest_reservation_counts(region.region_id)
		var region_result := region.region_save_ctrl.build_save_data(reservation_counts)
		if not region_result.succeeded:
			return SystemResult.failure("区域 %s 无法构建快照：%s" % [region.region_id, region_result.message])
		region_data[String(region.region_id)] = region_result.changes["region"]

	var clock_data := GameClockService.get_save_data()
	var world_tree_data := world_tree_ctrl.get_save_data()
	var snapshot := {
		"summary": {
			"day": int(clock_data["day"]),
			"world_tree_level": int(world_tree_data["level"]),
		},
		"clock": clock_data,
		"weather": weather_ctrl.get_save_data(),
		"session": session_data,
		"player": player.get_save_data(),
		"world_tree": world_tree_data,
		"water_network": water_network_ctrl.get_save_data(),
		"world_unlock": world_unlock_ctrl.get_save_data(),
		"talk_progress": npc_talk_progress_ctrl.get_save_data(),
		"npcs": npc_roster_ctrl.call("get_save_data") as Dictionary,
		"npc_schedule": npc_schedule_ctrl.call("get_save_data") as Dictionary,
		"twiglings": twigling_roster_ctrl.get_save_data(),
		"twigling_tasks": twigling_task_ctrl.get_save_data(),
		"twig_nest": twig_nest_ctrl.get_save_data(),
		"regions": region_data,
	}
	return SystemResult.success("玩法快照已经构建。", {"snapshot": snapshot})


# 无副作用地预检完整存档中的全部正式领域状态。
# snapshot：SaveService 已完成文件层验证的完整存档信封。
func can_restore_snapshot(snapshot: Dictionary) -> SystemResult:
	if _restoring:
		return SystemResult.failure("正在恢复存档。")
	var plan_result := _build_restore_transaction_plan(snapshot)
	if not plan_result.succeeded:
		return plan_result
	return SystemResult.success("完整玩法快照和配置重装计划有效。")


# 建立并提交完整隐藏恢复计划，成功后仅发一次 load_completed。
# snapshot：SaveService 已迁移并完成文件层验证的完整存档信封。
func restore_snapshot(snapshot: Dictionary) -> SystemResult:
	if _restoring:
		return SystemResult.failure("正在恢复存档。")
	var plan_result := _build_restore_transaction_plan(snapshot)
	if not plan_result.succeeded:
		return plan_result

	_restoring = true
	var restore_result := _commit_restore(plan_result.changes)
	_restoring = false
	if not restore_result.succeeded:
		return restore_result
	load_completed.emit()
	twig_nest_ctrl.finish_restore()
	twigling_task_ctrl.finish_restore()
	return SystemResult.success("存档已经完整恢复。")


# 为玩家、世界树、设施容器和全部区域地面建立无副作用组合恢复计划。
# snapshot：SaveService 已迁移到当前 schema 的完整存档。
func _build_restore_transaction_plan(snapshot: Dictionary) -> SystemResult:
	var required_sections: Array[String] = [
		"clock", "weather", "session", "player", "world_tree", "water_network", "world_unlock", "talk_progress", "npcs",
		"npc_schedule", "twiglings", "twigling_tasks", "twig_nest", "regions"
	]
	for section_name: String in required_sections:
		if not snapshot.get(section_name) is Dictionary:
			return SystemResult.failure("存档缺少领域分区：%s。" % section_name)
	if not NightService.validate_world_tree_registration() or not NightService.validate_world_unlock_registration():
		return SystemResult.failure("隐藏 Main 的世界树或世界解锁注册无效。")
	var talk_progress_result := npc_talk_progress_ctrl.build_restore_plan(snapshot["talk_progress"])
	if not talk_progress_result.succeeded:
		return talk_progress_result
	var npc_roster_result: SystemResult = npc_roster_ctrl.call("build_restore_plan", snapshot["npcs"])
	if not npc_roster_result.succeeded:
		return npc_roster_result
	var npc_schedule_result := npc_schedule_ctrl.call("can_load_save_data",
		snapshot["npc_schedule"],
		snapshot["npcs"],
		snapshot["session"]
	) as SystemResult
	if not npc_schedule_result.succeeded:
		return npc_schedule_result
	var water_network_result := water_network_ctrl.can_load_save_data(snapshot["water_network"])
	if not water_network_result.succeeded:
		return water_network_result

	var adjusted_snapshot := snapshot.duplicate(true)
	var overflow_by_region := {}
	var removed_audit: Array[Dictionary] = []
	var repack_result := _build_all_container_repack_plans(adjusted_snapshot, overflow_by_region, removed_audit)
	if not repack_result.succeeded:
		return repack_result

	var drop_plans := {}
	var regions := adjusted_snapshot["regions"] as Dictionary
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not is_instance_valid(region) or not is_instance_valid(region.region_drop_ctrl):
			return SystemResult.failure("已准备区域缺少 RegionDropCtrl：%s。" % region_id)
		if not regions.has(String(region_id)) or not regions[String(region_id)] is Dictionary:
			return SystemResult.failure("存档缺少已准备区域：%s。" % region_id)

		var region_data := regions[String(region_id)] as Dictionary
		var overflow_items := _amounts_to_stacks(overflow_by_region.get(String(region_id), {}))
		var drop_result := region.region_drop_ctrl.build_restore_plan(
			region_data.get("drops", []) as Array,
			int(region_data.get("next_drop_index", 0)),
			overflow_items
		)
		if not drop_result.succeeded:
			return SystemResult.failure("区域 %s 掉落恢复计划失败：%s" % [region_id, drop_result.message])
		drop_plans[String(region_id)] = drop_result.changes
		var planned_save_data := drop_result.changes["save_data"] as Dictionary
		region_data["drops"] = planned_save_data["drops"]
		region_data["next_drop_index"] = planned_save_data["next_drop_index"]

	var domain_validation := _validate_adjusted_snapshot(adjusted_snapshot)
	if not domain_validation.succeeded:
		return domain_validation
	var craft_owner_validation := _validate_craft_processing_owners(adjusted_snapshot)
	if not craft_owner_validation.succeeded:
		return craft_owner_validation
	return SystemResult.success("完整隐藏恢复计划已经建立。", {
		"snapshot": adjusted_snapshot,
		"talk_progress_plan": talk_progress_result.changes,
		"npc_roster_plan": npc_roster_result.changes,
		"drop_plans": drop_plans,
		"removed_audit": removed_audit,
		"overflow_total": _sum_nested_amounts(overflow_by_region),
	})


# 交叉验证 CraftOrder 与世界树/普通设施 ProcessingComp 的稳定 owner 一一对应。
# snapshot：已经通过全部分区基础验证的 schema v11 候选。
func _validate_craft_processing_owners(snapshot: Dictionary) -> SystemResult:
	var tasks := snapshot["twigling_tasks"] as Dictionary
	var craft_orders: Dictionary[String, Dictionary] = {}
	for raw_order: Variant in tasks["active_orders"] as Array:
		if not raw_order is Dictionary:
			continue
		var order := raw_order as Dictionary
		if int(order.get("order_kind", -1)) != TwiglingWorkOrder.OrderKind.CRAFT:
			continue
		craft_orders[String(order["order_id"])] = order
	var processing_owners: Dictionary[String, Dictionary] = {}
	var world_tree := snapshot["world_tree"] as Dictionary
	var world_tree_processing := world_tree.get("processing") as Dictionary
	var world_tree_result := _record_craft_processing_owner(
		processing_owners,
		world_tree_processing,
		&"root_surface",
		world_tree_ctrl.facility_comp.instance_id
	)
	if not world_tree_result.succeeded:
		return world_tree_result
	var regions := snapshot["regions"] as Dictionary
	for raw_region_id: Variant in regions:
		var region_data := regions[raw_region_id] as Dictionary
		var facilities := region_data.get("facilities") as Dictionary
		if facilities == null:
			continue
		for raw_instance_id: Variant in facilities:
			var facility := facilities[raw_instance_id] as Dictionary
			if facility == null or not facility.get("processing") is Dictionary:
				continue
			var result := _record_craft_processing_owner(
				processing_owners,
				facility["processing"] as Dictionary,
				StringName(raw_region_id),
				StringName(raw_instance_id)
			)
			if not result.succeeded:
				return result
	for order_id: String in craft_orders:
		var order := craft_orders[order_id]
		var processing_required := int(order["phase"]) == TwiglingCraftOrder.Phase.PROCESSING
		if processing_required != processing_owners.has(order_id):
			return SystemResult.failure("制作订单与 ProcessingComp owner 数量不一致。")
		if not processing_required:
			continue
		var owner := processing_owners[order_id]
		var selector := order["facility_selector"] as Dictionary
		if StringName(selector.get("region_id", "")) != owner["region_id"]:
			return SystemResult.failure("制作订单与 ProcessingComp 所属区域不一致。")
		if StringName(selector.get("facility_instance_id", "")) != owner["facility_instance_id"]:
			return SystemResult.failure("制作订单与 ProcessingComp 设施身份不一致。")
		if int(order["current_recipe_id"]) != int(owner["recipe_id"]):
			return SystemResult.failure("制作订单与 ProcessingComp 配方不一致。")
		var output_result := _get_saved_craft_output_amounts(snapshot, owner)
		if not output_result.succeeded:
			return output_result
		var output_amounts := output_result.changes["amounts"] as Dictionary
		for raw_item_id: Variant in order["output_credit"] as Dictionary:
			if int(order["output_credit"][raw_item_id]) > int(output_amounts.get(String(raw_item_id), 0)):
				return SystemResult.failure("制作订单 output_credit 超过设施 output 实际库存。")
	for owner_id: String in processing_owners:
		if not craft_orders.has(owner_id):
			return SystemResult.failure("ProcessingComp 指向不存在的 CraftOrder。")
	return SystemResult.success("制作订单与加工 owner 交叉验证通过。")


func _record_craft_processing_owner(
	owners: Dictionary[String, Dictionary],
	processing: Dictionary,
	region_id: StringName,
	facility_instance_id: StringName
) -> SystemResult:
	if processing == null or processing.get("state") == "IDLE":
		return SystemResult.success()
	if int(processing.get("control_owner_kind", 0)) != ProcessingComp.ControlOwnerKind.CRAFT_BATCH:
		return SystemResult.success()
	var owner_id := String(processing.get("control_owner_id", ""))
	if owner_id.is_empty() or owners.has(owner_id):
		return SystemResult.failure("制作 ProcessingComp owner 为空或重复。")
	owners[owner_id] = {
		"region_id": region_id,
		"facility_instance_id": facility_instance_id,
		"recipe_id": int(processing.get("active_recipe_id", 0)),
	}
	return SystemResult.success()


func _get_saved_craft_output_amounts(snapshot: Dictionary, owner: Dictionary) -> SystemResult:
	var region_id := owner["region_id"] as StringName
	var instance_id := owner["facility_instance_id"] as StringName
	if instance_id == world_tree_ctrl.facility_comp.instance_id:
		return SystemResult.success("世界树制作 output 已定位。", {
			"amounts": _sum_saved_slots((snapshot["world_tree"] as Dictionary)["water_slots"] as Array),
		})
	var region := region_host_ctrl.get_registered_region(region_id)
	var runtime_facility: FacilitySaveComp = null
	if is_instance_valid(region) and is_instance_valid(region.region_save_ctrl):
		for facility: FacilitySaveComp in region.region_save_ctrl.facilities:
			if facility.get_facility_instance_id() == instance_id:
				runtime_facility = facility
				break
	if not is_instance_valid(runtime_facility) or not is_instance_valid(runtime_facility.processing_comp):
		return SystemResult.failure("制作订单 output 所属设施不存在。")
	var output_binder: FacilityStorageBinder = null
	for binder: FacilityStorageBinder in runtime_facility.storage_binders:
		if binder.container == runtime_facility.processing_comp.output_container:
			output_binder = binder
			break
	if not is_instance_valid(output_binder):
		return SystemResult.failure("制作订单设施缺少 output Binder。")
	var region_data := (snapshot["regions"] as Dictionary).get(String(region_id)) as Dictionary
	if region_data == null or not region_data.get("facilities") is Dictionary:
		return SystemResult.failure("制作订单候选存档缺少所属区域设施。")
	var facilities := region_data["facilities"] as Dictionary
	if not facilities.get(String(instance_id)) is Dictionary:
		return SystemResult.failure("制作订单候选存档缺少所属设施。")
	var facility_data := facilities[String(instance_id)] as Dictionary
	var containers := facility_data.get("containers") as Dictionary
	if containers == null or not containers.get(String(output_binder.storage_key)) is Array:
		return SystemResult.failure("制作订单候选存档缺少设施 output 容器。")
	return SystemResult.success("制作设施 output 已定位。", {
		"amounts": _sum_saved_slots(containers[String(output_binder.storage_key)] as Array),
	})


func _sum_saved_slots(slots: Array) -> Dictionary:
	var result := {}
	for raw_slot: Variant in slots:
		if not raw_slot is Dictionary:
			continue
		var slot := raw_slot as Dictionary
		var item_id := int(slot.get("item_id", 0))
		var amount := int(slot.get("amount", 0))
		if item_id > 0 and amount > 0:
			result[str(item_id)] = int(result.get(str(item_id), 0)) + amount
	return result


# 验证已经完成容器重装和地面规划的领域快照。
# snapshot：所有容器 slot_data 已调整为当前配置合法状态的快照。
func _validate_adjusted_snapshot(snapshot: Dictionary) -> SystemResult:

	var player_data := snapshot["player"] as Dictionary
	var player_validation := player.can_load_save_data(player_data)
	if not player_validation.succeeded:
		return player_validation
	var position_data := player_data["position"] as Dictionary
	var saved_position := Vector2(float(position_data["x"]), float(position_data["y"]))
	var session_validation := region_host_ctrl.can_load_save_data(snapshot["session"], saved_position)
	if not session_validation.succeeded:
		return session_validation
	var clock_validation := GameClockService.can_load_save_data(snapshot["clock"])
	if not clock_validation.succeeded:
		return clock_validation
	var weather_validation := weather_ctrl.can_load_save_data(
		snapshot["weather"],
		int((snapshot["session"] as Dictionary)["world_seed"]),
		int((snapshot["clock"] as Dictionary)["day"])
	)
	if not weather_validation.succeeded:
		return weather_validation
	var world_tree_validation := world_tree_ctrl.can_load_save_data(snapshot["world_tree"])
	if not world_tree_validation.succeeded:
		return world_tree_validation
	var unlock_validation := world_unlock_ctrl.can_load_save_data(snapshot["world_unlock"])
	if not unlock_validation.succeeded:
		return unlock_validation
	var twigling_validation := twigling_roster_ctrl.can_load_save_data(snapshot["twiglings"])
	if not twigling_validation.succeeded:
		return twigling_validation
	var task_validation := twigling_task_ctrl.can_load_save_data(
		snapshot["twigling_tasks"], snapshot["twiglings"], snapshot["regions"]
	)
	if not task_validation.succeeded:
		return task_validation
	var saved_nest_level := _get_saved_twig_nest_level(snapshot)
	if saved_nest_level < 0:
		return SystemResult.failure("存档缺少外部巢庭设施等级。")
	var saved_twigling_count: int = ((snapshot["twiglings"] as Dictionary)["units"] as Dictionary).size()
	var nest_validation := twig_nest_ctrl.can_load_save_data(
		snapshot["twig_nest"],
		saved_nest_level,
		saved_twigling_count,
		snapshot["twiglings"]
	)
	if not nest_validation.succeeded:
		return nest_validation

	var regions := snapshot["regions"] as Dictionary
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not regions.has(String(region_id)) or not regions[String(region_id)] is Dictionary:
			return SystemResult.failure("存档缺少已准备区域：%s。" % region_id)
		var region_validation := region.region_save_ctrl.can_load_save_data(
			regions[String(region_id)],
			int((snapshot["clock"] as Dictionary)["day"])
		)
		if not region_validation.succeeded:
			return SystemResult.failure("区域 %s 无法恢复：%s" % [region_id, region_validation.message])
	return SystemResult.success("完整玩法快照有效。")


# 从地表设施快照读取唯一外部巢庭的保存等级。
# snapshot：包含 regions 分区的候选完整快照。
func _get_saved_twig_nest_level(snapshot: Dictionary) -> int:
	if not snapshot.get("regions") is Dictionary:
		return -1
	var regions := snapshot["regions"] as Dictionary
	if not regions.get("root_surface") is Dictionary:
		return -1
	var root_surface := regions["root_surface"] as Dictionary
	if not root_surface.get("facilities") is Dictionary:
		return -1
	var facilities := root_surface["facilities"] as Dictionary
	var instance_id := String(twig_nest_ctrl.facility_comp.instance_id)
	if not facilities.get(instance_id) is Dictionary:
		return -1
	var nest_facility := facilities[instance_id] as Dictionary
	var saved_level: Variant = nest_facility.get("level")
	if not saved_level is int and not saved_level is float:
		return -1
	var number := float(saved_level)
	if is_nan(number) or is_inf(number) or number != floorf(number) or number < 0.0:
		return -1
	return int(number)


# 为全部正式库存建立当前配置下的确定性重装计划并写入快照副本。
# snapshot：准备调整的内存深拷贝。
# overflow_by_region：按 region_id 和 item_id 汇总的合法溢出数量。
# removed_audit：当前配置已不存在物品的删除审计列表。
func _build_all_container_repack_plans(
	snapshot: Dictionary,
	overflow_by_region: Dictionary,
	removed_audit: Array[Dictionary]
) -> SystemResult:
	var session := snapshot["session"] as Dictionary
	if not session.get("active_region_id") is String:
		return SystemResult.failure("存档活动区域 ID 无效。")
	var active_region_id := String(session["active_region_id"])
	if not snapshot["regions"].has(active_region_id):
		return SystemResult.failure("玩家背包无法确定所属活动区域。")

	var player_data := snapshot["player"] as Dictionary
	if not player_data.get("inventory_slots") is Array:
		return SystemResult.failure("玩家背包槽位存档无效。")
	var player_plan := player.item_container.build_restore_repack_plan(player_data["inventory_slots"])
	if not player_plan.succeeded:
		return SystemResult.failure("玩家背包配置重装失败：%s" % player_plan.message)
	player_data["inventory_slots"] = player_plan.changes["slot_data"]
	_record_repack_effects(player_plan.changes, "player", active_region_id, overflow_by_region, removed_audit)

	var world_tree_data := snapshot["world_tree"] as Dictionary
	if not world_tree_data.get("input_slots") is Array or not world_tree_data.get("water_slots") is Array:
		return SystemResult.failure("世界树容器存档无效。")
	var world_tree_level := int(world_tree_data.get("level", 0))
	var input_slots := ConfigDb.facility.get_storage_slots(
		world_tree_ctrl.facility_comp.facility_id,
		world_tree_level,
		world_tree_ctrl.input_storage_binder.storage_key
	)
	var input_plan := world_tree_ctrl.input_container.build_configured_restore_repack_plan(
		input_slots,
		world_tree_data["input_slots"]
	)
	if not input_plan.succeeded:
		return SystemResult.failure("世界树输入配置重装失败：%s" % input_plan.message)
	world_tree_data["input_slots"] = input_plan.changes["slot_data"]
	_record_repack_effects(input_plan.changes, "world_tree/input", "root_surface", overflow_by_region, removed_audit)

	var water_slots := ConfigDb.facility.get_storage_slots(
		world_tree_ctrl.facility_comp.facility_id,
		world_tree_level,
		world_tree_ctrl.water_storage_binder.storage_key
	)
	var world_tree_plan := world_tree_ctrl.water_container.build_configured_restore_repack_plan(
		water_slots,
		world_tree_data["water_slots"]
	)
	if not world_tree_plan.succeeded:
		return SystemResult.failure("世界树水槽配置重装失败：%s" % world_tree_plan.message)
	world_tree_data["water_slots"] = world_tree_plan.changes["slot_data"]
	_record_repack_effects(world_tree_plan.changes, "world_tree", "root_surface", overflow_by_region, removed_audit)

	var regions := snapshot["regions"] as Dictionary
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		var region_data := regions[String(region_id)] as Dictionary
		if region_data == null or not region_data.get("facilities") is Dictionary:
			return SystemResult.failure("区域设施存档无效：%s。" % region_id)
		var facility_result := _build_region_facility_repack_plans(
			region,
			region_data["facilities"] as Dictionary,
			overflow_by_region,
			removed_audit
		)
		if not facility_result.succeeded:
			return facility_result
	return SystemResult.success("全部正式库存配置重装计划已经建立。")


# 为一个区域内存档存在的全部普通设施容器建立重装计划。
# region：当前已准备区域；saved_facilities：instance_id 到设施快照。
# overflow_by_region 与 removed_audit：跨容器汇总输出。
func _build_region_facility_repack_plans(
	region: RegionCtrl,
	saved_facilities: Dictionary,
	overflow_by_region: Dictionary,
	removed_audit: Array[Dictionary]
) -> SystemResult:
	for raw_instance_id: Variant in saved_facilities:
		var instance_id := StringName(String(raw_instance_id))
		var facility := _find_facility_save_comp(region.region_save_ctrl, instance_id)
		if not is_instance_valid(facility):
			return SystemResult.failure("存档设施在当前区域不存在：%s。" % instance_id)
		if not saved_facilities[raw_instance_id] is Dictionary:
			return SystemResult.failure("设施快照必须是 Dictionary。")

		var facility_data := saved_facilities[raw_instance_id] as Dictionary
		var containers := facility_data.get("containers") as Dictionary
		if containers == null:
			return SystemResult.failure("设施 containers 存档无效。")
		var saved_level := int(facility_data.get("level", -1))
		for binder: FacilityStorageBinder in _get_sorted_binders(facility.storage_binders):
			var storage_key := String(binder.storage_key)
			if not containers.get(storage_key) is Array:
				return SystemResult.failure("设施缺少存储组存档：%s。" % storage_key)

			var container_plan: SystemResult
			if saved_level > 0:
				var slot_infos := ConfigDb.facility.get_storage_slots(
					facility.facility_comp.facility_id,
					saved_level,
					binder.storage_key
				)
				container_plan = binder.container.build_configured_restore_repack_plan(
					slot_infos,
					containers[storage_key]
				)
			else:
				container_plan = binder.container.build_restore_repack_plan(containers[storage_key])
			if not container_plan.succeeded:
				return SystemResult.failure("设施 %s/%s 配置重装失败：%s" % [instance_id, storage_key, container_plan.message])

			containers[storage_key] = container_plan.changes["slot_data"]
			var owner := "%s/%s/%s" % [region.region_id, instance_id, storage_key]
			_record_repack_effects(
				container_plan.changes,
				owner,
				String(region.region_id),
				overflow_by_region,
				removed_audit
			)
	return SystemResult.success("区域设施配置重装计划已经建立。")


# 把一个容器计划的 overflow 和失效物品删除写入跨区域汇总。
# plan：ItemContainerComp 计划 changes；owner：审计所有者；region_id：溢出所属区域。
# overflow_by_region 与 removed_audit：待更新的汇总集合。
func _record_repack_effects(
	plan: Dictionary,
	owner: String,
	region_id: String,
	overflow_by_region: Dictionary,
	removed_audit: Array[Dictionary]
) -> void:
	var region_amounts: Dictionary = overflow_by_region.get(region_id, {})
	for raw_item: Variant in plan.get("overflow", []):
		if raw_item is ItemStack:
			var item := raw_item as ItemStack
			region_amounts[item.item_id] = int(region_amounts.get(item.item_id, 0)) + item.amount
	overflow_by_region[region_id] = region_amounts

	var removed: Dictionary = plan.get("removed_invalid", {})
	for item_id: int in removed:
		removed_audit.append({"owner": owner, "item_id": item_id, "amount": int(removed[item_id])})


# 按稳定 instance_id 查询区域当前普通设施存档组件。
# region_save_ctrl：当前区域聚合器；instance_id：准备查找的设施实例 ID。
func _find_facility_save_comp(region_save_ctrl: RegionSaveCtrl, instance_id: StringName) -> FacilitySaveComp:
	for facility: FacilitySaveComp in region_save_ctrl.facilities:
		if is_instance_valid(facility) and facility.get_facility_instance_id() == instance_id:
			return facility
	return null


# 按 storage_key 文本升序返回 Binder 副本。
# binders：当前设施显式登记的存储装配器。
func _get_sorted_binders(binders: Array[FacilityStorageBinder]) -> Array[FacilityStorageBinder]:
	var result := binders.duplicate()
	result.sort_custom(func(left: FacilityStorageBinder, right: FacilityStorageBinder) -> bool:
		return String(left.storage_key) < String(right.storage_key)
	)
	return result


# 把 item_id 到数量字典转换成稳定排序的 ItemStack 数组。
# raw_amounts：某一区域汇总后的 overflow 字典 Variant。
func _amounts_to_stacks(raw_amounts: Variant) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	if not raw_amounts is Dictionary:
		return result
	var item_ids: Array[int] = []
	for raw_item_id: Variant in raw_amounts as Dictionary:
		item_ids.append(int(raw_item_id))
	item_ids.sort()
	for item_id: int in item_ids:
		result.append(ItemStack.new(item_id, int((raw_amounts as Dictionary)[item_id])))
	return result


# 汇总全部区域 overflow 数量，用于一次性读档反馈。
# nested_amounts：region_id 到 item_id 数量字典。
func _sum_nested_amounts(nested_amounts: Dictionary) -> int:
	var total := 0
	for raw_region_amounts: Variant in nested_amounts.values():
		if not raw_region_amounts is Dictionary:
			continue
		for amount: Variant in (raw_region_amounts as Dictionary).values():
			total += int(amount)
	return total


# 判断当前运行状态是否允许同步构建睡眠快照。
# 形参：无。
func _can_build_snapshot() -> SystemResult:
	if SaveService.get_active_slot_id() <= 0:
		return SystemResult.failure("当前没有活动存档槽位。")
	if SaveService.is_writing() or _restoring:
		return SystemResult.failure("存档系统正忙。")
	if region_host_ctrl.is_traveling():
		return SystemResult.failure("区域切换中不能保存。")
	if is_instance_valid(player.collect_ctrl) and player.collect_ctrl.is_collecting():
		return SystemResult.failure("采集中不能保存。")
	if item_ui_session.is_active() or not item_ui_session.is_cursor_empty() or UiStateService.is_modal_open():
		return SystemResult.failure("物品界面活动时不能保存。")
	var twigling_result := twigling_roster_ctrl.can_build_save_data()
	if not twigling_result.succeeded:
		return twigling_result
	var task_result := twigling_task_ctrl.can_build_save_data()
	if not task_result.succeeded:
		return task_result
	var nest_result := twig_nest_ctrl.can_build_save_data()
	if not nest_result.succeeded:
		return nest_result
	var talk_progress_result := npc_talk_progress_ctrl.can_build_save_data()
	if not talk_progress_result.succeeded:
		return talk_progress_result
	var npc_schedule_result := npc_schedule_ctrl.call("can_build_save_data") as SystemResult
	if not npc_schedule_result.succeeded:
		return npc_schedule_result
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_drop_ctrl):
			return SystemResult.failure("已访问区域缺少掉落存档所有者。")
		if region.region_drop_ctrl.is_transaction_locked():
			return SystemResult.failure("区域物品事务中不能保存。")
	return SystemResult.success("当前状态允许保存。")


# 执行预检后的地面、容器和领域静默提交；失败候选 Main 由 AppRoot 整体释放。
# plan：_build_restore_transaction_plan 返回的 changes。
func _commit_restore(plan: Dictionary) -> SystemResult:
	var snapshot := plan["snapshot"] as Dictionary
	var drop_plans := plan["drop_plans"] as Dictionary
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		region.set_region_active(false)

	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		if not region.region_drop_ctrl.commit_restore_plan(drop_plans[String(region_id)]):
			return SystemResult.failure("区域 %s 地面掉落提交失败。" % region_id)

	var regions := snapshot["regions"] as Dictionary
	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		var region_result := region.region_save_ctrl.load_facility_save_data(
			regions[String(region_id)],
			int((snapshot["clock"] as Dictionary)["day"])
		)
		if not region_result.succeeded:
			return region_result

	var world_tree_result := world_tree_ctrl.load_save_data(snapshot["world_tree"])
	if not world_tree_result.succeeded:
		return world_tree_result
	var water_network_result := water_network_ctrl.load_save_data(snapshot["water_network"])
	if not water_network_result.succeeded:
		return water_network_result
	var unlock_result := world_unlock_ctrl.load_save_data(snapshot["world_unlock"])
	if not unlock_result.succeeded:
		return unlock_result
	var unlock_rebuild := world_unlock_ctrl.rebuild_from_sources_for_restore()
	if not unlock_rebuild.succeeded:
		return unlock_rebuild
	npc_schedule_ctrl.call("begin_restore")
	var npc_plan := plan["npc_roster_plan"] as Dictionary
	var npc_load: SystemResult = npc_roster_ctrl.call("load_save_data", npc_plan["data"] as Dictionary)
	if not npc_load.succeeded:
		return npc_load
	var npc_reconcile: SystemResult = npc_roster_ctrl.call("reconcile_from_conditions", false)
	if not npc_reconcile.succeeded:
		return npc_reconcile
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		var npc_sync: SystemResult = npc_roster_ctrl.call("sync_region", region)
		if not npc_sync.succeeded:
			return npc_sync
	var navigation_result := region_host_ctrl.initialize_navigation_for_restore()
	if not navigation_result.succeeded:
		return navigation_result
	var npc_schedule_load := npc_schedule_ctrl.call(
		"load_save_data",
		snapshot["npc_schedule"],
		snapshot["npcs"],
		snapshot["session"]
	) as SystemResult
	if not npc_schedule_load.succeeded:
		return npc_schedule_load
	var clock_result := GameClockService.load_save_data(snapshot["clock"])
	if not clock_result.succeeded:
		return clock_result
	var weather_result := weather_ctrl.load_save_data(
		snapshot["weather"],
		int((snapshot["session"] as Dictionary)["world_seed"]),
		GameClockService.get_day()
	)
	if not weather_result.succeeded:
		return weather_result

	for region_id: StringName in region_host_ctrl.get_registered_region_ids():
		var region := region_host_ctrl.get_registered_region(region_id)
		var resource_result := region.region_save_ctrl.load_resource_save_data(regions[String(region_id)])
		if not resource_result.succeeded:
			return resource_result
	var navigation_validation := region_host_ctrl.validate_navigation_contracts()
	if not navigation_validation.succeeded:
		return navigation_validation

	var player_data := snapshot["player"] as Dictionary
	var saved_player_position := _vector_from_save_data(player_data["position"])
	var player_plan := region_host_ctrl.build_player_restore_position(snapshot["session"], saved_player_position)
	if not player_plan.succeeded:
		return player_plan
	var final_player_position := player_plan.changes["position"] as Vector2
	player_data["position"] = {"x": final_player_position.x, "y": final_player_position.y}
	var player_result := player.load_save_data(player_data)
	if not player_result.succeeded:
		return player_result

	var roster_plan := twigling_roster_ctrl.build_restore_plan(
		snapshot["twiglings"],
		player_plan.changes["region"] as RegionCtrl,
		final_player_position
	)
	if not roster_plan.succeeded:
		return roster_plan
	var twigling_result := twigling_roster_ctrl.load_save_data(roster_plan.changes["data"])
	if not twigling_result.succeeded:
		return twigling_result
	var task_result := twigling_task_ctrl.load_save_data(snapshot["twigling_tasks"])
	if not task_result.succeeded:
		return task_result
	var nest_result := twig_nest_ctrl.load_save_data(snapshot["twig_nest"])
	if not nest_result.succeeded:
		return nest_result
	var session_result := region_host_ctrl.load_save_data(snapshot["session"])
	if not session_result.succeeded:
		return session_result
	var talk_progress_result := npc_talk_progress_ctrl.commit_restore_plan(plan["talk_progress_plan"])
	if not talk_progress_result.succeeded:
		return talk_progress_result
	var schedule_finish := npc_schedule_ctrl.call("finish_restore") as SystemResult
	if not schedule_finish.succeeded:
		return schedule_finish
	_request_processing_auto_checks()

	for entry: Dictionary in plan.get("removed_audit", []):
		GameLog.warn(GameLog.INVENTORY, "存档容器中的物品配置已失效并按规则移除。", entry)
	_set_content_adjustment_feedback(
		(plan.get("removed_audit", []) as Array).size(),
		int(plan.get("overflow_total", 0)),
		int(roster_plan.changes["fallback_count"]),
		int(npc_schedule_load.changes.get("fallback_count", 0))
	)
	return SystemResult.success("全部领域状态已经静默提交。")


# 全部存档分区提交后统一请求一次普通自动加工检查。
# 形参：无。
func _request_processing_auto_checks() -> void:
	if is_instance_valid(world_tree_ctrl.processing_comp):
		world_tree_ctrl.processing_comp.request_auto_check()
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_save_ctrl):
			continue
		for facility: FacilitySaveComp in region.region_save_ctrl.facilities:
			if is_instance_valid(facility.processing_comp):
				facility.processing_comp.request_auto_check()


# 按删除和 overflow 汇总生成至多一条读档内容调整反馈。
# removed_entry_count：发生失效物品删除的容器审计条目数。
# overflow_total：因当前储物配置变化转移到 DropFallback 的总数量。
# twigling_fallback_count：因地形变化回退到玩家附近的嫩枝数量。
# npc_fallback_count：因地形变化回退到正式到达点的 NPC 数量。
func _set_content_adjustment_feedback(
	removed_entry_count: int,
	overflow_total: int,
	twigling_fallback_count: int,
	npc_fallback_count: int
) -> void:
	var messages: Array[String] = []
	if removed_entry_count > 0:
		messages.append("部分物品因内容更新已移除")
	if overflow_total > 0:
		messages.append("部分物品因储物配置变化已移至区域保底位置")
	if twigling_fallback_count > 0:
		messages.append("部分嫩枝小人因地形变化回到了你身边")
	if npc_fallback_count > 0:
		messages.append("部分 NPC 因地形变化回到了正式到达点")
	if not messages.is_empty():
		FeedbackService.set_message("；".join(messages))


# 从存档 x/y 字典读取已经通过格式预检的二维坐标。
# data：包含有限 x 和 y 的存档字典。
func _vector_from_save_data(data: Dictionary) -> Vector2:
	return Vector2(float(data["x"]), float(data["y"]))


# 夜晚领域事务完成后同步构建并写入当前活动槽位。
# _summary：NightService 已经提交完成的清晨摘要。
func _on_night_completed(_summary: Dictionary) -> void:
	var snapshot_result := build_gameplay_snapshot()
	if not snapshot_result.succeeded:
		_append_save_failure_feedback()
		return
	var write_result := SaveService.write_active_snapshot(snapshot_result.changes["snapshot"])
	if not write_result.succeeded:
		_append_save_failure_feedback()


# 在现有清晨反馈后追加固定的睡眠存档失败提示。
# 形参：无。
func _append_save_failure_feedback() -> void:
	var current_message := FeedbackService.get_latest_message()
	var suffix := "保存失败，上一份存档仍保留"
	FeedbackService.set_message("%s\n%s" % [current_message, suffix] if not current_message.is_empty() else suffix)
