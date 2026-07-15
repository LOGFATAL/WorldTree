extends Node

# 开发者命令注册、受限语法、帮助、背包和玩家速度的集成测试。

# 测试使用的正式玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")

# 当前测试使用的命令注册表和上下文。
var _registry: DebugCommandRegistry = null
var _ctx: DebugCommandCtx = null

# 当前测试使用的真实玩家。
var _player: PlayerCtrl = null

# clear 和 close 回调的调用次数。
var _callback_counts := {"clear": 0, "close": 0}


# 回显参数的测试命令，用于验证 tokenizer 而不引入业务副作用。
class TestAlphaCommand:
	extends DebugCommand

	# 返回测试命令规范名。
	# 形参：无。
	func get_name() -> StringName:
		return &"test.alpha"

	# 返回测试命令别名。
	# 形参：无。
	func get_aliases() -> PackedStringArray:
		return PackedStringArray(["alpha"])

	# 返回测试命令语法。
	# 形参：无。
	func get_usage() -> String:
		return "test.alpha [values...]"

	# 返回测试命令说明。
	# 形参：无。
	func get_description() -> String:
		return "回显 tokenizer 生成的参数。"

	# 用竖线连接 tokenizer 生成的全部参数。
	# args：准备回显的参数。
	# _ctx：本测试命令不使用运行时依赖。
	func execute(args: PackedStringArray, _ctx: DebugCommandCtx) -> SystemResult:
		return SystemResult.success("|".join(args))


# 第二个规范名相近的测试命令，用于验证稳定排序和多候选补全。
class TestBetaCommand:
	extends DebugCommand

	# 返回测试命令规范名。
	# 形参：无。
	func get_name() -> StringName:
		return &"test.beta"

	# 返回测试命令语法。
	# 形参：无。
	func get_usage() -> String:
		return "test.beta"

	# 返回测试命令说明。
	# 形参：无。
	func get_description() -> String:
		return "提供第二个 test 前缀候选。"

	# 返回固定成功结果。
	# _args：本测试命令不接收参数。
	# _ctx：本测试命令不使用运行时依赖。
	func execute(_args: PackedStringArray, _ctx: DebugCommandCtx) -> SystemResult:
		return SystemResult.success("beta")


# 场景就绪后依次验证 Registry 和四个同步命令。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在命令测试开始前完成加载。"):
		return
	_player = PLAYER_SCENE.instantiate() as PlayerCtrl
	add_child(_player)
	_build_registry()

	if not _test_registration_and_completion():
		return
	if not _test_tokenizer_and_failures():
		return
	if not _test_help_and_clear():
		return
	if not _test_give_command():
		return
	if not _test_player_speed_command():
		return

	print("[WorldTreeTest] WT-021 debug command registry passed")
	get_tree().quit(0)


# 显式注册生产命令和两个测试命令，并建立稳定 Context。
# 形参：无。
func _build_registry() -> void:
	_registry = DebugCommandRegistry.new()
	_registry.register(DebugHelpCommand.new())
	_registry.register(DebugClearCommand.new())
	_registry.register(DebugGiveCommand.new())
	_registry.register(DebugPlayerSpeedCommand.new())
	_registry.register(DebugTravelCommand.new())
	_registry.register(TestAlphaCommand.new())
	_registry.register(TestBetaCommand.new())
	_ctx = DebugCommandCtx.new(
		_player,
		null,
		null,
		_registry,
		_player.speed,
		func() -> void: _callback_counts["clear"] += 1,
		func() -> void: _callback_counts["close"] += 1
	)


# 验证规范名、别名、稳定排序和规范名补全。
# 形参：无。
func _test_registration_and_completion() -> bool:
	if not _expect(_registry.find(&"ALPHA") == _registry.find(&"test.alpha"), "规范名和别名应该找到同一命令。"):
		return false
	var names := PackedStringArray()
	for command: DebugCommand in _registry.get_commands():
		names.append(String(command.get_name()))
	var expected := PackedStringArray(["clear", "give", "help", "player.speed", "test.alpha", "test.beta", "travel"])
	if not _expect(names == expected, "get_commands 应按规范名稳定排序。"):
		return false
	var test_completions := PackedStringArray(["test.alpha", "test.beta"])
	if not _expect(_registry.get_completions("TEST.") == test_completions, "补全应该大小写不敏感且稳定排序。"):
		return false
	return _expect(_registry.get_completions("pla") == PackedStringArray(["player.speed"]), "单一前缀应该只返回一个候选。")


# 验证空白、引号、转义、大小写及全部冻结语法失败边界。
# 形参：无。
func _test_tokenizer_and_failures() -> bool:
	var quoted := "TEST.ALPHA one \"hello world\" \"quote\\\"value\" \"slash\\\\value\""
	var parsed := _registry.execute_line(quoted, _ctx)
	if not _expect(parsed.succeeded, "双引号和受支持转义应该解析成功。"):
		return false
	if not _expect(parsed.message == "one|hello world|quote\"value|slash\\value", "tokenizer 参数内容不正确。"):
		return false
	if not _expect(_registry.execute_line("alpha\tone\t two", _ctx).message == "one|two", "Tab 和多空格应该分隔参数。"):
		return false
	if not _expect(_registry.execute_line("test.alpha \"\"", _ctx).succeeded, "空的双引号参数应该合法。"):
		return false
	if not _expect(not _registry.execute_line("", _ctx).succeeded, "空输入不能执行。"):
		return false
	if not _expect(not _registry.execute_line("test.alpha \"abc", _ctx).succeeded, "未闭合引号必须失败。"):
		return false
	var dangling_escape := "test.alpha \"abc" + "\\"
	if not _expect(not _registry.execute_line(dangling_escape, _ctx).succeeded, "悬空转义必须失败。"):
		return false
	if not _expect(not _registry.execute_line("test.alpha \"bad\\n\"", _ctx).succeeded, "未知转义必须失败。"):
		return false
	if not _expect(not _registry.execute_line("test.alpha a;test.beta", _ctx).succeeded, "命令串联语法必须失败。"):
		return false
	if not _expect(not _registry.execute_line("missing", _ctx).succeeded, "未知命令必须失败。"):
		return false
	if not _expect(not _registry.execute_line("a".repeat(513), _ctx).succeeded, "超长输入必须失败。"):
		return false

	var too_many_args := "test.alpha"
	for _index: int in range(33):
		too_many_args += " x"
	return _expect(not _registry.execute_line(too_many_args, _ctx).succeeded, "超过 32 个参数必须失败。")


# 验证帮助来自 Registry 元数据，clear 只调用明确回调。
# 形参：无。
func _test_help_and_clear() -> bool:
	var help_all := _registry.execute_line("commands", _ctx)
	if not _expect(help_all.succeeded and help_all.message.contains("give <item_id> <amount>"), "help 应列出注册命令。"):
		return false
	var help_give := _registry.execute_line("help item", _ctx)
	if not _expect(help_give.succeeded and help_give.message.contains("别名：item"), "help 应接受别名并显示元数据。"):
		return false
	if not _expect(not _registry.execute_line("help give extra", _ctx).succeeded, "help 多余参数必须失败。"):
		return false
	if not _expect(not _registry.execute_line("help missing", _ctx).succeeded, "help 未知命令必须失败。"):
		return false
	var cleared := _registry.execute_line("cls", _ctx)
	if not _expect(cleared.succeeded and cleared.message.is_empty(), "clear 应成功且不追加结果文本。"):
		return false
	if not _expect(_callback_counts["clear"] == 1, "clear 应只调用一次明确回调。"):
		return false
	return _expect(not _registry.execute_line("clear extra", _ctx).succeeded, "clear 不接受参数。")


# 验证 give 的配置查询、参数范围、别名和背包原子失败。
# 形参：无。
func _test_give_command() -> bool:
	if not _expect(_registry.execute_line("give 1001 2", _ctx).succeeded, "合法 give 应完整加入物品。"):
		return false
	if not _expect(_registry.execute_line("item 1001 1", _ctx).succeeded, "item 别名应该执行 give。"):
		return false
	if not _expect(_player.item_container.get_amount(1001) == 3, "两次 give 应通过正式背包接口累计物品。"):
		return false
	if not _expect(_player.item_container.try_remove_item(1001, 3), "give 测试应该能够清理已添加物品。"):
		return false

	var invalid_commands := PackedStringArray([
		"give missing 1",
		"give 1001 nope",
		"give 0 1",
		"give 1001 0",
		"give 1001 -1",
		"give 1001 1000001",
		"give 999999 1",
		"give 1001",
		"give 1001 1 extra",
	])
	for command: String in invalid_commands:
		var before := _player.item_container.get_total_amount()
		if not _expect(not _registry.execute_line(command, _ctx).succeeded, "非法 give 应失败：%s" % command):
			return false
		if not _expect(_player.item_container.get_total_amount() == before, "失败 give 不能修改背包。"):
			return false

	if not _expect(_player.item_container.try_add_item(1000, 480), "容量测试应该能够填满玩家背包。"):
		return false
	var before_full := _player.item_container.get_total_amount()
	var full_result := _registry.execute_line("give 1001 1", _ctx)
	if not _expect(not full_result.succeeded, "背包无法完整接收时 give 必须失败。"):
		return false
	if not _expect(_player.item_container.get_total_amount() == before_full, "容量不足不能部分添加物品。"):
		return false
	return _expect(_player.item_container.try_remove_item(1000, 480), "容量测试应该能够清理背包。")


# 验证 player.speed 的整数、小数、reset 和所有数值失败边界。
# 形参：无。
func _test_player_speed_command() -> bool:
	var default_speed := _player.speed
	if not _expect(_registry.execute_line("player.speed 300", _ctx).succeeded, "整数速度应该设置成功。"):
		return false
	if not _expect(is_equal_approx(_player.speed, 300.0), "整数速度没有写入当前玩家。"):
		return false
	if not _expect(_registry.execute_line("speed 90.5", _ctx).succeeded, "小数速度和别名应该设置成功。"):
		return false
	if not _expect(is_equal_approx(_player.speed, 90.5), "小数速度没有写入当前玩家。"):
		return false

	var invalid_values := PackedStringArray(["0", "-1", "nope", "nan", "inf", "5000.1"])
	for value: String in invalid_values:
		var before := _player.speed
		var result := _registry.execute_line("player.speed %s" % value, _ctx)
		if not _expect(not result.succeeded, "非法速度应该失败：%s" % value):
			return false
		if not _expect(_player.speed == before, "失败速度设置不能修改玩家。"):
			return false

	if not _expect(_registry.execute_line("player.speed reset", _ctx).succeeded, "reset 应恢复默认速度。"):
		return false
	return _expect(_player.speed == default_speed, "reset 没有恢复 Main 装配时的默认速度。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
