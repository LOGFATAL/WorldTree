extends Node

# 新采集交互链路的集成测试。

# 测试使用的玩家场景。
const PLAYER_SCENE: PackedScene = preload("res://scenes/actors/player/player.tscn")

# 测试使用的污水池场景。
const POLLUTED_POOL_SCENE: PackedScene = preload("res://scenes/interactables/polluted_pool.tscn")


# 场景就绪后验证采集成功与背包满预检。
# 形参：无。
func _ready() -> void:
	var player := PLAYER_SCENE.instantiate() as PlayerController
	var polluted_pool := POLLUTED_POOL_SCENE.instantiate()
	var container := player.get_node("Inventory") as ItemContainerComp
	container.initial_slot_count = 1
	add_child(player)
	add_child(polluted_pool)

	var interactable := polluted_pool.get_node("MainInteractable") as InteractableComp
	if not _expect(interactable != null and container != null, "测试场景缺少交互组件或物品容器。"):
		return

	var available_result := interactable.check_interaction(player)
	if not _expect(available_result.succeeded, "空背包的采集预检应该成功。"):
		return

	var collect_result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(collect_result.succeeded, "第一次采集应该成功。"):
		return
	if not _expect(container.get_amount(1000) == 10, "第一次采集后应拥有 10 份物品 1000。"):
		return

	if not _expect(container.try_add_item(1000, 30), "剩余污水应当能够填满第一个格子。"):
		return
	if not _expect(container.get_amount(1000) == 40, "污水单格数量应达到配置的 max_stack。"):
		return
	var full_result := interactable.check_interaction(player)
	if not _expect(not full_result.succeeded and full_result.message == "背包已满。", "满背包预检应返回明确原因。"):
		return

	var blocked_result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(not blocked_result.succeeded, "满背包时正式采集也必须失败。"):
		return
	if not _expect(container.get_amount(1000) == 40, "失败采集不能改变已经填满的物品格子。"):
		return

	print("[WorldTreeTest] collect interaction passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
