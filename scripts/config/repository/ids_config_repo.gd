extends RefCounted
class_name IdsConfigRepo

# 可交互对象 ID 配置仓库：解析规范 ID 段，并提供 object_id 到 ObjectKind 的唯一查询入口。

# 当前正式 ID 段及其 ObjectKind 合同。
const REQUIRED_SEGMENT_KINDS: Dictionary[int, int] = {
	10000: GlobalConfig.ObjectKind.FACILITY,
	20000: GlobalConfig.ObjectKind.NPC,
	30000: GlobalConfig.ObjectKind.TWIGLING,
	40000: GlobalConfig.ObjectKind.RESOURCE_POINT,
	100000: GlobalConfig.ObjectKind.SPECIAL,
}

# 当前有效的 ObjectKind 枚举值。
const VALID_OBJECT_KINDS: Array[int] = [
	GlobalConfig.ObjectKind.FACILITY,
	GlobalConfig.ObjectKind.NPC,
	GlobalConfig.ObjectKind.TWIGLING,
	GlobalConfig.ObjectKind.RESOURCE_POINT,
	GlobalConfig.ObjectKind.SPECIAL,
]

# Luban 生成的对象 ID 段配置表。
var _table: GlobalConfig.CommonTbIds


# 创建对象 ID 配置仓库。
# table_value：Luban 生成的对象 ID 段配置表。
func _init(table_value: GlobalConfig.CommonTbIds) -> void:
	assert(table_value != null, "IdsConfigRepo：对象 ID 配置表不能为空。")
	_table = table_value


# 根据任意可交互对象 ID 查询命中的规范段配置。
# object_id：需要解析的正整数对象 ID。
func get_info(object_id: int) -> GlobalConfig.CommonIds:
	var segment_id := get_canonical_segment(object_id)
	return _table.get_item(segment_id) if segment_id > 0 else null


# 根据任意可交互对象 ID 查询唯一 ObjectKind；无映射时返回 0。
# object_id：需要解析的正整数对象 ID。
func get_object_kind(object_id: int) -> int:
	var info := get_info(object_id)
	return info.object_kind if info != null else 0


# 使用纯整数运算计算对象 ID 所属的规范段首 ID。
# object_id：需要解析的正整数对象 ID。
func get_canonical_segment(object_id: int) -> int:
	if object_id <= 0:
		return 0

	var divisor := 1
	while object_id >= divisor * 10:
		divisor *= 10
	return object_id - object_id % divisor


# 验证全部 ID 段定义、枚举值、唯一性和当前正式映射。
# 形参：无。
func validate_catalog() -> SystemResult:
	var infos := _table.get_data_list()
	if infos.is_empty():
		return SystemResult.failure("对象 ID 段配置不能为空。")

	var seen_segments: Dictionary[int, bool] = {}
	for info: GlobalConfig.CommonIds in infos:
		if info.id <= 0 or get_canonical_segment(info.id) != info.id:
			return SystemResult.failure("对象 ID 段不是规范段首 ID：%d。" % info.id)
		if seen_segments.has(info.id):
			return SystemResult.failure("对象 ID 段重复：%d。" % info.id)
		if info.object_kind not in VALID_OBJECT_KINDS:
			return SystemResult.failure("对象 ID 段 %d 使用了无效 ObjectKind。" % info.id)
		seen_segments[info.id] = true

	for segment_id: int in REQUIRED_SEGMENT_KINDS:
		var info := _table.get_item(segment_id)
		if info == null:
			return SystemResult.failure("缺少正式对象 ID 段：%d。" % segment_id)
		if info.object_kind != REQUIRED_SEGMENT_KINDS[segment_id]:
			return SystemResult.failure("对象 ID 段 %d 的 ObjectKind 不符合正式映射。" % segment_id)

	return SystemResult.success("对象 ID 段配置有效。")
