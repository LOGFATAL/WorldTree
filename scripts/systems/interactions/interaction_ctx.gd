extends RefCounted
class_name InteractionCtx

# 一次交互请求的上下文。
# 它负责把交互参与者、设施身份、按键指令和解析结果集中保存。

# 发起交互的对象，通常是 Player。
var actor: Node = null

# 被交互的具体节点，通常是设施的 InteractableComp。
var target: Node = null

# 本次动作交给 Handler 使用的明确目标，具体类型由动作决定，例如 OPEN 使用 FacilityUiComp。
var action_target: Node = null

# 对应 facility.catalog 的设施 ID。
var facility_id: int = 0

# 本次交互使用的设施等级。
var level: int = 1

# 地图中具体设施实例的唯一 ID。
var instance_id: StringName = &""

# 设施上的交互位置，例如 main、body、input。
var slot: StringName = &""

# 玩家发出的交互指令，例如 PRIMARY 或 SECONDARY。
var cmd: int = 0

# ConfigDb 解析出的最终动作，例如 COLLECT。
# 创建上下文时尚未解析，因此初始值为 0。
var act: int = 0


# 写入一次交互请求的基础数据，并返回当前上下文。
# actor_value：发起交互的对象。
# target_value：被交互的目标节点。
# action_target_value：本次动作对应的功能组件或设施控制器。
# facility_id_value：设施配置 ID。
# level_value：设施当前等级。
# instance_id_value：具体设施实例 ID。
# slot_value：交互位置。
# cmd_value：玩家发出的交互指令。
func _init(
	actor_value: Node,
	target_value: Node,
	action_target_value: Node,
	facility_id_value: int,
	level_value: int,
	instance_id_value: StringName,
	slot_value: StringName,
	cmd_value: int
) -> void:
	actor = actor_value
	target = target_value
	action_target = action_target_value
	facility_id = facility_id_value
	level = level_value
	instance_id = instance_id_value
	slot = slot_value
	cmd = cmd_value


# 保存 ConfigDb 解析出的最终动作。
# act_value：InteractAct 枚举值。
func set_action(act_value: int) -> void:
	act = act_value


# 判断交互请求是否具备查询配置所需的数据。
# 形参：无。
func is_valid_request() -> bool:
	return (
		is_instance_valid(actor)
		and is_instance_valid(target)
		and facility_id > 0
		and level >= 0
		and not slot.is_empty()
		and cmd > 0
	)


# 判断交互动作是否已经解析完成。
# 形参：无。
func is_resolved() -> bool:
	return act > 0


# 返回便于调试输出的数据副本。
# 形参：无。
func to_dict() -> Dictionary:
	var actor_name: String = ""
	if is_instance_valid(actor):
		actor_name = actor.name

	var target_name: String = ""
	if is_instance_valid(target):
		target_name = target.name

	var action_target_name: String = ""
	if is_instance_valid(action_target):
		action_target_name = action_target.name

	return {
		"actor": actor_name,
		"target": target_name,
		"action_target": action_target_name,
		"facility_id": facility_id,
		"level": level,
		"instance_id": String(instance_id),
		"slot": String(slot),
		"cmd": cmd,
		"act": act,
	}
