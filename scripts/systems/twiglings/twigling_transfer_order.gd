extends RefCounted
class_name TwiglingTransferOrder

# 嫩枝搬运订单：保存一次同区域设施容器搬运的稳定身份、阶段、货物和存档数据。

# 订单是否等待认领、执行中、等待条件恢复或已经终结。
enum Status {
	PENDING,
	ACTIVE,
	WAITING,
	COMPLETED,
	CANCELLED,
}

# 当前订单导航和提交所处的业务阶段。
enum Phase {
	NONE,
	TO_SOURCE,
	TO_TARGET,
	RETURN_TO_SOURCE,
}

# 暂时不能继续订单时保存的稳定原因。
enum WaitReason {
	NONE,
	SOURCE_EMPTY,
	TARGET_FULL,
	NO_PATH,
	REGION_INACTIVE,
	SOURCE_INVALID,
	TARGET_INVALID,
}

# 订单存档必须包含的精确字段集合。
const SAVE_KEYS: Array[String] = [
	"task_id",
	"rule_id",
	"status",
	"phase",
	"assigned_twigling_id",
	"source_endpoint",
	"target_endpoint",
	"item_id",
	"planned_amount",
	"cargo_amount",
	"wait_reason",
]

# 当前会话内单调分配的稳定任务 ID。
var task_id: StringName = &""

# 创建当前订单的场景规则 ID。
var rule_id: StringName = &""

# 当前订单状态。
var status: Status = Status.PENDING

# 当前订单阶段。
var phase: Phase = Phase.NONE

# 当前唯一执行者；PENDING 和终态为空。
var assigned_twigling_id: StringName = &""

# 来源设施存储端点的稳定引用。
var source_endpoint: Dictionary = {}

# 目标设施存储端点的稳定引用。
var target_endpoint: Dictionary = {}

# 当前订单唯一搬运的物品配置 ID。
var item_id: int = 0

# 当前轮计划搬运且尚未交付的总数量。
var planned_amount: int = 0

# 已经进入执行者 Inventory 的订单货物数量。
var cargo_amount: int = 0

# WAITING 或 PENDING 暂停时的稳定原因。
var wait_reason: WaitReason = WaitReason.NONE


# 写入一份新建订单的完整初始数据。
# 各形参依次为任务、规则、端点、物品和计划数量。
func setup(
	task_id_value: StringName,
	rule_id_value: StringName,
	source_endpoint_value: Dictionary,
	target_endpoint_value: Dictionary,
	item_id_value: int,
	planned_amount_value: int
) -> TwiglingTransferOrder:
	task_id = task_id_value
	rule_id = rule_id_value
	source_endpoint = source_endpoint_value.duplicate(true)
	target_endpoint = target_endpoint_value.duplicate(true)
	item_id = item_id_value
	planned_amount = planned_amount_value
	return self


# 导出只包含 JSON 基础类型的完整订单存档。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"task_id": String(task_id),
		"rule_id": String(rule_id),
		"status": status,
		"phase": phase,
		"assigned_twigling_id": String(assigned_twigling_id),
		"source_endpoint": source_endpoint.duplicate(true),
		"target_endpoint": target_endpoint.duplicate(true),
		"item_id": item_id,
		"planned_amount": planned_amount,
		"cargo_amount": cargo_amount,
		"wait_reason": wait_reason,
	}


# 从已经通过基础文件解析的 Dictionary 建立并验证订单对象。
# data：active_work_orders 中的一条候选订单。
static func from_save_data(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("搬运订单字段不完整或包含未知字段。")
	if not _is_nonempty_string(data["task_id"]) or not _is_nonempty_string(data["rule_id"]):
		return SystemResult.failure("搬运订单任务或规则 ID 无效。")
	if not _is_enum_value(data["status"], Status.size()) or not _is_enum_value(data["phase"], Phase.size()):
		return SystemResult.failure("搬运订单状态或阶段无效。")
	if not _is_enum_value(data["wait_reason"], WaitReason.size()):
		return SystemResult.failure("搬运订单等待原因无效。")
	if not data["assigned_twigling_id"] is String:
		return SystemResult.failure("搬运订单执行者 ID 类型无效。")
	if not _is_positive_integer(data["item_id"]) or not _is_positive_integer(data["planned_amount"]):
		return SystemResult.failure("搬运订单物品或计划数量无效。")
	if not _is_nonnegative_integer(data["cargo_amount"]):
		return SystemResult.failure("搬运订单携货数量无效。")
	if not _is_endpoint_valid(data["source_endpoint"]) or not _is_endpoint_valid(data["target_endpoint"]):
		return SystemResult.failure("搬运订单设施端点无效。")

	var order := TwiglingTransferOrder.new().setup(
		StringName(data["task_id"]),
		StringName(data["rule_id"]),
		data["source_endpoint"] as Dictionary,
		data["target_endpoint"] as Dictionary,
		int(data["item_id"]),
		int(data["planned_amount"])
	)
	order.status = int(data["status"]) as Status
	order.phase = int(data["phase"]) as Phase
	order.assigned_twigling_id = StringName(data["assigned_twigling_id"])
	order.cargo_amount = int(data["cargo_amount"])
	order.wait_reason = int(data["wait_reason"]) as WaitReason
	var invariant := order.validate_invariants(false)
	if not invariant.succeeded:
		return invariant
	return SystemResult.success("搬运订单存档有效。", {"order": order})


# 验证订单状态、阶段、执行者和货物数量的组合不变量。
# allow_terminal：true 允许内存中尚未移除的 COMPLETED/CANCELLED 终态。
func validate_invariants(allow_terminal: bool = true) -> SystemResult:
	if task_id.is_empty() or rule_id.is_empty() or item_id <= 0 or planned_amount <= 0:
		return SystemResult.failure("搬运订单基础字段无效。")
	if not _is_endpoint_valid(source_endpoint) or not _is_endpoint_valid(target_endpoint):
		return SystemResult.failure("搬运订单端点无效。")
	if source_endpoint == target_endpoint:
		return SystemResult.failure("搬运订单来源和目标不能相同。")
	if status == Status.PENDING:
		if phase != Phase.NONE or not assigned_twigling_id.is_empty() or cargo_amount != 0:
			return SystemResult.failure("PENDING 搬运订单不变量无效。")
		return SystemResult.success()
	if status in [Status.COMPLETED, Status.CANCELLED]:
		if not allow_terminal:
			return SystemResult.failure("活动订单存档不能包含终态。")
		if phase != Phase.NONE or not assigned_twigling_id.is_empty() or cargo_amount != 0:
			return SystemResult.failure("终态搬运订单不变量无效。")
		return SystemResult.success()
	if status not in [Status.ACTIVE, Status.WAITING] or assigned_twigling_id.is_empty():
		return SystemResult.failure("活动搬运订单缺少有效执行者。")
	if phase == Phase.TO_SOURCE and cargo_amount != 0:
		return SystemResult.failure("前往来源阶段不能已经携货。")
	if phase in [Phase.TO_TARGET, Phase.RETURN_TO_SOURCE] and cargo_amount <= 0:
		return SystemResult.failure("携货阶段必须保存正数货物。")
	if phase == Phase.NONE:
		return SystemResult.failure("活动搬运订单不能处于 NONE 阶段。")
	if status == Status.WAITING and wait_reason == WaitReason.NONE:
		return SystemResult.failure("WAITING 搬运订单必须保存等待原因。")
	if status == Status.ACTIVE and wait_reason != WaitReason.NONE:
		return SystemResult.failure("ACTIVE 搬运订单不能保存等待原因。")
	return SystemResult.success()


# 判断字典是否只包含指定字段。
# data：候选字典；keys：唯一允许且全部必需的字段。
static func _has_exact_keys(data: Dictionary, keys: Array[String]) -> bool:
	if data.size() != keys.size():
		return false
	for key: String in keys:
		if not data.has(key):
			return false
	return true


# 验证设施存储端点只包含三个非空稳定字符串。
# value：候选端点 Variant。
static func _is_endpoint_valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var endpoint := value as Dictionary
	if not _has_exact_keys(endpoint, ["region_id", "facility_instance_id", "storage_key"]):
		return false
	return _is_nonempty_string(endpoint["region_id"]) and _is_nonempty_string(endpoint["facility_instance_id"]) \
		and _is_nonempty_string(endpoint["storage_key"])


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
