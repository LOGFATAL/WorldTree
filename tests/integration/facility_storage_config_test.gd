extends Node

# 设施显式存储槽位配置查询的集成测试。


# 场景启动后验证净水器 input 和 output 槽位配置。
# 形参：无。
func _ready() -> void:
	var input_slots := ConfigDb.facility.get_storage_slots(11000, 1, &"input")
	if not _expect(input_slots.size() == 1, "净水器输入仓应包含一个槽位。"):
		return
	if not _expect(input_slots[0].slot_id == 0 and input_slots[0].max_stack == 50, "输入槽 ID 和容量应与配置一致。"):
		return
	if not _expect(input_slots[0].item_ids == [1000] and input_slots[0].item_types.is_empty(), "输入槽应只允许污水 1000。"):
		return

	var output_slot := ConfigDb.facility.get_storage_slot(11000, 1, &"output", 0)
	if not _expect(output_slot != null and output_slot.max_stack == 50, "应能按稳定槽位 ID 查询净水器输出槽。"):
		return
	if not _expect(output_slot.item_ids == [1001] and output_slot.item_types.is_empty(), "输出槽应只允许净水 1001。"):
		return

	if not _expect(ConfigDb.facility.get_storage_slots(11000, 1, &"fuel").is_empty(), "不存在的存储组应返回空数组。"):
		return
	if not _expect(ConfigDb.facility.get_storage_slot(11000, 99, &"input", 0) == null, "不存在的设施等级应返回 null。"):
		return
	if not _expect(ConfigDb.facility.get_storage_slot(9999, 1, &"input", 0) == null, "不存在的设施应返回 null。"):
		return

	var repair_upgrade := ConfigDb.facility.get_upgrade_info(11000, 1)
	if not _expect(repair_upgrade != null, "应能按设施 ID 和目标等级查询净水器 Lv1 修复配置。"):
		return
	if not _expect(ConfigDb.facility.get_upgrade_info(11000, 999) == null, "不存在的目标等级应返回 null。"):
		return
	if not _expect(ConfigDb.facility.get_upgrade_info(9999, 2) == null, "不存在设施的升级配置应返回 null。"):
		return

	print("[WorldTreeTest] facility storage config passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
