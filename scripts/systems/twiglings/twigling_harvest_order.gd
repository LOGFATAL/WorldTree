extends TwiglingWorkOrder
class_name TwiglingHarvestOrder

# 采集订单：保存一轮采集、完整产物交付和清包所需的稳定状态。

enum Phase {
	NONE,
	TO_SOURCE,
	HARVESTING,
	TO_TARGET,
	DROP_CARGO,
}

enum WaitReason {
	NONE,
	NO_RESOURCE,
	ACCESS_BUSY,
	INVENTORY_FULL,
	TARGET_FULL,
	NO_PATH,
	REGION_ROUTE_BLOCKED,
	TRAVEL_BUSY,
	RESOURCE_INVALID,
	TARGET_INVALID,
	DROP_UNAVAILABLE,
}

const SAVE_KEYS: Array[String] = [
	"order_id", "request_id", "order_kind", "status", "assigned_twigling_id", "created_index", "phase",
	"source_region_id", "resource_point_id", "selected_resource_instance_id", "progress_item_id",
	"destination_endpoint", "output_snapshot", "round_remaining_time", "cargo_manifest",
	"planned_progress_amount", "wait_reason",
]

var phase: Phase = Phase.NONE
var source_region_id: StringName = &""
var resource_point_id: int = 0
var selected_resource_instance_id: StringName = &""
var progress_item_id: int = 0
var destination_endpoint: Dictionary = {}
var output_snapshot: Array[ItemStack] = []
var round_remaining_time: float = 0.0
var cargo_manifest: Array[ItemStack] = []
var planned_progress_amount: int = 0
var wait_reason: WaitReason = WaitReason.NONE


func setup(
	order_id_value: StringName,
	request_id_value: StringName,
	created_index_value: int,
	request: TwiglingHarvestRequest,
	outputs: Array[ItemStack],
	planned_progress_amount_value: int
) -> TwiglingHarvestOrder:
	setup_common(order_id_value, request_id_value, OrderKind.HARVEST, created_index_value)
	source_region_id = request.source_region_id
	resource_point_id = request.resource_point_id
	progress_item_id = request.progress_item_id
	destination_endpoint = request.destination_selector.duplicate(true)
	output_snapshot = _copy_stacks(outputs)
	planned_progress_amount = planned_progress_amount_value
	return self


func get_unfinished_commitment_amount() -> int:
	return 0 if status in [Status.COMPLETED, Status.CANCELLED] or phase == Phase.DROP_CARGO else planned_progress_amount


func is_in_cleanup_phase() -> bool:
	return phase == Phase.DROP_CARGO


func get_save_data() -> Dictionary:
	var data := get_common_save_data()
	data.merge({
		"phase": phase,
		"source_region_id": String(source_region_id),
		"resource_point_id": resource_point_id,
		"selected_resource_instance_id": String(selected_resource_instance_id),
		"progress_item_id": progress_item_id,
		"destination_endpoint": destination_endpoint.duplicate(true),
		"output_snapshot": _stacks_to_save_data(output_snapshot),
		"round_remaining_time": round_remaining_time,
		"cargo_manifest": _stacks_to_save_data(cargo_manifest),
		"planned_progress_amount": planned_progress_amount,
		"wait_reason": wait_reason,
	})
	return data


func validate_invariants(allow_terminal: bool = true) -> SystemResult:
	var common := validate_common(allow_terminal)
	if not common.succeeded:
		return common
	if order_kind != OrderKind.HARVEST or source_region_id.is_empty() or resource_point_id <= 0:
		return SystemResult.failure("采集订单种类或来源无效。")
	if progress_item_id <= 0 or planned_progress_amount <= 0 or output_snapshot.is_empty():
		return SystemResult.failure("采集订单产物或计划进度无效。")
	if not TwiglingTransferRequest.is_endpoint_valid(destination_endpoint):
		return SystemResult.failure("采集订单目标端点无效。")
	if _count_item(output_snapshot, progress_item_id) != planned_progress_amount:
		return SystemResult.failure("采集订单计划进度与产物快照不一致。")
	if status == Status.PENDING:
		if phase != Phase.NONE or not selected_resource_instance_id.is_empty() or not cargo_manifest.is_empty():
			return SystemResult.failure("PENDING 采集订单持有了运行时状态。")
		if round_remaining_time != 0.0 or wait_reason != WaitReason.NONE:
			return SystemResult.failure("PENDING 采集订单持有了计时或等待原因。")
		return SystemResult.success()
	if status in [Status.COMPLETED, Status.CANCELLED]:
		if phase != Phase.NONE or not cargo_manifest.is_empty() or round_remaining_time != 0.0:
			return SystemResult.failure("终态采集订单持有了运行时状态。")
		return SystemResult.success()
	if phase == Phase.NONE or selected_resource_instance_id.is_empty():
		return SystemResult.failure("活动采集订单缺少阶段或资源实例。")
	if phase == Phase.HARVESTING and round_remaining_time <= 0.0:
		return SystemResult.failure("采集中订单缺少剩余时间。")
	if phase != Phase.HARVESTING and round_remaining_time != 0.0:
		return SystemResult.failure("非采集阶段不能保存剩余时间。")
	if phase in [Phase.TO_TARGET, Phase.DROP_CARGO] and cargo_manifest.is_empty():
		return SystemResult.failure("携货采集阶段缺少 cargo。")
	if phase in [Phase.TO_SOURCE, Phase.HARVESTING] and not cargo_manifest.is_empty():
		return SystemResult.failure("产物提交前不能保存 cargo。")
	if status == Status.WAITING and wait_reason == WaitReason.NONE:
		return SystemResult.failure("WAITING 采集订单必须保存等待原因。")
	if status == Status.ACTIVE and wait_reason != WaitReason.NONE:
		return SystemResult.failure("ACTIVE 采集订单不能保存等待原因。")
	return SystemResult.success()


static func from_save_data(data: Dictionary) -> SystemResult:
	if not TwiglingWorkRequest.has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("采集订单字段不完整或包含未知字段。")
	if not _is_enum_value(data.get("phase"), Phase.size()) \
		or not _is_enum_value(data.get("wait_reason"), WaitReason.size()):
		return SystemResult.failure("采集订单阶段或等待原因无效。")
	if not TwiglingWorkRequest._is_nonempty_string(data.get("source_region_id")):
		return SystemResult.failure("采集订单来源区域无效。")
	if not _is_positive_integer(data.get("resource_point_id")) or not _is_positive_integer(data.get("progress_item_id")):
		return SystemResult.failure("采集订单资源或计数物品无效。")
	if not _is_positive_integer(data.get("planned_progress_amount")):
		return SystemResult.failure("采集订单计划进度无效。")
	if not data.get("selected_resource_instance_id") is String or not data.get("round_remaining_time") is float:
		return SystemResult.failure("采集订单资源实例或剩余时间无效。")
	var outputs: Variant = _stacks_from_save_data(data.get("output_snapshot"))
	var cargo: Variant = _stacks_from_save_data(data.get("cargo_manifest"), true)
	if outputs == null or cargo == null:
		return SystemResult.failure("采集订单物品快照无效。")
	var order := TwiglingHarvestOrder.new()
	var common := order.load_common_save_data(data)
	if not common.succeeded:
		return common
	order.phase = int(data["phase"]) as Phase
	order.source_region_id = StringName(data["source_region_id"])
	order.resource_point_id = int(data["resource_point_id"])
	order.selected_resource_instance_id = StringName(data["selected_resource_instance_id"])
	order.progress_item_id = int(data["progress_item_id"])
	if data["destination_endpoint"] is Dictionary:
		order.destination_endpoint = (data["destination_endpoint"] as Dictionary).duplicate(true)
	order.output_snapshot = outputs
	order.round_remaining_time = float(data["round_remaining_time"])
	order.cargo_manifest = cargo
	order.planned_progress_amount = int(data["planned_progress_amount"])
	order.wait_reason = int(data["wait_reason"]) as WaitReason
	var validation := order.validate_invariants(false)
	return SystemResult.success("采集订单存档有效。", {"order": order}) if validation.succeeded else validation


static func _stacks_to_save_data(stacks: Array[ItemStack]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for stack: ItemStack in stacks:
		result.append({"item_id": stack.item_id, "amount": stack.amount})
	return result


static func _stacks_from_save_data(value: Variant, allow_empty: bool = false) -> Variant:
	if not value is Array or (value as Array).is_empty() and not allow_empty:
		return null
	var result: Array[ItemStack] = []
	for raw_stack: Variant in value as Array:
		if not raw_stack is Dictionary:
			return null
		var stack := raw_stack as Dictionary
		if not TwiglingWorkRequest.has_exact_keys(stack, ["item_id", "amount"]):
			return null
		if not _is_positive_integer(stack.get("item_id")) or not _is_positive_integer(stack.get("amount")):
			return null
		result.append(ItemStack.new(int(stack["item_id"]), int(stack["amount"])))
	return result


static func _copy_stacks(stacks: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for stack: ItemStack in stacks:
		result.append(ItemStack.new(stack.item_id, stack.amount))
	return result


static func _count_item(stacks: Array[ItemStack], item_id: int) -> int:
	var amount := 0
	for stack: ItemStack in stacks:
		if stack.item_id == item_id:
			amount += stack.amount
	return amount
