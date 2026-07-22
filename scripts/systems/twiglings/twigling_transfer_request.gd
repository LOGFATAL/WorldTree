extends TwiglingWorkRequest
class_name TwiglingTransferRequest

# 搬运需求：表达两个精确设施存储端点之间的一次性总量或长期维持目标。

# 搬运需求存档的精确字段集合。
const SAVE_KEYS: Array[String] = [
	"request_id",
	"mode",
	"order_kind",
	"lifecycle",
	"assignee_mode",
	"assignee_ids",
	"worker_limit",
	"created_index",
	"source_selector",
	"destination_selector",
	"item_id",
	"batch_limit",
	"requested_amount",
	"delivered_amount",
	"maintain_amount",
]

# 来源设施存储端点的稳定选择器。
var source_selector: Dictionary = {}

# 目标设施存储端点的稳定选择器。
var destination_selector: Dictionary = {}

# 当前需求唯一搬运的物品配置 ID。
var item_id: int = 0

# 单张订单允许承诺的最大数量。
var batch_limit: int = 0

# ONE_SHOT 需要成功交付的总数量。
var requested_amount: int = 0

# ONE_SHOT 已经成功交付的累计数量。
var delivered_amount: int = 0

# STANDING 希望目标端点持续维持的数量。
var maintain_amount: int = 0


# 建立一份尚未分配稳定 ID 的搬运需求候选。
# amount：ONE_SHOT 的总量或 STANDING 的维持量；其余参数对应公开需求字段。
func setup(
	mode_value: Mode,
	source_selector_value: Dictionary,
	destination_selector_value: Dictionary,
	item_id_value: int,
	batch_limit_value: int,
	amount: int,
	worker_limit_value: int = 1,
	assignee_mode_value: AssigneeMode = AssigneeMode.ANY,
	assignee_ids_value: Array[StringName] = []
) -> TwiglingTransferRequest:
	setup_common(
		mode_value, TwiglingWorkOrder.OrderKind.TRANSFER, assignee_mode_value, assignee_ids_value, worker_limit_value
	)
	source_selector = source_selector_value.duplicate(true)
	destination_selector = destination_selector_value.duplicate(true)
	item_id = item_id_value
	batch_limit = batch_limit_value
	requested_amount = amount if mode == Mode.ONE_SHOT else 0
	maintain_amount = amount if mode == Mode.STANDING else 0
	delivered_amount = 0
	return self


# 验证公共字段、精确端点和模式专属数量不变量。
# require_identity：false 用于尚未发布的候选。
func validate_request(require_identity: bool = true) -> SystemResult:
	var common := validate_common(require_identity)
	if not common.succeeded:
		return common
	if order_kind != TwiglingWorkOrder.OrderKind.TRANSFER:
		return SystemResult.failure("搬运需求的 order_kind 必须是 TRANSFER。")
	if not is_endpoint_valid(source_selector) or not is_endpoint_valid(destination_selector):
		return SystemResult.failure("搬运需求来源或目标端点无效。")
	if source_selector == destination_selector:
		return SystemResult.failure("搬运需求来源和目标不能相同。")
	if item_id <= 0 or batch_limit <= 0:
		return SystemResult.failure("搬运需求物品或 batch_limit 无效。")
	if mode == Mode.ONE_SHOT:
		if requested_amount <= 0 or delivered_amount < 0 or delivered_amount > requested_amount:
			return SystemResult.failure("一次性搬运需求总量或进度无效。")
		if not require_identity and delivered_amount != 0:
			return SystemResult.failure("新发布或更新候选不能预先填写完成进度。")
		if maintain_amount != 0:
			return SystemResult.failure("一次性搬运需求不能保存维持数量。")
	elif maintain_amount <= 0 or requested_amount != 0 or delivered_amount != 0:
		return SystemResult.failure("长期搬运需求数量字段无效。")
	return SystemResult.success()


# 返回一次性需求尚未交付的数量；长期需求返回零。
# 形参：无。
func get_remaining_amount() -> int:
	return maxi(requested_amount - delivered_amount, 0) if mode == Mode.ONE_SHOT else 0


# 返回该具体需求定义的一次性目标总量；长期需求没有有限目标。
# 形参：无。
func get_target_amount() -> int:
	return requested_amount if mode == Mode.ONE_SHOT else 0


# 返回该具体需求已经完成的领域进度；搬运以成功放入目标容器的数量为准。
# 形参：无。
func get_completed_amount() -> int:
	return delivered_amount if mode == Mode.ONE_SHOT else 0


# 返回全部字段的 JSON 安全存档。
# 形参：无。
func get_save_data() -> Dictionary:
	var data := get_common_save_data()
	data.merge({
		"source_selector": source_selector.duplicate(true),
		"destination_selector": destination_selector.duplicate(true),
		"item_id": item_id,
		"batch_limit": batch_limit,
		"requested_amount": requested_amount,
		"delivered_amount": delivered_amount,
		"maintain_amount": maintain_amount,
	})
	return data


# 建立保留全部字段的独立副本。
# 形参：无。
func duplicate_request() -> TwiglingTransferRequest:
	var result := TwiglingTransferRequest.new()
	copy_common_to(result)
	result.source_selector = source_selector.duplicate(true)
	result.destination_selector = destination_selector.duplicate(true)
	result.item_id = item_id
	result.batch_limit = batch_limit
	result.requested_amount = requested_amount
	result.delivered_amount = delivered_amount
	result.maintain_amount = maintain_amount
	return result


# 比较两份需求的全部业务字段，供幂等更新避免重复信号。
# other：候选搬运需求。
func is_equivalent_to(other: TwiglingTransferRequest) -> bool:
	return is_instance_valid(other) and get_save_data() == other.get_save_data()


# 从严格 JSON 字典恢复一份搬运需求。
# data：requests 数组中的候选元素。
static func from_save_data(data: Dictionary) -> SystemResult:
	if not has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("搬运需求字段不完整或包含未知字段。")
	if not _is_positive_integer(data.get("item_id")) or not _is_positive_integer(data.get("batch_limit")):
		return SystemResult.failure("搬运需求存档物品或 batch_limit 无效。")
	if not _is_nonnegative_integer(data.get("requested_amount")):
		return SystemResult.failure("搬运需求存档总量无效。")
	if not _is_nonnegative_integer(data.get("delivered_amount")):
		return SystemResult.failure("搬运需求存档进度无效。")
	if not _is_nonnegative_integer(data.get("maintain_amount")):
		return SystemResult.failure("搬运需求存档维持量无效。")
	var request := TwiglingTransferRequest.new()
	var common := request.load_common_save_data(data)
	if not common.succeeded:
		return common
	if data["source_selector"] is Dictionary:
		request.source_selector = (data["source_selector"] as Dictionary).duplicate(true)
	if data["destination_selector"] is Dictionary:
		request.destination_selector = (data["destination_selector"] as Dictionary).duplicate(true)
	request.item_id = int(data["item_id"])
	request.batch_limit = int(data["batch_limit"])
	request.requested_amount = int(data["requested_amount"])
	request.delivered_amount = int(data["delivered_amount"])
	request.maintain_amount = int(data["maintain_amount"])
	var validation := request.validate_request(true)
	if not validation.succeeded:
		return validation
	return SystemResult.success("搬运需求存档有效。", {"request": request})


# 验证精确设施存储端点只包含三个非空稳定字符串。
# value：候选端点 Variant。
static func is_endpoint_valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var endpoint := value as Dictionary
	if not has_exact_keys(endpoint, ["region_id", "facility_instance_id", "storage_key"]):
		return false
	return _is_nonempty_string(endpoint["region_id"]) and _is_nonempty_string(endpoint["facility_instance_id"]) \
		and _is_nonempty_string(endpoint["storage_key"])
