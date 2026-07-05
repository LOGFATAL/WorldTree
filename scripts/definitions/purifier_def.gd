extends Resource
class_name PurifierDef

# 净化器定义：描述一种净化器的稳定 ID、显示名和所有升级等级。
# 它只保存静态配置；“当前是哪一级”属于运行时状态或存档。

# 净化器类型 ID；用于数据引用、存档和未来建造系统识别设备类型。
@export var purifier_id: StringName = &"simple_purifier"

# 净化器显示名；用于 HUD、交互反馈和调试输出。
@export var display_name: String = "简易净化器"

# 等级配置列表；每个元素应当是 PurifierLevelDef。
@export var levels: Array[Resource] = []


# 返回请求等级对应的配置；找不到时返回第一个有效等级作为兜底。
# 形参 requested_level：希望读取的净化器等级，通常来自运行时状态。
func get_level_def(requested_level: int) -> PurifierLevelDef:
	var safe_requested_level: int = requested_level
	if safe_requested_level < 1:
		safe_requested_level = 1

	var fallback_level_def: PurifierLevelDef = null
	for raw_level_def in levels:
		var level_def: PurifierLevelDef = raw_level_def as PurifierLevelDef
		if level_def == null:
			continue
		if fallback_level_def == null:
			fallback_level_def = level_def
		if level_def.get_safe_level() == safe_requested_level:
			return level_def

	return fallback_level_def


# 判断指定等级是否存在有效配置。
# 形参 requested_level：需要检查的净化器等级。
func has_level(requested_level: int) -> bool:
	var safe_requested_level: int = requested_level
	if safe_requested_level < 1:
		safe_requested_level = 1

	for raw_level_def in levels:
		var level_def: PurifierLevelDef = raw_level_def as PurifierLevelDef
		if level_def == null:
			continue
		if level_def.get_safe_level() == safe_requested_level:
			return true

	return false


# 返回当前定义中配置过的最高等级。
# 形参：无。
func get_highest_level() -> int:
	var highest_level: int = 1
	for raw_level_def in levels:
		var level_def: PurifierLevelDef = raw_level_def as PurifierLevelDef
		if level_def == null:
			continue
		var safe_level: int = level_def.get_safe_level()
		if safe_level > highest_level:
			highest_level = safe_level

	return highest_level


# 返回指定等级的输入资源数组；缺失配置时返回空数组。
# 形参 requested_level：希望读取的净化器等级。
func get_input_stacks(requested_level: int) -> Array[ResourceStackDef]:
	var level_def: PurifierLevelDef = get_level_def(requested_level)
	if level_def == null:
		return []
	return level_def.get_input_stacks()


# 返回指定等级的输出资源数组；缺失配置时返回空数组。
# 形参 requested_level：希望读取的净化器等级。
func get_output_stacks(requested_level: int) -> Array[ResourceStackDef]:
	var level_def: PurifierLevelDef = get_level_def(requested_level)
	if level_def == null:
		return []
	return level_def.get_output_stacks()


# 返回指定等级的升级消耗数组；缺失配置时返回空数组。
# 形参 requested_level：希望读取的净化器等级。
func get_upgrade_cost_stacks(requested_level: int) -> Array[ResourceStackDef]:
	var level_def: PurifierLevelDef = get_level_def(requested_level)
	if level_def == null:
		return []
	return level_def.get_upgrade_cost_stacks()


# 返回指定等级的特殊效果数组；缺失配置时返回空数组。
# 形参 requested_level：希望读取的净化器等级。
func get_effect_defs(requested_level: int) -> Array[PurifierEffectDef]:
	var level_def: PurifierLevelDef = get_level_def(requested_level)
	if level_def == null:
		return []
	return level_def.get_effect_defs()


# 返回指定等级的输入资源 ID；配置缺失时兜底为 polluted_water。
# 形参 requested_level：希望读取的净化器等级。
func get_input_resource_id(requested_level: int) -> StringName:
	var input_stacks: Array[ResourceStackDef] = get_input_stacks(requested_level)
	if input_stacks.size() == 0:
		return &"polluted_water"
	var first_stack: ResourceStackDef = input_stacks[0]
	return first_stack.resource_id


# 返回指定等级的安全输入数量；配置缺失时兜底为 1。
# 形参 requested_level：希望读取的净化器等级。
func get_input_amount(requested_level: int) -> int:
	var input_stacks: Array[ResourceStackDef] = get_input_stacks(requested_level)
	if input_stacks.size() == 0:
		return 1
	var first_stack: ResourceStackDef = input_stacks[0]
	return first_stack.get_safe_amount()


# 返回指定等级的输出资源 ID；配置缺失时兜底为 clean_water。
# 形参 requested_level：希望读取的净化器等级。
func get_output_resource_id(requested_level: int) -> StringName:
	var output_stacks: Array[ResourceStackDef] = get_output_stacks(requested_level)
	if output_stacks.size() == 0:
		return &"clean_water"
	var first_stack: ResourceStackDef = output_stacks[0]
	return first_stack.resource_id


# 返回指定等级的安全输出数量；配置缺失时兜底为 1。
# 形参 requested_level：希望读取的净化器等级。
func get_output_amount(requested_level: int) -> int:
	var output_stacks: Array[ResourceStackDef] = get_output_stacks(requested_level)
	if output_stacks.size() == 0:
		return 1
	var first_stack: ResourceStackDef = output_stacks[0]
	return first_stack.get_safe_amount()