extends Node

# WT-084 HarvestRound 预留、计时、完整提交和取消专项测试。

const RESOURCE_POINT_ID: int = 40000
const OUTPUT_ITEM_ID: int = 1000


func _ready() -> void:
	var point := ResourcePointComp.new()
	point.resource_point_id = RESOURCE_POINT_ID
	point.instance_id_mode = InteractionSourceComp.InstanceIdMode.MANUAL
	point.instance_id = &"harvest_round_test_0001"
	var collector := Node.new()
	add_child(point)
	add_child(collector)
	var round := HarvestRound.new()
	var outputs: Array[ItemStack] = [ItemStack.new(OUTPUT_ITEM_ID, 20)]
	if not _expect(round.try_start(point, collector, outputs, 1.0).succeeded, "HarvestRound 应该能够开始。"):
		return
	if not _expect(round.advance(0.4) == false and round.remaining_time > 0.5, "HarvestRound 应该保留剩余时间。"):
		return
	if not _expect(not round.try_complete(Callable(self, "_commit")).succeeded, "未完成轮次不能提交。"):
		return
	if not _expect(round.advance(0.6) == true, "HarvestRound 完整推进后应该等待提交。"):
		return
	if not _expect(round.try_complete(Callable(self, "_commit")).succeeded, "完成轮次应该能够提交。"):
		return
	if not _expect(point.harvests_used == 1 and not point.has_reservation(collector), "成功提交应该消费本轮预留。"):
		return
	var cancelled := HarvestRound.new()
	if not _expect(cancelled.try_start(point, collector, outputs, 1.0).succeeded, "第二轮应该能够开始。"):
		return
	if not _expect(cancelled.cancel().succeeded and point.get_active_reservation_count() == 0, "取消应该释放资源预留。"):
		return
	print("[WorldTreeTest] WT-084 harvest round passed")
	get_tree().quit(0)


func _commit() -> SystemResult:
	return SystemResult.success("HarvestRound 测试产物已提交。")


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
