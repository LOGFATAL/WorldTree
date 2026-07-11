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


# 创建当前格子数据的独立副本。
# 形参：无。
func copy() -> RefCounted:
	return get_script().new(item_id, amount)
