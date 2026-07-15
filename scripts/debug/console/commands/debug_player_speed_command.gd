extends DebugCommand
class_name DebugPlayerSpeedCommand

# 玩家速度命令：修改当前永久玩家的真实 speed 属性或恢复场景默认值。

# 允许设置的最小和最大移动速度。
const MIN_SPEED: float = 1.0
const MAX_SPEED: float = 5000.0


# 返回命令规范名。
# 形参：无。
func get_name() -> StringName:
	return &"player.speed"


# 返回命令别名。
# 形参：无。
func get_aliases() -> PackedStringArray:
	return PackedStringArray(["speed"])


# 返回命令语法。
# 形参：无。
func get_usage() -> String:
	return "player.speed <value|reset>"


# 返回命令说明。
# 形参：无。
func get_description() -> String:
	return "设置当前玩家移动速度，或恢复 Main 场景默认值。"


# 验证速度参数并同步修改当前永久玩家。
# args：一个有限浮点数或 reset。
# ctx：必须提供有效玩家和默认速度快照。
func execute(args: PackedStringArray, ctx: DebugCommandCtx) -> SystemResult:
	if args.size() != 1:
		return SystemResult.failure("用法：%s" % get_usage())
	if ctx == null or not is_instance_valid(ctx.player):
		return SystemResult.failure("玩家已经失效。")

	if args[0].to_lower() == "reset":
		ctx.player.speed = ctx.default_player_speed
		return SystemResult.success("玩家速度已恢复为 %.1f。" % ctx.default_player_speed)
	if not args[0].is_valid_float():
		return SystemResult.failure("速度必须是数字或 reset。")

	var speed_value := args[0].to_float()
	if is_nan(speed_value) or is_inf(speed_value):
		return SystemResult.failure("速度必须是有限数字。")
	if speed_value < MIN_SPEED or speed_value > MAX_SPEED:
		return SystemResult.failure("速度必须在 %.1f 到 %.1f 之间。" % [MIN_SPEED, MAX_SPEED])

	ctx.player.speed = speed_value
	return SystemResult.success("玩家速度已设置为 %.1f。" % speed_value)
