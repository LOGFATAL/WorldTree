extends Node
class_name TransferRuleComp

# 设施搬运规则组件：声明同一区域两个正式存储端点之间的长期搬运目标。

# 规则启用状态或装配引用主动刷新后发出。
signal rule_changed()

# 当前 Main 内唯一的稳定规则 ID。
@export var rule_id: StringName = &""

# false 停止创建新订单；已经取货的订单仍完成恢复流程。
@export var enabled: bool = true:
	set(value):
		if enabled == value:
			return
		enabled = value
		if is_node_ready():
			rule_changed.emit()

# 提供待搬物品的设施存储装配器。
@export var source_storage_binder: FacilityStorageBinder = null

# 嫩枝取货时到达的固定场景目标。
@export var source_work_point: Node2D = null

# 接收待搬物品的设施存储装配器。
@export var target_storage_binder: FacilityStorageBinder = null

# 嫩枝交货时到达的固定场景目标。
@export var target_work_point: Node2D = null

# 当前规则唯一允许搬运的物品配置 ID。
@export var item_id: int = 0

# 目标容器希望长期维持的物品数量。
@export_range(1, 999999, 1) var target_amount: int = 1

# 单张订单允许搬运的最大数量。
@export_range(1, 999999, 1) var batch_limit: int = 1

# 多规则评估和订单认领使用的降序优先级。
@export var priority: int = 0


# 节点就绪时暴露明显的基础场景装配错误。
# 形参：无。
func _ready() -> void:
	var validation := validate_contract(false)
	assert(validation.succeeded, validation.message)


# 验证规则身份、设施端点、区域归属和可选导航目标合同。
# require_navigation：true 时额外要求区域导航已建立且两个 WorkPoint 可走。
func validate_contract(require_navigation: bool = true) -> SystemResult:
	if rule_id.is_empty() or item_id <= 0 or target_amount <= 0 or batch_limit <= 0:
		return SystemResult.failure("TransferRuleComp：规则字段无效。")
	if not is_instance_valid(source_storage_binder) or not is_instance_valid(target_storage_binder):
		return SystemResult.failure("TransferRuleComp：缺少来源或目标存储 Binder。")
	if not is_instance_valid(source_work_point) or not is_instance_valid(target_work_point):
		return SystemResult.failure("TransferRuleComp：缺少来源或目标 WorkPoint。")
	if source_storage_binder.container == target_storage_binder.container:
		return SystemResult.failure("TransferRuleComp：来源和目标容器不能相同。")
	if not _is_binder_identity_valid(source_storage_binder) or not _is_binder_identity_valid(target_storage_binder):
		return SystemResult.failure("TransferRuleComp：设施存储端点身份无效。")

	var region := get_region_ctrl()
	if not is_instance_valid(region):
		return SystemResult.failure("TransferRuleComp：规则不属于有效 RegionCtrl。")
	for node: Node in [source_storage_binder, target_storage_binder, source_work_point, target_work_point]:
		if _find_region(node) != region:
			return SystemResult.failure("TransferRuleComp：全部端点和 WorkPoint 必须属于同一区域。")
	if require_navigation:
		var navigation := region.region_navigation_ctrl
		if not is_instance_valid(navigation) or not navigation.is_initialized():
			return SystemResult.failure("TransferRuleComp：所属区域导航尚未初始化。")
		if not navigation.is_world_position_walkable(source_work_point.global_position):
			return SystemResult.failure("TransferRuleComp：来源 WorkPoint 不可走。")
		if not navigation.is_world_position_walkable(target_work_point.global_position):
			return SystemResult.failure("TransferRuleComp：目标 WorkPoint 不可走。")
	return SystemResult.success("搬运规则场景合同有效。")


# 返回规则当前能否创建或继续未取货订单。
# 形参：无。
func is_runtime_available() -> bool:
	return enabled and is_source_available() and is_target_available()


# 返回来源存储端点当前是否有效可用。
# 形参：无。
func is_source_available() -> bool:
	return _is_binder_runtime_available(source_storage_binder)


# 返回目标存储端点当前是否有效可用。
# 形参：无。
func is_target_available() -> bool:
	return _is_binder_runtime_available(target_storage_binder)


# 返回当前规则直属或祖先链中唯一的区域控制器。
# 形参：无。
func get_region_ctrl() -> RegionCtrl:
	return _find_region(self)


# 构造来源设施存储端点的稳定存档引用。
# 形参：无。
func get_source_endpoint() -> Dictionary:
	return _build_endpoint(source_storage_binder)


# 构造目标设施存储端点的稳定存档引用。
# 形参：无。
func get_target_endpoint() -> Dictionary:
	return _build_endpoint(target_storage_binder)


# 主动通知任务系统重新验证当前规则。
# 形参：无。
func notify_rule_changed() -> void:
	rule_changed.emit()


# 判断 Binder 是否拥有完整设施身份、存储键和容器。
# binder：候选设施存储装配器。
func _is_binder_identity_valid(binder: FacilityStorageBinder) -> bool:
	return is_instance_valid(binder.facility_comp) and binder.facility_comp.is_valid_facility() \
		and not binder.storage_key.is_empty() and is_instance_valid(binder.container)


# 判断 Binder 当前等级是否正式启用对应存储组。
# binder：候选设施存储装配器。
func _is_binder_runtime_available(binder: FacilityStorageBinder) -> bool:
	return is_instance_valid(binder) and _is_binder_identity_valid(binder) and binder.is_storage_available()


# 把一个 Binder 转换为不包含 NodePath 的稳定端点。
# binder：已经通过身份验证的设施存储装配器。
func _build_endpoint(binder: FacilityStorageBinder) -> Dictionary:
	var region := _find_region(binder)
	if not is_instance_valid(region) or not _is_binder_identity_valid(binder):
		return {}
	return {
		"region_id": String(region.region_id),
		"facility_instance_id": String(binder.facility_comp.instance_id),
		"storage_key": String(binder.storage_key),
	}


# 返回节点祖先链中的唯一 RegionCtrl。
# node：准备检查所属区域的节点。
func _find_region(node: Node) -> RegionCtrl:
	var cursor := node
	var found: RegionCtrl = null
	while cursor != null:
		if cursor is RegionCtrl:
			if found != null:
				return null
			found = cursor as RegionCtrl
		cursor = cursor.get_parent()
	return found
