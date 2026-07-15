extends DebugCommand
class_name DebugGiveCommand

# 发道具命令：通过物品配置和玩家背包原子接口完整添加一种物品。

# 单次命令允许添加的最大数量。
const MAX_AMOUNT: int = 1_000_000


# 返回命令规范名。
# 形参：无。
func get_name() -> StringName:
	return &"give"


# 返回命令别名。
# 形参：无。
func get_aliases() -> PackedStringArray:
	return PackedStringArray(["item"])


# 返回命令语法。
# 形参：无。
func get_usage() -> String:
	return "give <item_id> <amount>"


# 返回命令说明。
# 形参：无。
func get_description() -> String:
	return "向玩家背包完整添加指定数量的物品。"


# 验证配置、背包容量并同步提交一次原子添加。
# args：物品 ID 和 1 到 1,000,000 的整数数量。
# ctx：必须提供有效玩家和背包。
func execute(args: PackedStringArray, ctx: DebugCommandCtx) -> SystemResult:
	if args.size() != 2:
		return SystemResult.failure("用法：%s" % get_usage())
	if not args[0].is_valid_int() or not args[1].is_valid_int():
		return SystemResult.failure("物品 ID 和数量必须是整数。")

	var item_id := args[0].to_int()
	var amount := args[1].to_int()
	if item_id <= 0:
		return SystemResult.failure("物品 ID 必须大于 0。")
	if amount < 1 or amount > MAX_AMOUNT:
		return SystemResult.failure("数量必须在 1 到 %d 之间。" % MAX_AMOUNT)
	if not ConfigDb.is_loaded():
		return SystemResult.failure("物品配置尚未加载。")
	if ConfigDb.item.get_item(item_id) == null:
		return SystemResult.failure("物品 ID %d 不存在。" % item_id)
	if ctx == null or not is_instance_valid(ctx.player):
		return SystemResult.failure("玩家已经失效。")

	var inventory := ctx.player.item_container
	if not is_instance_valid(inventory):
		return SystemResult.failure("玩家背包已经失效。")
	if not inventory.can_add_item(item_id, amount):
		return SystemResult.failure("玩家背包空间不足，无法完整添加物品。")

	var added := inventory.try_add_item(item_id, amount)
	assert(added, "DebugGiveCommand：容量预检通过后添加仍然失败。")
	var item_name := ConfigDb.item.get_display_name(item_id)
	if item_name.is_empty():
		item_name = "物品 %d" % item_id
	return SystemResult.success("已向玩家背包添加 %d 个%s。" % [amount, item_name])
