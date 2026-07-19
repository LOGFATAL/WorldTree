# 单区域世界解锁控制器：索引区域效果，验证配置双向绑定，并按稳定顺序应用已解锁效果。

extends Node
class_name RegionUnlockCtrl

# 当前区域内全部世界解锁效果；数组顺序就是同一解锁 ID 下的效果执行顺序。
@export var effects: Array[WorldUnlockEffectComp] = []

# 解锁 ID 到对应效果组件列表的索引。
var _effects_by_unlock_id: Dictionary[StringName, Array] = {}

# 效果索引是否已经建立。
var _index_built: bool = false

# 建立索引时发现的首个静态配置错误。
var _index_error: String = ""


# 节点就绪时建立解锁 ID 到效果组件的索引。
# 形参：无。
func _ready() -> void:
	_build_effect_index()


# 验证当前区域、正式配置和场景效果之间的双向绑定。
# region：拥有当前控制器和效果组件的区域。
# configured_ids：配置中明确属于当前区域的全部解锁 ID。
func validate_bindings(region: RegionCtrl, configured_ids: Array[StringName]) -> SystemResult:
	_ensure_effect_index()

	if not _index_error.is_empty():
		return SystemResult.failure(_index_error)
	if not is_instance_valid(region):
		return SystemResult.failure("世界解锁绑定缺少有效区域。")
	if get_parent() != region:
		return SystemResult.failure("RegionUnlockCtrl 必须是所属 RegionCtrl 的直接子节点。")

	var configured_id_set: Dictionary[StringName, bool] = {}
	for unlock_id: StringName in configured_ids:
		configured_id_set[unlock_id] = true
		if not _effects_by_unlock_id.has(unlock_id):
			return SystemResult.failure("区域 %s 缺少解锁 %s 的效果绑定。" % [region.region_id, unlock_id])

	for unlock_id: StringName in _effects_by_unlock_id:
		if not configured_id_set.has(unlock_id):
			return SystemResult.failure("区域 %s 存在未配置的解锁效果 %s。" % [region.region_id, unlock_id])

		var indexed_effects: Array[WorldUnlockEffectComp] = []
		indexed_effects.assign(_effects_by_unlock_id[unlock_id])
		for effect: WorldUnlockEffectComp in indexed_effects:
			if not region.is_ancestor_of(effect):
				return SystemResult.failure("解锁效果 %s 不属于区域 %s。" % [unlock_id, region.region_id])

			var validation := effect.can_apply_effect()
			if not validation.succeeded:
				return validation

	return SystemResult.success("区域世界解锁绑定有效。")


# 无副作用地检查指定解锁 ID 的全部效果是否可以应用。
# unlock_ids：准备在当前区域应用的稳定解锁 ID。
func can_apply_unlocks(unlock_ids: Array[StringName]) -> SystemResult:
	_ensure_effect_index()

	if not _index_error.is_empty():
		return SystemResult.failure(_index_error)

	for unlock_id: StringName in unlock_ids:
		if not _effects_by_unlock_id.has(unlock_id):
			return SystemResult.failure("当前区域缺少解锁 %s 的效果绑定。" % unlock_id)

		var indexed_effects: Array[WorldUnlockEffectComp] = []
		indexed_effects.assign(_effects_by_unlock_id[unlock_id])
		for effect: WorldUnlockEffectComp in indexed_effects:
			var validation := effect.can_apply_effect()
			if not validation.succeeded:
				return validation

	return SystemResult.success("区域世界解锁效果可以应用。")


# 按解锁 ID 升序和 Inspector 绑定顺序应用全部效果。
# unlock_ids：需要在当前区域正式应用的稳定解锁 ID。
func apply_unlocks(unlock_ids: Array[StringName]) -> SystemResult:
	var validation := can_apply_unlocks(unlock_ids)
	if not validation.succeeded:
		return validation

	var sorted_ids: Array[StringName] = []
	sorted_ids.assign(unlock_ids)
	sorted_ids.sort_custom(Callable(self, "_string_name_precedes"))

	for unlock_id: StringName in sorted_ids:
		var indexed_effects: Array[WorldUnlockEffectComp] = []
		indexed_effects.assign(_effects_by_unlock_id[unlock_id])

		for effect: WorldUnlockEffectComp in indexed_effects:
			effect.apply_effect()
			if not effect.is_effect_applied():
				return SystemResult.failure("解锁效果 %s 在预检通过后应用失败。" % unlock_id)

	return SystemResult.success("区域世界解锁效果已经应用。")


# 在隐藏读档候选中按稳定顺序同步应用全部永久效果。
# unlock_ids：需要在当前区域恢复的稳定解锁 ID。
func apply_restore_unlocks(unlock_ids: Array[StringName]) -> SystemResult:
	var validation := can_apply_unlocks(unlock_ids)
	if not validation.succeeded:
		return validation
	var sorted_ids: Array[StringName] = []
	sorted_ids.assign(unlock_ids)
	sorted_ids.sort_custom(Callable(self, "_string_name_precedes"))
	for unlock_id: StringName in sorted_ids:
		var indexed_effects: Array[WorldUnlockEffectComp] = []
		indexed_effects.assign(_effects_by_unlock_id[unlock_id])
		for effect: WorldUnlockEffectComp in indexed_effects:
			effect.apply_restore_effect()
			if not effect.is_effect_applied():
				return SystemResult.failure("解锁效果 %s 在恢复预检通过后应用失败。" % unlock_id)
	return SystemResult.success("区域世界解锁恢复效果已经同步应用。")


# 在需要查询前确保效果索引已经建立。
# 形参：无。
func _ensure_effect_index() -> void:
	if not _index_built:
		_build_effect_index()


# 按 unlock_id 建立效果索引，并保存首个静态错误。
# 形参：无。
func _build_effect_index() -> void:
	_effects_by_unlock_id.clear()
	_index_error = ""
	_index_built = true

	var seen_effects: Dictionary[int, bool] = {}
	for effect: WorldUnlockEffectComp in effects:
		if not is_instance_valid(effect):
			_index_error = "RegionUnlockCtrl 包含无效效果引用。"
			return
		if effect.unlock_id.is_empty():
			_index_error = "RegionUnlockCtrl 包含空 unlock_id。"
			return

		var effect_instance_id := effect.get_instance_id()
		if seen_effects.has(effect_instance_id):
			_index_error = "RegionUnlockCtrl 重复登记了同一个效果节点。"
			return
		seen_effects[effect_instance_id] = true

		var indexed_effects: Array[WorldUnlockEffectComp] = []
		if _effects_by_unlock_id.has(effect.unlock_id):
			indexed_effects.assign(_effects_by_unlock_id[effect.unlock_id])

		indexed_effects.append(effect)
		_effects_by_unlock_id[effect.unlock_id] = indexed_effects


# 按 StringName 的文本内容提供稳定字典序。
# left_id：左侧稳定 ID。
# right_id：右侧稳定 ID。
func _string_name_precedes(left_id: StringName, right_id: StringName) -> bool:
	return String(left_id) < String(right_id)
