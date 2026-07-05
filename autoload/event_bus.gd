extends Node
class_name EventBus

# 全局事件总线：只广播“已经发生的领域事件”，不保存玩法状态，也不执行玩法逻辑。
# 使用原则：系统之间需要松耦合同步时监听它；局部输入、局部碰撞和具体规则执行不要塞进这里。

# 游戏日期变化后广播；day 是新的当前天数。
signal day_changed(day: int)

# 核心资源数量变化后广播；四个形参分别是污水、淡水、世界树储水和生命芽数量。
signal resources_changed(polluted_water: int, clean_water: int, tree_water: int, life_sprouts: int)

# 建筑被修复后广播；building_id 是被修复建筑的稳定 ID。
signal building_repaired(building_id: StringName)

# 世界复苏状态变化后广播；revived 表示首片土地是否复苏，root_cellar_revealed 表示根下入口是否显现。
signal revival_state_changed(revived: bool, root_cellar_revealed: bool)

# 玩法反馈文本变化后广播；message 是可显示给 UI 或调试层的中文文本。
signal feedback_message_changed(message: String)


# 广播日期变化事件。
# 形参 day：新的当前天数。
func emit_day_changed(day: int) -> void:
	day_changed.emit(day)


# 广播资源数量变化事件。
# 形参 polluted_water：污水数量；clean_water：淡水数量；tree_water：世界树储水数量；life_sprouts：生命芽数量。
func emit_resources_changed(polluted_water: int, clean_water: int, tree_water: int, life_sprouts: int) -> void:
	resources_changed.emit(polluted_water, clean_water, tree_water, life_sprouts)


# 广播建筑修复事件。
# 形参 building_id：被修复建筑的稳定 ID。
func emit_building_repaired(building_id: StringName) -> void:
	building_repaired.emit(building_id)


# 广播复苏状态变化事件。
# 形参 revived：首片土地是否复苏；root_cellar_revealed：根下入口是否显现。
func emit_revival_state_changed(revived: bool, root_cellar_revealed: bool) -> void:
	revival_state_changed.emit(revived, root_cellar_revealed)


# 广播反馈文本变化事件。
# 形参 message：本次玩法或交互产生的中文反馈文本。
func emit_feedback_message_changed(message: String) -> void:
	feedback_message_changed.emit(message)