extends Node

# FLOW-02 显式存储槽位配置应用的集成测试。


# 验证槽位容量、过滤规则、配置副本和失败事务。
# 形参：无。
func _ready() -> void:
	var first_info := _make_slot_info(0, 50, [1000], [])
	var second_info := _make_slot_info(1, 0, [1000], [])
	var slot_infos: Array[GlobalConfig.StorageSlotInfo] = [first_info, second_info]
	var container := ItemContainerComp.new()
	container.setup_configured_slots(slot_infos)
	add_child(container)

	if not _expect(container.get_slot_count() == 2, "配置应建立两个稳定槽位。"):
		return
	if not _expect(container.try_add_item(1000, 81), "两个槽位应能保存 81 份污水。"):
		return
	if not _expect(container.get_stack(0).amount == 50 and container.get_stack(1).amount == 31, "第一槽使用覆盖容量，第二槽使用物品默认堆叠上限。"):
		return
	if not _expect(not container.try_add_item(1001, 1), "槽位过滤规则应拒绝未允许的物品。"):
		return

	first_info.item_ids[0] = 9999
	if not _expect(container.try_add_item(1000, 9), "容器应复制配置数组，不受源配置后续修改影响。"):
		return
	if not _expect(container.get_amount(1000) == 90, "两个槽位的污水总量应达到 90。"):
		return
	if not _expect(not container.try_add_item(1000, 1) and container.get_amount(1000) == 90, "超过全部槽位容量时应失败且保持原状态。"):
		return

	print("[WorldTreeTest] FLOW-02 storage slot application passed")
	get_tree().quit(0)


# 创建测试使用的 Luban 存储槽位配置。
# slot_id：槽位在存储组中的稳定 ID。
# max_stack：槽位容量覆盖值；零表示使用物品默认值。
# item_ids：允许存放的物品 ID。
# item_types：允许存放的物品类型。
func _make_slot_info(slot_id: int, max_stack: int, item_ids: Array[int], item_types: Array[int]) -> GlobalConfig.StorageSlotInfo:
	return GlobalConfig.StorageSlotInfo.new({
		"slot_id": slot_id,
		"max_stack": max_stack,
		"item_ids": item_ids,
		"item_types": item_types,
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
