extends Node

# WT-038/WT-088 巢庭修复、培育、active 出生和持久释放意图端到端测试。

# 正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# active 出生信号是否观察到已经完整提交的 release intent。
var _birth_observed_release_intent: bool = false

# active 出生信号是否观察到已经生效的位置约束。
var _birth_observed_position_constraint: bool = false


# 初始化正式会话并执行完整巢庭玩家流程。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "TwigNestFlowTest：ConfigDb 应该已经加载。"):
		return
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var initialization := region_host.initialize_new_session(380038)
	if not _expect(initialization.succeeded, "巢庭测试无法初始化正式区域会话：%s" % initialization.message):
		return

	var weather_ctrl := main.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(380038).succeeded, "TwigNestFlowTest：天气初始化失败。")

	var root_surface := region_host.get_registered_region(&"root_surface")
	var nest_region := region_host.get_registered_region(&"twigling_nest")
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var nest_root := root_surface.get_node("Interactables/TwigNest01")
	var facility := nest_root.get_node("FacilityComp") as FacilityComp
	var repair := nest_root.get_node("FacilityRepairComp") as FacilityRepairComp
	var nest := nest_root.get_node("TwigNestCtrl") as TwigNestCtrl
	var world_tree := root_surface.get_node("SetPieces/WorldTreeRoot/WorldTreeCtrl") as WorldTreeCtrl

	if not _test_repair_and_first_birth(repair, facility, nest, player, roster, nest_region):
		return
	if not await _test_talk_and_paid_birth(main, region_host, nest_root, nest_region, nest, player, roster, world_tree):
		return

	print("[WorldTreeTest] WT-038 twig nest flow passed")
	get_tree().quit(0)


# 验证修复原子排入 FIRST_FREE，并在内部区域 inactive 时于释放点完成首次出生。
# repair：外部巢庭修复组件。
# facility：外部巢庭等级所有者。
# nest：唯一巢庭领域控制器。
# player：支付修复材料的正式玩家。
# roster：正式嫩枝名册。
# nest_region：启动时预加载的内部区域。
func _test_repair_and_first_birth(
	repair: FacilityRepairComp,
	facility: FacilityComp,
	nest: TwigNestCtrl,
	player: PlayerCtrl,
	roster: TwiglingRosterCtrl,
	nest_region: RegionCtrl
) -> bool:
	if not _expect(facility.level == 0 and not nest_region.is_region_active(), "巢庭应该以 Lv0 和内部 inactive 开始。"):
		return false
	var costs := repair.get_repair_costs()
	if not _expect(not costs.is_empty() and player.item_container.try_add_items(costs), "玩家应该能装入当前巢庭修复成本。"):
		return false
	var repair_result := repair.try_repair(player.item_container)
	if not _expect(repair_result.succeeded and facility.level == 1, "巢庭修复应该成功提升到 Lv1。"):
		return false
	var first_pending := not nest.is_first_birth_completed()
	first_pending = first_pending and nest.get_pending_kind() == TwigNestCtrl.PendingKind.FIRST_FREE
	if not _expect(first_pending and nest.get_pending_type_id() == 30000, "修复完成时必须已经排入 FIRST_FREE。"):
		return false

	var night_result := NightService.resolve_night()
	if not _expect(night_result.succeeded, "首次免费出生夜晚应该成功：%s" % night_result.message):
		return false
	if not _expect(nest.is_first_birth_completed() and nest.get_pending_count() == 0, "首次出生后应清空 pending 并记录完成。"):
		return false
	if not _expect(roster.get_twiglings().size() == 1, "首次夜晚应该创建一只正式嫩枝。"):
		return false
	var first := roster.get_twiglings()[0]
	var released_inactive := first.get_region_ctrl() == nest_region and not first.is_high_fidelity_active()
	return _expect(released_inactive, "内部 inactive 时第一只嫩枝应直接在巢庭内低精度释放。")


# 验证进入内部区域、枝管家 TALK、组合水源扣费和 active 区域出生导航。
# 其余形参分别为正式 Main、区域宿主、外部巢庭、内部区域、领域控制器、玩家、名册和世界树。
func _test_talk_and_paid_birth(
	main: Node,
	region_host: RegionHostCtrl,
	nest_root: Node,
	nest_region: RegionCtrl,
	nest: TwigNestCtrl,
	player: PlayerCtrl,
	roster: TwiglingRosterCtrl,
	world_tree: WorldTreeCtrl
) -> bool:
	var travel := nest_root.get_node("TravelComp") as TravelComp
	var travel_result := travel.request_travel(player)
	if not _expect(travel_result.succeeded, "已修复巢庭应该允许进入内部区域。"):
		return false
	await get_tree().create_timer(0.45).timeout
	if not _expect(region_host.get_active_region_id() == &"twigling_nest", "旅行后活动区域应该是嫩枝巢庭。"):
		return false

	var costs := nest.get_current_cultivation_costs()
	var player_costs: Array[ItemStack] = []
	var water_cost := 0
	for cost: ItemStack in costs:
		if cost.item_id == TwigNestCtrl.WATER_ITEM_ID:
			water_cost += cost.amount
		else:
			player_costs.append(cost.copy())
	if not _expect(player.item_container.try_add_items(player_costs), "玩家应该能装入普通培育材料。"):
		return false
	var world_water := mini(6, water_cost)
	if not _expect(
		world_tree.water_container.try_add_item(TwigNestCtrl.WATER_ITEM_ID, world_water),
		"中央水槽应能准备水网前不可远程使用的淡水。"
	):
		return false
	if water_cost > 0:
		var player_water_ready := player.item_container.try_add_item(TwigNestCtrl.WATER_ITEM_ID, water_cost)
		if not _expect(player_water_ready, "玩家应能装入全部培育淡水。"):
			return false

	var steward := nest_region.get_node("Actors/TwigSteward") as TwigStewardCtrl
	var interactable := steward.get_node("MainInteractable") as InteractableComp
	var talk_result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	var talk_opened := talk_result.succeeded and UiStateService.active_modal == UiStateService.ModalUi.TALK
	if not _expect(talk_opened, "枝管家应通过 TALK 打开模态。"):
		return false
	var talk_panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	var view_host := talk_panel.get_node("Panel/PanelMargin/RootVBox/ContentHost")
	var view := view_host.get_child(0) as TwigStewardView
	if not _expect(is_instance_valid(view), "TalkPanel 应创建 TwigStewardView。"):
		return false
	(view.get_node("MenuView/OpenCultivationButton") as Button).pressed.emit()
	var cultivate_button := view.get_node("CultivationView/Actions/CultivateButton") as Button
	if not _expect(not cultivate_button.disabled, "全部成本满足时培育按钮应该启用。"):
		return false
	cultivate_button.pressed.emit()
	if not _expect(nest.get_pending_kind() == TwigNestCtrl.PendingKind.PAID, "培育按钮应该排入唯一 PAID pending。"):
		return false
	if not _expect(
		world_tree.water_container.get_amount(TwigNestCtrl.WATER_ITEM_ID) == world_water,
		"水网开启前培育不能远程扣除中央淡水。"
	):
		return false
	if not _expect(player.item_container.get_amount(TwigNestCtrl.WATER_ITEM_ID) == 0, "水网前玩家背包应支付全部淡水。"):
		return false
	if not _expect(talk_panel.try_close_panel().succeeded, "培育提交后应该能够关闭 TALK。"):
		return false

	_birth_observed_release_intent = false
	_birth_observed_position_constraint = false
	nest.birth_completed.connect(_on_active_birth_completed.bind(nest))
	var second_night := NightService.resolve_night()
	if not _expect(second_night.succeeded, "付费培育出生夜晚应该成功：%s" % second_night.message):
		return false
	if not _expect(roster.get_twiglings().size() == 2 and nest.get_pending_count() == 0, "付费夜晚应该创建第二只嫩枝并清空 pending。"):
		return false
	var second := roster.get_twiglings()[1]
	var active_birth := second.get_region_ctrl() == nest_region and second.is_high_fidelity_active()
	if not _expect(active_birth and second.nav_ctrl.is_navigating(), "内部 active 时新嫩枝应该从出生点开始导航到释放点。"):
		return false
	var birth_state_visible := _birth_observed_release_intent and _birth_observed_position_constraint
	if not _expect(birth_state_visible, "第一个出生领域信号必须看到 release intent 和位置约束。"):
		return false
	second.nav_ctrl.cancel_navigation(&"test_release_retry")
	var cancelled_preserved := nest.has_release_intent(second.actor_instance_id)
	cancelled_preserved = cancelled_preserved and roster.get_twiglings().size() == 2
	if not _expect(cancelled_preserved, "释放导航取消后必须保留 intent，且不能重复创建小人。"):
		return false

	var preferred_id := nest.get_preferred_release_point_id(second.actor_instance_id)
	var preferred_point := nest.release_points_root.get_node_or_null(String(preferred_id)) as Marker2D
	if not _expect(is_instance_valid(preferred_point), "active 出生应该保存有效首选释放点。"):
		return false
	var blocker := _create_release_point_blocker(nest_region, preferred_point)
	var position_before_inactive := second.position
	nest_region.set_region_active(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var inactive_preserved := nest.has_release_intent(second.actor_instance_id)
	inactive_preserved = inactive_preserved and second.position.is_equal_approx(position_before_inactive)
	if not _expect(inactive_preserved, "区域 inactive 时必须保留真实位置和 release intent。"):
		return false

	nest_region.set_region_active(true)
	for _frame: int in 360:
		if not nest.has_release_intent(second.actor_instance_id):
			break
		await get_tree().physics_frame
	var released := not nest.has_release_intent(second.actor_instance_id)
	released = released and not second.has_position_constraint()
	released = released and roster.get_twiglings().size() == 2
	blocker.free()
	return _expect(released, "目标占用和区域恢复后应该改选释放点，且只完成原有小人的 intent。")


# 在 active 出生信号中记录 release intent 与位置约束是否已经完整可见。
# kind：本次完成的出生类型。
# twigling：刚加入正式名册的小人。
# nest：发出本次出生信号的巢庭控制器。
func _on_active_birth_completed(
	kind: TwigNestCtrl.PendingKind,
	twigling: TwiglingCtrl,
	nest: TwigNestCtrl
) -> void:
	if kind != TwigNestCtrl.PendingKind.PAID:
		return
	_birth_observed_release_intent = nest.has_release_intent(twigling.actor_instance_id)
	_birth_observed_position_constraint = twigling.has_position_constraint()


# 在指定 ReleasePoint 创建只参与动态占用复验的测试区域角色。
# region：内部巢庭区域。
# release_point：当前 intent 的首选释放点。
func _create_release_point_blocker(region: RegionCtrl, release_point: Marker2D) -> RegionActorCtrl:
	var blocker := RegionActorCtrl.new()
	blocker.actor_instance_id = &"test_release_intent_blocker"
	var collision := CollisionShape2D.new()
	blocker.add_child(collision)
	blocker.body_collision = collision
	blocker.position = region.actors.to_local(release_point.global_position)
	region.actors.add_child(blocker)
	return blocker


# 验证测试条件，失败时输出说明并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
