extends Area2D
class_name PlayerInteractor

# 玩家交互检测器：负责找最近的交互点，并把按键请求转交给目标。
# 具体玩法行为交给 InteractableComp 和 InteractionService 处理。

# 当前优先交互点变化时发出；interactable 为新的目标，为 null 时表示没有目标。
signal active_interactable_changed(interactable: Area2D)

# 玩家按下交互键并准备触发目标时发出；interactable 为即将被触发的目标。
signal interaction_requested(interactable: Area2D)

# 当前停留在玩家交互检测范围内的候选交互点列表。
var _nearby_interactables: Array[Area2D] = []

# 本帧计算出的最近可用交互点；没有目标时为 null。
var _active_interactable: Area2D = null

# 区域事务是否允许检测和触发世界交互目标。
var _detection_enabled: bool = true


# 连接 Area2D 的进入/离开信号，用来维护附近交互点列表。
# 形参：无。
func _ready() -> void:
	area_entered.connect(_on_area_entered)
	area_exited.connect(_on_area_exited)


# 尝试触发当前最近的可交互目标。
# 形参：无。
# 返回：成功发出交互请求时返回 true。
func try_interact() -> bool:
	if not _detection_enabled:
		return false

	var player := _get_interactor_actor() as PlayerCtrl
	if player != null and not player.can_request_world_interaction():
		return false

	var interactable := get_active_interactable()
	if interactable == null:
		GameLog.debug(GameLog.INTERACTION, "玩家发起交互，但附近没有可用目标。", {
			"actor": get_parent().name,
			"position": global_position,
		})
		return false
	if not interactable.has_method("interact"):
		return false

	GameLog.debug(GameLog.INTERACTION, "玩家向目标发起交互请求。", {
		"actor": get_parent().name,
		"target": interactable.name,
	})
	interaction_requested.emit(interactable)
	interactable.interact(_get_interactor_actor())
	return true


# 返回当前优先交互目标；调用前会刷新一次候选列表。
# 形参：无。
func get_active_interactable() -> Area2D:
	if not _detection_enabled:
		return null

	_refresh_active_interactable()
	return _active_interactable


# 判断指定交互目标是否仍在范围内且可以使用。
# interactable：需要检查的原始锁定交互目标。
# 返回：目标有效、仍在范围内且当前允许交互时返回 true。
func is_interactable_available(interactable: Area2D) -> bool:
	return (
		is_instance_valid(interactable)
		and _detection_enabled
		and _nearby_interactables.has(interactable)
		and _can_use_interactable(interactable)
	)


# 设置玩家交互检测是否启用，并在停用时清空当前目标。
# enabled：false 关闭 Area2D monitoring 并清空候选列表。
func set_detection_enabled(enabled: bool) -> void:
	if _detection_enabled == enabled:
		return

	_detection_enabled = enabled
	monitoring = enabled

	if enabled:
		return

	_nearby_interactables.clear()
	if _active_interactable != null:
		_active_interactable = null
		active_interactable_changed.emit(null)


# 当检测范围进入一个 Area2D 时，把合格目标加入候选列表。
# 形参 area：刚进入玩家交互检测范围的 Area2D。
func _on_area_entered(area: Area2D) -> void:
	if not _detection_enabled:
		return
	if not _is_interactable_candidate(area):
		return
	if not _nearby_interactables.has(area):
		_nearby_interactables.append(area)
	_refresh_active_interactable()


# 当检测范围离开一个 Area2D 时，从候选列表移除它。
# 形参 area：刚离开玩家交互检测范围的 Area2D。
func _on_area_exited(area: Area2D) -> void:
	_nearby_interactables.erase(area)
	_refresh_active_interactable()


# 清理候选列表并重新计算当前优先交互目标。
# 形参：无。
func _refresh_active_interactable() -> void:
	var previous := _active_interactable
	_prune_interactables()
	_active_interactable = _find_nearest_interactable()

	if previous != _active_interactable:
		active_interactable_changed.emit(_active_interactable)


# 移除已经失效或不再像交互点的候选对象。
# 形参：无。
func _prune_interactables() -> void:
	var valid_interactables: Array[Area2D] = []
	for interactable in _nearby_interactables:
		if _is_interactable_candidate(interactable):
			valid_interactables.append(interactable)
	_nearby_interactables = valid_interactables


# 在附近候选交互点中选择距离玩家最近的一个。
# 形参：无。
func _find_nearest_interactable() -> Area2D:
	var nearest: Area2D = null
	var nearest_distance := INF

	for interactable in _nearby_interactables:
		if not _can_use_interactable(interactable):
			continue

		var distance := global_position.distance_squared_to(interactable.global_position)
		if distance < nearest_distance:
			nearest = interactable
			nearest_distance = distance

	return nearest


# 判断一个 Area2D 是否具备手动交互接口。
# area：需要检查的 Area2D。
func _is_interactable_candidate(area: Area2D) -> bool:
	if not is_instance_valid(area) or not area.has_method("interact"):
		return false

	var interactable := area as InteractableComp
	return interactable == null or interactable.is_manual_activation()


# 判断一个候选交互点当前是否允许玩家使用。
# 形参 interactable：已经具备 interact() 方法的候选交互点。
func _can_use_interactable(interactable: Area2D) -> bool:
	if not _is_interactable_candidate(interactable):
		return false
	if interactable.has_method("can_interact"):
		return interactable.can_interact(_get_interactor_actor())
	return true


# 返回真正执行交互的主体节点，通常是 InteractionDetector 的父节点 Player。
# 形参：无。
func _get_interactor_actor() -> Node:
	# 检测范围是 Player 的子节点；真正触发交互的主体应是 Player 本身。
	var actor := get_parent()
	if actor != null:
		return actor
	return self
