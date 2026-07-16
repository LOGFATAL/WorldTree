# 单次世界解锁提交结果：保存本次新解锁 ID 和完整清晨摘要，不负责规则判断或场景修改。

extends RefCounted
class_name WorldUnlockBatch

# 本次全部新满足且此前尚未解锁的稳定 ID。
var newly_unlocked_ids: Array[StringName] = []

# 本次新解锁产生的全部非空摘要，尚未截断为三条。
var summary_messages: Array[String] = []