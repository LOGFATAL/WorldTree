extends RefCounted
class_name TwiglingWorkRequest

# 小人工作需求公共数据：保存玩家意图、生命周期、分配限制和稳定身份。

# 需求是完成一次总量，还是持续维持目标条件。
enum Mode {
	ONE_SHOT,
	STANDING,
}

# 需求是否参与调度，或正在安全暂停、暂停、删除。
enum Lifecycle {
	ACTIVE,
	PAUSING,
	PAUSED,
	CANCELLING,
}

# 需求允许任意合格小人，还是只允许指定集合。
enum AssigneeMode {
	ANY,
	SPECIFIC,
}

# 公共存档字段；具体 Request 在此基础上增加自己的字段。
const COMMON_SAVE_KEYS: Array[String] = [
	"request_id",
	"mode",
	"order_kind",
	"lifecycle",
	"assignee_mode",
	"assignee_ids",
	"worker_limit",
	"created_index",
]

# 当前存档内永久不复用的需求 ID。
var request_id: StringName = &""

# ONE_SHOT 或 STANDING。
var mode: Mode = Mode.ONE_SHOT

# 当前需求生成的具体订单种类。
var order_kind: int = TwiglingWorkOrder.OrderKind.TRANSFER

# 当前需求生命周期。
var lifecycle: Lifecycle = Lifecycle.ACTIVE

# 小人分配模式。
var assignee_mode: AssigneeMode = AssigneeMode.ANY

# SPECIFIC 模式允许领取需求的小人稳定 ID。
var assignee_ids: Array[StringName] = []

# 当前需求允许同时存在的最大活动订单数。
var worker_limit: int = 1

# 与需求 ID 分配编号相同的稳定创建顺序。
var created_index: int = 0


# 写入候选需求的公共可编辑字段；稳定身份由 TwiglingTaskCtrl 分配。
# mode_value/order_kind_value/assignee_mode_value/assignee_ids_value/worker_limit_value：公共需求配置。
func setup_common(
	mode_value: Mode,
	order_kind_value: int,
	assignee_mode_value: AssigneeMode,
	assignee_ids_value: Array[StringName],
	worker_limit_value: int
) -> TwiglingWorkRequest:
	mode = mode_value
	order_kind = order_kind_value
	assignee_mode = assignee_mode_value
	assignee_ids = assignee_ids_value.duplicate()
	worker_limit = worker_limit_value
	return self


# 由 TwiglingTaskCtrl 写入稳定身份和初始生命周期。
# request_id_value：新需求 ID；created_index_value：对应的单调编号。
func assign_identity(request_id_value: StringName, created_index_value: int) -> void:
	request_id = request_id_value
	created_index = created_index_value
	lifecycle = Lifecycle.ACTIVE


# 验证公共字段、身份、模式和指定小人集合。
# require_identity：false 用于尚未由 TaskCtrl 分配 ID 的发布候选。
func validate_common(require_identity: bool = true) -> SystemResult:
	if require_identity and (request_id.is_empty() or created_index <= 0):
		return SystemResult.failure("工作需求缺少稳定身份。")
	if not require_identity and (not request_id.is_empty() or created_index != 0):
		return SystemResult.failure("候选工作需求不能预先占用稳定身份。")
	if not require_identity and lifecycle != Lifecycle.ACTIVE:
		return SystemResult.failure("候选工作需求必须使用初始 ACTIVE 生命周期。")
	if mode < 0 or mode >= Mode.size() or lifecycle < 0 or lifecycle >= Lifecycle.size():
		return SystemResult.failure("工作需求模式或生命周期无效。")
	if order_kind < 0 or order_kind >= TwiglingWorkOrder.OrderKind.size():
		return SystemResult.failure("工作需求订单种类无效。")
	if assignee_mode < 0 or assignee_mode >= AssigneeMode.size() or worker_limit <= 0:
		return SystemResult.failure("工作需求分配模式或 worker_limit 无效。")
	if assignee_mode == AssigneeMode.ANY and not assignee_ids.is_empty():
		return SystemResult.failure("ANY 工作需求不能保存指定小人集合。")
	if assignee_mode == AssigneeMode.SPECIFIC and assignee_ids.is_empty():
		return SystemResult.failure("SPECIFIC 工作需求必须指定至少一只小人。")
	var unique_ids: Dictionary[StringName, bool] = {}
	for twigling_id: StringName in assignee_ids:
		if twigling_id.is_empty() or unique_ids.has(twigling_id):
			return SystemResult.failure("工作需求指定小人 ID 为空或重复。")
		unique_ids[twigling_id] = true
	return SystemResult.success()


# 返回指定小人是否满足当前需求的显式分配集合。
# twigling_id：候选小人的稳定实例 ID。
func accepts_assignee(twigling_id: StringName) -> bool:
	return not twigling_id.is_empty() and (assignee_mode == AssigneeMode.ANY or twigling_id in assignee_ids)


# 导出公共字段的 JSON 安全字典。
# 形参：无。
func get_common_save_data() -> Dictionary:
	var saved_assignee_ids: Array[String] = []
	for twigling_id: StringName in assignee_ids:
		saved_assignee_ids.append(String(twigling_id))
	return {
		"request_id": String(request_id),
		"mode": mode,
		"order_kind": order_kind,
		"lifecycle": lifecycle,
		"assignee_mode": assignee_mode,
		"assignee_ids": saved_assignee_ids,
		"worker_limit": worker_limit,
		"created_index": created_index,
	}


# 把公共字段复制到同一种具体 Request，用于原子更新候选和测试快照。
# target：准备接收公共字段的对象。
func copy_common_to(target: TwiglingWorkRequest) -> void:
	target.request_id = request_id
	target.mode = mode
	target.order_kind = order_kind
	target.lifecycle = lifecycle
	target.assignee_mode = assignee_mode
	target.assignee_ids = assignee_ids.duplicate()
	target.worker_limit = worker_limit
	target.created_index = created_index


# 从存档公共字段恢复到已经创建的具体 Request。
# data：已经通过具体类型精确字段检查的存档字典。
func load_common_save_data(data: Dictionary) -> SystemResult:
	if not _is_nonempty_string(data.get("request_id")) or not _is_positive_integer(data.get("created_index")):
		return SystemResult.failure("工作需求存档身份无效。")
	if not _is_enum_value(data.get("mode"), Mode.size()):
		return SystemResult.failure("工作需求存档模式无效。")
	if not _is_enum_value(data.get("order_kind"), TwiglingWorkOrder.OrderKind.size()):
		return SystemResult.failure("工作需求存档订单种类无效。")
	if not _is_enum_value(data.get("lifecycle"), Lifecycle.size()):
		return SystemResult.failure("工作需求存档生命周期无效。")
	if not _is_enum_value(data.get("assignee_mode"), AssigneeMode.size()):
		return SystemResult.failure("工作需求存档分配模式无效。")
	if not _is_positive_integer(data.get("worker_limit")) or not data.get("assignee_ids") is Array:
		return SystemResult.failure("工作需求存档 worker_limit 或指定集合无效。")
	var restored_ids: Array[StringName] = []
	for raw_id: Variant in data["assignee_ids"] as Array:
		if not _is_nonempty_string(raw_id):
			return SystemResult.failure("工作需求存档包含无效小人 ID。")
		restored_ids.append(StringName(raw_id))
	request_id = StringName(data["request_id"])
	mode = int(data["mode"]) as Mode
	order_kind = int(data["order_kind"])
	lifecycle = int(data["lifecycle"]) as Lifecycle
	assignee_mode = int(data["assignee_mode"]) as AssigneeMode
	assignee_ids = restored_ids
	worker_limit = int(data["worker_limit"])
	created_index = int(data["created_index"])
	return validate_common(true)


# 判断字典是否只包含全部指定字段。
# data：候选字典；keys：唯一允许且全部必需的字段。
static func has_exact_keys(data: Dictionary, keys: Array[String]) -> bool:
	if data.size() != keys.size():
		return false
	for key: String in keys:
		if not data.has(key):
			return false
	return true


# 判断值是否为非空字符串。
# value：候选 JSON 值。
static func _is_nonempty_string(value: Variant) -> bool:
	return value is String and not String(value).is_empty()


# 判断值是否为枚举范围内的整数。
# value：候选 JSON 值；size：枚举成员数量。
static func _is_enum_value(value: Variant, size: int) -> bool:
	return _is_nonnegative_integer(value) and int(value) < size


# 判断值是否为正整数。
# value：候选 JSON 数值。
static func _is_positive_integer(value: Variant) -> bool:
	return _is_nonnegative_integer(value) and float(value) > 0.0


# 判断值是否为非负有限整数。
# value：候选 JSON 数值。
static func _is_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0
