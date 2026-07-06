extends Node

# 交互注册服务：记录当前场景树里可交互对象的进入和离开，供地图系统连接交互信号。
# 它不执行玩法，只维护运行时对象索引；真正的 action 仍由 InteractionRouter / Dispatcher / Executor 处理。

# 交互物注册后发出；interactable 是进入场景树的交互节点。
signal interactable_registered(interactable: Node)

# 交互物注销后发出；interactable 是即将离开场景树的交互节点。
signal interactable_unregistered(interactable: Node)

# 当前注册的交互物弱引用列表；弱引用可以避免节点释放后服务仍强行持有对象。
var _interactable_refs: Array[WeakRef] = []

# 按 runtime_instance_id 查询交互物；键是实例 ID 字符串，值是 WeakRef。
var _interactables_by_instance_id: Dictionary = {}


# 注册一个交互物，并广播给当前地图系统。
# 形参 interactable：通常是 InteractionArea，也可以是兼容相同方法和信号的节点。
func register_interactable(interactable: Node) -> void:
	if interactable == null:
		return

	_cleanup_invalid_refs()
	if not _has_interactable(interactable):
		_interactable_refs.append(weakref(interactable))

	var instance_id: StringName = _get_runtime_instance_id(interactable)
	if String(instance_id) != "":
		_interactables_by_instance_id[String(instance_id)] = weakref(interactable)

	interactable_registered.emit(interactable)


# 注销一个交互物，并清掉它的实例 ID 索引。
# 形参 interactable：即将离开场景树的交互节点。
func unregister_interactable(interactable: Node) -> void:
	if interactable == null:
		return

	_remove_interactable_ref(interactable)
	var instance_id: StringName = _get_runtime_instance_id(interactable)
	if String(instance_id) != "":
		var key: String = String(instance_id)
		if _interactables_by_instance_id.has(key):
			var stored_ref: WeakRef = _interactables_by_instance_id[key] as WeakRef
			if stored_ref == null or stored_ref.get_ref() == interactable:
				_interactables_by_instance_id.erase(key)

	interactable_unregistered.emit(interactable)


# 返回当前仍有效的交互物列表。
# 形参：无。
func get_registered_interactables() -> Array[Node]:
	_cleanup_invalid_refs()
	var interactables: Array[Node] = []
	for interactable_ref in _interactable_refs:
		var interactable: Node = interactable_ref.get_ref() as Node
		if interactable != null:
			interactables.append(interactable)
	return interactables


# 根据运行时实例 ID 查询交互物。
# 形参 instance_id：要查询的运行时实例 ID。
func get_interactable_by_instance_id(instance_id: StringName) -> Node:
	var key: String = String(instance_id)
	if key == "" or not _interactables_by_instance_id.has(key):
		return null
	var interactable_ref: WeakRef = _interactables_by_instance_id[key] as WeakRef
	if interactable_ref == null:
		_interactables_by_instance_id.erase(key)
		return null
	var interactable: Node = interactable_ref.get_ref() as Node
	if interactable == null:
		_interactables_by_instance_id.erase(key)
	return interactable


# 返回当前注册的有效交互物数量。
# 形参：无。
func get_registered_count() -> int:
	_cleanup_invalid_refs()
	return _interactable_refs.size()


# 判断指定节点是否已注册。
# 形参 interactable：需要检查的交互节点。
func _has_interactable(interactable: Node) -> bool:
	for interactable_ref in _interactable_refs:
		if interactable_ref.get_ref() == interactable:
			return true
	return false


# 移除指定节点的弱引用。
# 形参 interactable：需要移除的交互节点。
func _remove_interactable_ref(interactable: Node) -> void:
	for index in range(_interactable_refs.size() - 1, -1, -1):
		var interactable_ref: WeakRef = _interactable_refs[index]
		var stored_interactable: Node = interactable_ref.get_ref() as Node
		if stored_interactable == null or stored_interactable == interactable:
			_interactable_refs.remove_at(index)


# 清理已经释放的交互物弱引用和实例 ID 索引。
# 形参：无。
func _cleanup_invalid_refs() -> void:
	for index in range(_interactable_refs.size() - 1, -1, -1):
		var interactable_ref: WeakRef = _interactable_refs[index]
		if interactable_ref == null or interactable_ref.get_ref() == null:
			_interactable_refs.remove_at(index)

	for key in _interactables_by_instance_id.keys():
		var stored_ref: WeakRef = _interactables_by_instance_id[key] as WeakRef
		if stored_ref == null or stored_ref.get_ref() == null:
			_interactables_by_instance_id.erase(key)


# 从交互物读取运行时实例 ID；节点不支持时返回空 ID。
# 形参 interactable：需要读取实例 ID 的交互节点。
func _get_runtime_instance_id(interactable: Node) -> StringName:
	if interactable != null and interactable.has_method("get_runtime_instance_id"):
		var raw_instance_id: Variant = interactable.call("get_runtime_instance_id")
		return StringName(raw_instance_id)
	return &""