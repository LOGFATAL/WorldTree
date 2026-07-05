extends Resource
class_name PurifierEffectDef

# 净化器效果定义：描述某一级净化器附带的特殊效果；当前只做数据占位，不直接执行玩法。

# 效果稳定 ID；用于调试、存档迁移和未来效果系统识别。
@export var effect_id: StringName = &""

# 效果类型；代码只识别类型，例如 auto_process、area_pollution_reduction。
@export var effect_type: StringName = &""

# 整数参数；适合次数、半径、固定数量等效果数值。
@export var int_value: int = 0

# 浮点参数；适合概率、时间、倍率等效果数值。
@export var float_value: float = 0.0

# 条件标签；例如 twigling_assigned、requires_power，空字符串表示无条件。
@export var condition_tag: StringName = &""

# 给设计者看的效果说明；运行时代码不依赖这段文本。
@export_multiline var description: String = ""


# 判断这条效果配置是否有效。
# 形参：无。
func is_valid_effect() -> bool:
	if String(effect_type) == "":
		return false
	return true


# 返回可存档或调试显示的字典快照。
# 形参：无。
func to_dictionary() -> Dictionary:
	return {
		"effect_id": String(effect_id),
		"effect_type": String(effect_type),
		"int_value": int_value,
		"float_value": float_value,
		"condition_tag": String(condition_tag),
		"description": description,
	}