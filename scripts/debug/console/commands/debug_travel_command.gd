extends DebugCommand
class_name DebugTravelCommand

# 区域旅行命令：关闭控制台后向正式 RegionHostCtrl 提交区域和 Spawn 请求。


# 返回命令规范名。
# 形参：无。
func get_name() -> StringName:
	return &"travel"


# 返回命令别名。
# 形参：无。
func get_aliases() -> PackedStringArray:
	return PackedStringArray(["tp"])


# 返回命令语法。
# 形参：无。
func get_usage() -> String:
	return "travel <region_id> <spawn_id>"


# 返回命令说明。
# 形参：无。
func get_description() -> String:
	return "通过正式区域事务前往指定 Region 和 Spawn。"


# 预检正式区域事务，关闭控制台并同步提交旅行请求。
# args：目标 region ID 和 spawn ID，不接受场景路径。
# ctx：必须提供永久玩家、RegionHostCtrl 和关闭回调。
func execute(args: PackedStringArray, ctx: DebugCommandCtx) -> SystemResult:
	if args.size() != 2:
		return SystemResult.failure("用法：%s" % get_usage())
	if _looks_like_path(args[0]) or _looks_like_path(args[1]):
		return SystemResult.failure("travel 只接受 region_id 和 spawn_id，不接受场景路径。")
	if ctx == null or not is_instance_valid(ctx.player):
		return SystemResult.failure("玩家已经失效。")
	if not is_instance_valid(ctx.region_host):
		return SystemResult.failure("区域控制器已经失效。")
	if not ctx.close_console.is_valid():
		return SystemResult.failure("控制台关闭能力不可用。")

	var region_id := StringName(args[0])
	var spawn_id := StringName(args[1])
	var validation := ctx.region_host.can_travel(ctx.player, region_id, spawn_id)
	if not validation.succeeded:
		return validation

	ctx.close_console.call()
	var result := ctx.region_host.request_travel(ctx.player, region_id, spawn_id)
	if not result.succeeded and not result.message.is_empty():
		FeedbackService.set_message(result.message)
	return result


# 判断参数是否明显是场景或文件系统路径。
# value：准备作为 region ID 或 spawn ID 的原始参数。
func _looks_like_path(value: String) -> bool:
	var normalized := value.to_lower()
	return normalized.contains("/") or normalized.contains("\\") or normalized.ends_with(".tscn")
