extends Node

# FLOW-01 物品容器事务接口集成测试。

# 被测试的物品容器脚本。
const ItemContainerType = preload("res://scripts/components/item_container_comp.gd")

# 测试使用的运行时物品堆类型。
const ItemStackData = preload("res://scripts/systems/inventory/item_stack.gd")

# 测试期间记录的格子变化事件。
var _slot_changes: Array[Dictionary] = []

# 测试期间记录的物品总量变化事件。
var _item_changes: Array[Dictionary] = []


# 建立三格容器并执行 FLOW-01 全部验收场景。
# 形参：无。
func _ready() -> void:
	var container := ItemContainerType.new()
	container.initial_slot_count = 3
	container.slot_changed.connect(_on_slot_changed)
	container.item_amount_changed.connect(_on_item_amount_changed)
	add_child(container)

	if not _expect(container.try_add_item(1000, 70), "70 份污水应拆分到两个格子。"):
		return
	if not _expect(container.get_stack(0).amount == 40 and container.get_stack(1).amount == 30, "污水应按 max_stack = 40 堆叠。"):
		return
	if not _expect(container.try_add_item(1003, 20), "第三个格子应能接收生命芽。"):
		return
	if not _expect(container.can_add_item(1000, 10), "第二格污水仍应能接收 10 份。"):
		return
	if not _expect(container.try_add_item(1000, 10), "污水第二格应能补满。"):
		return

	var failed_add: Array[ItemStackData] = [ItemStackData.new(1003, 70), ItemStackData.new(1000, 1)]
	if not _expect(not container.try_add_items(failed_add), "批量加入任意一项放不下时应整体失败。"):
		return
	if not _expect(container.get_amount(1000) == 80 and container.get_amount(1003) == 20, "失败的批量加入不能产生部分写入。"):
		return

	_slot_changes.clear()
	_item_changes.clear()
	var removed_items: Array[ItemStackData] = [ItemStackData.new(1000, 50), ItemStackData.new(1003, 20)]
	if not _expect(container.can_remove_items(removed_items), "容器应通过批量扣除预检。"):
		return
	if not _expect(container.try_remove_items(removed_items), "批量扣除应成功。"):
		return
	if not _expect(container.get_amount(1000) == 30 and container.get_amount(1003) == 0, "批量扣除后的总量不正确。"):
		return
	if not _expect(container.get_stack(1) == null and container.get_stack(2) == null, "扣空后的格子应恢复为 null。"):
		return
	if not _expect(_slot_changes.size() == 3 and _item_changes.size() == 2, "批量扣除应发出正确数量的变化信号。"):
		return

	_slot_changes.clear()
	_item_changes.clear()
	var failed_remove: Array[ItemStackData] = [ItemStackData.new(1000, 31), ItemStackData.new(1003, 1)]
	if not _expect(not container.try_remove_items(failed_remove), "任意一种物品不足时批量扣除应失败。"):
		return
	if not _expect(container.get_amount(1000) == 30 and container.get_amount(1003) == 0, "失败的批量扣除不能改变物品数量。"):
		return
	if not _expect(_slot_changes.is_empty() and _item_changes.is_empty(), "失败的批量扣除不应发出变化信号。"):
		return

	var stack_snapshot := container.get_stack(0)
	stack_snapshot.amount = 999
	if not _expect(container.get_amount(1000) == 30, "外部修改格子副本不能改变容器内部状态。"):
		return

	print("[WorldTreeTest] FLOW-01 item container transactions passed")
	get_tree().quit(0)


# 记录一次格子变化信号。
# slot_index：发生变化的格子下标。
# previous_stack：变化前的格子副本。
# current_stack：变化后的格子副本。
func _on_slot_changed(slot_index: int, previous_stack: Variant, current_stack: Variant) -> void:
	_slot_changes.append({
		"slot_index": slot_index,
		"previous_stack": previous_stack,
		"current_stack": current_stack,
	})


# 记录一次物品总量变化信号。
# item_id：发生变化的物品配置 ID。
# previous_amount：变化前的总数量。
# current_amount：变化后的总数量。
func _on_item_amount_changed(item_id: int, previous_amount: int, current_amount: int) -> void:
	_item_changes.append({
		"item_id": item_id,
		"previous_amount": previous_amount,
		"current_amount": current_amount,
	})


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
