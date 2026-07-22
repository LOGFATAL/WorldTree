extends Node

# WT-041A WorkPoint 参数锚点、有限队列、硬占用、稳定顺序和退出清理专项测试。

class ConstraintOwner:
	extends Node

	var constraints: Dictionary[StringName, bool] = {}

	func add_position_constraint(owner_id: StringName) -> bool:
		if owner_id.is_empty():
			return false
		constraints[owner_id] = true
		return true

	func remove_position_constraint(owner_id: StringName) -> void:
		constraints.erase(owner_id)


func _ready() -> void:
	if not await _test_single_access_queue():
		return
	if not await _test_multiple_access_slots():
		return
	print("[WorldTreeTest] WT-041A work point comp passed")
	get_tree().quit(0)


func _test_single_access_queue() -> bool:
	var work_point := WorkPointComp.new()
	work_point.access_capacity = 1
	work_point.waiting_capacity = 1
	add_child(work_point)
	var first := ConstraintOwner.new()
	var second := ConstraintOwner.new()
	add_child(first)
	add_child(second)

	if not _expect(work_point.validate_layout().succeeded, "合法单工位布局应该通过验证。"):
		return false
	if not _expect(work_point.try_enqueue(&"owner_a").succeeded, "第一个 owner 应该取得软票据。"):
		return false
	if not _expect(work_point.try_enqueue(&"owner_b").succeeded, "等待容量应该接纳第二个 owner。"):
		return false
	if not _expect(not work_point.try_enqueue(&"owner_c").succeeded, "软票据不能超过工位与等待容量之和。"):
		return false
	if not _expect(work_point.get_ticket_owner_ids() == [&"owner_a", &"owner_b"], "软票据顺序必须稳定。"):
		return false
	var first_target := work_point.get_navigation_target(&"owner_a")
	var second_target := work_point.get_navigation_target(&"owner_b")
	if not _expect(first_target.name == &"AccessSlot01", "队首 owner 应该先接近 AccessSlot。"):
		return false
	if not _expect(second_target.name == &"WaitingPoint01", "等待 owner 应该前往 WaitingPoint。"):
		return false
	work_point.mark_arrived(&"owner_b")
	if not _expect(not work_point.try_acquire_access(&"owner_b", second).succeeded, "后到队首之前不能抢占硬槽。"):
		return false
	work_point.mark_arrived(&"owner_a")
	if not _expect(work_point.try_acquire_access(&"owner_a", first).succeeded, "队首到场后应该取得硬槽。"):
		return false
	if not _expect(not first.constraints.is_empty(), "硬槽必须同步建立位置约束。"):
		return false
	work_point.release_access(&"owner_a")
	if not _expect(first.constraints.is_empty(), "释放硬槽必须同步清除位置约束。"):
		return false
	work_point.release(&"owner_a")
	if not _expect(work_point.try_acquire_access(&"owner_b", second).succeeded, "队首释放后等待 owner 应该获槽。"):
		return false
	work_point.release(&"owner_b")
	work_point.release(&"owner_b")
	if not _expect(second.constraints.is_empty(), "重复释放不能残留位置约束。"):
		return false

	var exiting := ConstraintOwner.new()
	add_child(exiting)
	work_point.try_enqueue(&"owner_exit")
	work_point.mark_arrived(&"owner_exit")
	work_point.try_acquire_access(&"owner_exit", exiting)
	exiting.queue_free()
	await get_tree().process_frame
	if not _expect(work_point.get_ticket_owner_ids().is_empty(), "owner 退出树必须清理票据和硬槽。"):
		return false
	work_point.slot_spacing = 0.0
	if not _expect(not work_point.validate_layout().succeeded, "非法布局参数必须提供失败结果。"):
		return false
	work_point.queue_free()
	first.queue_free()
	second.queue_free()
	return true


func _test_multiple_access_slots() -> bool:
	var work_point := WorkPointComp.new()
	work_point.access_capacity = 2
	work_point.waiting_capacity = 1
	add_child(work_point)
	var first := ConstraintOwner.new()
	var second := ConstraintOwner.new()
	add_child(first)
	add_child(second)
	work_point.try_enqueue(&"multi_a")
	work_point.try_enqueue(&"multi_b")
	work_point.try_enqueue(&"multi_c")
	if not _expect(work_point.get_navigation_target(&"multi_a") != work_point.get_navigation_target(&"multi_b"),
		"多 AccessSlot 的接近位置不能重叠。"):
		return false
	if not _expect(work_point.get_navigation_target(&"multi_c").name == &"WaitingPoint01", "第三个 owner 应等待。"):
		return false
	work_point.mark_arrived(&"multi_a")
	work_point.mark_arrived(&"multi_b")
	if not _expect(work_point.try_acquire_access(&"multi_a", first).succeeded, "第一个 owner 应获得首个硬槽。"):
		return false
	if not _expect(work_point.try_acquire_access(&"multi_b", second).succeeded, "第二个 owner 应获得另一个硬槽。"):
		return false
	if not _expect(work_point.get_navigation_target(&"multi_a") != work_point.get_navigation_target(&"multi_b"),
		"两个硬占用必须指向不同 AccessSlot。"):
		return false
	work_point.release(&"multi_a")
	work_point.release(&"multi_b")
	work_point.release(&"multi_c")
	work_point.queue_free()
	first.queue_free()
	second.queue_free()
	return true


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
