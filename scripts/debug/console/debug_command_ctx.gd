extends RefCounted
class_name DebugCommandCtx

# 调试命令上下文：保存当前 Main 运行期的明确依赖和控制台生命周期回调。

# Main 永久持有的唯一玩家。
var player: PlayerCtrl = null

# Main 永久持有的区域宿主。
var region_host: RegionHostCtrl = null

# Main 场景级输入控制器。
var game_input_ctrl: GameInputCtrl = null

# 当前控制台使用的命令注册表。
var registry: DebugCommandRegistry = null

# Main 场景装配时玩家的默认移动速度。
var default_player_speed: float = 0.0

# 清空控制台输出的明确回调。
var clear_output: Callable = Callable()

# 同步关闭控制台的明确回调。
var close_console: Callable = Callable()


# 保存一组命令执行期间稳定不变的运行时依赖。
# 其余形参依次对应同名公开成员。
func _init(
	player_value: PlayerCtrl,
	region_host_value: RegionHostCtrl,
	game_input_ctrl_value: GameInputCtrl,
	registry_value: DebugCommandRegistry,
	default_player_speed_value: float,
	clear_output_value: Callable,
	close_console_value: Callable
) -> void:
	player = player_value
	region_host = region_host_value
	game_input_ctrl = game_input_ctrl_value
	registry = registry_value
	default_player_speed = default_player_speed_value
	clear_output = clear_output_value
	close_console = close_console_value
