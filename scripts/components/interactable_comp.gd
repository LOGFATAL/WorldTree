extends Area2D
class_name InteractableComp

# 场景中的交互区域组件。
# 它负责收集对象身份和交互指令，并创建 InteractionCtx。

# 交互区域接受请求的触发方式。
enum ActivationMode {
	# 进入玩家候选列表，通过 E 和 PRIMARY 触发。
	MANUAL,

	# 不进入手动候选，CharacterBody2D 进入时通过 AUTO 触发。
	AUTO_BODY_ENTER,
}

# 交互区域的可用性或展示所依赖的来源状态变化时发出。
signal interaction_state_changed()

# 当前交互区域所属的对象身份组件。
@export var source_comp: InteractionSourceComp = null

# 当前交互区域在设施中的位置，例如 main、input 或 output。
@export var slot: StringName = &"main"

# 当前交互区域是否允许被玩家使用。
@export var enabled: bool = true:
	set(value):
		if enabled == value:
			return
		enabled = value
		interaction_state_changed.emit()

# 当前交互区域的触发方式。
@export var activation_mode: ActivationMode = ActivationMode.MANUAL

# 当前交互动作交给 Handler 使用的明确目标，具体类型由动作决定。
# OPEN 当前关联 FacilityUiComp；不需要额外目标的动作可以留空。
@export var action_target: Node = null

# 是否已有一次自动交互等待在物理回调结束后提交。
var _auto_request_pending: bool = false

# 本次等待提交自动交互的玩家。
var _pending_auto_actor: PlayerCtrl = null

# 当前来源组件是否仍处于场景树生命周期内。
var _source_available: bool = false


# 节点进入场景树后检查必要的场景引用。
# 形参：无。
func _ready() -> void:
	if source_comp == null:
		enabled = false
		GameLog.error(GameLog.INTERACTION, "交互区域没有关联来源组件。", {
			"area": name,
			"owner": get_parent().name,
		})
		return

	if slot.is_empty():
		enabled = false
		GameLog.error(GameLog.INTERACTION, "交互区域没有配置 slot。", {
			"area": name,
			"object_id": source_comp.get_interaction_object_id(),
		})

	_source_available = source_comp.is_inside_tree()
	source_comp.interaction_state_changed.connect(_on_source_state_changed)
	source_comp.tree_exiting.connect(_on_source_tree_exiting)

	if activation_mode == ActivationMode.AUTO_BODY_ENTER:
		body_entered.connect(_on_body_entered)


# 交互区域先于来源组件退出时，断开来源生命周期信号。
# 形参：无。
func _exit_tree() -> void:
	if not is_instance_valid(source_comp):
		return
	if source_comp.interaction_state_changed.is_connected(_on_source_state_changed):
		source_comp.interaction_state_changed.disconnect(_on_source_state_changed)
	if source_comp.tree_exiting.is_connected(_on_source_tree_exiting):
		source_comp.tree_exiting.disconnect(_on_source_tree_exiting)


# 判断指定对象当前是否可以使用这个交互区域。
# actor：准备发起交互的对象，通常是 Player。
func can_interact(actor: Node) -> bool:
	if not enabled or not _source_available:
		return false
	return is_instance_valid(source_comp) and source_comp.can_actor_interact(actor)


# 判断当前区域是否应该进入玩家的手动交互候选列表。
# 形参：无。
func is_manual_activation() -> bool:
	return activation_mode == ActivationMode.MANUAL


# 返回当前交互区域默认主指令的提示文本。形参：无。
func get_prompt_text() -> String:
	if not is_manual_activation():
		return ""
	if not _source_available or not is_instance_valid(source_comp) or not source_comp.is_interaction_source_valid():
		return ""

	var info := ConfigDb.interaction.get_interact_info(source_comp.get_interaction_object_kind(), source_comp.get_interaction_object_id(), slot, GlobalConfig.InteractCmd.PRIMARY)
	return info.prompt if info != null else ""


# 执行当前交互区域的默认主交互。
# actor：发起交互的对象，通常是 Player。
func interact(actor: Node) -> void:
	if not is_manual_activation():
		return
	request_interaction(actor, GlobalConfig.InteractCmd.PRIMARY)


# CharacterBody2D 进入自动区域时登记一次延迟 AUTO 请求。
# body：刚进入当前区域的物理对象；正式旅行当前只接受 PlayerCtrl。
func _on_body_entered(body: Node2D) -> void:
	if activation_mode != ActivationMode.AUTO_BODY_ENTER:
		return

	var actor := body as PlayerCtrl
	if actor == null or _auto_request_pending:
		return

	_auto_request_pending = true
	_pending_auto_actor = actor
	call_deferred(&"_commit_pending_auto_interaction")


# 在物理信号结束后重新验证并提交待处理的自动交互。
# 形参：无。
func _commit_pending_auto_interaction() -> void:
	var actor := _pending_auto_actor
	_auto_request_pending = false
	_pending_auto_actor = null

	if activation_mode != ActivationMode.AUTO_BODY_ENTER or not enabled:
		return
	if not is_instance_valid(actor) or not is_inside_tree():
		return
	if not overlaps_body(actor):
		return
	if not can_interact(actor):
		return

	request_interaction(actor, GlobalConfig.InteractCmd.AUTO)


# 来源状态变化后通知交互选择与界面重新读取当前路由状态。
func _on_source_state_changed() -> void:
	interaction_state_changed.emit()


# 来源组件离开场景树时立即使当前交互区域失效。
# 形参：无。
func _on_source_tree_exiting() -> void:
	_source_available = false
	interaction_state_changed.emit()


# 对指定指令执行无副作用预检，供交互提示 UI 查询失败原因。
# actor：准备发起交互的对象，通常是 Player。
# cmd：准备检查的 InteractCmd 枚举值。
func check_interaction(actor: Node, cmd: int = GlobalConfig.InteractCmd.PRIMARY) -> SystemResult:
	if not can_interact(actor):
		return SystemResult.failure("当前目标不可交互。")

	return InteractionService.can_execute(_create_context(actor, cmd))


# 使用指定指令创建并执行一次交互请求。
# actor：发起交互的对象，通常是 Player。
# cmd：玩家发出的 InteractCmd 枚举值。
func request_interaction(actor: Node, cmd: int) -> SystemResult:
	if not can_interact(actor):
		return SystemResult.failure("当前目标不可交互。")

	return InteractionService.execute(_create_context(actor, cmd))


# 创建当前交互区域对应的交互上下文。
# actor：发起交互的对象。
# cmd：玩家发出的 InteractCmd 枚举值。
func _create_context(actor: Node, cmd: int) -> InteractionCtx:
	return InteractionCtx.new(
		actor,
		self,
		action_target,
		source_comp,
		source_comp.get_interaction_object_kind(),
		source_comp.get_interaction_object_id(),
		source_comp.get_interaction_instance_id(),
		slot,
		cmd
	)
