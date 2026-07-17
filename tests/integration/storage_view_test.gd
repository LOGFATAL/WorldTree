extends Node

# 普通储物详情视图的 Binder 类型、双向权限和重复生命周期集成测试。

# 测试使用的普通储物详情视图场景。
const STORAGE_VIEW_SCENE: PackedScene = preload("res://scenes/ui/facility/storage_view.tscn")


# 建立独立 Binder 和容器并验证 StorageView 的最小公共合同。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在储物视图测试前完成加载。"):
		return

	var container := ItemContainerComp.new()
	container.initial_slot_count = 4
	add_child(container)

	var binder := FacilityStorageBinder.new()
	binder.storage_key = &"storage"
	binder.container = container

	var view := STORAGE_VIEW_SCENE.instantiate()
	if not _expect(view != null, "StorageView 场景应该能够实例化。"):
		binder.free()
		return
	add_child(view)

	if not _test_setup_and_teardown(view, binder, container):
		binder.free()
		return
	if not _test_setup_and_teardown(view, binder, container):
		binder.free()
		return

	binder.free()
	print("[WorldTreeTest] storage view passed")
	get_tree().quit(0)


# 验证一次 setup/teardown 不修改库存并返回唯一双向绑定。
# view：已经进入场景树的 StorageView。
# binder：提供测试容器的 FacilityStorageBinder。
# container：需要保持内容的真实物品容器。

func _test_setup_and_teardown(view: Node, binder: FacilityStorageBinder, container: ItemContainerComp) -> bool:
	view.setup(binder, null)
	var bindings: Array[ItemContainerBinding] = view.get_container_bindings()
	if not _expect(bindings.size() == 1, "StorageView 应该只暴露一个容器绑定。"):
		return false

	var binding: ItemContainerBinding = bindings[0]
	if not _expect(binding.view == view.get_node("StorageContainerView"), "容器绑定应该引用正式储物视图。"):
		return false
	if not _expect(binding.container == container, "容器绑定应该引用 Binder 的真实容器。"):
		return false
	if not _expect(binding.allow_take and binding.allow_put and binding.quick_transfer_target, "储物容器应该允许双向操作和快捷投入。"):
		return false

	if container.get_amount(1000) == 0 and not _expect(container.try_add_item(1000, 3), "测试容器应该能够加入污水。"):
		return false

	var slots_grid := view.get_node("StorageContainerView/SlotsPanel/SlotsMargin/SlotsScroll/SlotsGrid") as GridContainer
	if not _expect(slots_grid.get_child_count() == 4, "StorageView 应该显示 Binder 容器的全部格子。"):
		return false

	view.teardown()
	if not _expect(slots_grid.get_child_count() == 0, "teardown 应该解除容器视图。"):
		return false
	return _expect(container.get_amount(1000) == 3, "teardown 不应该修改储物容器内容。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
