extends TwiglingWorkOrder
class_name TwiglingTransferOrder

# 搬运订单：保存一次有限设施容器搬运的阶段、端点、货物和等待原因。

# 当前订单导航和容器提交所处的业务阶段。
enum Phase {
	NONE,
	TO_SOURCE,
	TO_TARGET,
	RETURN_TO_SOURCE,
}

# 暂时不能继续搬运时保存的稳定原因。
enum WaitReason {
	NONE,
	SOURCE_EMPTY,
	TARGET_FULL,
	NO_PATH,
	REGION_INACTIVE,
	SOURCE_INVALID,
	TARGET_INVALID,
	ACCESS_BUSY,
	LOCAL_ROUTE_BLOCKED,
	REGION_ROUTE_BLOCKED,
	TRAVEL_BUSY,
	ENDPOINT_UNAVAILABLE,
	RETURN_BLOCKED,
}

# 搬运订单存档的精确字段集合。
const SAVE_KEYS: Array[String] = [
	"order_id",
	"request_id",
	"order_kind",
	"status",
	"assigned_twigling_id",
	"created_index",
	"phase",
	"source_endpoint",
	"target_endpoint",
	"item_id",
	"planned_amount",
	"cargo_amount",
	"wait_reason",
]

# 当前订单导航和提交阶段。
var phase: Phase = Phase.NONE

# 来源设施存储端点的稳定引用。
var source_endpoint: Dictionary = {}

# 目标设施存储端点的稳定引用。
var target_endpoint: Dictionary = {}

# 当前订单唯一搬运的物品配置 ID。
var item_id: int = 0

# 当前轮已经承诺且尚未交付的总数量。
var planned_amount: int = 0

# 已经进入执行者 Inventory 的订单货物数量。
var cargo_amount: int = 0

# WAITING 时保存的稳定原因。
var wait_reason: WaitReason = WaitReason.NONE


# 写入一份新订单的完整初始数据。
# 前三个参数是公共身份，其余参数是搬运端点、物品和计划数量。
func setup(
	order_id_value: StringName,
	request_id_value: StringName,
	created_index_value: int,
	source_endpoint_value: Dictionary,
	target_endpoint_value: Dictionary,
	item_id_value: int,
	planned_amount_value: int
) -> TwiglingTransferOrder:
	setup_common(order_id_value, request_id_value, OrderKind.TRANSFER, created_index_value)
	source_endpoint = source_endpoint_value.duplicate(true)
	target_endpoint = target_endpoint_value.duplicate(true)
	item_id = item_id_value
	planned_amount = planned_amount_value
	return self


# 导出只包含 JSON 基础类型的完整订单存档。
# 形参：无。
func get_save_data() -> Dictionary:
	var data := get_common_save_data()
	data.merge({
		"phase": phase,
		"source_endpoint": source_endpoint.duplicate(true),
		"target_endpoint": target_endpoint.duplicate(true),
		"item_id": item_id,
		"planned_amount": planned_amount,
		"cargo_amount": cargo_amount,
		"wait_reason": wait_reason,
	})
	return data


# 返回该具体订单仍占用的一次性目标承诺；退回来源时已经不再承诺交付目标。
# 形参：无。
func get_unfinished_commitment_amount() -> int:
	if status in [Status.COMPLETED, Status.CANCELLED] or phase == Phase.RETURN_TO_SOURCE:
		return 0
	return planned_amount


# 返回搬运订单是否正在清空订单货物；该阶段仍持有原执行者，但不再增加需求进度。
# 形参：无。
func is_in_cleanup_phase() -> bool:
	return phase == Phase.RETURN_TO_SOURCE


# 从严格 JSON 字典建立并验证搬运订单对象。
# data：active_orders 数组中的一条候选订单。
static func from_save_data(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("搬运订单字段不完整或包含未知字段。")
	if not _is_enum_value(data.get("phase"), Phase.size()):
		return SystemResult.failure("搬运订单阶段无效。")
	if not _is_enum_value(data.get("wait_reason"), WaitReason.size()):
		return SystemResult.failure("搬运订单等待原因无效。")
	if not _is_positive_integer(data.get("item_id")) or not _is_positive_integer(data.get("planned_amount")):
		return SystemResult.failure("搬运订单物品或计划数量无效。")
	if not _is_nonnegative_integer(data.get("cargo_amount")):
		return SystemResult.failure("搬运订单携货数量无效。")
	if not _is_endpoint_valid(data.get("source_endpoint")):
		return SystemResult.failure("搬运订单来源端点无效。")
	if not _is_endpoint_valid(data.get("target_endpoint")):
		return SystemResult.failure("搬运订单目标端点无效。")

	var order := TwiglingTransferOrder.new()
	var common := order.load_common_save_data(data)
	if not common.succeeded:
		return common
	order.phase = int(data["phase"]) as Phase
	order.source_endpoint = (data["source_endpoint"] as Dictionary).duplicate(true)
	order.target_endpoint = (data["target_endpoint"] as Dictionary).duplicate(true)
	order.item_id = int(data["item_id"])
	order.planned_amount = int(data["planned_amount"])
	order.cargo_amount = int(data["cargo_amount"])
	order.wait_reason = int(data["wait_reason"]) as WaitReason
	var invariant := order.validate_invariants(false)
	if not invariant.succeeded:
		return invariant
	return SystemResult.success("搬运订单存档有效。", {"order": order})


# 验证公共状态、搬运阶段、执行者和货物数量组合。
# allow_terminal：true 允许内存中尚未发布并移除的终态。
func validate_invariants(allow_terminal: bool = true) -> SystemResult:
	var common := validate_common(allow_terminal)
	if not common.succeeded:
		return common
	if order_kind != OrderKind.TRANSFER or item_id <= 0 or planned_amount <= 0:
		return SystemResult.failure("搬运订单种类、物品或计划数量无效。")
	if not _is_endpoint_valid(source_endpoint):
		return SystemResult.failure("搬运订单来源端点无效。")
	if not _is_endpoint_valid(target_endpoint) or source_endpoint == target_endpoint:
		return SystemResult.failure("搬运订单目标端点无效或与来源相同。")
	if cargo_amount < 0 or cargo_amount > planned_amount:
		return SystemResult.failure("搬运订单 cargo 超出计划数量。")
	if status == Status.PENDING:
		if phase != Phase.NONE or cargo_amount != 0 or wait_reason != WaitReason.NONE:
			return SystemResult.failure("PENDING 搬运订单持有了阶段、cargo 或等待原因。")
		return SystemResult.success()
	if status in [Status.COMPLETED, Status.CANCELLED]:
		if phase != Phase.NONE or cargo_amount != 0 or wait_reason != WaitReason.NONE:
			return SystemResult.failure("终态搬运订单持有了阶段、cargo 或等待原因。")
		return SystemResult.success()
	if phase == Phase.NONE:
		return SystemResult.failure("活动搬运订单不能处于 NONE 阶段。")
	if phase == Phase.TO_SOURCE and cargo_amount != 0:
		return SystemResult.failure("前往来源阶段不能已经携货。")
	if phase in [Phase.TO_TARGET, Phase.RETURN_TO_SOURCE] and cargo_amount <= 0:
		return SystemResult.failure("携货阶段必须保存正数 cargo。")
	if status == Status.WAITING and wait_reason == WaitReason.NONE:
		return SystemResult.failure("WAITING 搬运订单必须保存等待原因。")
	if status == Status.ACTIVE and wait_reason != WaitReason.NONE:
		return SystemResult.failure("ACTIVE 搬运订单不能保存等待原因。")
	return SystemResult.success()


# 订单侧独立校验基础字典，避免订单类反向依赖具体 Request 类。
static func _has_exact_keys(data: Dictionary, keys: Array[String]) -> bool:
	if data.size() != keys.size():
		return false
	for key: String in keys:
		if not data.has(key):
			return false
	return true


# 搬运订单只依赖稳定的三元端点结构，不依赖搬运 Request 类。
static func _is_endpoint_valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var endpoint := value as Dictionary
	if not _has_exact_keys(endpoint, ["region_id", "facility_instance_id", "storage_key"]):
		return false
	return _is_nonempty_string(endpoint["region_id"]) and _is_nonempty_string(endpoint["facility_instance_id"]) \
		and _is_nonempty_string(endpoint["storage_key"])


# 判断值是否为枚举范围内的整数。
# value：候选 JSON 值；size：枚举成员数量。
static func _is_enum_value(value: Variant, size: int) -> bool:
	return _is_nonnegative_integer(value) and int(value) < size


# 判断值是否为正整数。
# value：候选 JSON 数值。
static func _is_positive_integer(value: Variant) -> bool:
	return _is_nonnegative_integer(value) and float(value) > 0.0


# 判断值是否为非空字符串。
static func _is_nonempty_string(value: Variant) -> bool:
	return value is String and not String(value).is_empty()


# 判断值是否为非负有限整数。
# value：候选 JSON 数值。
static func _is_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0
