@abstract
class_name DebugCommand
extends RefCounted

# 开发者命令抽象：声明稳定元数据，并同步调用正式运行时 API。


# 返回命令唯一的小写规范名。
# 形参：无。
@abstract func get_name() -> StringName


# 返回命令可选的小写别名。
# 形参：无。
func get_aliases() -> PackedStringArray:
	return PackedStringArray()


# 返回面向开发者的简短命令语法。
# 形参：无。
@abstract func get_usage() -> String


# 返回命令效果的一句话说明。
# 形参：无。
@abstract func get_description() -> String


# 同步验证参数并调用正式运行时 API。
# args：不包含命令名的原始参数。
# ctx：当前 Main 装配的稳定调试依赖。
@abstract func execute(args: PackedStringArray, ctx: DebugCommandCtx) -> SystemResult
