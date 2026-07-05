extends RefCounted
class_name RuleTextFormatter

# 规则文本格式化器：把水循环导出的字典快照统一拼成 HUD / 面板可读的中文短文本。
# 它不读取节点、不修改状态，只负责把数据转成显示字符串。


# 格式化只有产出的规则，例如“污水池采集：污水 x1”。
# 形参 state：规则状态快照；fallback_name：状态缺失时使用的显示名。
static func format_named_output_rule(state: Dictionary, fallback_name: String) -> String:
	var display_name: String = str(state.get("display_name", fallback_name))
	var outputs: Array = get_stack_array(state, "outputs")
	if outputs.size() == 0:
		return "%s：未配置" % display_name
	return "%s：%s" % [display_name, format_stack_array(outputs)]


# 格式化输入到输出的转换规则，例如“简易净化器：2级污水 x1 -> 淡水 x2”。
# 形参 state：规则状态快照；fallback_name：状态缺失时使用的显示名。
static func format_conversion_rule(state: Dictionary, fallback_name: String) -> String:
	var display_name: String = str(state.get("display_name", fallback_name))
	var inputs: Array = get_stack_array(state, "inputs")
	var outputs: Array = get_stack_array(state, "outputs")
	if inputs.size() == 0 or outputs.size() == 0:
		return "%s：未配置" % display_name

	var level_text: String = ""
	if state.has("level"):
		level_text = "%d级" % int(state.get("level", 1))

	return "%s：%s%s -> %s" % [
		display_name,
		level_text,
		format_stack_array(inputs),
		format_stack_array(outputs),
	]


# 从状态字典里读取资源堆叠数组。
# 形参 state：规则状态快照；key：要读取的字段名。
static func get_stack_array(state: Dictionary, key: String) -> Array:
	var raw_value: Variant = state.get(key, [])
	if raw_value is Array:
		return raw_value as Array
	return []


# 把资源堆叠字典数组格式化为中文显示。
# 形参 stacks：资源堆叠字典数组。
static func format_stack_array(stacks: Array) -> String:
	if stacks.size() == 0:
		return "无"

	var parts: PackedStringArray = PackedStringArray()
	for raw_stack in stacks:
		if raw_stack is Dictionary:
			parts.append(format_stack_dictionary(raw_stack as Dictionary))
	if parts.size() == 0:
		return "无"
	return "、".join(parts)


# 把单个资源堆叠字典格式化为中文显示。
# 形参 stack：包含 resource_id/display_name/amount 的资源堆叠字典。
static func format_stack_dictionary(stack: Dictionary) -> String:
	var display_name: String = str(stack.get("display_name", stack.get("resource_id", "资源")))
	var amount: int = int(stack.get("amount", 0))
	return "%s x%d" % [display_name, amount]