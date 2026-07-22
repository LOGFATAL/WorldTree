extends RefCounted
class_name TwiglingWorkOrder

# 小人工作订单公共数据：保存有限执行单元的稳定身份、种类、状态和执行者。

# 当前订单要求执行的领域工作种类。
enum OrderKind {
	TRANSFER,
	HARVEST,
	CRAFT,
}

# 订单是否待分配、执行中、等待世界条件或已经终结。
enum Status {
	PENDING,
	ACTIVE,
	WAITING,
	COMPLETED,
	CANCELLED,
}

# 公共存档字段；具体 Order 在此基础上增加自己的字段。
const COMMON_SAVE_KEYS: Array[String] = [
	"order_id",
	"request_id",
	"order_kind",
	"status",
	"assigned_twigling_id",
	"created_index",
]

# 当前存档内永久不复用的订单 ID。
var order_id: StringName = &""

# 创建当前订单的活动需求 ID。
var request_id: StringName = &""

# 当前订单的领域种类。
var order_kind: OrderKind = OrderKind.TRANSFER

# 当前订单状态。
var status: Status = Status.PENDING

# 当前唯一执行者；PENDING 和终态必须为空。
var assigned_twigling_id: StringName = &""

# 与订单 ID 分配编号相同的稳定创建顺序。
var created_index: int = 0


# 写入公共订单身份和类型。
# order_id_value/request_id_value/created_index_value：TaskCtrl 分配的稳定值；order_kind_value：具体种类。
func setup_common(
	order_id_value: StringName,
	request_id_value: StringName,
	order_kind_value: OrderKind,
	created_index_value: int
) -> TwiglingWorkOrder:
	order_id = order_id_value
	request_id = request_id_value
	order_kind = order_kind_value
	created_index = created_index_value
	status = Status.PENDING
	return self


# 验证公共身份、种类、状态和执行者组合。
# allow_terminal：true 允许内存中尚未发布并移除的终态。
func validate_common(allow_terminal: bool = true) -> SystemResult:
	if order_id.is_empty() or request_id.is_empty() or created_index <= 0:
		return SystemResult.failure("工作订单缺少稳定身份。")
	if order_kind < 0 or order_kind >= OrderKind.size() or status < 0 or status >= Status.size():
		return SystemResult.failure("工作订单种类或状态无效。")
	if status == Status.PENDING:
		if not assigned_twigling_id.is_empty():
			return SystemResult.failure("PENDING 工作订单不能持有执行者。")
		return SystemResult.success()
	if status in [Status.COMPLETED, Status.CANCELLED]:
		if not allow_terminal:
			return SystemResult.failure("活动订单存档不能包含终态。")
		if not assigned_twigling_id.is_empty():
			return SystemResult.failure("终态工作订单不能持有执行者。")
		return SystemResult.success()
	if assigned_twigling_id.is_empty():
		return SystemResult.failure("ACTIVE 或 WAITING 工作订单必须持有执行者。")
	return SystemResult.success()


# 导出公共字段的 JSON 安全字典。
# 形参：无。
func get_common_save_data() -> Dictionary:
	return {
		"order_id": String(order_id),
		"request_id": String(request_id),
		"order_kind": order_kind,
		"status": status,
		"assigned_twigling_id": String(assigned_twigling_id),
		"created_index": created_index,
	}


# 从存档公共字段恢复到已经创建的具体 Order。
# data：已经通过具体类型精确字段检查的存档字典。
func load_common_save_data(data: Dictionary) -> SystemResult:
	if not _is_nonempty_string(data.get("order_id")) or not _is_nonempty_string(data.get("request_id")):
		return SystemResult.failure("工作订单存档身份无效。")
	if not _is_positive_integer(data.get("created_index")):
		return SystemResult.failure("工作订单存档创建编号无效。")
	if not _is_enum_value(data.get("order_kind"), OrderKind.size()):
		return SystemResult.failure("工作订单存档种类无效。")
	if not _is_enum_value(data.get("status"), Status.size()) or not data.get("assigned_twigling_id") is String:
		return SystemResult.failure("工作订单存档状态或执行者无效。")
	order_id = StringName(data["order_id"])
	request_id = StringName(data["request_id"])
	order_kind = int(data["order_kind"]) as OrderKind
	status = int(data["status"]) as Status
	assigned_twigling_id = StringName(data["assigned_twigling_id"])
	created_index = int(data["created_index"])
	return validate_common(false)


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
