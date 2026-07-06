extends InteractionActionExecutor
class_name WaterLoopState

# 水循环状态：负责交互上下文转发、资源库存广播和睡觉后的夜晚吸收结算。
# 采集、净化、供水、建筑修复已拆到独立执行器；复苏状态由 RestorationState 保存。

# 背包或天数变化后发出；day 是当前天数，后面四个形参是对应资源数量。
signal inventory_changed(day: int, polluted_water: int, clean_water: int, tree_water: int, life_sprouts: int)

# 复苏状态变化后发出；revived 表示首片土地是否复苏，root_cellar_revealed 表示入口是否打开。
signal revival_state_changed(revived: bool, root_cellar_revealed: bool)

# 建筑状态变化后发出；purification_basin_repaired 表示净化池废墟是否已经修复。
signal building_state_changed(purification_basin_repaired: bool)

# 交互反馈文本变化后发出；message 是给 UI 或调试层显示的中文反馈。
signal feedback_message_changed(message: String)

# 交互点父节点路径；本节点挂在 RootSurface 下，因此默认指向 WorldObjects。
@export var interactions_root_path: NodePath = NodePath("../WorldObjects")

# 是否使用 InteractionRegistryService 接收运行时新注册的交互物。
@export var use_interaction_registry: bool = true

# 交互行为路由节点路径；它把 interaction_id 翻译为 action_id。
@export var interaction_router_path: NodePath = NodePath("../InteractionRouter")

# 交互动作分发器节点路径；存在时由它把 action_id 分发给执行器。
@export var interaction_action_dispatcher_path: NodePath = NodePath("../InteractionActionDispatcher")

# 是否优先使用全局资源服务；正式生产中应保持开启，局部测试场景可关闭后使用 resource_bank_path。
@export var use_global_resource_bank: bool = true

# 资源银行节点路径；仅在全局 ResourceBankService 不存在或关闭 use_global_resource_bank 时作为回退。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 是否优先使用全局时间服务；正式生产中应保持开启，局部测试场景可关闭后使用本节点 day。
@export var use_global_game_clock: bool = true

# 建筑状态节点路径；用于把建筑状态变化转发给 HUD。
@export var building_state_path: NodePath = NodePath("../BuildingState")

# 复苏状态节点路径；用于夜晚吸收淡水后触发复苏。
@export var restoration_state_path: NodePath = NodePath("../RestorationState")

# 复苏规则 ID；用于从 DefinitionDb 读取首次复苏条件、奖励、解锁标记和反馈文本。
@export var restoration_rule_id: StringName = GameIds.RESTORATION_RULE_ROOT_SURFACE_FIRST_REVIVAL

# 当前天数缓存；启用 GameClockService 时会跟随全局服务同步。
var day: int = 1

# 已解析到的交互行为路由节点。
var _interaction_router: InteractionRouter = null

# 已解析到的交互动作分发器。
var _interaction_action_dispatcher: InteractionActionDispatcher = null

# 已解析到的交互注册服务。
var _interaction_registry: Node = null

# 已解析到的全局或局部资源银行节点。
var _resource_bank: ResourceBank = null

# 已解析到的全局时间服务节点。
var _game_clock: Node = null

# 已解析到的建筑状态节点。
var _building_state: BuildingState = null

# 已解析到的复苏状态节点。
var _restoration_state: RestorationState = null

# 已解析到的复苏规则定义；使用 Resource 弱类型，避免新 class_name 尚未进入 Godot 全局类缓存时 Autoload 解析失败。
var _restoration_rule_def: Resource = null


# 场景就绪后解析依赖、接入交互注册服务、扫描交互点，并推送初始状态。
# 形参：无。
func _ready() -> void:
	_resolve_interaction_router()
	_resolve_game_clock()
	_resolve_resource_bank()
	_resolve_building_state()
	_resolve_restoration_state()
	_resolve_restoration_rule_def()
	_resolve_interaction_action_dispatcher()
	_resolve_interaction_registry()
	_connect_interactables()
	_emit_inventory_changed()
	_emit_revival_state_changed()
	_emit_building_state_changed()


# 返回本执行器支持的交互 action 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return [InteractionRouter.ACTION_SLEEP_AND_RESOLVE_NIGHT]


# 执行交互 action；当前只处理睡觉后的夜晚结算。
# 形参 action_id：由 InteractionRouter 解析出的动作 ID；interaction_id：原始交互类型 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if action_id == InteractionRouter.ACTION_SLEEP_AND_RESOLVE_NIGHT:
		_sleep_and_resolve_night(interactor)
		return ActionResult.make_success("", action_id, interaction_id)

	var failure_message: String = "WaterLoopState 不再处理该交互：%s" % interaction_id
	return ActionResult.make_failure(failure_message, action_id, interaction_id)


# 返回当前 HUD 需要的库存快照。
# 形参：无。
func get_inventory_state() -> Dictionary:
	if _resource_bank == null:
		return {
			"day": day,
			"polluted_water": 0,
			"clean_water": 0,
			"tree_water": 0,
			"life_sprouts": 0,
		}

	return {
		"day": day,
		"polluted_water": _resource_bank.get_amount(GameIds.RESOURCE_POLLUTED_WATER),
		"clean_water": _resource_bank.get_amount(GameIds.RESOURCE_CLEAN_WATER),
		"tree_water": _resource_bank.get_amount(GameIds.RESOURCE_TREE_WATER),
		"life_sprouts": _resource_bank.get_amount(GameIds.RESOURCE_LIFE_SPROUTS),
	}


# 返回当前复苏状态快照；实际状态由 RestorationState 保存。
# 形参：无。
func get_revival_state() -> Dictionary:
	if _restoration_state == null:
		return {
			"revived": false,
			"root_cellar_revealed": false,
		}
	return _restoration_state.get_revival_state()


# 返回当前建筑修复状态快照。
# 形参：无。
func get_building_state() -> Dictionary:
	return {
		"purification_basin_repaired": _is_purification_basin_repaired(),
	}


# 返回水循环自身可存档的数据；资源、复苏和日期未来可由各自服务保存。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"day": day,
	}


# 从存档数据恢复水循环自身状态；缺失字段使用安全默认值。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的水循环状态字典。
func load_save_data(data: Dictionary) -> void:
	_set_current_day(int(data.get("day", 1)))
	_emit_inventory_changed()
	_emit_revival_state_changed()
	_emit_building_state_changed()


# 解析交互行为路由节点。
# 形参：无。
func _resolve_interaction_router() -> void:
	_interaction_router = get_node_or_null(interaction_router_path) as InteractionRouter
	if _interaction_router == null:
		push_warning("WaterLoopState: interaction_router_path not found: %s" % interaction_router_path)


# 解析交互动作分发器；存在时把自己注册为 action 执行器。
# 形参：无。
func _resolve_interaction_action_dispatcher() -> void:
	_interaction_action_dispatcher = get_node_or_null(interaction_action_dispatcher_path) as InteractionActionDispatcher
	if _interaction_action_dispatcher == null:
		return
	_interaction_action_dispatcher.register_executor(self)


# 解析交互注册服务，并接入已经注册或之后动态注册的交互物。
# 形参：无。
func _resolve_interaction_registry() -> void:
	_interaction_registry = null
	if not use_interaction_registry:
		return
	_interaction_registry = get_node_or_null("/root/InteractionRegistryService")
	if _interaction_registry == null:
		return

	var registered_callable: Callable = Callable(self, "_on_interactable_registered")
	if _interaction_registry.has_signal("interactable_registered") and not _interaction_registry.is_connected("interactable_registered", registered_callable):
		_interaction_registry.connect("interactable_registered", registered_callable)

	var unregistered_callable: Callable = Callable(self, "_on_interactable_unregistered")
	if _interaction_registry.has_signal("interactable_unregistered") and not _interaction_registry.is_connected("interactable_unregistered", unregistered_callable):
		_interaction_registry.connect("interactable_unregistered", unregistered_callable)

	if _interaction_registry.has_method("get_registered_interactables"):
		var raw_interactables: Variant = _interaction_registry.call("get_registered_interactables")
		if raw_interactables is Array:
			for raw_interactable in raw_interactables:
				var interactable: Node = raw_interactable as Node
				_connect_interactable(interactable)


# 解析全局时间服务，并同步当前天数。
# 形参：无。
func _resolve_game_clock() -> void:
	_game_clock = null
	if use_global_game_clock:
		_game_clock = get_node_or_null("/root/GameClockService")

	if _game_clock == null:
		return

	day = _game_clock.get_day()
	var callable: Callable = Callable(self, "_on_game_clock_day_changed")
	if not _game_clock.is_connected("day_changed", callable):
		_game_clock.connect("day_changed", callable)


# 解析资源银行；优先使用全局 ResourceBankService，失败时回退到场景内节点。
# 形参：无。
func _resolve_resource_bank() -> void:
	_resource_bank = null
	if use_global_resource_bank:
		_resource_bank = get_node_or_null("/root/ResourceBankService") as ResourceBank

	if _resource_bank == null:
		_resource_bank = get_node_or_null(resource_bank_path) as ResourceBank

	if _resource_bank == null:
		push_warning("WaterLoopState: resource bank not found. Tried /root/ResourceBankService and %s" % resource_bank_path)
		return

	var callable: Callable = Callable(self, "_on_resource_bank_changed")
	if not _resource_bank.is_connected("resources_changed", callable):
		_resource_bank.connect("resources_changed", callable)


# 解析建筑状态节点，并把建筑状态变化转发给 HUD。
# 形参：无。
func _resolve_building_state() -> void:
	_building_state = get_node_or_null(building_state_path) as BuildingState
	if _building_state == null:
		push_warning("WaterLoopState: building_state_path not found: %s" % building_state_path)
		return

	var callable: Callable = Callable(self, "_on_building_state_changed")
	if not _building_state.is_connected("building_state_changed", callable):
		_building_state.connect("building_state_changed", callable)


# 解析复苏状态节点。
# 形参：无。
func _resolve_restoration_state() -> void:
	_restoration_state = get_node_or_null(restoration_state_path) as RestorationState
	if _restoration_state == null:
		push_warning("WaterLoopState: restoration_state_path not found: %s" % restoration_state_path)
		return

	var callable: Callable = Callable(self, "_on_restoration_state_changed")
	if not _restoration_state.is_connected("revival_state_changed", callable):
		_restoration_state.connect("revival_state_changed", callable)


# 解析复苏规则定义。
# 形参：无。
func _resolve_restoration_rule_def() -> void:
	_restoration_rule_def = null
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_restoration_rule_def"):
		return

	var raw_rule_def: Variant = definition_db.call("get_restoration_rule_def", _get_restoration_rule_id())
	_restoration_rule_def = raw_rule_def as Resource
	if _restoration_rule_def == null:
		push_warning("WaterLoopState: restoration rule not found: %s" % _get_restoration_rule_id())


# 扫描场景中的交互点，并连接交互信号；这是交互注册服务之外的兜底机制。
# 形参：无。
func _connect_interactables() -> void:
	var interactions_root: Node = get_node_or_null(interactions_root_path)
	if interactions_root == null:
		push_warning("WaterLoopState: interactions_root_path not found: %s" % interactions_root_path)
		return

	_connect_interactable_tree(interactions_root)


# 递归扫描一个节点及其子节点里的交互物。
# 形参 node：要扫描的节点。
func _connect_interactable_tree(node: Node) -> void:
	if node == null:
		return
	_connect_interactable(node)
	for child in node.get_children():
		_connect_interactable_tree(child)


# 将一个交互点接入水循环状态机。
# 形参 node：候选交互节点，通常是 InteractionArea 实例。
func _connect_interactable(node: Node) -> void:
	if node == null:
		return
	if node.has_signal("interacted_with_context"):
		var context_callable: Callable = Callable(self, "_on_interaction_context_created")
		if not node.is_connected("interacted_with_context", context_callable):
			node.connect("interacted_with_context", context_callable)
		return

	if node.has_signal("interacted_with_instance"):
		var instance_callable: Callable = Callable(self, "_on_interacted_with_instance")
		if not node.is_connected("interacted_with_instance", instance_callable):
			node.connect("interacted_with_instance", instance_callable)
		return

	if not node.has_signal("interacted"):
		return

	var callable: Callable = Callable(self, "_on_interacted")
	if not node.is_connected("interacted", callable):
		node.connect("interacted", callable)


# 将一个交互点从水循环状态机断开。
# 形参 node：即将注销或离开场景树的交互节点。
func _disconnect_interactable(node: Node) -> void:
	if node == null:
		return
	var context_callable: Callable = Callable(self, "_on_interaction_context_created")
	if node.has_signal("interacted_with_context") and node.is_connected("interacted_with_context", context_callable):
		node.disconnect("interacted_with_context", context_callable)

	var instance_callable: Callable = Callable(self, "_on_interacted_with_instance")
	if node.has_signal("interacted_with_instance") and node.is_connected("interacted_with_instance", instance_callable):
		node.disconnect("interacted_with_instance", instance_callable)

	var callable: Callable = Callable(self, "_on_interacted")
	if node.has_signal("interacted") and node.is_connected("interacted", callable):
		node.disconnect("interacted", callable)


# 交互物主动注册时，立即连接它的交互信号。
# 形参 interactable：刚注册到 InteractionRegistryService 的交互节点。
func _on_interactable_registered(interactable: Node) -> void:
	_connect_interactable(interactable)


# 交互物注销时，断开它的交互信号。
# 形参 interactable：刚从 InteractionRegistryService 注销的交互节点。
func _on_interactable_unregistered(interactable: Node) -> void:
	_disconnect_interactable(interactable)


# 根据交互上下文补齐 action_id，再交给正式 action 执行入口处理。
# 形参 context：InteractionArea 创建的交互上下文。
func _on_interaction_context_created(context: InteractionContext) -> void:
	if context == null:
		return
	if String(context.action_id) == "":
		context.action_id = _get_action_id_for_interaction(context.interaction_id)
	_dispatch_interaction_context(context)


# 兼容旧式带实例 ID 的交互信号。
# 形参 interaction_id：交互类型 ID；runtime_instance_id：运行时实例 ID；interactor：触发交互的主体节点。
func _on_interacted_with_instance(interaction_id: String, runtime_instance_id: String, interactor: Node) -> void:
	var stable_interaction_id: StringName = StringName(interaction_id)
	var context: InteractionContext = InteractionContext.from_values(stable_interaction_id, StringName(runtime_instance_id), interactor)
	context.action_id = _get_action_id_for_interaction(stable_interaction_id)
	_dispatch_interaction_context(context)


# 兼容最旧式只带 interaction_id 的交互信号。
# 形参 interaction_id：交互类型 ID；interactor：触发交互的主体节点。
func _on_interacted(interaction_id: String, interactor: Node) -> void:
	var stable_interaction_id: StringName = StringName(interaction_id)
	var context: InteractionContext = InteractionContext.from_values(stable_interaction_id, &"", interactor)
	context.action_id = _get_action_id_for_interaction(stable_interaction_id)
	_dispatch_interaction_context(context)


# 分发交互上下文；有分发器时交给分发器，否则直接由本节点执行。
# 形参 context：已包含 action_id 的交互上下文。
func _dispatch_interaction_context(context: InteractionContext) -> ActionResult:
	if _interaction_action_dispatcher != null:
		return _interaction_action_dispatcher.dispatch_context(context)
	return execute_interaction_context(context)


# 返回交互 ID 对应的动作 ID；没有路由节点或路由缺失时使用本脚本内的保底路由。
# 形参 interaction_id：InteractionArea 发出的行为类型 ID。
func _get_action_id_for_interaction(interaction_id: StringName) -> StringName:
	if _interaction_router != null:
		var routed_action_id: StringName = _interaction_router.get_action_id(interaction_id)
		if String(routed_action_id) != "":
			return routed_action_id
	return _get_fallback_action_id_for_interaction(interaction_id)


# 返回保底动作 ID，避免路由节点缺失时整个闭环失效。
# 形参 interaction_id：InteractionArea 发出的行为类型 ID。
func _get_fallback_action_id_for_interaction(interaction_id: StringName) -> StringName:
	match interaction_id:
		GameIds.INTERACTION_POLLUTED_POOL:
			return InteractionRouter.ACTION_COLLECT_POLLUTED_POOL
		GameIds.INTERACTION_SIMPLE_PURIFIER:
			return InteractionRouter.ACTION_USE_SIMPLE_PURIFIER
		GameIds.INTERACTION_WORLD_TREE_FEED_POINT:
			return InteractionRouter.ACTION_INTERACT_WORLD_TREE
		GameIds.INTERACTION_TREEHOUSE_BED:
			return InteractionRouter.ACTION_SLEEP_AND_RESOLVE_NIGHT
		GameIds.INTERACTION_PURIFICATION_BASIN_RUIN:
			return InteractionRouter.ACTION_REPAIR_PURIFICATION_BASIN
		_:
			return &""


# 睡觉并推进夜晚结算。
# 形参 _interactor：触发睡觉的主体节点；当前阶段暂未使用。
func _sleep_and_resolve_night(_interactor: Node) -> void:
	var next_day: int = _advance_day()

	if _resource_bank == null:
		_emit_inventory_changed()
		_set_feedback_message("第 %d 天清晨：资源系统尚未就绪，夜晚结算被跳过。" % next_day)
		return

	var absorbed_tree_water: int = _resource_bank.clear_resource(GameIds.RESOURCE_TREE_WATER)
	if absorbed_tree_water > 0:
		_resolve_restoration_rule_def()
		if _restoration_state == null:
			_emit_inventory_changed()
			_set_feedback_message("第 %d 天清晨：复苏系统尚未就绪，世界树储水被吸收但没有结算复苏。" % day)
			return
		if not _can_apply_restoration_rule(absorbed_tree_water):
			_emit_inventory_changed()
			_set_feedback_message(_format_restoration_feedback(_get_insufficient_water_feedback(), absorbed_tree_water, "无"))
			return

		var first_revival: bool = _apply_restoration_rule_unlocks()
		var applied_reward_stacks: Array[ResourceStackDef] = []
		if first_revival:
			applied_reward_stacks = _get_restoration_reward_stacks()
			ResourceTransactionHelper.add_resource_stacks(_resource_bank, applied_reward_stacks)

		var rewards_text: String = ResourceTransactionHelper.format_resource_stacks(applied_reward_stacks, _resource_bank, _get_definition_db())
		var feedback_template: String = _get_repeat_success_feedback()
		if first_revival:
			feedback_template = _get_first_success_feedback()
		_emit_revival_state_changed()
		_set_feedback_message(_format_restoration_feedback(feedback_template, absorbed_tree_water, rewards_text))
		return

	_emit_inventory_changed()
	_set_feedback_message(_format_restoration_feedback(_get_insufficient_water_feedback(), 0, "无"))


# 返回复苏规则 ID；未配置时回退到根部地表首次复苏规则。
# 形参：无。
func _get_restoration_rule_id() -> StringName:
	if String(restoration_rule_id) == "":
		return GameIds.RESTORATION_RULE_ROOT_SURFACE_FIRST_REVIVAL
	return restoration_rule_id


# 判断当前夜晚吸收量是否满足复苏规则。
# 形参 absorbed_tree_water：夜晚实际吸收的世界树储水数量。
func _can_apply_restoration_rule(absorbed_tree_water: int) -> bool:
	if _restoration_rule_def == null:
		return absorbed_tree_water > 0
	if _restoration_rule_def.has_method("can_apply"):
		var raw_can_apply: Variant = _restoration_rule_def.call("can_apply", absorbed_tree_water)
		return bool(raw_can_apply)
	return absorbed_tree_water >= int(_restoration_rule_def.get("required_absorbed_tree_water"))


# 应用复苏规则里的解锁标记，并返回本次是否是首次复苏。
# 形参：无。
func _apply_restoration_rule_unlocks() -> bool:
	if _restoration_state == null:
		return false

	var current_state: Dictionary = _restoration_state.get_revival_state()
	var was_revived: bool = bool(current_state.get("revived", false))
	var next_revived: bool = was_revived
	var next_root_cellar_revealed: bool = bool(current_state.get("root_cellar_revealed", false))

	if _should_rule_revive_first_patch():
		next_revived = true
	if _should_rule_reveal_root_cellar():
		next_root_cellar_revealed = true

	_restoration_state.set_revival_state(next_revived, next_root_cellar_revealed)
	return not was_revived and next_revived


# 返回规则是否应标记首片土地复苏。
# 形参：无。
func _should_rule_revive_first_patch() -> bool:
	if _restoration_rule_def == null:
		return true
	return bool(_restoration_rule_def.get("revive_first_patch"))


# 返回规则是否应显现根下入口。
# 形参：无。
func _should_rule_reveal_root_cellar() -> bool:
	if _restoration_rule_def == null:
		return true
	return bool(_restoration_rule_def.get("reveal_root_cellar"))


# 返回本次首次复苏应发放的奖励资源数组。
# 形参：无。
func _get_restoration_reward_stacks() -> Array[ResourceStackDef]:
	if _restoration_rule_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_LIFE_SPROUTS, 1)
	if _restoration_rule_def.has_method("get_reward_stacks"):
		var raw_reward_stacks: Variant = _restoration_rule_def.call("get_reward_stacks")
		return _collect_resource_stack_defs(raw_reward_stacks)
	return _collect_resource_stack_defs(_restoration_rule_def.get("rewards"))


# 从 Variant 转成有效资源堆叠数组。
# 形参 raw_stacks：配置或规则方法返回的原始数组。
func _collect_resource_stack_defs(raw_stacks: Variant) -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	if not raw_stacks is Array:
		return valid_stacks

	for raw_stack in raw_stacks:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks

# 返回首次复苏成功反馈文本模板。
# 形参：无。
func _get_first_success_feedback() -> String:
	if _restoration_rule_def == null:
		return "第 {day} 天清晨：根须亮起，第一片土地复苏，并结出 {rewards}。"
	return str(_restoration_rule_def.get("first_success_feedback"))


# 返回重复吸收成功反馈文本模板。
# 形参：无。
func _get_repeat_success_feedback() -> String:
	if _restoration_rule_def == null:
		return "第 {day} 天清晨：世界树继续吸收淡水，复苏气息在根间流动。"
	return str(_restoration_rule_def.get("repeat_success_feedback"))


# 返回储水不足反馈文本模板。
# 形参：无。
func _get_insufficient_water_feedback() -> String:
	if _restoration_rule_def == null:
		return "第 {day} 天清晨：昨夜没有淡水被吸收，土地依旧干涸。"
	return str(_restoration_rule_def.get("insufficient_water_feedback"))


# 根据复苏规则格式化反馈文本。
# 形参 feedback_template：反馈模板；absorbed_tree_water：夜晚实际吸收量；rewards_text：已格式化的奖励文本。
func _format_restoration_feedback(feedback_template: String, absorbed_tree_water: int, rewards_text: String) -> String:
	if _restoration_rule_def != null and _restoration_rule_def.has_method("format_feedback"):
		var raw_message: Variant = _restoration_rule_def.call("format_feedback", feedback_template, day, absorbed_tree_water, rewards_text)
		return str(raw_message)

	var message: String = feedback_template
	message = message.replace("{day}", str(day))
	message = message.replace("{absorbed_tree_water}", str(absorbed_tree_water))
	message = message.replace("{rewards}", rewards_text)
	return message


# 全局时间服务天数变化时，同步本节点缓存并刷新 HUD。
# 形参 new_day：GameClockService 推送的新天数。
func _on_game_clock_day_changed(new_day: int) -> void:
	day = new_day
	_emit_inventory_changed()


# 资源银行数量变化时，转发给 HUD 使用。
# 形参 _polluted_water：污水数量；_clean_water：淡水数量；_tree_water：世界树储水数量；_life_sprouts：生命芽数量。
func _on_resource_bank_changed(_polluted_water: int, _clean_water: int, _tree_water: int, _life_sprouts: int) -> void:
	_emit_inventory_changed()


# 建筑状态变化时，转发给 HUD 使用。
# 形参 purification_basin_repaired：净化池废墟是否已经修复。
func _on_building_state_changed(purification_basin_repaired: bool) -> void:
	building_state_changed.emit(purification_basin_repaired)


# 复苏状态变化时，转发给 HUD 使用。
# 形参 revived：首片土地是否复苏；root_cellar_revealed：根下入口是否显现。
func _on_restoration_state_changed(revived: bool, root_cellar_revealed: bool) -> void:
	revival_state_changed.emit(revived, root_cellar_revealed)


# 推进一天；优先委托给 GameClockService，缺失时使用本地 day 回退。
# 形参：无。
func _advance_day() -> int:
	if _game_clock != null:
		day = _game_clock.advance_day(1)
		return day

	day += 1
	return day


# 设置当前天数；优先同步到 GameClockService，缺失时只更新本地缓存。
# 形参 new_day：希望设置的新天数。
func _set_current_day(new_day: int) -> void:
	var safe_day: int = new_day
	if safe_day < 1:
		safe_day = 1

	if _game_clock != null:
		_game_clock.set_day(safe_day)
	else:
		day = safe_day


# 查询净化池废墟是否已经修复。
# 形参：无。
func _is_purification_basin_repaired() -> bool:
	if _building_state == null:
		return false
	return _building_state.is_purification_basin_repaired()


# 发出当前资源和天数状态。
# 形参：无。
func _emit_inventory_changed() -> void:
	var inventory: Dictionary = get_inventory_state()
	inventory_changed.emit(
		int(inventory["day"]),
		int(inventory["polluted_water"]),
		int(inventory["clean_water"]),
		int(inventory["tree_water"]),
		int(inventory["life_sprouts"])
	)


# 发出当前复苏状态。
# 形参：无。
func _emit_revival_state_changed() -> void:
	var state: Dictionary = get_revival_state()
	revival_state_changed.emit(
		bool(state.get("revived", false)),
		bool(state.get("root_cellar_revealed", false))
	)


# 发出当前建筑修复状态。
# 形参：无。
func _emit_building_state_changed() -> void:
	building_state_changed.emit(_is_purification_basin_repaired())


# 设置反馈文本，同时同步到 FeedbackService 或 EventBus。
# 形参 message：本次交互或结算产生的中文反馈。
func _set_feedback_message(message: String) -> void:
	print("[水循环] %s" % message)
	feedback_message_changed.emit(message)

	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return

	var event_bus: Node = _get_event_bus()
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)


# 返回 DefinitionDb Autoload 节点；不存在时返回 null。
# 形参：无。
func _get_definition_db() -> Node:
	return get_node_or_null("/root/DefinitionDb")


# 返回 EventBus Autoload 节点；不存在时返回 null。
# 形参：无。
func _get_event_bus() -> Node:
	return get_node_or_null("/root/EventBus")
