extends RefCounted
class_name ItemSlot


# 槽位在所属容器中的稳定 ID。
var slot_id: int = -1

# 槽位配置的数量上限
var _max_stack: int = 0

# 槽位数量上限的覆盖规则
var _max_stack_override: int = 0

# 槽位允许保存的指定物品 ID。
var _allowed_item_ids: Array[int] = []

# 槽位允许保存的物品类型。
var _allowed_item_types: Array[int] = []

# 槽位当前保存的物品堆；null 表示空槽。
var _stack: ItemStack


# 创建运行时槽位。
# slot_id_value：槽位的稳定 ID；-1 表示尚未分配。
func _init(slot_id_value: int = -1) -> void:
	slot_id = slot_id_value


# 根据 Luban 配置创建运行时槽位。
# info：单个存储槽位的配置。
static func from_config(info: GlobalConfig.StorageSlotInfo) -> ItemSlot:
	assert(info != null, "ItemSlot：创建槽位时配置不能为空。")

	var slot := ItemSlot.new(info.slot_id)
	slot.apply_config(info)
	return slot


# 应用已经通过配置校验的槽位规则。
# info：准备应用的新槽位配置。
func apply_config(info: GlobalConfig.StorageSlotInfo) -> void:
	assert(info != null, "ItemSlot：槽位配置不能为空。")
	assert(slot_id < 0 or slot_id == info.slot_id, "ItemSlot：升级配置不能改变已有 slot_id。")

	slot_id = info.slot_id
	_max_stack_override = info.max_stack
	_max_stack = _resolve_max_stack(_stack.item_id) if _stack != null else 0
	_allowed_item_ids.assign(info.item_ids)
	_allowed_item_types.assign(info.item_types)


# 判断槽位当前是否为空。
# 形参：无。
func is_empty() -> bool:
	return _stack == null


# 返回当前物品堆的独立副本。
# 形参：无。
func get_item() -> ItemStack:
	return _stack.copy() as ItemStack if _stack != null else null


# 返回指定物品在当前槽位中的数量。
# item_id：需要查询的物品配置 ID。
func get_amount(item_id: int) -> int:
	return _stack.amount if _stack != null and _stack.item_id == item_id else 0


# 判断槽位规则是否允许指定物品进入。
# item_id：准备存入的物品配置 ID。
func allows_item(item_id: int) -> bool:
	return _is_allowed_by_rules(item_id, _allowed_item_ids, _allowed_item_types)


# 返回槽位还能接收多少指定物品。
# item_id：准备存入的物品配置 ID。
func get_free_space(item_id: int) -> int:
	if not allows_item(item_id):
		return 0
	if _stack != null and _stack.item_id != item_id:
		return 0

	return maxi(_max_stack - get_amount(item_id), 0)


# 向当前槽位加入物品，并返回实际加入数量。
# item_id：准备加入的物品配置 ID。
# amount：请求加入的数量。
func add_item(item_id: int, amount: int) -> int:
	if amount <= 0 or not allows_item(item_id):
		return 0
	if _stack != null and _stack.item_id != item_id:
		return 0

	if _max_stack == 0:
		_max_stack = _resolve_max_stack(item_id)

	var added_amount := mini(amount, get_free_space(item_id))
	if added_amount <= 0:
		return 0

	if _stack == null:
		_stack = ItemStack.new(item_id, added_amount)
	else:
		_stack.amount += added_amount
	return added_amount


# 从当前槽位移除物品，并返回实际移除数量。
# item_id：准备移除的物品配置 ID。
# amount：请求移除的数量。
func remove_item(item_id: int, amount: int) -> int:
	if amount <= 0 or _stack == null or _stack.item_id != item_id:
		return 0

	var removed_amount := mini(amount, _stack.amount)
	_stack.amount -= removed_amount
	if _stack.amount == 0:
		_stack = null
		_max_stack = 0
	return removed_amount


# 使用指定物品堆替换槽位内容；传入 null 表示清空。
# stack：准备写入槽位的物品堆。
func try_set_item(stack: ItemStack) -> bool:
	if stack == null:
		_stack = null
		_max_stack = 0
		return true
	if not stack.is_valid() or not allows_item(stack.item_id):
		return false

	var resolved_max_stack := _resolve_max_stack(stack.item_id)
	if resolved_max_stack <= 0 or stack.amount > resolved_max_stack:
		return false

	_stack = stack.copy() as ItemStack
	_max_stack = resolved_max_stack
	return true


# 创建槽位规则和物品内容的深层副本。
# 形参：无。
func copy() -> ItemSlot:
	var copied := ItemSlot.new(slot_id)
	copied._max_stack = _max_stack
	copied._max_stack_override = _max_stack_override
	copied._allowed_item_ids.assign(_allowed_item_ids)
	copied._allowed_item_types.assign(_allowed_item_types)
	copied._stack = _stack.copy() as ItemStack if _stack != null else null
	return copied


# 根据指定规则判断物品是否允许进入槽位。
# item_id：需要检查的物品配置 ID。
# allowed_ids：明确允许的物品 ID。
# allowed_types：允许的物品类型。
func _is_allowed_by_rules(item_id: int, allowed_ids: Array[int], allowed_types: Array[int]) -> bool:
	var item := ConfigDb.item.get_item(item_id)
	if item == null:
		return false
	if allowed_ids.is_empty() and allowed_types.is_empty():
		return true
	return allowed_ids.has(item_id) or allowed_types.has(item.type)


# 解析指定物品进入槽位后使用的数量上限。
# item_id：准备进入槽位的物品配置 ID。
func _resolve_max_stack(item_id: int) -> int:
	return _max_stack_override if _max_stack_override > 0 else ConfigDb.item.get_max_stack(item_id)