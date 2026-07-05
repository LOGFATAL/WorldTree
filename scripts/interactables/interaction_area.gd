extends Area2D
class_name InteractionArea

# 通用交互点：只描述“这里可以被玩家触发”，具体玩法结果由上层系统根据交互 ID 分发。
# 正式交互物优先通过 InteractionDef 提供 ID、显示名和提示文本。

# 交互触发后发出；interaction_id 是行为类型 ID，interactor 是触发主体。
signal interacted(interaction_id: String, interactor: Node)

# 带实例 ID 的交互信号；未来建造出的多个同类交互物可以用 runtime_instance_id 区分。
signal interacted_with_instance(interaction_id: String, runtime_instance_id: String, interactor: Node)

# 带完整上下文的交互信号；新系统优先监听这个信号。
signal interacted_with_context(context: InteractionContext)

# 可选交互定义；正式交互物优先使用 Resource，方便集中管理 ID 和提示文本。
@export var interaction_def: InteractionDef = null

# 交互定义 ID；当 interaction_def 为空时，会优先用它从 DefinitionDb 查找定义。
@export var interaction_def_id: StringName = &""

# 交互点行为 ID fallback；当 interaction_def 和 interaction_def_id 都不可用时使用。
@export var interaction_id: StringName = &"interaction_area"

# 交互点显示名 fallback；当 interaction_def 为空时使用。
@export var display_name: String = "交互点"

# 玩家靠近时显示的提示文本 fallback；当 interaction_def 为空时使用。
@export_multiline var prompt_text: String = "按 E / Space 交互"

# 运行时实例 ID；建造系统生成多个同类物体时写入，例如 purifier_0007。
@export var runtime_instance_id: StringName = &""

# 是否允许当前交互点被触发；关闭后 can_interact() 会返回 false。
@export var enabled: bool = true


# 初始化交互点，把自身加入统一分组，并尝试从 DefinitionDb 自动补齐 InteractionDef。
# 形参：无。
func _ready() -> void:
	_resolve_interaction_def()
	add_to_group("interactables")


# 返回当前交互点的行为类型 ID。
# 形参：无。
func get_interaction_id() -> StringName:
	if interaction_def != null:
		return interaction_def.interaction_id
	if String(interaction_def_id) != "":
		return interaction_def_id
	return interaction_id


# 返回当前交互点的运行时实例 ID；没有显式配置时使用节点名兜底。
# 形参：无。
func get_runtime_instance_id() -> StringName:
	if String(runtime_instance_id) != "":
		return runtime_instance_id
	return StringName(name)


# 返回当前交互点显示名。
# 形参：无。
func get_display_name() -> String:
	if interaction_def != null:
		return interaction_def.display_name
	return display_name


# 判断指定主体当前是否可以触发这个交互点。
# 形参 _interactor：请求交互的主体节点；当前阶段暂未使用。
func can_interact(_interactor: Node) -> bool:
	if not enabled:
		return false
	if interaction_def != null:
		return interaction_def.enabled_by_default
	return true


# 返回 UI 或调试层可显示的交互提示文本。
# 形参：无。
func get_prompt_text() -> String:
	if interaction_def != null:
		return interaction_def.prompt_text
	return prompt_text


# 创建本次交互上下文，不触发实际交互。
# 形参 interactor：触发交互的主体节点，通常是 Player。
func create_interaction_context(interactor: Node) -> InteractionContext:
	return InteractionContext.from_values(get_interaction_id(), get_runtime_instance_id(), interactor, self)


# 执行交互，并向外发出普通信号、实例信号和上下文信号。
# 形参 interactor：触发交互的主体节点，通常是 Player。
func interact(interactor: Node) -> void:
	if not can_interact(interactor):
		return

	var context: InteractionContext = create_interaction_context(interactor)
	print("[交互] %s / %s triggered by %s" % [context.interaction_id, context.runtime_instance_id, interactor.name])
	interacted.emit(String(context.interaction_id), interactor)
	interacted_with_instance.emit(String(context.interaction_id), String(context.runtime_instance_id), interactor)
	interacted_with_context.emit(context)


# 从 DefinitionDb 自动解析 InteractionDef，避免未来每个动态交互物都手动拖 .tres。
# 形参：无。
func _resolve_interaction_def() -> void:
	if interaction_def != null:
		return

	var lookup_id: StringName = _get_interaction_def_lookup_id()
	if String(lookup_id) == "":
		return

	var definition_db: Node = get_node_or_null("/root/DefinitionDb")
	if definition_db == null or not definition_db.has_method("get_interaction_def"):
		return

	var raw_interaction_def: Variant = definition_db.call("get_interaction_def", lookup_id)
	interaction_def = raw_interaction_def as InteractionDef


# 返回用于查询 InteractionDef 的稳定 ID。
# 形参：无。
func _get_interaction_def_lookup_id() -> StringName:
	if String(interaction_def_id) != "":
		return interaction_def_id
	if String(interaction_id) != "" and interaction_id != &"interaction_area":
		return interaction_id
	return &""