extends CharacterBody2D
class_name PlayerController

# 玩家移动控制器：当前只处理移动和朝向，交互逻辑放在 PlayerInteractor。

# 玩家移动速度，单位是像素/秒。
@export var speed := 180.0

# 玩家用于接收和保存物品的容器组件。
@export var item_container: ItemContainerComp = null

# 玩家最近一次非零移动方向，后续可供动画朝向和交互朝向使用。
var facing_direction := Vector2.DOWN


# 玩家进入场景树后验证必要组件引用。
# 形参：无。
func _ready() -> void:
	if item_container == null:
		GameLog.error(GameLog.INVENTORY, "玩家没有关联物品容器。", {
			"player": name,
		})


# 向交互处理器提供玩家的物品容器能力。
# 形参：无。
func get_item_container() -> ItemContainerComp:
	return item_container


# 每个物理帧读取移动输入，并把速度交给 CharacterBody2D。
# 形参 _delta：Godot 传入的物理帧间隔；当前逻辑不直接使用。
func _physics_process(_delta: float) -> void:
	var input_vector := _read_movement_input()
	velocity = input_vector * speed

	if input_vector != Vector2.ZERO:
		facing_direction = input_vector

	move_and_slide()


# 汇总 WASD / 方向键输入，并返回标准化方向。
# 形参：无。
func _read_movement_input() -> Vector2:
	var input_vector := Vector2.ZERO

	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_vector.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_vector.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_vector.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_vector.y += 1.0

	return input_vector.normalized()
