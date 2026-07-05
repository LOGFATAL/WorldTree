extends RefCounted
class_name SystemResult

# 系统操作结果：用于统一表达某个系统操作是否成功、给 UI 的反馈文本，以及附带变化数据。
# 它本身不执行任何逻辑，只是跨系统传递结果的轻量对象。

# 操作是否成功。
var succeeded: bool = false

# 操作产生的反馈文本；可为空。
var message: String = ""

# 操作附带的变化数据；键和值由具体系统约定。
var changes: Dictionary = {}


# 配置当前结果对象并返回自身，方便链式创建。
# 形参 success_value：是否成功；message_value：反馈文本；changes_value：附带变化数据。
func setup(success_value: bool, message_value: String = "", changes_value: Dictionary = {}) -> SystemResult:
	succeeded = success_value
	message = message_value
	changes = changes_value.duplicate(true)
	return self


# 判断结果是否成功。
# 形参：无。
func is_success() -> bool:
	return succeeded


# 返回可调试或未来存档查看的字典快照。
# 形参：无。
func to_dictionary() -> Dictionary:
	return {
		"succeeded": succeeded,
		"message": message,
		"changes": changes.duplicate(true),
	}