extends CharacterBody2D
class_name PlayerCtrl

# 玩家控制器：负责移动、朝向和玩家级能力引用。
# 交互目标选择交给 PlayerInteractor，采集计时交给 CollectCtrl。

# 移动输入从无变为有时发出。
signal movement_started

# 玩家移动速度，单位是像素/秒。
@export var speed := 180.0

# 玩家用于接收和保存物品的容器组件。
@export var item_container: ItemContainerComp = null

# 玩家持有的计时采集控制器。
@export var collect_ctrl: CollectCtrl = null

# 玩家最近一次非零移动方向，后续可供动画朝向和交互朝向使用。
var facing_direction := Vector2.DOWN

# 当前是否存在移动方向输入。
var _movement_input_active := false

# Main 场景为当前玩家绑定的输入控制器。
var _input_ctrl: GameInputCtrl = null

# 区域事务是否允许玩家读取移动输入。
var _movement_enabled: bool = true


# 玩家进入场景树后验证必要组件引用。
# 形参：无。
func _ready() -> void:
	if item_container == null:
		GameLog.error(GameLog.INVENTORY, "玩家没有关联物品容器。", {
			"player": name,
		})
	if collect_ctrl == null:
		GameLog.error(GameLog.INTERACTION, "玩家没有关联采集控制器。", {
			"player": name,
		})


# 向交互处理器提供玩家的物品容器能力。
# 形参：无。
func get_item_container() -> ItemContainerComp:
	return item_container


# 绑定当前玩家使用的场景级输入控制器。
# input_ctrl：Main 场景装配给当前玩家的输入控制器。
func bind_input_ctrl(input_ctrl: GameInputCtrl) -> void:
	assert(input_ctrl != null, "PlayerCtrl：不能绑定空的 GameInputCtrl。")
	assert(_input_ctrl == null or _input_ctrl == input_ctrl, "PlayerCtrl：不能重复绑定不同的 GameInputCtrl。")
	_input_ctrl = input_ctrl


# 判断当前是否存在移动输入。
# 形参：无。
# 返回：当前存在任意非零移动方向输入时返回 true。
func is_movement_input_active() -> bool:
	return _movement_input_active


# 判断玩家当前是否允许发起新的世界交互请求。
# 形参：无。
# 返回：没有正在采集时返回 true。
func can_request_world_interaction() -> bool:
	return collect_ctrl == null or not collect_ctrl.is_collecting()


# 查询经过模态 UI 屏蔽的交互键按住状态。
# 形参：无。
# 返回：输入控制器已绑定且允许持续世界交互时返回 true。
func is_world_interact_held() -> bool:
	return _input_ctrl != null and _input_ctrl.is_world_interact_held()


# 屏蔽交互输入，直到物理按键真正松开。
# 形参：无。
func suppress_interact_until_release() -> void:
	assert(_input_ctrl != null, "PlayerCtrl：尚未绑定 GameInputCtrl。")
	_input_ctrl.suppress_interact_until_release()


# 每个物理帧读取移动输入，并把速度交给 CharacterBody2D。
# 形参 _delta：Godot 传入的物理帧间隔；当前逻辑不直接使用。
func _physics_process(_delta: float) -> void:
	if not _movement_enabled:
		velocity = Vector2.ZERO
		_movement_input_active = false
		return

	var input_vector := _read_movement_input()
	var was_movement_input_active := _movement_input_active
	_movement_input_active = input_vector != Vector2.ZERO

	if _movement_input_active and not was_movement_input_active:
		movement_started.emit()

	velocity = input_vector * speed
	if _movement_input_active:
		facing_direction = input_vector

	move_and_slide()


# 从 InputMap 汇总玩家移动输入，并返回强度不超过 1 的方向。
# 形参：无。
func _read_movement_input() -> Vector2:
	return Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")


# 设置玩家是否允许通过输入移动。
# enabled：false 时立即清零速度和当前移动输入状态。
func set_movement_enabled(enabled: bool) -> void:
	_movement_enabled = enabled
	if enabled:
		return

	velocity = Vector2.ZERO
	_movement_input_active = false


# 返回当前是否允许玩家读取移动输入。
# 形参：无。
func is_movement_enabled() -> bool:
	return _movement_enabled
