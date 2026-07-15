extends DebugCommand
class_name DebugHelpCommand

# 帮助命令：从 Registry 元数据生成完整命令列表或单条命令说明。


# 返回命令规范名。
# 形参：无。
func get_name() -> StringName:
	return &"help"


# 返回命令别名。
# 形参：无。
func get_aliases() -> PackedStringArray:
	return PackedStringArray(["commands"])


# 返回命令语法。
# 形参：无。
func get_usage() -> String:
	return "help [command]"


# 返回命令说明。
# 形参：无。
func get_description() -> String:
	return "列出全部命令或显示指定命令的详细帮助。"


# 根据 Registry 中的稳定元数据构建帮助文本。
# args：可选的单个命令规范名或别名。
# ctx：必须提供当前 Registry。
func execute(args: PackedStringArray, ctx: DebugCommandCtx) -> SystemResult:
	if args.size() > 1:
		return SystemResult.failure("用法：%s" % get_usage())
	if ctx == null or ctx.registry == null:
		return SystemResult.failure("命令注册表不可用。")

	if args.is_empty():
		var lines := PackedStringArray(["可用命令："])
		for command: DebugCommand in ctx.registry.get_commands():
			lines.append("%s - %s" % [command.get_usage(), command.get_description()])
		return SystemResult.success("\n".join(lines))

	var command := ctx.registry.find(StringName(args[0]))
	if command == null:
		return SystemResult.failure("未知命令：%s。用法：%s" % [args[0], get_usage()])

	var details := PackedStringArray([
		"命令：%s" % command.get_name(),
		"用法：%s" % command.get_usage(),
		"说明：%s" % command.get_description(),
	])
	var aliases := command.get_aliases()
	if not aliases.is_empty():
		details.append("别名：%s" % ", ".join(aliases))
	return SystemResult.success("\n".join(details))
