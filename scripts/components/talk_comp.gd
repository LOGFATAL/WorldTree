extends Node
class_name TalkComp

# TALK 目标组件：声明唯一 NPC 身份、专属 TalkView 场景和交给 View 的业务目标。

# 当前 TALK 主体的唯一 NPC 身份来源。
@export var npc_source: NpcInteractionSourceComp = null

# 当前说话者使用的专属 TalkView 场景。
@export var talk_view_scene: PackedScene = null

# TalkView.setup() 接收的具体业务目标。
@export var talk_target: Node = null


# 节点就绪时验证 TALK 内容装配。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(npc_source), "TalkComp：缺少 NpcInteractionSourceComp。")
	assert(is_instance_valid(talk_view_scene), "TalkComp：缺少 TalkView 场景。")
	assert(is_instance_valid(talk_target), "TalkComp：缺少 talk_target。")
	assert(ConfigDb.is_loaded() and ConfigDb.npc != null, "TalkComp：NPC 配置尚未加载。")
	assert(ConfigDb.npc.get_catalog(get_npc_id()) != null, "TalkComp：npc_id 缺少 catalog。")
	assert(ConfigDb.npc.get_dialog(get_npc_id()) != null, "TalkComp：npc_id 缺少 dialog。")

# 无副作用检查当前 TALK 目标能否为指定玩家打开。
# player：准备与当前说话者交谈的玩家。
func can_open(player: PlayerCtrl) -> SystemResult:
	if not is_instance_valid(player) or not is_instance_valid(talk_target):
		return SystemResult.failure("当前交谈目标已经失效。")
	if not is_instance_valid(npc_source) or not npc_source.is_interaction_source_valid():
		return SystemResult.failure("当前交谈目标缺少有效 NPC 身份。")
	if not is_instance_valid(talk_view_scene) or not talk_view_scene.can_instantiate():
		return SystemResult.failure("当前交谈界面不可用。")
	if not ConfigDb.is_loaded() or ConfigDb.npc == null:
		return SystemResult.failure("NPC 配置尚未完成加载。")
	var npc_id := get_npc_id()
	if ConfigDb.npc.get_catalog(npc_id) == null or ConfigDb.npc.get_dialog(npc_id) == null:
		return SystemResult.failure("当前 NPC 缺少 catalog 或 dialog。")
	return SystemResult.success("可以打开交谈界面。")


# 返回 NpcInteractionSourceComp 持有的唯一 NPC 配置 ID。
func get_npc_id() -> int:
	return npc_source.get_interaction_object_id() if is_instance_valid(npc_source) else 0
