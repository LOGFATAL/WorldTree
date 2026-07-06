extends Node2D

# 根部地表控制器：负责连接地图内玩家交互状态、运行时状态节点和主界面 UI。

# 玩家交互检测器路径；默认指向本场景内的 Player/InteractionDetector。
@export var player_interactor_path := NodePath("WorldObjects/Player/InteractionDetector")

# 水循环状态节点路径；当前用于库存和睡觉结算信号。
@export var water_loop_state_path := NodePath("WaterLoopState")

# 复苏状态节点路径；当前用于 HUD 复苏状态显示。
@export var restoration_state_path := NodePath("RestorationState")

# 规则状态提供器路径；当前用于 HUD 采集、净化、供水和世界树阶段规则显示。
@export var rule_state_provider_path := NodePath("RuleStateProvider")

# 世界树阶段状态节点路径；当前用于 HUD 阶段显示。
@export var world_tree_stage_state_path := NodePath("WorldTreeStageState")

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

# 已解析到的规则状态提供器；运行时由 rule_state_provider_path 查找得到。
var _rule_state_provider: RuleStateProvider = null

# 已解析到的世界树阶段状态节点。
var _world_tree_stage_state: Node = null

# 已解析到的交互提示 Label；运行时由 interaction_prompt_path 查找得到。
var _interaction_prompt: Label = null

# 已解析到的 HUD 节点；运行时由 hud_path 查找得到。
var _hud: Control = null

# 已解析到的反馈服务；运行时优先从 /root/FeedbackService 查找。
var _feedback_service: Node = null


# 场景就绪后查找节点，并连接交互提示和 HUD 更新信号。
# 形参：无。
func _ready() -> void:
	_resolve_nodes()
	_connect_player_interactor()
	_connect_water_loop_state()
	_connect_restoration_state()
	_connect_world_tree_stage_state()
	_connect_feedback_service()
	_push_initial_ui_state()


# 按导出的 NodePath 解析本控制器需要协调的节点。
# 形参：无。
func _resolve_nodes() -> void:
	_player_interactor = get_node_or_null(player_interactor_path) as Area2D
	_water_loop_state = get_node_or_null(water_loop_state_path)
	_restoration_state = get_node_or_null(restoration_state_path) as RestorationState
	_rule_state_provider = get_node_or_null(rule_state_provider_path) as RuleStateProvider
	_world_tree_stage_state = get_node_or_null(world_tree_stage_state_path)
	_interaction_prompt = get_node_or_null(interaction_prompt_path) as Label
	_hud = get_node_or_null(hud_path) as Control
	_feedback_service = get_node_or_null("/root/FeedbackService")

	if _player_interactor == null:
		push_warning("RootSurfaceController: player_interactor_path not found: %s" % player_interactor_path)
	if _water_loop_state == null:
		push_warning("RootSurfaceController: water_loop_state_path not found: %s" % water_loop_state_path)
	if _restoration_state == null:
		push_warning("RootSurfaceController: restoration_state_path not found: %s" % restoration_state_path)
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
	if _hud == null:
		return
	if _hud.has_method("update_inventory"):
		_hud.call("update_inventory", day, polluted_water, clean_water, tree_water, life_sprouts)


# 复苏状态变化时，刷新 HUD 的复苏状态文本。
# 形参 revived：首片土地是否复苏；root_cellar_revealed：根下入口是否显现。
func _on_revival_state_changed(revived: bool, root_cellar_revealed: bool) -> void:
	if _hud == null:
		return
	if _hud.has_method("update_revival_state"):
		_hud.call("update_revival_state", revived, root_cellar_revealed)


# 建筑状态变化时，刷新 HUD 的建筑状态文本，并同步当前规则显示。
# 形参 purification_basin_repaired：净化池废墟是否已经修复。
func _on_building_state_changed(purification_basin_repaired: bool) -> void:
	if _hud == null:
		return
	if _hud.has_method("update_building_state"):
		_hud.call("update_building_state", purification_basin_repaired)
	_push_rule_state_to_hud()


# 世界树阶段变化时，刷新 HUD 的阶段与规则显示。
# 形参 _stage_id：新阶段 ID；_stage_index：新阶段序号；_display_name：新阶段显示名。
func _on_world_tree_stage_changed(_stage_id: StringName, _stage_index: int, _display_name: String) -> void:
	_push_rule_state_to_hud()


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

	if _hud.has_method("update_world_tree_stage_state"):
		_hud.call("update_world_tree_stage_state", _rule_state_provider.get_world_tree_stage_state())

	if _hud.has_method("update_gathering_state"):
		_hud.call("update_gathering_state", _rule_state_provider.get_gathering_state())

	if _hud.has_method("update_purifier_state"):
		_hud.call("update_purifier_state", _rule_state_provider.get_purifier_state())

	if _hud.has_method("update_world_tree_feed_state"):
		_hud.call("update_world_tree_feed_state", _rule_state_provider.get_world_tree_feed_state())