extends TwiglingWorkRequest
class_name TwiglingCraftRequest

# 制作需求：表达目标产量、配方选择和四项外部供给选择。

enum SelectorMode {
	AUTO,
	SPECIFIC,
}

const SAVE_KEYS: Array[String] = [
	"request_id", "mode", "order_kind", "lifecycle", "assignee_mode", "assignee_ids", "worker_limit",
	"created_index", "target_item_id", "requested_amount", "produced_amount", "delivered_amount",
	"maintain_amount", "final_recipe_mode", "final_recipe_id", "ingredient_default_selector",
	"ingredient_overrides", "catalyst_default_selector", "catalyst_overrides", "facility_default_selector",
	"facility_overrides", "destination_default_selector", "destination_overrides", "batch_limit",
]

var target_item_id: int = 0
var requested_amount: int = 0
var produced_amount: int = 0
var delivered_amount: int = 0
var maintain_amount: int = 0
var final_recipe_mode: SelectorMode = SelectorMode.AUTO
var final_recipe_id: int = 0
var ingredient_default_selector: Dictionary = {"mode": SelectorMode.AUTO}
var ingredient_overrides: Dictionary = {}
var catalyst_default_selector: Dictionary = {"mode": SelectorMode.AUTO}
var catalyst_overrides: Dictionary = {}
var facility_default_selector: Dictionary = {"mode": SelectorMode.AUTO}
var facility_overrides: Dictionary = {}
var destination_default_selector: Dictionary = {"mode": SelectorMode.AUTO}
var destination_overrides: Dictionary = {}
var batch_limit: int = 1


# 建立一份尚未分配稳定 ID 的制作需求候选。
# 各 selector 使用 AUTO 或精确设施/存储身份。
func setup(
	mode_value: Mode,
	target_item_id_value: int,
	amount: int,
	final_recipe_mode_value: SelectorMode = SelectorMode.AUTO,
	final_recipe_id_value: int = 0,
	batch_limit_value: int = 1,
	worker_limit_value: int = 1,
	assignee_mode_value: AssigneeMode = AssigneeMode.ANY,
	assignee_ids_value: Array[StringName] = []
) -> TwiglingCraftRequest:
	setup_common(
		mode_value, TwiglingWorkOrder.OrderKind.CRAFT, assignee_mode_value, assignee_ids_value, worker_limit_value
	)
	target_item_id = target_item_id_value
	requested_amount = amount if mode == Mode.ONE_SHOT else 0
	maintain_amount = amount if mode == Mode.STANDING else 0
	final_recipe_mode = final_recipe_mode_value
	final_recipe_id = final_recipe_id_value if final_recipe_mode == SelectorMode.SPECIFIC else 0
	batch_limit = batch_limit_value
	return self


# 验证公共字段、数量、最终配方和全部选择器。
# require_identity：false 用于尚未发布的候选。
func validate_request(require_identity: bool = true) -> SystemResult:
	var common := validate_common(require_identity)
	if not common.succeeded:
		return common
	if order_kind != TwiglingWorkOrder.OrderKind.CRAFT:
		return SystemResult.failure("制作需求的 order_kind 必须是 CRAFT。")
	if target_item_id <= 0 or ConfigDb.item.get_item(target_item_id) == null or batch_limit <= 0:
		return SystemResult.failure("制作目标物品或单批上限无效。")
	if mode == Mode.ONE_SHOT:
		if requested_amount <= 0 or produced_amount < 0:
			return SystemResult.failure("一次性制作总量或生产进度无效。")
		if delivered_amount < 0 or delivered_amount > produced_amount or maintain_amount != 0:
			return SystemResult.failure("一次性制作交付进度或维持量无效。")
		if not require_identity and (produced_amount != 0 or delivered_amount != 0):
			return SystemResult.failure("新制作需求不能预填进度。")
	elif maintain_amount <= 0 or requested_amount != 0 or produced_amount != 0 or delivered_amount != 0:
		return SystemResult.failure("长期制作数量字段无效。")
	if final_recipe_mode < 0 or final_recipe_mode >= SelectorMode.size():
		return SystemResult.failure("制作最终配方选择模式无效。")
	if final_recipe_mode == SelectorMode.AUTO and final_recipe_id != 0:
		return SystemResult.failure("自动最终配方不能保存指定 ID。")
	if final_recipe_mode == SelectorMode.SPECIFIC and not _recipe_produces_target(final_recipe_id):
		return SystemResult.failure("指定最终配方不存在或不产出目标物品。")
	for selector: Dictionary in [ingredient_default_selector, catalyst_default_selector, destination_default_selector]:
		if not is_storage_selector_valid(selector):
			return SystemResult.failure("制作存储选择器无效。")
	if not is_facility_selector_valid(facility_default_selector):
		return SystemResult.failure("制作设施选择器无效。")
	for overrides: Dictionary in [ingredient_overrides, catalyst_overrides, destination_overrides]:
		if not _are_overrides_valid(overrides, false):
			return SystemResult.failure("制作存储覆盖选择器无效。")
	if not _are_overrides_valid(facility_overrides, true):
		return SystemResult.failure("制作设施覆盖选择器无效。")
	return SystemResult.success("制作需求有效。")


func get_target_amount() -> int:
	return requested_amount if mode == Mode.ONE_SHOT else 0


func get_completed_amount() -> int:
	return produced_amount if mode == Mode.ONE_SHOT else 0


func get_remaining_amount() -> int:
	return maxi(requested_amount - produced_amount, 0) if mode == Mode.ONE_SHOT else 0


# 导出 JSON 安全制作需求。
# 形参：无。
func get_save_data() -> Dictionary:
	var data := get_common_save_data()
	data.merge({
		"target_item_id": target_item_id,
		"requested_amount": requested_amount,
		"produced_amount": produced_amount,
		"delivered_amount": delivered_amount,
		"maintain_amount": maintain_amount,
		"final_recipe_mode": final_recipe_mode,
		"final_recipe_id": final_recipe_id,
		"ingredient_default_selector": ingredient_default_selector.duplicate(true),
		"ingredient_overrides": ingredient_overrides.duplicate(true),
		"catalyst_default_selector": catalyst_default_selector.duplicate(true),
		"catalyst_overrides": catalyst_overrides.duplicate(true),
		"facility_default_selector": facility_default_selector.duplicate(true),
		"facility_overrides": facility_overrides.duplicate(true),
		"destination_default_selector": destination_default_selector.duplicate(true),
		"destination_overrides": destination_overrides.duplicate(true),
		"batch_limit": batch_limit,
	})
	return data


# 构建保留全部可编辑字段的独立副本。
# 形参：无。
func duplicate_request() -> TwiglingCraftRequest:
	var result := TwiglingCraftRequest.new()
	copy_common_to(result)
	for property: StringName in [
		&"target_item_id", &"requested_amount", &"produced_amount", &"delivered_amount", &"maintain_amount",
		&"final_recipe_mode", &"final_recipe_id", &"batch_limit",
	]:
		result.set(property, get(property))
	for property: StringName in [
		&"ingredient_default_selector", &"ingredient_overrides", &"catalyst_default_selector",
		&"catalyst_overrides", &"facility_default_selector", &"facility_overrides",
		&"destination_default_selector", &"destination_overrides",
	]:
		result.set(property, (get(property) as Dictionary).duplicate(true))
	return result


func is_equivalent_to(other: TwiglingCraftRequest) -> bool:
	return is_instance_valid(other) and get_save_data() == other.get_save_data()


# 从严格字段字典恢复制作需求。
# data：SaveService 已完成基础 JSON 类型检查的字典。
static func from_save_data(data: Dictionary) -> SystemResult:
	if not has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("制作需求字段不完整或包含未知字段。")
	var request := TwiglingCraftRequest.new()
	var common := request.load_common_save_data(data)
	if not common.succeeded:
		return common
	for property: StringName in [
		&"target_item_id", &"requested_amount", &"produced_amount", &"delivered_amount", &"maintain_amount",
		&"final_recipe_mode", &"final_recipe_id", &"batch_limit",
	]:
		if not _is_nonnegative_integer(data.get(property)):
			return SystemResult.failure("制作需求数字字段无效。")
		request.set(property, int(data[property]))
	for property: StringName in [
		&"ingredient_default_selector", &"ingredient_overrides", &"catalyst_default_selector",
		&"catalyst_overrides", &"facility_default_selector", &"facility_overrides",
		&"destination_default_selector", &"destination_overrides",
	]:
		if not data.get(property) is Dictionary:
			return SystemResult.failure("制作需求选择器字段无效。")
		request.set(property, (data[property] as Dictionary).duplicate(true))
	var validation := request.validate_request(true)
	return SystemResult.success("制作需求存档有效。", {"request": request}) if validation.succeeded else validation


# 判断 AUTO 或精确存储端点选择器格式。
# selector：包含 mode，SPECIFIC 时包含标准存储端点。
static func is_storage_selector_valid(selector: Dictionary) -> bool:
	if selector.get("mode") == SelectorMode.AUTO:
		return selector.size() == 1
	if selector.get("mode") != SelectorMode.SPECIFIC:
		return false
	var endpoint := selector.duplicate(true)
	endpoint.erase("mode")
	return TwiglingTransferRequest.is_endpoint_valid(endpoint)


# 判断 AUTO 或精确加工设施选择器格式。
# selector：SPECIFIC 时包含 region_id 和 facility_instance_id。
static func is_facility_selector_valid(selector: Dictionary) -> bool:
	if selector.get("mode") == SelectorMode.AUTO:
		return selector.size() == 1
	return selector.size() == 3 and selector.get("mode") == SelectorMode.SPECIFIC \
		and _is_nonempty_string(selector.get("region_id")) \
		and _is_nonempty_string(selector.get("facility_instance_id"))


func _recipe_produces_target(recipe_id: int) -> bool:
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	if recipe == null:
		return false
	for output: GlobalConfig.ItemPair in recipe.outputs:
		if output.id == target_item_id and output.amount > 0:
			return true
	return false


func _are_overrides_valid(overrides: Dictionary, facility_selector: bool) -> bool:
	for raw_id: Variant in overrides:
		if not _is_positive_integer(int(raw_id)) or not overrides[raw_id] is Dictionary:
			return false
		var selector := overrides[raw_id] as Dictionary
		if facility_selector and not is_facility_selector_valid(selector):
			return false
		if not facility_selector and not is_storage_selector_valid(selector):
			return false
	return true
