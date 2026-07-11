extends RefCounted
class_name GameLog

# 游戏日志工具：统一日志级别、业务分类、结构化上下文和调用位置。
# 该类不保存运行时状态，所有接口都通过静态函数直接调用。

# 日志严重程度，用于选择对应的 Godot 输出接口。
enum Level {
	DEBUG,
	INFO,
	WARNING,
	ERROR,
}

# Release 构建允许输出的最低日志级别。
const RELEASE_MIN_LEVEL: int = Level.WARNING

# 通用系统日志分类。
const SYSTEM: StringName = &"SYSTEM"

# Luban 与运行时配置日志分类。
const CONFIG: StringName = &"CONFIG"

# 玩家与设施交互日志分类。
const INTERACTION: StringName = &"INTERACTION"

# 世界资源采集日志分类。
const COLLECTION: StringName = &"COLLECTION"

# 物品库存与容器日志分类。
const INVENTORY: StringName = &"INVENTORY"

# 设施实例与设施功能日志分类。
const FACILITY: StringName = &"FACILITY"

# 建筑建造、升级和修复日志分类。
const BUILDING: StringName = &"BUILDING"

# 世界树状态与成长日志分类。
const WORLD_TREE: StringName = &"WORLD_TREE"

# 存档读取与写入日志分类。
const SAVE: StringName = &"SAVE"

# 用户界面日志分类。
const UI: StringName = &"UI"

# 当前日志脚本路径，用于从调用栈中过滤 GameLog 自身。
const SCRIPT_PATH: String = "res://scripts/core/game_log.gd"


# 输出仅用于调试构建的日志，并自动附加调用位置。
# category：日志所属的业务分类。
# message：需要记录的主要信息。
# context：与本条日志相关的结构化字段。
static func debug(category: StringName, message: String, context: Dictionary = {}) -> void:
	_write(Level.DEBUG, category, message, context, true)


# 输出正常运行过程中的信息日志。
# category：日志所属的业务分类。
# message：需要记录的主要信息。
# context：与本条日志相关的结构化字段。
static func info(category: StringName, message: String, context: Dictionary = {}) -> void:
	_write(Level.INFO, category, message, context, false)


# 输出可恢复问题的警告日志，并在调试构建中附加调用位置。
# category：日志所属的业务分类。
# message：需要记录的警告信息。
# context：与本条日志相关的结构化字段。
static func warn(category: StringName, message: String, context: Dictionary = {}) -> void:
	_write(Level.WARNING, category, message, context, true)


# 输出程序或配置错误日志，并在调试构建中附加调用位置。
# category：日志所属的业务分类。
# message：需要记录的错误信息。
# context：与本条日志相关的结构化字段。
static func error(category: StringName, message: String, context: Dictionary = {}) -> void:
	_write(Level.ERROR, category, message, context, true)


# 根据日志级别格式化内容，并转交给对应的 Godot 输出接口。
# level：当前日志的严重程度。
# category：日志所属的业务分类。
# message：需要记录的主要信息。
# context：与本条日志相关的结构化字段。
# include_caller：是否尝试附加真实调用位置。
static func _write(
	level: Level,
	category: StringName,
	message: String,
	context: Dictionary,
	include_caller: bool
) -> void:
	if not _is_level_enabled(level):
		return

	var output := "[%s][%s] %s%s" % [
		_get_level_name(level),
		_get_category_name(category),
		message,
		_format_context(context),
	]

	if include_caller:
		output += _format_caller()

	# 开发构建把全部级别镜像到“输出”面板，便于按时间顺序观察完整流程。
	if OS.is_debug_build():
		print(output)
		if level == Level.WARNING:
			push_warning(output)
		elif level == Level.ERROR:
			push_error(output)
		return

	# Release 构建只输出达到 RELEASE_MIN_LEVEL 的日志。
	match level:
		Level.DEBUG, Level.INFO:
			print(output)
		Level.WARNING:
			push_warning(output)
		Level.ERROR:
			push_error(output)


# 判断当前构建是否允许输出指定日志级别。
# level：需要检查的日志严重程度。
static func _is_level_enabled(level: Level) -> bool:
	return OS.is_debug_build() or level >= RELEASE_MIN_LEVEL


# 返回日志级别对应的显示名称。
# level：需要转换的日志严重程度。
static func _get_level_name(level: Level) -> String:
	match level:
		Level.DEBUG:
			return "DEBUG"
		Level.INFO:
			return "INFO"
		Level.WARNING:
			return "WARN"
		Level.ERROR:
			return "ERROR"
		_:
			return "UNKNOWN"


# 返回日志分类名称；空分类会被统一归入 SYSTEM。
# category：需要转换的业务分类。
static func _get_category_name(category: StringName) -> String:
	if category.is_empty():
		return String(SYSTEM)
	return String(category)


# 把结构化上下文字段转换成紧凑的单行文本。
# context：需要格式化的键值数据。
static func _format_context(context: Dictionary) -> String:
	if context.is_empty():
		return ""

	var fields: PackedStringArray = []
	for key: Variant in context:
		fields.append("%s=%s" % [str(key), _format_value(context[key])])
	return " | %s" % " ".join(fields)


# 把上下文字段值转换成适合日志阅读的单行文本。
# value：需要格式化的字段值。
static func _format_value(value: Variant) -> String:
	if value is Dictionary or value is Array:
		return JSON.stringify(value)
	return str(value)


# 在调试构建中生成真实调用位置文本。
# 形参：无。
static func _format_caller() -> String:
	if not OS.is_debug_build():
		return ""

	var caller := _find_caller()
	if caller.is_empty():
		return ""

	var source: String = caller.get("source", "unknown")
	var function_name: String = caller.get("function", "unknown")
	var line: int = caller.get("line", 0)
	return "\nAt: %s:%d::%s()" % [source, line, function_name]


# 从当前调用栈中查找第一层不属于 GameLog 的调用者。
# 形参：无。
static func _find_caller() -> Dictionary:
	for frame: Dictionary in get_stack():
		if String(frame.get("source", "")) != SCRIPT_PATH:
			return frame
	return {}
