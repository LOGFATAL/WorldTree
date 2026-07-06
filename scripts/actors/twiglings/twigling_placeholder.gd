extends Node2D
class_name TwiglingPlaceholder

# 嫩枝小人占位表现：第一切片只提供生命出现的反馈，不做复杂 AI 或任务系统。
# 后续正式美术接入时优先替换 VisualRoot 下的视觉节点，保留本脚本作为基础视觉状态入口。

# idle 摆动幅度，单位是像素。
@export var idle_bob_pixels: float = 2.0

# idle 摆动速度。
@export var idle_bob_speed: float = 2.5

# 视觉根节点路径；只移动视觉，不移动逻辑脚底点。
@export var visual_root_path: NodePath = NodePath("VisualRoot")

# 已解析到的视觉根节点。
var _visual_root: Node2D = null

# 初始视觉位置。
var _base_visual_position: Vector2 = Vector2.ZERO

# idle 计时器。
var _time: float = 0.0


# 场景就绪后缓存视觉根节点和初始位置。
# 形参：无。
func _ready() -> void:
	_visual_root = get_node_or_null(visual_root_path) as Node2D
	if _visual_root != null:
		_base_visual_position = _visual_root.position


# 每帧更新占位 idle 摆动。
# 形参 delta：帧间隔秒数。
func _process(delta: float) -> void:
	if _visual_root == null:
		return
	_time += delta
	var offset_y: float = sin(_time * idle_bob_speed) * idle_bob_pixels
	_visual_root.position = _base_visual_position + Vector2(0.0, offset_y)
