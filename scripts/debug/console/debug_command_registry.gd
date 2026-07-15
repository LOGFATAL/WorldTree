extends RefCounted
class_name DebugCommandRegistry

# 调试命令注册表：负责显式注册、受限分词、稳定查找和同步执行。

# 单行命令允许的最大字符数。
const MAX_INPUT_LENGTH: int = 512

# 一条命令允许的最大参数数量，不包含命令名。
const MAX_ARGUMENT_COUNT: int = 32

# 按规范名保存的命令集合。
var _commands: Dictionary[StringName, DebugCommand] = {}

# 同时包含规范名和别名的命令查找表。
var _lookup: Dictionary[StringName, DebugCommand] = {}


# 注册一个命令及其全部别名；合同冲突属于开发错误。
# command：准备加入当前控制台的无状态命令对象。
func register(command: DebugCommand) -> void:
	assert(command != null, "DebugCommandRegistry：不能注册空命令。")
	var canonical_name := _normalize_name(command.get_name())
	assert(not canonical_name.is_empty(), "DebugCommandRegistry：命令规范名不能为空。")
	assert(_is_valid_name(String(canonical_name)), "DebugCommandRegistry：命令规范名包含非法字符。")
	assert(canonical_name == command.get_name(), "DebugCommandRegistry：命令规范名必须使用小写。")
	assert(not _lookup.has(canonical_name), "DebugCommandRegistry：命令规范名或别名冲突。")

	_commands[canonical_name] = command
	_lookup[canonical_name] = command
	for alias_text: String in command.get_aliases():
		var alias := _normalize_name(StringName(alias_text))
		assert(not alias.is_empty(), "DebugCommandRegistry：命令别名不能为空。")
		assert(_is_valid_name(String(alias)), "DebugCommandRegistry：命令别名包含非法字符。")
		assert(alias == StringName(alias_text), "DebugCommandRegistry：命令别名必须使用小写。")
		assert(not _lookup.has(alias), "DebugCommandRegistry：命令规范名或别名冲突。")
		_lookup[alias] = command


# 分词、查找并同步执行一行命令。
# raw_text：LineEdit 提交的完整原始文本。
# ctx：当前 Main 装配的命令上下文。
func execute_line(raw_text: String, ctx: DebugCommandCtx) -> SystemResult:
	var tokenized := _tokenize(raw_text)
	if not bool(tokenized["succeeded"]):
		return SystemResult.failure(String(tokenized["message"]))

	var tokens := tokenized["tokens"] as PackedStringArray
	var command_name := _normalize_name(StringName(tokens[0]))
	var command := find(command_name)
	if command == null:
		return SystemResult.failure("未知命令：%s。输入 help 查看可用命令。" % tokens[0])

	var args := PackedStringArray()
	for index: int in range(1, tokens.size()):
		args.append(tokens[index])
	return command.execute(args, ctx)


# 按规范名或别名查找命令，输入大小写不敏感。
# command_name：准备查找的命令名。
func find(command_name: StringName) -> DebugCommand:
	return _lookup.get(_normalize_name(command_name)) as DebugCommand


# 按规范名排序返回全部命令。
# 形参：无。
func get_commands() -> Array[DebugCommand]:
	var names: Array[String] = []
	for command_name: StringName in _commands:
		names.append(String(command_name))
	names.sort()

	var result: Array[DebugCommand] = []
	for command_name: String in names:
		result.append(_commands[StringName(command_name)])
	return result


# 按规范名排序返回匹配前缀的补全候选。
# prefix：用户尚未完成的第一个命令词。
func get_completions(prefix: String) -> PackedStringArray:
	var normalized_prefix := prefix.to_lower()
	var result := PackedStringArray()
	for command: DebugCommand in get_commands():
		var command_name := String(command.get_name())
		if command_name.begins_with(normalized_prefix):
			result.append(command_name)
	return result


# 把命令名统一为小写 StringName。
# command_name：规范名、别名或用户输入名。
func _normalize_name(command_name: StringName) -> StringName:
	return StringName(String(command_name).to_lower())


# 验证命令名只包含小写 ASCII、数字、点、下划线和短横线。
# command_name：准备注册的规范名或别名。
func _is_valid_name(command_name: String) -> bool:
	for index: int in command_name.length():
		var code := command_name.unicode_at(index)
		var is_lowercase := code >= 97 and code <= 122
		var is_digit := code >= 48 and code <= 57
		if not is_lowercase and not is_digit and code not in [45, 46, 95]:
			return false
	return not command_name.is_empty()


# 按冻结语法把原始命令拆成命令名和参数。
# raw_text：尚未去除引号或转义的完整输入。
func _tokenize(raw_text: String) -> Dictionary:
	if raw_text.length() > MAX_INPUT_LENGTH:
		return _tokenize_failure("命令长度不能超过 %d 个字符。" % MAX_INPUT_LENGTH)

	var tokens := PackedStringArray()
	var current := ""
	var token_started := false
	var in_quotes := false
	var escaping := false
	for index: int in raw_text.length():
		var character := raw_text.substr(index, 1)
		if escaping:
			if character != "\"" and character != "\\":
				return _tokenize_failure("双引号内只支持 \\\" 和 \\\\ 转义。")
			current += character
			escaping = false
			token_started = true
			continue

		if in_quotes:
			if character == "\\":
				escaping = true
			elif character == "\"":
				in_quotes = false
			else:
				current += character
			token_started = true
			continue

		if character == "\"":
			in_quotes = true
			token_started = true
		elif character == " " or character == "\t":
			if token_started:
				tokens.append(current)
				current = ""
				token_started = false
		elif character in [";", "|", "<", ">", "'", "$"]:
			return _tokenize_failure("当前控制台不支持命令串联、重定向、变量或单引号语法。")
		else:
			current += character
			token_started = true

	if escaping:
		return _tokenize_failure("命令末尾存在悬空转义。")
	if in_quotes:
		return _tokenize_failure("命令中存在未闭合的双引号。")
	if token_started:
		tokens.append(current)
	if tokens.is_empty():
		return _tokenize_failure("命令不能为空。")
	if tokens.size() - 1 > MAX_ARGUMENT_COUNT:
		return _tokenize_failure("命令参数不能超过 %d 个。" % MAX_ARGUMENT_COUNT)
	return {"succeeded": true, "message": "", "tokens": tokens}


# 创建统一的分词失败结果。
# message：面向开发者的具体语法错误。
func _tokenize_failure(message: String) -> Dictionary:
	return {"succeeded": false, "message": message, "tokens": PackedStringArray()}
