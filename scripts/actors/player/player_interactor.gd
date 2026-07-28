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
# interactable：需要检查的原始锁定交互目标；允许传入已经失效的跨帧引用。
# 返回：目标有效、仍在范围内且当前允许交互时返回 true。
func is_interactable_available(interactable: Variant) -> bool:
	return (
		is_instance_valid(interactable)
		and interactable is Area2D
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

	for interactable: Area2D in _nearby_interactables:
		_disconnect_interactable_state(interactable)
	_nearby_interactables.clear()
	if _active_interactable != null:
		_active_interactable = null
		active_interactable_changed.emit(null)


# 返回当前是否允许检测和触发世界交互。形参：无。
func is_detection_enabled() -> bool:
	return _detection_enabled


# 当检测范围进入一个 Area2D 时，把合格目标加入候选列表。
# 形参 area：刚进入玩家交互检测范围的 Area2D。
func _on_area_entered(area: Area2D) -> void:
	if not _detection_enabled:
		return
	if not _is_interactable_candidate(area):
		return
	if not _nearby_interactables.has(area):
		_nearby_interactables.append(area)
		_connect_interactable_state(area)
	_refresh_active_interactable()


# 当检测范围离开一个 Area2D 时，从候选列表移除它。
# 形参 area：刚离开玩家交互检测范围的 Area2D。
func _on_area_exited(area: Area2D) -> void:
	_disconnect_interactable_state(area)
	_nearby_interactables.erase(area)
	_refresh_active_interactable()


# 监听候选交互区域的状态变化，以便立即重算目标并刷新当前目标界面。
# interactable：状态刚刚发生变化的候选交互区域。
func _connect_interactable_state(interactable: Area2D) -> void:
	var typed_interactable := interactable as InteractableComp
	if typed_interactable == null:
		return

	var callback := _on_interactable_state_changed.bind(interactable)
	if not typed_interactable.interaction_state_changed.is_connected(callback):
		typed_interactable.interaction_state_changed.connect(callback)


# 停止监听已经离开检测范围的交互区域。
# interactable：不再属于当前候选列表的交互区域；允许传入已经失效的引用。
func _disconnect_interactable_state(interactable: Variant) -> void:
	if not is_instance_valid(interactable) or not interactable is Area2D:
		return

	var typed_interactable := interactable as InteractableComp
	if typed_interactable == null:
		return

	var callback := _on_interactable_state_changed.bind(interactable)
	if typed_interactable.interaction_state_changed.is_connected(callback):
		typed_interactable.interaction_state_changed.disconnect(callback)


# 交互区域状态变化后重算最近目标；当前目标未更换时仍通知界面刷新。
# interactable：状态刚刚发生变化的候选交互区域；设施整棵退出时可能已经失效。
func _on_interactable_state_changed(interactable: Variant) -> void:
	if not is_instance_valid(interactable) or not interactable is Area2D:
		_refresh_active_interactable()
		return
	if not _nearby_interactables.has(interactable):
		return

	var refresh_current: bool = _active_interactable == interactable
	_refresh_active_interactable(refresh_current)


# 清理候选列表并重新计算当前优先交互目标。
# force_emit：当前目标身份未变化时，是否仍发出刷新信号。
func _refresh_active_interactable(force_emit: bool = false) -> void:
	var previous := _active_interactable
	_prune_interactables()
	_active_interactable = _find_nearest_interactable()

	if force_emit or previous != _active_interactable:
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
# area：需要检查的候选引用；允许传入已经失效的跨帧引用。
func _is_interactable_candidate(area: Variant) -> bool:
	if not is_instance_valid(area) or not area is Area2D:
		return false
	var area_node := area as Area2D
	if not area_node.has_method("interact"):
		return false

	var interactable := area_node as InteractableComp
	return interactable == null or interactable.is_manual_activation()


# 判断一个候选交互点当前是否允许玩家使用。
# interactable：需要验证可用性的候选引用；允许传入已经失效的跨帧引用。
func _can_use_interactable(interactable: Variant) -> bool:
	if not _is_interactable_candidate(interactable):
		return false
	var area := interactable as Area2D
	if area.has_method("can_interact"):
		return area.can_interact(_get_interactor_actor())
	return true


# 返回真正执行交互的主体节点，通常是 InteractionDetector 的父节点 Player。
# 形参：无。
func _get_interactor_actor() -> Node:
	# 检测范围是 Player 的子节点；真正触发交互的主体应是 Player 本身。
	var actor := get_parent()
	if actor != null:
		return actor
	return self
