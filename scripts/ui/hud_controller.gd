extends VBoxContainer
class_name HudController

# HUD 控制器：显示当前天数、核心水资源、生命芽、世界树阶段、复苏状态、建筑状态、规则状态和最新反馈。

# 资源状态标签路径；默认指向本场景的 ResourceLabel。
@export var resource_label_path: NodePath = NodePath("ResourceLabel")

# 世界树阶段标签路径；默认指向本场景的 StageLabel。
@export var stage_label_path: NodePath = NodePath("StageLabel")

# 当前目标标签路径；默认指向本场景的 GoalLabel。
@export var goal_label_path: NodePath = NodePath("GoalLabel")

# 复苏状态标签路径；默认指向本场景的 RevivalLabel。
@export var revival_label_path: NodePath = NodePath("RevivalLabel")

# 建筑状态标签路径；默认指向本场景的 BuildingLabel。
@export var building_label_path: NodePath = NodePath("BuildingLabel")

# 当前规则标签路径；默认指向本场景的 RuleLabel。
@export var rule_label_path: NodePath = NodePath("RuleLabel")

# 反馈文本标签路径；默认指向本场景的 FeedbackLabel。
@export var feedback_label_path: NodePath = NodePath("FeedbackLabel")

# 已解析到的资源状态标签。
var _resource_label: Label = null

# 已解析到的世界树阶段标签。
var _stage_label: Label = null

# 已解析到的当前目标标签。
var _goal_label: Label = null

# 已解析到的复苏状态标签。
var _revival_label: Label = null

# 已解析到的建筑状态标签。
var _building_label: Label = null

# 已解析到的当前规则标签。
var _rule_label: Label = null

# 已解析到的反馈文本标签。
var _feedback_label: Label = null

# 最近一次采集规则状态快照。
var _gathering_state: Dictionary = {}

# 最近一次净化器状态快照。
var _purifier_state: Dictionary = {}

# 最近一次世界树供水状态快照。
var _world_tree_feed_state: Dictionary = {}


# 场景就绪后解析子标签，并写入默认显示内容。
# 形参：无。
func _ready() -> void:
	_resource_label = get_node_or_null(resource_label_path) as Label
	_stage_label = get_node_or_null(stage_label_path) as Label
	_goal_label = get_node_or_null(goal_label_path) as Label
	_revival_label = get_node_or_null(revival_label_path) as Label
	_building_label = get_node_or_null(building_label_path) as Label
	_rule_label = get_node_or_null(rule_label_path) as Label
	_feedback_label = get_node_or_null(feedback_label_path) as Label

	update_inventory(1, 0, 0, 0, 0)
	update_world_tree_stage_state({})
	update_current_goal({
		"title": "采集污染水",
		"description": "从附近污水池取得第一份污染水。",
	})
	update_revival_state(false, false)
	update_building_state(false)
	_update_rule_label()
	update_feedback_message("目标：污水池 -> 净化器 -> 世界树 -> 树屋睡觉 -> 修复净化池废墟")


# 更新天数和资源显示。
# 形参 day：当前天数；polluted_water：污水数量；clean_water：淡水数量；tree_water：世界树储水数量；life_sprouts：生命芽数量。
func update_inventory(day: int, polluted_water: int, clean_water: int, tree_water: int, life_sprouts: int) -> void:
	if _resource_label == null:
		return
	_resource_label.text = "第 %d 天  污水：%d  淡水：%d  世界树储水：%d  生命芽：%d" % [
		day,
		polluted_water,
		clean_water,
		tree_water,
		life_sprouts,
	]



# 更新世界树阶段显示。
# 形参 world_tree_stage_state：由 RuleStateProvider.get_world_tree_stage_state() 提供的阶段快照。
func update_world_tree_stage_state(world_tree_stage_state: Dictionary) -> void:
	if _stage_label == null:
		return

	var current_stage: Dictionary = _get_dictionary(world_tree_stage_state, "current_stage")
	if current_stage.is_empty():
		_stage_label.text = "世界树阶段：未配置"
		return

	var stage_index: int = int(current_stage.get("stage_index", 1))
	var stage_name: String = str(current_stage.get("display_name", "未知阶段"))
	var has_next_stage: bool = bool(world_tree_stage_state.get("has_next_stage", false))
	if not has_next_stage:
		_stage_label.text = "世界树阶段：%d级 %s  |  当前切片最高阶段" % [stage_index, stage_name]
		return

	var next_stage: Dictionary = _get_dictionary(world_tree_stage_state, "next_stage")
	var next_name: String = str(next_stage.get("display_name", "下一阶段"))
	var costs: Array = RuleTextFormatter.get_stack_array(next_stage, "advance_costs")
	var costs_text: String = RuleTextFormatter.format_stack_array(costs)
	_stage_label.text = "世界树阶段：%d级 %s  |  下一阶段：%s（需要：%s）" % [
		stage_index,
		stage_name,
		next_name,
		costs_text,
	]


# 更新当前目标显示。
# 形参 goal_state：由 RootSurfaceController 推导出的目标状态，包含 title 和 description。
func update_current_goal(goal_state: Dictionary) -> void:
	if _goal_label == null:
		return
	var title: String = str(goal_state.get("title", "确认当前目标"))
	var description: String = str(goal_state.get("description", "继续推进世界树根部的复苏。"))
	_goal_label.text = "当前目标：%s\n%s" % [title, description]

# 更新复苏和根下入口状态显示。
# 形参 revived：首片土地是否复苏；root_cellar_revealed：根下入口是否打开。
func update_revival_state(revived: bool, root_cellar_revealed: bool) -> void:
	if _revival_label == null:
		return

	var revived_text: String = "未复苏"
	if revived:
		revived_text = "已复苏"

	var cellar_text: String = "未打开"
	if root_cellar_revealed:
		cellar_text = "已打开"

	_revival_label.text = "复苏：%s  根下入口：%s" % [revived_text, cellar_text]


# 更新第一座建筑修复状态显示。
# 形参 purification_basin_repaired：净化池废墟是否已经修复。
func update_building_state(purification_basin_repaired: bool) -> void:
	if _building_label == null:
		return

	var basin_text: String = "未修复"
	if purification_basin_repaired:
		basin_text = "已修复"

	_building_label.text = "净化池：%s" % basin_text


# 更新采集规则显示数据。
# 形参 gathering_state：由 RuleStateProvider.get_gathering_state() 提供的采集规则快照。
func update_gathering_state(gathering_state: Dictionary) -> void:
	_gathering_state = gathering_state
	_update_rule_label()


# 更新净化器规则显示数据。
# 形参 purifier_state：由 RuleStateProvider.get_purifier_state() 提供的净化器状态快照。
func update_purifier_state(purifier_state: Dictionary) -> void:
	_purifier_state = purifier_state
	_update_rule_label()


# 更新世界树供水规则显示数据。
# 形参 world_tree_feed_state：由 RuleStateProvider.get_world_tree_feed_state() 提供的供水规则快照。
func update_world_tree_feed_state(world_tree_feed_state: Dictionary) -> void:
	_world_tree_feed_state = world_tree_feed_state
	_update_rule_label()


# 更新最新反馈文本。
# 形参 message：水循环状态或交互系统产生的中文反馈。
func update_feedback_message(message: String) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = message



# 从字典中安全读取子字典。
# 形参 source：来源字典；key：要读取的字段名。
func _get_dictionary(source: Dictionary, key: String) -> Dictionary:
	var raw_value: Variant = source.get(key, {})
	if raw_value is Dictionary:
		return raw_value as Dictionary
	return {}

# 刷新当前规则标签，把采集、净化和供水的配置拼成一行。
# 形参：无。
func _update_rule_label() -> void:
	if _rule_label == null:
		return

	var gathering_text: String = RuleTextFormatter.format_named_output_rule(_gathering_state, "采集")
	var purifier_text: String = RuleTextFormatter.format_conversion_rule(_purifier_state, "净化")
	var feed_text: String = RuleTextFormatter.format_conversion_rule(_world_tree_feed_state, "供水")
	_rule_label.text = "%s  |  %s  |  %s" % [gathering_text, purifier_text, feed_text]
