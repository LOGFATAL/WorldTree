extends TwiglingWorkRequest
class_name TwiglingHarvestRequest

# 采集需求：表达一个来源区域和资源类型到精确设施存储端点的采集目标。

const SAVE_KEYS: Array[String] = [
	"request_id", "mode", "order_kind", "lifecycle", "assignee_mode", "assignee_ids", "worker_limit",
	"created_index", "source_region_id", "resource_point_id", "progress_item_id", "destination_selector",
	"requested_amount", "delivered_amount", "maintain_amount",
]

var source_region_id: StringName = &""
var resource_point_id: int = 0
var progress_item_id: int = 0
var destination_selector: Dictionary = {}
var requested_amount: int = 0
var delivered_amount: int = 0
var maintain_amount: int = 0


# 建立一份尚未分配稳定 ID 的采集需求候选。
func setup(
	mode_value: Mode,
	source_region_id_value: StringName,
	resource_point_id_value: int,
	progress_item_id_value: int,
	destination_selector_value: Dictionary,
	amount: int,
	worker_limit_value: int = 1,
	assignee_mode_value: AssigneeMode = AssigneeMode.ANY,
	assignee_ids_value: Array[StringName] = []
) -> TwiglingHarvestRequest:
	setup_common(
		mode_value, TwiglingWorkOrder.OrderKind.HARVEST, assignee_mode_value, assignee_ids_value, worker_limit_value
	)
	source_region_id = source_region_id_value
	resource_point_id = resource_point_id_value
	progress_item_id = progress_item_id_value
	destination_selector = destination_selector_value.duplicate(true)
	requested_amount = amount if mode == Mode.ONE_SHOT else 0
	maintain_amount = amount if mode == Mode.STANDING else 0
	delivered_amount = 0
	return self


# 验证公共字段、来源、产物和模式专属数量。
func validate_request(require_identity: bool = true) -> SystemResult:
	var common := validate_common(require_identity)
	if not common.succeeded:
		return common
	if order_kind != TwiglingWorkOrder.OrderKind.HARVEST:
		return SystemResult.failure("采集需求的 order_kind 必须是 HARVEST。")
	if source_region_id.is_empty() or resource_point_id <= 0 or progress_item_id <= 0:
		return SystemResult.failure("采集需求来源或计数物品无效。")
	if not TwiglingTransferRequest.is_endpoint_valid(destination_selector):
		return SystemResult.failure("采集需求目标端点无效。")
	var info := ConfigDb.resource_point.get_point(resource_point_id)
	if info == null or info.time_cost <= 0.0 or info.outputs.is_empty():
		return SystemResult.failure("采集需求资源类型配置无效。")
	var contains_progress_item := false
	for output: GlobalConfig.ItemPair in info.outputs:
		if output.id == progress_item_id and output.amount > 0:
			contains_progress_item = true
	if not contains_progress_item:
		return SystemResult.failure("采集需求计数物品不属于资源产物。")
	if mode == Mode.ONE_SHOT:
		if requested_amount <= 0 or delivered_amount < 0 or delivered_amount > requested_amount:
			return SystemResult.failure("一次性采集需求总量或进度无效。")
		if not require_identity and delivered_amount != 0:
			return SystemResult.failure("新采集需求不能预先填写完成进度。")
		if maintain_amount != 0:
			return SystemResult.failure("一次性采集需求不能保存维持数量。")
	elif maintain_amount <= 0 or requested_amount != 0 or delivered_amount != 0:
		return SystemResult.failure("长期采集需求数量字段无效。")
	return SystemResult.success()


func get_target_amount() -> int:
	return requested_amount if mode == Mode.ONE_SHOT else 0


func get_completed_amount() -> int:
	return delivered_amount if mode == Mode.ONE_SHOT else 0


func get_remaining_amount() -> int:
	return maxi(requested_amount - delivered_amount, 0) if mode == Mode.ONE_SHOT else 0


func get_save_data() -> Dictionary:
	var data := get_common_save_data()
	data.merge({
		"source_region_id": String(source_region_id),
		"resource_point_id": resource_point_id,
		"progress_item_id": progress_item_id,
		"destination_selector": destination_selector.duplicate(true),
		"requested_amount": requested_amount,
		"delivered_amount": delivered_amount,
		"maintain_amount": maintain_amount,
	})
	return data


func duplicate_request() -> TwiglingHarvestRequest:
	var result := TwiglingHarvestRequest.new()
	copy_common_to(result)
	result.source_region_id = source_region_id
	result.resource_point_id = resource_point_id
	result.progress_item_id = progress_item_id
	result.destination_selector = destination_selector.duplicate(true)
	result.requested_amount = requested_amount
	result.delivered_amount = delivered_amount
	result.maintain_amount = maintain_amount
	return result


func is_equivalent_to(other: TwiglingHarvestRequest) -> bool:
	return is_instance_valid(other) and get_save_data() == other.get_save_data()


static func from_save_data(data: Dictionary) -> SystemResult:
	if not has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("采集需求字段不完整或包含未知字段。")
	if not _is_nonempty_string(data.get("source_region_id")):
		return SystemResult.failure("采集需求来源区域无效。")
	if not _is_positive_integer(data.get("resource_point_id")) or not _is_positive_integer(data.get("progress_item_id")):
		return SystemResult.failure("采集需求资源或计数物品无效。")
	if not _is_nonnegative_integer(data.get("requested_amount")):
		return SystemResult.failure("采集需求总量无效。")
	if not _is_nonnegative_integer(data.get("delivered_amount")):
		return SystemResult.failure("采集需求进度无效。")
	if not _is_nonnegative_integer(data.get("maintain_amount")):
		return SystemResult.failure("采集需求维持量无效。")
	var request := TwiglingHarvestRequest.new()
	var common := request.load_common_save_data(data)
	if not common.succeeded:
		return common
	request.source_region_id = StringName(data["source_region_id"])
	request.resource_point_id = int(data["resource_point_id"])
	request.progress_item_id = int(data["progress_item_id"])
	if data["destination_selector"] is Dictionary:
		request.destination_selector = (data["destination_selector"] as Dictionary).duplicate(true)
	request.requested_amount = int(data["requested_amount"])
	request.delivered_amount = int(data["delivered_amount"])
	request.maintain_amount = int(data["maintain_amount"])
	var validation := request.validate_request(true)
	return SystemResult.success("采集需求存档有效。", {"request": request}) if validation.succeeded else validation
