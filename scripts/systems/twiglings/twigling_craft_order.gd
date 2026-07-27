extends TwiglingWorkOrder
class_name TwiglingCraftOrder

# 制作订单：保存有限生产承诺、当前步骤、批次和真实产出归属。

enum Phase {
	PLANNING,
	TO_SOURCE,
	LOADING_CARGO,
	TO_FACILITY,
	STAGING_INPUT,
	WAITING_ACCESS,
	PROCESSING,
	COLLECTING_OUTPUT,
	TO_DESTINATION,
	CLEANUP,
	DROP_CARGO,
}

enum WaitReason {
	NONE,
	NO_LEARNED_RECIPE,
	NO_RECIPE_SOURCE,
	NO_SOURCE_MATERIAL,
	SOURCE_INVALID,
	FACILITY_BUSY,
	FACILITY_INVALID,
	INPUT_SHORTAGE,
	CATALYST_SHORTAGE,
	INPUT_AND_CATALYST_SHORTAGE,
	OUTPUT_FULL,
	DESTINATION_FULL,
	DESTINATION_INVALID,
	CAPACITY_SHORTAGE,
	NAVIGATION_UNAVAILABLE,
	FACILITY_REMOVED,
	NETWORK_SHORTAGE,
}

const SAVE_KEYS: Array[String] = [
	"order_id", "request_id", "order_kind", "status", "assigned_twigling_id", "created_index", "phase",
	"wait_reason", "planned_final_amount", "produced_for_order", "delivered_for_order",
	"selected_final_recipe_id", "current_recipe_id", "current_step_item_id", "current_step_target_amount",
	"current_step_completed_amount", "current_batch_cycles_total", "current_batch_cycles_completed",
	"source_selector", "catalyst_selector", "facility_selector", "destination_selector", "input_manifest",
	"catalyst_manifest", "output_credit", "cargo_manifest",
]

var phase: Phase = Phase.PLANNING
var wait_reason: WaitReason = WaitReason.NONE
var planned_final_amount: int = 0
var produced_for_order: int = 0
var delivered_for_order: int = 0
var selected_final_recipe_id: int = 0
var current_recipe_id: int = 0
var current_step_item_id: int = 0
var current_step_target_amount: int = 0
var current_step_completed_amount: int = 0
var current_batch_cycles_total: int = 0
var current_batch_cycles_completed: int = 0
var source_selector: Dictionary = {}
var catalyst_selector: Dictionary = {}
var facility_selector: Dictionary = {}
var destination_selector: Dictionary = {}
var input_manifest: Dictionary = {}
var catalyst_manifest: Dictionary = {}
var output_credit: Dictionary = {}
var cargo_manifest: Dictionary = {}
var plan_steps: Array[Dictionary] = []
var current_step_index: int = 0


# 建立一张尚未分配执行者的有限制作订单。
func setup_from_request(
	order_id_value: StringName,
	request: TwiglingCraftRequest,
	created_index_value: int,
	planned_amount: int
) -> TwiglingCraftOrder:
	setup_common(order_id_value, request.request_id, OrderKind.CRAFT, created_index_value)
	planned_final_amount = planned_amount
	destination_selector = request.destination_default_selector.duplicate(true)
	return self


func get_unfinished_commitment_amount() -> int:
	return maxi(planned_final_amount - produced_for_order, 0)


func is_in_cleanup_phase() -> bool:
	return phase in [Phase.CLEANUP, Phase.DROP_CARGO, Phase.TO_DESTINATION]


func validate_invariants(allow_terminal: bool = true) -> SystemResult:
	var common := validate_common(allow_terminal)
	if not common.succeeded:
		return common
	if order_kind != OrderKind.CRAFT or planned_final_amount <= 0:
		return SystemResult.failure("制作订单种类或计划量无效。")
	if produced_for_order < 0 or delivered_for_order < 0 or delivered_for_order > produced_for_order:
		return SystemResult.failure("制作订单生产或交付进度无效。")
	if selected_final_recipe_id < 0 or current_recipe_id < 0 or current_step_item_id < 0:
		return SystemResult.failure("制作订单配方或步骤身份无效。")
	if current_step_target_amount < 0 or current_step_completed_amount < 0:
		return SystemResult.failure("制作订单步骤进度无效。")
	if current_batch_cycles_total < 0 or current_batch_cycles_completed < 0:
		return SystemResult.failure("制作订单批次进度无效。")
	if current_batch_cycles_completed > current_batch_cycles_total:
		return SystemResult.failure("制作订单已完成轮次超过批次上限。")
	if phase < 0 or phase >= Phase.size() or wait_reason < 0 or wait_reason >= WaitReason.size():
		return SystemResult.failure("制作订单阶段或等待原因无效。")
	for selector: Dictionary in [source_selector, catalyst_selector, facility_selector, destination_selector]:
		if not selector.is_empty() and not _is_selector_valid(selector):
			return SystemResult.failure("制作订单包含非法选择器。")
	for manifest: Dictionary in [input_manifest, catalyst_manifest, output_credit, cargo_manifest]:
		if not _is_manifest_valid(manifest):
			return SystemResult.failure("制作订单包含非法物品清单。")
	if status == Status.PENDING:
		if phase != Phase.PLANNING or not assigned_twigling_id.is_empty() or not cargo_manifest.is_empty() \
			or not output_credit.is_empty() or current_recipe_id != 0:
			return SystemResult.failure("PENDING 制作订单不能持有执行资源。")
	return SystemResult.success("制作订单不变量有效。")


# 导出不包含可重算未来计划的严格制作订单快照。
# 形参：无。
func get_save_data() -> Dictionary:
	var data := get_common_save_data()
	data.merge({
		"phase": phase,
		"wait_reason": wait_reason,
		"planned_final_amount": planned_final_amount,
		"produced_for_order": produced_for_order,
		"delivered_for_order": delivered_for_order,
		"selected_final_recipe_id": selected_final_recipe_id,
		"current_recipe_id": current_recipe_id,
		"current_step_item_id": current_step_item_id,
		"current_step_target_amount": current_step_target_amount,
		"current_step_completed_amount": current_step_completed_amount,
		"current_batch_cycles_total": current_batch_cycles_total,
		"current_batch_cycles_completed": current_batch_cycles_completed,
		"source_selector": source_selector.duplicate(true),
		"catalyst_selector": catalyst_selector.duplicate(true),
		"facility_selector": facility_selector.duplicate(true),
		"destination_selector": destination_selector.duplicate(true),
		"input_manifest": input_manifest.duplicate(true),
		"catalyst_manifest": catalyst_manifest.duplicate(true),
		"output_credit": output_credit.duplicate(true),
		"cargo_manifest": cargo_manifest.duplicate(true),
	})
	return data


# 从严格字段字典恢复制作订单，不重建未来 CraftPlan。
# data：SaveService 已验证 JSON 基础类型的订单字典。
static func from_save_data(data: Dictionary) -> SystemResult:
	if not TwiglingWorkRequest.has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("制作订单字段不完整或包含未知字段。")
	var order := TwiglingCraftOrder.new()
	var common := order.load_common_save_data(data)
	if not common.succeeded:
		return common
	for property: StringName in [
		&"phase", &"wait_reason", &"planned_final_amount", &"produced_for_order", &"delivered_for_order",
		&"selected_final_recipe_id", &"current_recipe_id", &"current_step_item_id",
		&"current_step_target_amount", &"current_step_completed_amount", &"current_batch_cycles_total",
		&"current_batch_cycles_completed",
	]:
		if not _is_nonnegative_integer(data.get(property)):
			return SystemResult.failure("制作订单数字字段无效。")
		order.set(property, int(data[property]))
	for property: StringName in [
		&"source_selector", &"catalyst_selector", &"facility_selector", &"destination_selector",
		&"input_manifest", &"catalyst_manifest", &"output_credit", &"cargo_manifest",
	]:
		if not data.get(property) is Dictionary:
			return SystemResult.failure("制作订单字典字段无效。")
		order.set(property, (data[property] as Dictionary).duplicate(true))
	var validation := order.validate_invariants(false)
	return SystemResult.success("制作订单存档有效。", {"order": order}) if validation.succeeded else validation


# 把 ItemStack 数组汇总为 JSON 安全 item_id 到数量字典。
# items：准备记账的物品快照。
static func items_to_manifest(items: Array[ItemStack]) -> Dictionary:
	var result := {}
	for item: ItemStack in items:
		result[str(item.item_id)] = int(result.get(str(item.item_id), 0)) + item.amount
	return result


# 把 JSON 安全清单恢复为稳定 item_id 升序 ItemStack 数组。
# manifest：item_id 文本到正整数数量。
static func manifest_to_items(manifest: Dictionary) -> Array[ItemStack]:
	var ids: Array[int] = []
	for raw_id: Variant in manifest:
		ids.append(int(raw_id))
	ids.sort()
	var result: Array[ItemStack] = []
	for item_id: int in ids:
		result.append(ItemStack.new(item_id, int(manifest[str(item_id)])))
	return result


static func _is_manifest_valid(manifest: Dictionary) -> bool:
	for raw_id: Variant in manifest:
		if not raw_id is String or not String(raw_id).is_valid_int() or int(raw_id) <= 0:
			return false
		if not _is_positive_integer(manifest[raw_id]) or ConfigDb.item.get_item(int(raw_id)) == null:
			return false
	return true


static func _is_selector_valid(selector: Dictionary) -> bool:
	if selector.get("mode") == TwiglingCraftRequest.SelectorMode.AUTO:
		return selector.size() == 1
	if selector.has("storage_key"):
		return TwiglingCraftRequest.is_storage_selector_valid(selector)
	return TwiglingCraftRequest.is_facility_selector_valid(selector)
