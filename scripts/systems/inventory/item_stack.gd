extends RefCounted
class_name ItemStack

# 一格物品的运行时数据。
# item_id：当前格子保存的物品配置 ID。
var item_id: int

# 当前格子内的物品数量。
var amount: int


# 创建一格物品数据。
# item_id_value：需要放入格子的物品配置 ID。
# amount_value：格子中的初始物品数量。
func _init(item_id_value: int, amount_value: int) -> void:
	item_id = item_id_value
	amount = amount_value


# 判断当前格子数据是否有效。
# 形参：无。
func is_valid() -> bool:
	return item_id > 0 and amount > 0


# 判断当前物品堆能否与另一个物品堆合并。
# other：准备与当前物品堆合并的数据。
func can_merge_with(other: ItemStack) -> bool:
	return other != null and item_id == other.item_id


# 创建当前物品堆的独立副本。
# 形参：无。
func copy() -> ItemStack:
	return ItemStack.new(item_id, amount)
