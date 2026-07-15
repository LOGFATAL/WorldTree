extends DebugCommand
class_name DebugClearCommand

# 清屏命令：通过 Context 回调清空控制台输出，不接触 UI 节点。


# 返回命令规范名。
# 形参：无。
func get_name() -> StringName:
	return &"clear"


# 返回命令别名。
# 形参：无。
func get_aliases() -> PackedStringArray:
	return PackedStringArray(["cls"])


# 返回命令语法。
# 形参：无。
func get_usage() -> String:
	return "clear"


# 返回命令说明。
# 形参：无。
func get_description() -> String:
	return "清空控制台输出，但保留本次运行的命令历史。"


# 验证无参数后调用明确的清屏回调。
# args：必须为空。
# ctx：必须提供有效 clear_output Callable。
func execute(args: PackedStringArray, ctx: DebugCommandCtx) -> SystemResult:
	if not args.is_empty():
		return SystemResult.failure("用法：%s" % get_usage())
	if ctx == null or not ctx.clear_output.is_valid():
		return SystemResult.failure("控制台清屏能力不可用。")
	ctx.clear_output.call()
	return SystemResult.success()
