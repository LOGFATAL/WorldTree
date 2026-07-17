extends FacilityDetailView
class_name StorageView

# 普通储物设施详情视图：把单个 FacilityStorageBinder 暴露给通用设施面板。

# 显示普通储物设施唯一容器的视图。
@onready var _storage_container_view: ItemContainerView = %StorageContainerView

# 当前视图绑定的设施存储装配器。
var _storage_binder: FacilityStorageBinder = null

# 暴露给公共设施面板的双向容器绑定规则。
var _container_bindings: Array[ItemContainerBinding] = []


# 节点就绪时验证必要的容器视图。
# 形参：无。
func _ready() -> void:
	assert(_storage_container_view != null, "StorageView：缺少 StorageContainerView。")


# 打开面板时绑定普通储物设施的唯一容器。
# detail_target：FacilityUiComp 提供的 FacilityStorageBinder。
# _player_container：玩家背包由公共设施面板管理，本视图不直接使用。
func setup(detail_target: Node, _player_container: ItemContainerComp) -> void:
	assert(is_node_ready(), "StorageView：必须在节点就绪后执行 setup。")
	assert(_storage_binder == null, "StorageView：重复执行了 setup。")

	var binder := detail_target as FacilityStorageBinder
	assert(binder != null, "StorageView：detail_target 必须是 FacilityStorageBinder。")
	assert(is_instance_valid(binder.container), "StorageView：FacilityStorageBinder 缺少有效容器。")

	_storage_binder = binder
	_storage_container_view.bind_container(_storage_binder.container)
	_container_bindings.clear()
	var binding := ItemContainerBinding.new(_storage_container_view, _storage_binder.container, true, true, true)
	_container_bindings.append(binding)


# 关闭面板时解绑容器视图并清理运行时引用。
# 形参：无。
func teardown() -> void:
	_storage_container_view.unbind_container()
	_container_bindings.clear()
	_storage_binder = null


# 返回公共设施面板可以双向操作的普通储物容器规则。
# 形参：无。
func get_container_bindings() -> Array[ItemContainerBinding]:
	assert(_storage_binder != null, "StorageView：必须先执行 setup。")
	return _container_bindings
