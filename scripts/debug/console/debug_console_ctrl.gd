extends Control
class_name DebugConsoleCtrl

# 开发者控制台：管理 debug-build 输入、输出、历史、补全和运行状态恢复。

# 控制台切换键对应的 InputMap action。
const TOGGLE_ACTION: StringName = &"debug_console_toggle"

# 输出和命令历史的固定容量。
const MAX_OUTPUT_LINES: int = 200
const MAX_HISTORY_ENTRIES: int = 50

# 控制台三类输出使用的固定颜色。
const INPUT_COLOR: Color = Color(0.72, 0.82, 0.9)
const SUCCESS_COLOR: Color = Color(0.55, 0.88, 0.62)
const ERROR_COLOR: Color = Color(1.0, 0.5, 0.48)
const INFO_COLOR: Color = Color(0.82, 0.82, 0.76)

# Main 永久持有的唯一玩家。
@export var player: PlayerCtrl = null

# Main 永久持有的区域宿主。
@export var region_host: RegionHostCtrl = null

# Main 场景级输入控制器。
@export var game_input_ctrl: GameInputCtrl = null

# 显示控制台输出历史。
@onready var _output: RichTextLabel = %Output

# 接收当前命令文本。
@onready var _command_input: LineEdit = %CommandInput

# 当前进程显式注册的命令集合。
var _registry: DebugCommandRegistry = null

# 每条命令共享的当前 Main 依赖。
var _context: DebugCommandCtx = null

# 按逻辑行保存的控制台输出与颜色。
var _output_entries: Array[Dictionary] = []

# 当前进程内最近执行的非空命令。
var _command_history: Array[String] = []

# 当前历史浏览位置；-1 表示正在编辑新命令。
var _history_index: int = -1

# Main 场景装配时玩家的默认速度。
var _default_player_speed: float = 0.0

# 打开控制台前玩家的移动允许状态。
var _movement_was_enabled: bool = true

# 当前控制台是否已经完成打开事务。
var _is_open: bool = false

# 当前构建是否允许创建和使用开发者命令。
var _console_enabled: bool = false


# 初始化 debug-build 命令、上下文和输入信号；release build 保持完全停用。
# 形参：无。
func _ready() -> void:
	hide()
	assert(_output != null, "DebugConsoleCtrl：缺少 Output。")
	assert(_command_input != null, "DebugConsoleCtrl：缺少 CommandInput。")
	_console_enabled = OS.is_debug_build()
	if not _console_enabled:
		set_process_input(false)
		return

	_registry = DebugCommandRegistry.new()
	_register_commands()
	_default_player_speed = player.speed if is_instance_valid(player) else 0.0
	_context = DebugCommandCtx.new(
		player,
		region_host,
		game_input_ctrl,
		_registry,
		_default_player_speed,
		clear_console_output,
		close_console
	)
	_command_input.text_submitted.connect(_on_command_submitted)
	_command_input.gui_input.connect(_on_command_input_gui_input)


# 最高优先级消费控制台切换键和打开期间的 Esc。
# event：Godot 传入的原始输入事件。
func _input(event: InputEvent) -> void:
	if not _console_enabled or not event.is_pressed():
		return
	var key_event := event as InputEventKey
	if key_event != null and key_event.echo:
		return

	if event.is_action_pressed(TOGGLE_ACTION):
		get_viewport().set_input_as_handled()
		if _is_open:
			close_console()
		else:
			try_open_console()
		return

	if _is_open and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_console()


# 尝试打开控制台并同步冻结当前玩家控制。
# 形参：无。
func try_open_console() -> bool:
	if not _console_enabled or _is_open:
		return false
	if not _validate_runtime_dependencies():
		return false
	if region_host.is_traveling():
		return false

	_movement_was_enabled = player.is_movement_enabled()
	game_input_ctrl.set_input_blocked(true)
	player.set_movement_enabled(false)
	_is_open = true
	show()
	move_to_front()
	_focus_command_input.call_deferred()
	return true


# 关闭控制台，并按固定顺序恢复打开前的玩家和输入状态。
# 形参：无。
func close_console() -> void:
	if not _is_open:
		return
	_is_open = false
	hide()
	if is_instance_valid(_command_input) and _command_input.is_inside_tree():
		_command_input.release_focus()
	if is_instance_valid(game_input_ctrl):
		game_input_ctrl.set_input_blocked(false)
	if is_instance_valid(player):
		player.set_movement_enabled(_movement_was_enabled)
	if is_instance_valid(game_input_ctrl):
		game_input_ctrl.suppress_interact_until_release()
	if is_instance_valid(get_viewport()):
		get_viewport().gui_release_focus()


# 返回当前控制台是否已经打开。
# 形参：无。
func is_console_open() -> bool:
	return _is_open


# 返回当前 debug build 使用的命令注册表。
# 形参：无。
func get_registry() -> DebugCommandRegistry:
	return _registry


# 清空控制台输出，但保留当前进程的命令历史。
# 形参：无。
func clear_console_output() -> void:
	_output_entries.clear()
	if is_instance_valid(_output):
		_output.clear()


# 节点意外退出时恢复控制台持有的输入和玩家状态。
# 形参：无。
func _exit_tree() -> void:
	if _is_open:
		close_console()


# 显式注册首版五个无状态调试命令。
# 形参：无。
func _register_commands() -> void:
	_registry.register(DebugHelpCommand.new())
	_registry.register(DebugClearCommand.new())
	_registry.register(DebugGiveCommand.new())
	_registry.register(DebugPlayerSpeedCommand.new())
	_registry.register(DebugTravelCommand.new())


# 验证打开控制台所需的三个 Main 运行对象。
# 形参：无。
func _validate_runtime_dependencies() -> bool:
	if not is_instance_valid(player):
		GameLog.error(GameLog.UI, "开发者控制台缺少有效玩家。")
		return false
	if not is_instance_valid(region_host):
		GameLog.error(GameLog.UI, "开发者控制台缺少有效 RegionHostCtrl。")
		return false
	if not is_instance_valid(game_input_ctrl):
		GameLog.error(GameLog.UI, "开发者控制台缺少有效 GameInputCtrl。")
		return false
	return true


# 把焦点和光标放回命令输入框末尾。
# 形参：无。
func _focus_command_input() -> void:
	if not _is_open or not is_instance_valid(_command_input):
		return
	_command_input.grab_focus()
	_command_input.caret_column = _command_input.text.length()


# 记录、执行并显示一条 LineEdit 提交的非空命令。
# raw_text：开发者刚提交的完整命令文本。
func _on_command_submitted(raw_text: String) -> void:
	_command_input.clear()
	_history_index = -1
	if raw_text.strip_edges().is_empty():
		_focus_command_input()
		return

	_record_history(raw_text)
	_append_output("> %s" % raw_text, INPUT_COLOR)
	var result := _registry.execute_line(raw_text, _context)
	if not result.message.is_empty():
		var prefix := "[OK] " if result.succeeded else "[ERR] "
		var color := SUCCESS_COLOR if result.succeeded else ERROR_COLOR
		_append_output("%s%s" % [prefix, result.message], color)
	if _is_open:
		_focus_command_input()


# 在 LineEdit 内处理 Up、Down 和 Tab，不把它们传给默认 GUI 行为。
# event：CommandInput 收到的 GUI 输入事件。
func _on_command_input_gui_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	match key_event.keycode:
		KEY_UP:
			_show_previous_history()
			_command_input.accept_event()
		KEY_DOWN:
			_show_next_history()
			_command_input.accept_event()
		KEY_TAB:
			_complete_command_name()
			_command_input.accept_event()


# 把非连续重复命令加入固定容量历史。
# raw_text：刚刚执行的原始命令。
func _record_history(raw_text: String) -> void:
	if not _command_history.is_empty() and _command_history.back() == raw_text:
		return
	_command_history.append(raw_text)
	if _command_history.size() > MAX_HISTORY_ENTRIES:
		_command_history.pop_front()


# 显示历史中的上一条命令，并稳定停在最旧边界。
# 形参：无。
func _show_previous_history() -> void:
	if _command_history.is_empty():
		return
	if _history_index < 0:
		_history_index = _command_history.size() - 1
	else:
		_history_index = maxi(_history_index - 1, 0)
	_set_input_text(_command_history[_history_index])


# 显示历史中的下一条命令；越过最新记录后恢复空输入。
# 形参：无。
func _show_next_history() -> void:
	if _history_index < 0:
		return
	if _history_index < _command_history.size() - 1:
		_history_index += 1
		_set_input_text(_command_history[_history_index])
		return
	_history_index = -1
	_set_input_text("")


# 设置输入框文本并把光标移动到末尾。
# value：准备显示的命令历史或补全结果。
func _set_input_text(value: String) -> void:
	_command_input.text = value
	_command_input.caret_column = value.length()


# 对第一个命令词执行单匹配或共同前缀补全。
# 形参：无。
func _complete_command_name() -> void:
	var prefix := _command_input.text
	if prefix.contains(" ") or prefix.contains("\t"):
		return
	var completions := _registry.get_completions(prefix)
	if completions.is_empty():
		return
	if completions.size() == 1:
		_set_input_text(completions[0])
		return

	var common_prefix := _get_common_prefix(completions)
	if common_prefix.length() > prefix.length():
		_set_input_text(common_prefix)
	_append_output("候选：%s" % ", ".join(completions), INFO_COLOR)


# 返回一组已排序命令名的最长共同前缀。
# values：至少包含两个规范命令名的补全候选。
func _get_common_prefix(values: PackedStringArray) -> String:
	var common := values[0]
	for index: int in range(1, values.size()):
		while not values[index].begins_with(common) and not common.is_empty():
			common = common.substr(0, common.length() - 1)
	return common


# 按换行拆分并追加固定颜色输出，超过容量时移除最旧逻辑行。
# text：已经由控制台添加固定前缀的可信纯文本。
# color：当前输入、成功、失败或候选信息的固定颜色。
func _append_output(text: String, color: Color) -> void:
	for line: String in text.split("\n", true):
		_output_entries.append({"text": line, "color": color})
	while _output_entries.size() > MAX_OUTPUT_LINES:
		_output_entries.pop_front()
	_render_output()


# 使用 RichTextLabel 栈 API 重绘纯文本输出，避免命令文本注入 BBCode。
# 形参：无。
func _render_output() -> void:
	_output.clear()
	for entry: Dictionary in _output_entries:
		_output.push_color(entry["color"] as Color)
		_output.add_text(String(entry["text"]))
		_output.add_text("\n")
		_output.pop()
