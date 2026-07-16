# 世界解锁效果组件合同：把稳定解锁 ID 转换为一个可预检、可幂等应用的场景效果。

@abstract
class_name WorldUnlockEffectComp
extends Node

# 驱动当前场景效果的稳定世界解锁 ID。
@export var unlock_id: StringName = &""


# 无副作用地检查当前效果是否可以安全应用。
# 形参：无。
@abstract func can_apply_effect() -> SystemResult


# 正式应用当前效果；重复调用必须是安全 no-op。
# 形参：无。
@abstract func apply_effect() -> void


# 返回当前组件是否已经应用过效果。
# 形参：无。
@abstract func is_effect_applied() -> bool