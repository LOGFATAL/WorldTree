extends Node
class_name TalkComp

# TALK 目标组件：声明说话者名称、专属 TalkView 场景和交给 View 的业务目标。

# 公共 TalkPanel 标题显示的说话者名称。
@export var speaker_name: String = ""

# 当前说话者使用的专属 TalkView 场景。
@export var talk_view_scene: PackedScene = null

# TalkView.setup() 接收的具体业务目标。
@export var talk_target: Node = null


# 节点就绪时验证 TALK 内容装配。
# 形参：无。
func _ready() -> void:
	assert(not speaker_name.is_empty(), "TalkComp：speaker_name 不能为空。")
	assert(is_instance_valid(talk_view_scene), "TalkComp：缺少 TalkView 场景。")
	assert(is_instance_valid(talk_target), "TalkComp：缺少 talk_target。")


# 无副作用检查当前 TALK 目标能否为指定玩家打开。
# player：准备与当前说话者交谈的玩家。
func can_open(player: PlayerCtrl) -> SystemResult:
	if not is_instance_valid(player) or not is_instance_valid(talk_target):
		return SystemResult.failure("当前交谈目标已经失效。")
	if not is_instance_valid(talk_view_scene) or not talk_view_scene.can_instantiate():
		return SystemResult.failure("当前交谈界面不可用。")
	return SystemResult.success("可以打开交谈界面。")
