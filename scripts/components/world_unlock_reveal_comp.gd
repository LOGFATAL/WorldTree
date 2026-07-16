# 世界解锁显示效果：解锁后显示一个初始隐藏且不拥有玩法状态的视觉节点。

extends WorldUnlockEffectComp
class_name WorldUnlockRevealComp

# 解锁后需要显示的纯视觉节点。
@export var target: CanvasItem = null

# 当前实例是否已经应用过显示效果。
var _applied: bool = false


# 检查纯视觉目标有效，并确认场景资源中的初始状态为隐藏。
# 形参：无。
func can_apply_effect() -> SystemResult:
	if _applied:
		return SystemResult.success("显示效果已经应用。")
	if not is_instance_valid(target):
		return SystemResult.failure("世界解锁显示效果缺少有效目标。")
	if target.is_queued_for_deletion():
		return SystemResult.failure("世界解锁显示目标已经等待删除。")
	if target.visible:
		return SystemResult.failure("世界解锁显示目标必须在场景资源中初始隐藏。")

	return SystemResult.success("世界解锁显示效果可以应用。")


# 标记效果已应用，并显示目标视觉。
# 形参：无。
func apply_effect() -> void:
	if _applied:
		return

	var validation := can_apply_effect()
	if not validation.succeeded:
		GameLog.error(GameLog.SYSTEM, "应用世界解锁显示效果失败。", {"unlock_id": unlock_id})
		assert(validation.succeeded, validation.message)
		return

	_applied = true
	target.show()


# 返回当前组件是否已经应用过显示效果。
# 形参：无。
func is_effect_applied() -> bool:
	return _applied