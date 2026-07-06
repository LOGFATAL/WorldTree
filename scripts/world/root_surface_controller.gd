extends Node2D

# 根部地表控制器：负责连接地图内玩家交互状态、运行时状态节点和主界面 UI。

# 玩家交互检测器路径；默认指向本场景内的 Player/InteractionDetector。
@export var player_interactor_path := NodePath("WorldObjects/Player/InteractionDetector")

# 水循环状态节点路径；当前用于库存和睡觉结算信号。
@export var water_loop_state_path := NodePath("WaterLoopState")

# 复苏状态节点路径；当前用于 HUD 复苏状态显示。
@export var restoration_state_path := NodePath("RestorationState")

# 建筑状态节点路径；当前用于存档注册、目标判断和 HUD 更新。
@export var building_state_path := NodePath("BuildingState")

# 净化器运行时状态节点路径；当前用于存档注册和目标规则刷新。
@export var purifier_runtime_state_path := NodePath("PurifierRuntimeState")

# 规则状态提供器路径；当前用于 HUD 采集、净化、供水和世界树阶段规则显示。
@export var rule_state_provider_path := NodePath("RuleStateProvider")

# 世界树阶段状态节点路径；当前用于 HUD 阶段显示。
@export var world_tree_stage_state_path := NodePath("WorldTreeStageState")

# 嫩枝小人占位节点路径；条件满足后显示，缺失时不会阻塞场景运行。
@export var twigling_placeholder_path := NodePath("Actors/TwiglingPlaceholder")

# 交互提示 UI 路径；RootSurface 被挂在 Main/WorldRoot 下，因此默认向上找到 UiRoot。
@export var interaction_prompt_path := NodePath("../../UiRoot/InteractionPrompt")

# HUD 路径；RootSurface 被挂在 Main/WorldRoot 下，因此默认向上找到 UiRoot。
@export var hud_path := NodePath("../../UiRoot/Hud")

# 已解析到的玩家交互检测器节点；运行时由 player_interactor_path 查找得到。
var _player_interactor: Area2D = null

# 已解析到的水循环状态节点；运行时由 water_loop_state_path 查找得到。
var _water_loop_state: Node = null

# 已解析到的复苏状态节点；运行时由 restoration_state_path 查找得到。
var _restoration_state: RestorationState = null

# 已解析到的建筑状态节点。
var _building_state: BuildingState = null

# 已解析到的净化器运行时状态节点。
var _purifier_runtime_state: PurifierRuntimeState = null

# 已解析到的规则状态提供器；运行时由 rule_state_provider_path 查找得到。
var _rule_state_provider: RuleStateProvider = null

# 已解析到的世界树阶段状态节点。
var _world_tree_stage_state: Node = null

# 已解析到的嫩枝小人占位节点。
var _twigling_placeholder: Node2D = null

# 已解析到的交互提示 Label；运行时由 interaction_prompt_path 查找得到。
var _interaction_prompt: Label = null

# 已解析到的 HUD 节点；运行时由 hud_path 查找得到。
var _hud: Control = null

# 已解析到的反馈服务；运行时优先从 /root/FeedbackService 查找。
var _feedback_service: Node = null

# 已解析到的存档服务；运行时优先从 /root/SaveService 查找。
var _save_service: Node = null

# 最近一次资源和天数快照，用于目标面板判断。
var _latest_inventory: Dictionary = {
	"day": 1,
	"polluted_water": 0,
	"clean_water": 0,
	"tree_water": 0,
	"life_sprouts": 0,
}

# 最近一次复苏状态快照，用于目标面板和嫩枝小人显示。
var _latest_revival_state: Dictionary = {
	"revived": false,
	"root_cellar_revealed": false,
}

# 最近一次建筑状态快照，用于目标面板判断。
var _latest_building_state: Dictionary = {
	"purification_basin_repaired": false,
}

# 最近一次世界树阶段状态快照，用于目标面板判断。
var _latest_world_tree_stage_state: Dictionary = {}


# 场景就绪后查找节点，并连接交互提示和 HUD 更新信号。
# 形参：无。
func _ready() -> void:
	_resolve_nodes()
	_connect_player_interactor()
	_connect_water_loop_state()
	_connect_restoration_state()
	_connect_building_state()
	_connect_purifier_runtime_state()
	_connect_world_tree_stage_state()
	_connect_feedback_service()
	_connect_save_service()
	_register_save_state_nodes()
	_push_initial_ui_state()


# 离开场景树时注销当前地图注册到 SaveService 的局部状态节点。
# 形参：无。
func _exit_tree() -> void:
	_unregister_save_state_nodes()


# 处理正式生产阶段的最小存档快捷入口。
# 形参 event：Godot 输入事件。
func _unhandled_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if _save_service == null:
		return

	match key_event.keycode:
		KEY_F5:
			if _save_service.has_method("save_game"):
				_save_service.call("save_game")
		KEY_F9:
			if _save_service.has_method("load_game"):
				_save_service.call("load_game")
		KEY_F6:
			if _save_service.has_method("start_new_game"):
				_save_service.call("start_new_game")


# 按导出的 NodePath 解析本控制器需要协调的节点。
# 形参：无。
func _resolve_nodes() -> void:
	_player_interactor = get_node_or_null(player_interactor_path) as Area2D
	_water_loop_state = get_node_or_null(water_loop_state_path)
	_restoration_state = get_node_or_null(restoration_state_path) as RestorationState
	_building_state = get_node_or_null(building_state_path) as BuildingState
	_purifier_runtime_state = get_node_or_null(purifier_runtime_state_path) as PurifierRuntimeState
	_rule_state_provider = get_node_or_null(rule_state_provider_path) as RuleStateProvider
	_world_tree_stage_state = get_node_or_null(world_tree_stage_state_path)
	_twigling_placeholder = get_node_or_null(twigling_placeholder_path) as Node2D
	_interaction_prompt = get_node_or_null(interaction_prompt_path) as Label
	_hud = get_node_or_null(hud_path) as Control
	_feedback_service = get_node_or_null("/root/FeedbackService")
	_save_service = get_node_or_null("/root/SaveService")

	if _player_interactor == null:
		push_warning("RootSurfaceController: player_interactor_path not found: %s" % player_interactor_path)
	if _water_loop_state == null:
		push_warning("RootSurfaceController: water_loop_state_path not found: %s" % water_loop_state_path)
	if _restoration_state == null:
		push_warning("RootSurfaceController: restoration_state_path not found: %s" % restoration_state_path)
	if _building_state == null:
		push_warning("RootSurfaceController: building_state_path not found: %s" % building_state_path)
	if _purifier_runtime_state == null:
		push_warning("RootSurfaceController: purifier_runtime_state_path not found: %s" % purifier_runtime_state_path)
	if _rule_state_provider == null:
		push_warning("RootSurfaceController: rule_state_provider_path not found: %s" % rule_state_provider_path)
	if _world_tree_stage_state == null:
		push_warning("RootSurfaceController: world_tree_stage_state_path not found: %s" % world_tree_stage_state_path)
	if _interaction_prompt == null:
		push_warning("RootSurfaceController: interaction_prompt_path not found: %s" % interaction_prompt_path)
	if _hud == null:
		push_warning("RootSurfaceController: hud_path not found: %s" % hud_path)


# 连接玩家交互检测器的当前目标变化信号到提示 UI。
# 形参：无。
func _connect_player_interactor() -> void:
	if _player_interactor == null:
		return
	if _player_interactor.has_signal("active_interactable_changed"):
		_player_interactor.connect("active_interactable_changed", Callable(self, "_on_active_interactable_changed"))


# 连接水循环状态信号到 HUD。
# 形参：无。
func _connect_water_loop_state() -> void:
	if _water_loop_state == null:
		return
	_connect_signal_if_exists(_water_loop_state, "inventory_changed", "_on_inventory_changed")
	_connect_signal_if_exists(_water_loop_state, "building_state_changed", "_on_building_state_changed")
	_connect_signal_if_exists(_water_loop_state, "feedback_message_changed", "_on_feedback_message_changed")


# 连接复苏状态信号到 HUD。
# 形参：无。
func _connect_restoration_state() -> void:
	if _restoration_state == null:
		return
	_connect_signal_if_exists(_restoration_state, "revival_state_changed", "_on_revival_state_changed")


# 连接建筑状态信号到 HUD 和目标面板。
# 形参：无。
func _connect_building_state() -> void:
	if _building_state == null:
		return
	_connect_signal_if_exists(_building_state, "building_state_changed", "_on_building_state_changed")


# 连接净化器等级变化信号，用于刷新规则和目标面板。
# 形参：无。
func _connect_purifier_runtime_state() -> void:
	if _purifier_runtime_state == null:
		return
	_connect_signal_if_exists(_purifier_runtime_state, "purifier_level_changed", "_on_purifier_level_changed")


# 连接世界树阶段状态信号到 HUD。
# 形参：无。
func _connect_world_tree_stage_state() -> void:
	if _world_tree_stage_state == null:
		return
	_connect_signal_if_exists(_world_tree_stage_state, "world_tree_stage_changed", "_on_world_tree_stage_changed")


# 连接全局反馈服务；拆出去的执行器会通过它推送反馈文本。
# 形参：无。
func _connect_feedback_service() -> void:
	if _feedback_service == null:
		return
	_connect_signal_if_exists(_feedback_service, "feedback_message_changed", "_on_feedback_message_changed")


# 连接存档服务信号，读档或新游戏后刷新当前 UI。
# 形参：无。
func _connect_save_service() -> void:
	if _save_service == null:
		return
	_connect_signal_if_exists(_save_service, "load_completed", "_on_save_service_state_changed")
	_connect_signal_if_exists(_save_service, "new_game_started", "_on_save_service_new_game_started")


# 把当前地图局部状态注册给 SaveService。
# 形参：无。
func _register_save_state_nodes() -> void:
	if _save_service == null or not _save_service.has_method("register_state_node"):
		return
	_register_save_state_node(&"water_loop", _water_loop_state)
	_register_save_state_node(&"restoration", _restoration_state)
	_register_save_state_node(&"building", _building_state)
	_register_save_state_node(&"purifier", _purifier_runtime_state)
	_register_save_state_node(&"world_tree_stage", _world_tree_stage_state)


# 从 SaveService 注销当前地图局部状态。
# 形参：无。
func _unregister_save_state_nodes() -> void:
	if _save_service == null or not _save_service.has_method("unregister_state_node"):
		return
	_unregister_save_state_node(&"water_loop", _water_loop_state)
	_unregister_save_state_node(&"restoration", _restoration_state)
	_unregister_save_state_node(&"building", _building_state)
	_unregister_save_state_node(&"purifier", _purifier_runtime_state)
	_unregister_save_state_node(&"world_tree_stage", _world_tree_stage_state)


# 注册单个存档状态节点。
# 形参 state_key：存档键；state_node：要注册的状态节点。
func _register_save_state_node(state_key: StringName, state_node: Node) -> void:
	if state_node != null:
		_save_service.call("register_state_node", state_key, state_node)


# 注销单个存档状态节点。
# 形参 state_key：存档键；state_node：要注销的状态节点。
func _unregister_save_state_node(state_key: StringName, state_node: Node) -> void:
	if state_node != null:
		_save_service.call("unregister_state_node", state_key, state_node)


# 在场景启动时主动推一次当前 UI 状态，避免 UI 等到第一次信号后才刷新。
# 形参：无。
func _push_initial_ui_state() -> void:
	if _player_interactor != null and _player_interactor.has_method("get_active_interactable"):
		var active_interactable: Area2D = _player_interactor.call("get_active_interactable") as Area2D
		_on_active_interactable_changed(active_interactable)

	if _water_loop_state != null and _water_loop_state.has_method("get_inventory_state"):
		var inventory: Dictionary = _water_loop_state.call("get_inventory_state")
		_on_inventory_changed(
			int(inventory.get("day", 1)),
			int(inventory.get("polluted_water", 0)),
			int(inventory.get("clean_water", 0)),
			int(inventory.get("tree_water", 0)),
			int(inventory.get("life_sprouts", 0))
		)

	if _restoration_state != null:
		var revival_state: Dictionary = _restoration_state.get_revival_state()
		_on_revival_state_changed(
			bool(revival_state.get("revived", false)),
			bool(revival_state.get("root_cellar_revealed", false))
		)

	if _water_loop_state != null and _water_loop_state.has_method("get_building_state"):
		var building_state: Dictionary = _water_loop_state.call("get_building_state")
		_on_building_state_changed(bool(building_state.get("purification_basin_repaired", false)))

	_push_rule_state_to_hud()
	_update_twigling_visibility()
	_push_current_goal_to_hud()


# 安全连接指定节点上的信号，避免重复连接和缺失信号导致报错。
# 形参 source：信号来源节点；signal_name：信号名；method_name：当前控制器上的回调函数名。
func _connect_signal_if_exists(source: Node, signal_name: StringName, method_name: StringName) -> void:
	if not source.has_signal(signal_name):
		return

	var callable := Callable(self, method_name)
	if not source.is_connected(signal_name, callable):
		source.connect(signal_name, callable)


# 玩家当前优先交互目标变化时，刷新提示 UI。
# 形参 interactable：新的优先交互目标；为 null 时隐藏提示。
func _on_active_interactable_changed(interactable: Area2D) -> void:
	if _interaction_prompt == null:
		return
	if _interaction_prompt.has_method("show_interactable"):
		_interaction_prompt.call("show_interactable", interactable)


# 水循环库存变化时，刷新 HUD 的资源状态。
# 形参 day：当前天数；polluted_water：污水数量；clean_water：淡水数量；tree_water：世界树储水数量；life_sprouts：生命芽数量。
func _on_inventory_changed(day: int, polluted_water: int, clean_water: int, tree_water: int, life_sprouts: int) -> void:
	_latest_inventory = {
		"day": day,
		"polluted_water": polluted_water,
		"clean_water": clean_water,
		"tree_water": tree_water,
		"life_sprouts": life_sprouts,
	}
	if _hud == null:
		return
	if _hud.has_method("update_inventory"):
		_hud.call("update_inventory", day, polluted_water, clean_water, tree_water, life_sprouts)
	_push_current_goal_to_hud()


# 复苏状态变化时，刷新 HUD 的复苏状态文本。
# 形参 revived：首片土地是否复苏；root_cellar_revealed：根下入口是否显现。
func _on_revival_state_changed(revived: bool, root_cellar_revealed: bool) -> void:
	_latest_revival_state = {
		"revived": revived,
		"root_cellar_revealed": root_cellar_revealed,
	}
	_update_twigling_visibility()
	if _hud == null:
		return
	if _hud.has_method("update_revival_state"):
		_hud.call("update_revival_state", revived, root_cellar_revealed)
	_push_current_goal_to_hud()


# 建筑状态变化时，刷新 HUD 的建筑状态文本，并同步当前规则显示。
# 形参 purification_basin_repaired：净化池废墟是否已经修复。
func _on_building_state_changed(purification_basin_repaired: bool) -> void:
	_latest_building_state = {
		"purification_basin_repaired": purification_basin_repaired,
	}
	if _hud == null:
		return
	if _hud.has_method("update_building_state"):
		_hud.call("update_building_state", purification_basin_repaired)
	_push_rule_state_to_hud()
	_push_current_goal_to_hud()


# 世界树阶段变化时，刷新 HUD 的阶段与规则显示。
# 形参 _stage_id：新阶段 ID；_stage_index：新阶段序号；_display_name：新阶段显示名。
func _on_world_tree_stage_changed(_stage_id: StringName, _stage_index: int, _display_name: String) -> void:
	_push_rule_state_to_hud()
	_push_current_goal_to_hud()


# 净化器等级变化时，刷新规则和目标显示。
# 形参 _purifier_id：净化器类型 ID；_level：新等级。
func _on_purifier_level_changed(_purifier_id: StringName, _level: int) -> void:
	_push_rule_state_to_hud()
	_push_current_goal_to_hud()


# SaveService 读档完成后，重新推送 UI 状态。
# 形参 _path：刚读取的存档路径。
func _on_save_service_state_changed(_path: String) -> void:
	_push_initial_ui_state()


# SaveService 新游戏完成后，重新推送 UI 状态。
# 形参：无。
func _on_save_service_new_game_started() -> void:
	_push_initial_ui_state()


# 水循环反馈文本变化时，刷新 HUD 的反馈行。
# 形参 message：最新中文反馈文本。
func _on_feedback_message_changed(message: String) -> void:
	if _hud == null:
		return
	if _hud.has_method("update_feedback_message"):
		_hud.call("update_feedback_message", message)


# 把当前采集、净化器、供水规则和世界树阶段状态推给 HUD。
# 形参：无。
func _push_rule_state_to_hud() -> void:
	if _hud == null or _rule_state_provider == null:
		return

	_latest_world_tree_stage_state = _rule_state_provider.get_world_tree_stage_state()
	if _hud.has_method("update_world_tree_stage_state"):
		_hud.call("update_world_tree_stage_state", _latest_world_tree_stage_state)

	if _hud.has_method("update_gathering_state"):
		_hud.call("update_gathering_state", _rule_state_provider.get_gathering_state())

	if _hud.has_method("update_purifier_state"):
		_hud.call("update_purifier_state", _rule_state_provider.get_purifier_state())

	if _hud.has_method("update_world_tree_feed_state"):
		_hud.call("update_world_tree_feed_state", _rule_state_provider.get_world_tree_feed_state())
	_push_current_goal_to_hud()


# 根据当前状态刷新目标面板。
# 形参：无。
func _push_current_goal_to_hud() -> void:
	if _hud == null or not _hud.has_method("update_current_goal"):
		return
	_hud.call("update_current_goal", _build_current_goal_state())


# 根据资源、复苏、建筑和世界树阶段推导当前目标。
# 形参：无。
func _build_current_goal_state() -> Dictionary:
	var polluted_water: int = int(_latest_inventory.get("polluted_water", 0))
	var clean_water: int = int(_latest_inventory.get("clean_water", 0))
	var tree_water: int = int(_latest_inventory.get("tree_water", 0))
	var life_sprouts: int = int(_latest_inventory.get("life_sprouts", 0))
	var revived: bool = bool(_latest_revival_state.get("revived", false))
	var basin_repaired: bool = bool(_latest_building_state.get("purification_basin_repaired", false))

	if not revived:
		if tree_water > 0:
			return _make_goal_state("回树屋休息", "让世界树在夜晚吸收今日储水，唤醒第一片土地。")
		if clean_water > 0:
			return _make_goal_state("向世界树根心供水", "把淡水交给世界树，准备夜晚复苏结算。")
		if polluted_water > 0:
			return _make_goal_state("使用简易净化器", "把污染水净化成可供世界树吸收的淡水。")
		return _make_goal_state("采集污染水", "从附近污水池取得第一份污染水。")

	if not basin_repaired:
		if life_sprouts > 0:
			return _make_goal_state("修复净化池废墟", "使用生命芽修复第一座设施，提升净化效率。")
		return _make_goal_state("确认复苏奖励", "首片土地已经复苏，检查生命芽并准备修复废墟。")

	if _has_next_world_tree_stage():
		if _can_afford_next_world_tree_stage():
			return _make_goal_state("推进世界树阶段", "根须已准备好进入下一阶段。")
		return _make_goal_state("准备阶段推进资源", "继续净化淡水，为世界树下一阶段积累资源。")

	return _make_goal_state("第一切片目标完成", "核心复苏闭环、建筑修复和世界树阶段目标已完成。")


# 创建目标面板状态字典。
# 形参 title：目标标题；description：目标说明。
func _make_goal_state(title: String, description: String) -> Dictionary:
	return {
		"title": title,
		"description": description,
	}


# 判断当前世界树是否还有下一阶段。
# 形参：无。
func _has_next_world_tree_stage() -> bool:
	return bool(_latest_world_tree_stage_state.get("has_next_stage", false))


# 判断当前资源是否足够推进下一世界树阶段。
# 形参：无。
func _can_afford_next_world_tree_stage() -> bool:
	var next_stage: Dictionary = _get_dictionary(_latest_world_tree_stage_state, "next_stage")
	var raw_costs: Variant = next_stage.get("advance_costs", [])
	if not raw_costs is Array:
		return true
	for raw_cost in raw_costs:
		if not raw_cost is Dictionary:
			continue
		var cost: Dictionary = raw_cost as Dictionary
		var resource_id: String = str(cost.get("resource_id", ""))
		var amount: int = int(cost.get("amount", 0))
		if amount <= 0:
			continue
		if _get_inventory_amount(resource_id) < amount:
			return false
	return true


# 从最近库存快照中读取指定资源数量。
# 形参 resource_id：资源稳定 ID 字符串。
func _get_inventory_amount(resource_id: String) -> int:
	if resource_id == String(GameIds.RESOURCE_POLLUTED_WATER):
		return int(_latest_inventory.get("polluted_water", 0))
	if resource_id == String(GameIds.RESOURCE_CLEAN_WATER):
		return int(_latest_inventory.get("clean_water", 0))
	if resource_id == String(GameIds.RESOURCE_TREE_WATER):
		return int(_latest_inventory.get("tree_water", 0))
	if resource_id == String(GameIds.RESOURCE_LIFE_SPROUTS):
		return int(_latest_inventory.get("life_sprouts", 0))
	return 0


# 根据复苏状态控制嫩枝小人占位显示。
# 形参：无。
func _update_twigling_visibility() -> void:
	if _twigling_placeholder == null:
		return
	var revived: bool = bool(_latest_revival_state.get("revived", false))
	_twigling_placeholder.visible = revived
	if revived:
		_twigling_placeholder.process_mode = Node.PROCESS_MODE_INHERIT
	else:
		_twigling_placeholder.process_mode = Node.PROCESS_MODE_DISABLED


# 从字典中安全读取子字典。
# 形参 source：来源字典；key：要读取的字段名。
func _get_dictionary(source: Dictionary, key: String) -> Dictionary:
	var raw_value: Variant = source.get(key, {})
	if raw_value is Dictionary:
		return raw_value as Dictionary
	return {}
