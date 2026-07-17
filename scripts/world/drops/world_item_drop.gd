extends Area2D
class_name WorldItemDrop

# 单个区域地面物品实体：保存一类物品及数量，只向 RegionDropCtrl 报告玩家重叠。

# 玩家进入拾取范围时发出。
# drop：当前地面物品实体。
# player：进入范围的正式玩家。
signal player_entered(drop: WorldItemDrop, player: PlayerCtrl)

# 玩家离开拾取范围时发出。
# drop：当前地面物品实体。
# player：离开范围的正式玩家。
signal player_exited(drop: WorldItemDrop, player: PlayerCtrl)

# 地面物品数量发生变化时发出。
# previous_amount：变化前的数量。
# current_amount：变化后的数量。
signal amount_changed(previous_amount: int, current_amount: int)

# 当前掉落在所属区域中的稳定 ID。
var drop_id: StringName = &""

# 当前掉落保存的物品配置 ID。
var item_id: int = 0

# 当前掉落保存的物品数量，地面数量不受背包单格上限限制。
var amount: int = 0

# 通用占位视觉。
@onready var _visual: Sprite2D = %Visual

# 当前物品配置显示名称。
@onready var _item_name_label: Label = %ItemNameLabel

# 数量大于一时显示的数量文本。
@onready var _amount_label: Label = %AmountLabel

# 玩家自动拾取范围。
@onready var _pickup_shape: CollisionShape2D = %PickupShape


# 节点就绪时连接物理重叠信号并刷新初始显示。
# 形参：无。
func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_refresh_visuals()


# 设置一条经过 RegionDropCtrl 验证的地面物品数据。
# drop_id_value：所属区域分配的稳定掉落 ID。
# item_id_value：当前物品配置 ID。
# amount_value：当前地面数量。
func setup(drop_id_value: StringName, item_id_value: int, amount_value: int) -> void:
	assert(not drop_id_value.is_empty(), "WorldItemDrop：drop_id 不能为空。")
	assert(ConfigDb.item.get_item(item_id_value) != null, "WorldItemDrop：item_id 必须存在于当前配置。")
	assert(amount_value > 0, "WorldItemDrop：amount 必须大于零。")

	drop_id = drop_id_value
	item_id = item_id_value
	amount = amount_value
	if is_node_ready():
		_refresh_visuals()


# 修改当前地面数量；零数量只能由 RegionDropCtrl 移除节点。
# amount_value：准备显示和保存的新数量。
func set_amount(amount_value: int) -> void:
	assert(amount_value > 0, "WorldItemDrop：存活掉落的 amount 必须大于零。")
	if amount == amount_value:
		return
	var previous_amount := amount
	amount = amount_value
	_refresh_visuals()
	amount_changed.emit(previous_amount, amount)


# 启用或关闭当前实体的玩家检测。
# enabled：true 允许物理重叠，false 保留数据但关闭拾取。
func set_pickup_enabled(enabled: bool) -> void:
	monitoring = enabled
	monitorable = enabled
	if is_instance_valid(_pickup_shape):
		_pickup_shape.disabled = not enabled


# 返回正式玩家当前是否仍与拾取范围重叠。
# player：RegionDropCtrl 绑定的唯一玩家。
func is_player_overlapping(player: PlayerCtrl) -> bool:
	if not is_instance_valid(player) or not monitoring:
		return false
	return get_overlapping_bodies().has(player)


# 刷新物品名称、数量文本和占位视觉状态。
# 形参：无。
func _refresh_visuals() -> void:
	if not is_node_ready():
		return
	_item_name_label.text = ConfigDb.item.get_display_name(item_id) if item_id > 0 else ""
	_amount_label.text = "x%d" % amount if amount > 1 else ""
	_amount_label.visible = amount > 1
	_visual.visible = item_id > 0 and amount > 0


# 只把正式玩家进入事件上报给区域控制器。
# body：Godot 物理回调传入的重叠物体。
func _on_body_entered(body: Node2D) -> void:
	var player := body as PlayerCtrl
	if player != null:
		player_entered.emit(self, player)


# 只把正式玩家离开事件上报给区域控制器。
# body：Godot 物理回调传入的重叠物体。
func _on_body_exited(body: Node2D) -> void:
	var player := body as PlayerCtrl
	if player != null:
		player_exited.emit(self, player)
