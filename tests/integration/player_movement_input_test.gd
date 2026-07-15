extends Node

# 玩家移动 InputMap 配置、方向强度和 movement_started 边沿行为集成测试。

# 测试使用的真实玩家场景。
@onready var _player: PlayerCtrl = $Player

# 本轮测试观察到的移动开始信号次数。
var _movement_started_count: int = 0


# 依次验证移动动作配置、连续输入和对角线归一化。
# 形参：无。
func _ready() -> void:
	_player.set_physics_process(false)
	_player.movement_started.connect(_on_movement_started)
	_release_movement_actions()

	if not _test_input_map_events():
		return
	if not _test_movement_vector_and_signal():
		return

	print("[WorldTreeTest] player movement input passed")
	get_tree().quit(0)


# 验证四个移动 action 同时包含字母键和方向键。
# 形参：无。
func _test_input_map_events() -> bool:
	return (
		_expect(_has_key_event(&"move_left", KEY_A) and _has_key_event(&"move_left", KEY_LEFT), "move_left 应绑定 A 和左方向键。")
		and _expect(
			_has_key_event(&"move_right", KEY_D) and _has_key_event(&"move_right", KEY_RIGHT),
			"move_right 应绑定 D 和右方向键。"
		)
		and _expect(_has_key_event(&"move_up", KEY_W) and _has_key_event(&"move_up", KEY_UP), "move_up 应绑定 W 和上方向键。")
		and _expect(_has_key_event(&"move_down", KEY_S) and _has_key_event(&"move_down", KEY_DOWN), "move_down 应绑定 S 和下方向键。")
	)


# 验证 Input.get_vector 驱动速度、对角线强度和移动开始边沿信号。
# 形参：无。
func _test_movement_vector_and_signal() -> bool:
	Input.action_press(&"move_right")
	_player._physics_process(0.0)
	if not _expect(_player.velocity.is_equal_approx(Vector2.RIGHT * _player.speed), "单独向右时速度应该等于 speed。"):
		return false
	if not _expect(_movement_started_count == 1, "移动输入从无到有时应该发出一次 movement_started。"):
		return false

	Input.action_press(&"move_down")
	_player._physics_process(0.0)
	var diagonal := Vector2(1.0, 1.0).normalized() * _player.speed
	if not _expect(_player.velocity.is_equal_approx(diagonal), "右下对角移动应该归一化，不能比单轴移动更快。"):
		return false
	if not _expect(_movement_started_count == 1, "连续改变移动方向不能重复发出 movement_started。"):
		return false

	_release_movement_actions()
	_player._physics_process(0.0)
	if not _expect(_player.velocity == Vector2.ZERO and not _player.is_movement_input_active(), "松开全部移动 action 后玩家应该停止。"):
		return false

	Input.action_press(&"move_left")
	_player._physics_process(0.0)
	_release_movement_actions()
	return _expect(_movement_started_count == 2, "停止后再次移动应该发出新的 movement_started。")


# 判断指定 action 是否绑定了给定逻辑键或物理键。
# action：需要检查的 InputMap action。
# keycode：期望存在的按键常量。
func _has_key_event(action: StringName, keycode: Key) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		var key_event := event as InputEventKey
		if key_event != null and (key_event.keycode == keycode or key_event.physical_keycode == keycode):
			return true
	return false


# 松开全部测试移动 action，避免输入状态泄漏到其他测试。
# 形参：无。
func _release_movement_actions() -> void:
	Input.action_release(&"move_left")
	Input.action_release(&"move_right")
	Input.action_release(&"move_up")
	Input.action_release(&"move_down")


# 记录玩家移动输入从无到有。
# 形参：无。
func _on_movement_started() -> void:
	_movement_started_count += 1


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	_release_movement_actions()
	get_tree().quit(1)
	return false
