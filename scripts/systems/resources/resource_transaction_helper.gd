extends Object
class_name ResourceTransactionHelper

# 资源交易辅助：集中处理资源堆叠的检查、扣除、发放和显示文本。
# 它不保存状态，只操作调用方传入的 ResourceBank。


# 创建一个临时资源堆叠数组，用作配置缺失时的安全兜底。
# 形参 resource_id：资源稳定 ID；amount：资源数量。
static func make_single_resource_stack(resource_id: StringName, amount: int) -> Array[ResourceStackDef]:
	var stack: ResourceStackDef = ResourceStackDef.new()
	stack.resource_id = resource_id
	stack.amount = amount

	var stacks: Array[ResourceStackDef] = []
	stacks.append(stack)
	return stacks


# 查找第一条当前库存不足的资源堆叠。
# 形参 resource_bank：资源银行；stacks：需要检查的资源堆叠数组。
static func find_missing_resource_stack(resource_bank: ResourceBank, stacks: Array[ResourceStackDef]) -> ResourceStackDef:
	if resource_bank == null:
		return null

	for stack in stacks:
		if stack == null:
			continue
		if not resource_bank.can_spend(stack.resource_id, stack.get_safe_amount()):
			return stack
	return null


# 批量扣除资源堆叠；调用前应先确认库存足够。
# 形参 resource_bank：资源银行；stacks：需要扣除的资源堆叠数组。
static func spend_resource_stacks(resource_bank: ResourceBank, stacks: Array[ResourceStackDef]) -> void:
	if resource_bank == null:
		return

	for stack in stacks:
		if stack == null:
			continue
		resource_bank.spend_resource(stack.resource_id, stack.get_safe_amount())


# 批量增加资源堆叠。
# 形参 resource_bank：资源银行；stacks：需要增加的资源堆叠数组。
static func add_resource_stacks(resource_bank: ResourceBank, stacks: Array[ResourceStackDef]) -> void:
	if resource_bank == null:
		return

	for stack in stacks:
		if stack == null:
			continue
		resource_bank.add_resource(stack.resource_id, stack.get_safe_amount())


# 把资源堆叠数组格式化为中文反馈文本。
# 形参 stacks：需要显示的资源堆叠数组；resource_bank：可选资源银行；definition_db：可选定义库。
static func format_resource_stacks(stacks: Array[ResourceStackDef], resource_bank: ResourceBank = null, definition_db: Node = null) -> String:
	if stacks.size() == 0:
		return "无"

	var parts: PackedStringArray = PackedStringArray()
	for stack in stacks:
		if stack == null:
			continue
		parts.append(ResourceTransactionHelper.resource_stack_to_label(stack, resource_bank, definition_db))
	if parts.is_empty():
		return "无"
	return "、".join(parts)


# 把单条资源堆叠格式化为中文反馈文本。
# 形参 stack：需要显示的资源堆叠；resource_bank：可选资源银行；definition_db：可选定义库。
static func resource_stack_to_label(stack: ResourceStackDef, resource_bank: ResourceBank = null, definition_db: Node = null) -> String:
	if stack == null:
		return "无效资源"
	return "%s x%d" % [ResourceTransactionHelper.get_resource_display_name(stack.resource_id, resource_bank, definition_db), stack.get_safe_amount()]


# 返回资源显示名，优先使用 ResourceBank，其次使用 DefinitionDb。
# 形参 resource_id：资源稳定 ID；resource_bank：可选资源银行；definition_db：可选定义库。
static func get_resource_display_name(resource_id: StringName, resource_bank: ResourceBank = null, definition_db: Node = null) -> String:
	if resource_bank != null:
		return resource_bank.get_resource_display_name(resource_id)

	if definition_db != null and definition_db.has_method("get_resource_display_name"):
		var raw_display_name: Variant = definition_db.call("get_resource_display_name", resource_id)
		return str(raw_display_name)

	return String(resource_id)


# 把资源堆叠数组转换成字典数组，供 HUD、调试或未来存档查看。
# 形参 stacks：需要转换的资源堆叠数组；resource_bank：可选资源银行；definition_db：可选定义库。
static func resource_stacks_to_dictionaries(stacks: Array[ResourceStackDef], resource_bank: ResourceBank = null, definition_db: Node = null) -> Array[Dictionary]:
	var snapshots: Array[Dictionary] = []
	for stack in stacks:
		if stack == null:
			continue
		var snapshot: Dictionary = stack.to_dictionary()
		snapshot["display_name"] = ResourceTransactionHelper.get_resource_display_name(stack.resource_id, resource_bank, definition_db)
		snapshots.append(snapshot)
	return snapshots