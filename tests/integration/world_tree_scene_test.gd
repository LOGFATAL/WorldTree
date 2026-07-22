extends Node

# 正式世界树场景、OPEN 交互和通用设施面板的集成测试。

# 测试使用的正式世界树场景。
@onready var _world_tree: Node2D = $WorldTreeRoot

# 测试使用的真实玩家场景。
@onready var _player: PlayerCtrl = $Player

# 测试使用的通用设施面板。
@onready var _panel: FacilityPanelCtrl = $FacilityPanel

# 测试使用的公共物品 UI 会话。
@onready var _item_ui_session: ItemUiSessionCtrl = $ItemUiSession

# 世界树中央淡水容器。
@onready var _water_container: ItemContainerComp = $WorldTreeRoot/WaterContainer

# 世界树污水输入容器。
@onready var _input_container: ItemContainerComp = $WorldTreeRoot/InputContainer

# 玩家背包容器。
@onready var _player_items: ItemContainerComp = $Player/Inventory

# 世界树正式主交互区域。
@onready var _interactable: InteractableComp = $WorldTreeRoot/MainInteractable


# 验证世界树正式场景的装配、打开界面和淡水投入链路。形参：无。
func _ready() -> void:
	if UiStateService.is_modal_open():
		var reset_result := UiStateService.commit_close(UiStateService.active_modal)
		assert(reset_result.succeeded, "WorldTreeSceneTest：测试初始化时清理模态状态失败。")

	var facility := _world_tree.get_node("FacilityComp") as FacilityComp
	var ctrl := _world_tree.get_node("WorldTreeCtrl") as WorldTreeCtrl
	var processing := _world_tree.get_node("ProcessingComp") as ProcessingComp
	var facility_ui := _world_tree.get_node("FacilityUiComp") as FacilityUiComp
	var collision_shape := _interactable.get_node("CollisionShape2D") as CollisionShape2D
	if not _expect(facility.facility_id == 10000 and facility.level == 1, "正式世界树应该使用设施 10000 和一级初始等级。"):
		return
	if not _expect(ctrl.facility_comp == facility and ctrl.water_container == _water_container, "WorldTreeCtrl 场景引用错误。"):
		return
	var processing_valid := ctrl.input_container == _input_container and ctrl.processing_comp == processing
	processing_valid = processing_valid and processing.input_container == _input_container
	processing_valid = processing_valid and processing.output_container == _water_container
	processing_valid = processing_valid and processing.catalyst_container == null
	if not _expect(processing_valid, "世界树净水组件必须使用 input 和同一 WaterContainer，且不装配触媒容器。"):
		return
	var ui_routes_world_tree := facility_ui.detail_target == ctrl and facility_ui.detail_scene != null
	if not _expect(ui_routes_world_tree, "FacilityUiComp 应该把 WorldTreeView 路由到 WorldTreeCtrl。"):
		return
	if not _expect(_interactable.action_target == facility_ui, "世界树主交互应该把 OPEN 目标指向 FacilityUiComp。"):
		return
	var collision_valid := collision_shape != null and collision_shape.shape is CircleShape2D
	if not _expect(collision_valid, "世界树 MainInteractable 必须拥有有效的圆形交互范围。"):
		return

	var previous_process_mode := _player.process_mode
	var opened := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	var panel_opened := opened.succeeded and _panel.visible
	panel_opened = panel_opened and UiStateService.active_modal == UiStateService.ModalUi.FACILITY
	if not _expect(panel_opened, "世界树 PRIMARY 应该打开通用设施面板。"):
		return
	if not _expect(_player.process_mode == Node.PROCESS_MODE_DISABLED, "世界树界面打开期间应该禁用玩家处理。"):
		return

	var detail_host := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	var detail_loaded := detail_host.get_child_count() == 1 and detail_host.get_child(0) is WorldTreeView
	if not _expect(detail_loaded, "世界树应该动态加载 WorldTreeView。"):
		return

	if not _expect(_player_items.try_add_item(1001, 10), "场景测试应该能够向玩家背包加入十份淡水。"):
		return
	var take_water := _item_ui_session.try_left_click(_player_items, 0, false, false)
	var put_water := _item_ui_session.try_left_click(_water_container, 0, false, false)
	if not _expect(take_water.succeeded and put_water.succeeded, "玩家应该能够把淡水手动放入世界树 output 水槽。"):
		return
	if not _expect(_player_items.get_amount(1001) == 0 and _water_container.get_amount(1001) == 10, "手动投入后淡水应该进入同一中央水槽。"):
		return
	if not _expect(_player_items.try_add_item(1000, 3), "场景测试应该能够向玩家背包加入污水。"):
		return
	var quick_input := _item_ui_session.try_left_click(_player_items, 0, true, true)
	if not _expect(quick_input.succeeded and _input_container.get_amount(1000) == 3, "Shift+Ctrl 应该把污水投入世界树 input。"):
		return

	if not _expect(_panel.try_close_panel().succeeded, "鼠标为空时应该能够关闭世界树界面。"):
		return
	if not _expect(not _panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE, "关闭后应该清理世界树界面状态。"):
		return
	if not _expect(_player.process_mode == previous_process_mode, "关闭世界树界面后应该恢复玩家进程模式。"):
		return

	print("[WorldTreeTest] world tree scene passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
