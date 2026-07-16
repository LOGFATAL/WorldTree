# 世界解锁移除效果：解锁后永久移除一个完整场景节点及其视觉和碰撞子树。

extends WorldUnlockEffectComp
class_name WorldUnlockRemoveComp

# 解锁后需要整体移除的场景节点。
@export var target: Node = null

# 当前实例是否已经提交过移除效果。
var _applied: bool = false


# 检查目标有效，并确保组件不位于即将删除的目标子树中。
# 形参：无。
func can_apply_effect() -> SystemResult:
	if _applied:
		return SystemResult.success("移除效果已经应用。")
	if not is_instance_valid(target):
		return SystemResult.failure("世界解锁移除效果缺少有效目标。")
	if target.is_queued_for_deletion():
		return SystemResult.failure("世界解锁移除目标已经等待删除。")
	if target == self or target.is_ancestor_of(self):
		return SystemResult.failure("世界解锁移除组件不能位于目标子树中。")

	return SystemResult.success("世界解锁移除效果可以应用。")


# 标记效果已应用，并让目标在当前帧末整体释放。
# 形参：无。
func apply_effect() -> void:
	if _applied:
		return

	var validation := can_apply_effect()
	if not validation.succeeded:
		GameLog.error(GameLog.SYSTEM, "应用世界解锁移除效果失败。", {"unlock_id": unlock_id})
		assert(validation.succeeded, validation.message)
		return

	_applied = true
	target.queue_free()


# 返回当前组件是否已经提交过移除效果。
# 形参：无。
func is_effect_applied() -> bool:
	return _applied