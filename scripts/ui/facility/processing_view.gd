extends FacilityDetailView
class_name ProcessingView

const WATER_ITEM_ID: int = 1001
const WATER_NETWORK_CTRL_SCRIPT: Script = preload("res://scripts/systems/water/water_network_ctrl.gd")

# 加工详情视图：显示加工状态、配方和容器，并向 ProcessingComp 发送选择变化。

# 是否允许玩家向 output 放入物品；普通设施默认关闭，世界树中央水槽开启。
@export var allow_output_put: bool = false

# 显示设施输入仓的容器视图。
@onready var _input_view: ItemContainerView = %InputView

# 承载可选触媒说明和容器视图。
@onready var _catalyst_section: VBoxContainer = %CatalystSection

# 显示当前配方的触媒需求。
@onready var _catalyst_requirement_label: Label = %CatalystRequirementLabel

# 显示设施可选触媒仓的容器视图。
@onready var _catalyst_view: ItemContainerView = %CatalystView

# 为输出仓提供尺寸稳定的状态边框。
@onready var _output_panel: PanelContainer = %OutputPanel

# 显示设施输出仓的容器视图。
@onready var _output_view: ItemContainerView = %OutputView

# 显示当前加工状态。
@onready var _status_label: Label = %StatusLabel

# 选择当前准备加工的配方。
@onready var _recipe_option: OptionButton = %RecipeOption

# 显示加工等待、剩余时间或阻塞状态。
@onready var _process_label: Label = %ProcessLabel

# 显示当前加工完成比例。
@onready var _progress_bar: ProgressBar = %ProgressBar

# 当前视图绑定的加工组件。
var _processing_comp: ProcessingComp = null

# 当前在配方选项中选中的配方 ID。
var _selected_recipe_id: int = 0

# 暴露给公共设施面板的容器绑定规则。
var _container_bindings: Array[ItemContainerBinding] = []

# 输出仓普通状态和阻塞状态的固定尺寸边框样式。
var _output_normal_style: StyleBoxFlat = null
var _output_blocked_style: StyleBoxFlat = null


# 节点就绪时验证必要的容器视图。
# 形参：无。
func _ready() -> void:
	assert(_input_view != null, "ProcessingView：缺少 InputView。")
	assert(_catalyst_section != null, "ProcessingView：缺少 CatalystSection。")
	assert(_catalyst_requirement_label != null, "ProcessingView：缺少 CatalystRequirementLabel。")
	assert(_catalyst_view != null, "ProcessingView：缺少 CatalystView。")
	assert(_output_panel != null, "ProcessingView：缺少 OutputPanel。")
	assert(_output_view != null, "ProcessingView：缺少 OutputView。")
	assert(_status_label != null, "ProcessingView：缺少 StatusLabel。")
	assert(_recipe_option != null, "ProcessingView：缺少 RecipeOption。")
	assert(_process_label != null, "ProcessingView：缺少 ProcessLabel。")
	assert(_progress_bar != null, "ProcessingView：缺少 ProgressBar。")
	_output_normal_style = _build_output_panel_style(Color(0.0, 0.0, 0.0, 0.0))
	_output_blocked_style = _build_output_panel_style(Color(0.92, 0.62, 0.18, 0.95))
	_output_panel.add_theme_stylebox_override("panel", _output_normal_style)
	set_process(false)


# 打开面板时绑定加工组件及其输入、输出容器。
# detail_target：FacilityUiComp 提供的 ProcessingComp。
# _player_container：玩家背包；加工详情当前不直接使用，由公共面板管理。
func setup(detail_target: Node, _player_container: ItemContainerComp) -> void:
	assert(is_node_ready(), "ProcessingView：必须在节点就绪后执行 setup。")
	assert(_processing_comp == null, "ProcessingView：重复执行了 setup。")

	var processing := detail_target as ProcessingComp
	assert(processing != null, "ProcessingView：detail_target 必须是 ProcessingComp。")
	assert(processing.input_container != null, "ProcessingView：ProcessingComp 缺少输入仓。")
	assert(processing.output_container != null, "ProcessingView：ProcessingComp 缺少输出仓。")

	_processing_comp = processing
	_input_view.bind_container(_processing_comp.input_container)
	if _processing_comp.has_catalyst_container():
		_catalyst_view.bind_container(_processing_comp.catalyst_container)
	_output_view.bind_container(_processing_comp.output_container)

	_container_bindings.clear()
	_container_bindings.append(ItemContainerBinding.new(
		_input_view,
		_processing_comp.input_container,
		true,
		true,
		true
	))
	if _processing_comp.has_catalyst_container():
		_container_bindings.append(ItemContainerBinding.new(
			_catalyst_view, _processing_comp.catalyst_container, true, true, true
		))
	_container_bindings.append(ItemContainerBinding.new(
		_output_view, _processing_comp.output_container, true, allow_output_put, false
	))
	_connect_signals()
	_setup_recipe_options()
	_refresh_processing_controls()
	set_process(_processing_comp.state == ProcessingComp.State.RUNNING)


# 关闭面板时断开信号、解除容器视图并清理运行时引用。
# 形参：无。
func teardown() -> void:
	set_process(false)
	_disconnect_signals()
	_input_view.unbind_container()
	if is_instance_valid(_processing_comp) and _processing_comp.has_catalyst_container():
		_catalyst_view.unbind_container()
	_output_view.unbind_container()
	_output_panel.add_theme_stylebox_override("panel", _output_normal_style)
	_catalyst_section.hide()
	_recipe_option.clear()
	_selected_recipe_id = 0
	_container_bindings.clear()
	_processing_comp = null

# 返回公共面板可以操作的输入仓和输出仓规则。
# 形参：无。
func get_container_bindings() -> Array[ItemContainerBinding]:
	assert(_processing_comp != null, "ProcessingView：必须先执行 setup。")
	return _container_bindings


# 加工运行期间逐帧刷新剩余时间和进度。
# _delta：Godot 传入的帧间隔，本函数不直接使用。
func _process(_delta: float) -> void:
	if is_instance_valid(_processing_comp):
		_refresh_processing_controls()


# 连接当前视图控件和加工组件的运行时信号。
# 形参：无。
func _connect_signals() -> void:
	_recipe_option.item_selected.connect(_on_recipe_option_selected)
	_processing_comp.state_changed.connect(_on_processing_state_changed)
	_processing_comp.cycle_completed.connect(_on_cycle_completed)
	_processing_comp.selected_recipe_changed.connect(_on_selected_recipe_changed)
	_processing_comp.facility_status_changed.connect(_on_facility_status_changed)
	_processing_comp.tree_exiting.connect(_on_processing_target_tree_exiting)
	if _processing_comp.has_catalyst_container():
		_processing_comp.catalyst_container.item_amount_changed.connect(_on_catalyst_amount_changed)


# 断开当前视图建立的全部运行时信号。
# 形参：无。
func _disconnect_signals() -> void:
	if _recipe_option.item_selected.is_connected(_on_recipe_option_selected):
		_recipe_option.item_selected.disconnect(_on_recipe_option_selected)

	if not is_instance_valid(_processing_comp):
		return
	if _processing_comp.state_changed.is_connected(_on_processing_state_changed):
		_processing_comp.state_changed.disconnect(_on_processing_state_changed)
	if _processing_comp.cycle_completed.is_connected(_on_cycle_completed):
		_processing_comp.cycle_completed.disconnect(_on_cycle_completed)
	if _processing_comp.selected_recipe_changed.is_connected(_on_selected_recipe_changed):
		_processing_comp.selected_recipe_changed.disconnect(_on_selected_recipe_changed)
	if _processing_comp.facility_status_changed.is_connected(_on_facility_status_changed):
		_processing_comp.facility_status_changed.disconnect(_on_facility_status_changed)
	if _processing_comp.tree_exiting.is_connected(_on_processing_target_tree_exiting):
		_processing_comp.tree_exiting.disconnect(_on_processing_target_tree_exiting)
	if _processing_comp.has_catalyst_container():
		if _processing_comp.catalyst_container.item_amount_changed.is_connected(_on_catalyst_amount_changed):
			_processing_comp.catalyst_container.item_amount_changed.disconnect(_on_catalyst_amount_changed)


# 根据当前设施配置建立可选配方列表。
# 形参：无。
func _setup_recipe_options() -> void:
	_recipe_option.clear()
	_recipe_option.add_item("无")
	_recipe_option.set_item_metadata(0, 0)
	_selected_recipe_id = _processing_comp.get_selected_recipe_id()

	var facility_comp := _processing_comp.facility_comp
	var processing_info := ConfigDb.facility.get_processing_info(facility_comp.facility_id, facility_comp.level)
	if processing_info == null:
		_recipe_option.select(0)
		_selected_recipe_id = 0
		return

	var selected_index := 0
	for recipe_info: GlobalConfig.RecipeInfo in processing_info.infos:
		var index := _recipe_option.item_count
		_recipe_option.add_item(_get_recipe_display_name(recipe_info.recipe_id), recipe_info.recipe_id)
		_recipe_option.set_item_metadata(index, recipe_info.recipe_id)
		if recipe_info.recipe_id == _selected_recipe_id:
			selected_index = index

	_recipe_option.select(selected_index)
	_selected_recipe_id = int(_recipe_option.get_item_metadata(selected_index))


# 记录玩家在配方选项中选择的配方。
# index：被选中选项的索引。
func _on_recipe_option_selected(index: int) -> void:
	var recipe_id := int(_recipe_option.get_item_metadata(index))
	var result := _processing_comp.set_selected_recipe(recipe_id)
	if not result.succeeded:
		feedback_requested.emit(result.message)
		_setup_recipe_options()
		_refresh_processing_controls()
		return
	_selected_recipe_id = recipe_id
	_refresh_processing_controls()


# 加工状态改变时调整逐帧刷新并更新控件。
# _previous_state：改变前的加工状态。
# current_state：改变后的加工状态。
func _on_processing_state_changed(_previous_state: int, current_state: int) -> void:
	set_process(current_state == ProcessingComp.State.RUNNING)
	_refresh_processing_controls()


# 一轮产物写入后刷新当前轮显示，不发送公共完成提示。
# _recipe_id：刚刚完成的配方 ID，本函数不直接使用。
func _on_cycle_completed(_recipe_id: int) -> void:
	_refresh_processing_controls()


# 普通配方选择从其他运行时入口变化时刷新视图。
# recipe_id：当前普通自动加工选择。
func _on_selected_recipe_changed(recipe_id: int) -> void:
	_selected_recipe_id = recipe_id
	_refresh_processing_controls()


# 公共加工摘要变化时刷新统一状态文本。
func _on_facility_status_changed() -> void:
	_refresh_processing_controls()


# 触媒库存变化时刷新触媒区显示，确保无需求的剩余物仍可取回。
# _item_id、_previous_amount、_current_amount：本次容器数量变化，本函数只需重新读取最终状态。
func _on_catalyst_amount_changed(_item_id: int, _previous_amount: int, _current_amount: int) -> void:
	_refresh_catalyst_section()


# 当前加工设施退出场景树时清理视图绑定。
# 形参：无。
func _on_processing_target_tree_exiting() -> void:
	feedback_requested.emit("当前加工设施已经失效。")
	teardown()


# 刷新状态、剩余时间、进度和控件可用状态。
# 形参：无。
func _refresh_processing_controls() -> void:
	if not is_instance_valid(_processing_comp):
		return

	var is_idle := _processing_comp.state == ProcessingComp.State.IDLE
	var is_stopping := _processing_comp.is_stopping()
	var craft_controlled := _processing_comp.get_control_owner_kind() == ProcessingComp.ControlOwnerKind.CRAFT_BATCH
	_selected_recipe_id = _processing_comp.get_selected_recipe_id()
	_refresh_catalyst_section()
	_refresh_output_highlight()
	_status_label.text = "状态：%s" % FacilityStatusText.format_summary(
		_processing_comp.get_facility_status_summary()
	)

	match _processing_comp.state:
		ProcessingComp.State.IDLE:
			_progress_bar.value = 0.0
			if _selected_recipe_id <= 0:
				_process_label.text = "请选择自动加工配方"
			else:
				match _processing_comp.last_stop_reason:
					ProcessingComp.StopReason.MANUAL:
						_process_label.text = "加工已停止"
					ProcessingComp.StopReason.INPUT_SHORTAGE:
						_process_label.text = "原料不足，已停止加工"
					ProcessingComp.StopReason.CATALYST_SHORTAGE:
						_process_label.text = "触媒不足，已停止加工"
					ProcessingComp.StopReason.NETWORK_SHORTAGE:
						_process_label.text = "等待水网供水"
					ProcessingComp.StopReason.RECIPE_UNAVAILABLE:
						_process_label.text = "当前等级不再支持该配方"
					_:
						_process_label.text = "等待开始"

		ProcessingComp.State.WAITING_OUTPUT:
			_process_label.text = "小人等待输出空间" if craft_controlled else "输出仓空间不足"
			_progress_bar.value = 0.0

		ProcessingComp.State.WAITING_SUPPLY:
			_process_label.text = _get_water_wait_text() \
				if _processing_comp.last_stop_reason == ProcessingComp.StopReason.NETWORK_SHORTAGE \
				else "等待原料或触媒"
			_progress_bar.value = 0.0

		ProcessingComp.State.AWAITING_RELEASE:
			_process_label.text = "小人正在收取产物"
			_progress_bar.value = 1.0

		ProcessingComp.State.RUNNING:
			_progress_bar.value = _processing_comp.get_progress_ratio()
			if craft_controlled:
				_process_label.text = "剩余 %.1f 秒" % _processing_comp.remaining_time
			elif is_stopping:
				_process_label.text = "本轮仍会完成并写入产物"
			else:
				_process_label.text = "剩余 %.1f 秒" % _processing_comp.remaining_time

		ProcessingComp.State.BLOCKED_OUTPUT:
			_progress_bar.value = 1.0
			if craft_controlled:
				_process_label.text = "输出仓空间不足，等待取出"
			elif is_stopping:
				_process_label.text = "取出产物后停止"
			else:
				_process_label.text = "输出仓空间不足，等待取出"

	_recipe_option.disabled = craft_controlled
	for index: int in _recipe_option.item_count:
		_recipe_option.set_item_disabled(index, not is_idle and index != 0)


# 根据输出等待状态切换尺寸稳定的 OutputView 外框。
# 形参：无。
func _refresh_output_highlight() -> void:
	var highlighted := _processing_comp.state in [
		ProcessingComp.State.WAITING_OUTPUT,
		ProcessingComp.State.BLOCKED_OUTPUT,
	]
	var style := _output_blocked_style if highlighted else _output_normal_style
	_output_panel.add_theme_stylebox_override("panel", style)


# 构建固定 2 px 边框，普通状态仅把边框颜色设为透明。
# border_color：当前边框颜色。
func _build_output_panel_style(border_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = border_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	return style


# 根据当前轮或当前选择的配方刷新可选触媒区。
# 形参：无。
func _refresh_catalyst_section() -> void:
	if not is_instance_valid(_processing_comp) or not _processing_comp.has_catalyst_container():
		_catalyst_section.hide()
		return

	var recipe_id := _processing_comp.active_recipe_id
	if _processing_comp.state == ProcessingComp.State.IDLE:
		recipe_id = _processing_comp.get_selected_recipe_id()
	var catalysts := _processing_comp.get_cycle_catalysts(recipe_id)
	var has_inventory := _processing_comp.catalyst_container.get_total_amount() > 0
	_catalyst_section.visible = not catalysts.is_empty() or has_inventory
	if catalysts.is_empty():
		_catalyst_requirement_label.text = "当前配方无需触媒"
		return

	var requirements: Array[String] = []
	for catalyst: ItemStack in catalysts:
		var display_name := ConfigDb.item.get_display_name(catalyst.item_id)
		if display_name.is_empty():
			display_name = "物品 %d" % catalyst.item_id
		requirements.append("%s x%d" % [display_name, catalyst.amount])
	var lines: Array[String] = ["触媒需求：%s" % "、".join(requirements)]
	var water_supply: Dictionary = _processing_comp.get_water_supply_snapshot(recipe_id)
	var water_required := int(water_supply.get("required_amount", 0))
	if water_required > 0:
		var water_name := ConfigDb.item.get_display_name(WATER_ITEM_ID)
		lines.append("本地触媒：%s x%d" % [water_name, int(water_supply.get("local_amount", 0))])
		if bool(water_supply.get("network_enabled", false)):
			var central_amount := int(water_supply.get("central_amount", 0))
			if not bool(water_supply.get("succeeded", false)):
				central_amount = mini(
					int(water_supply.get("central_available", 0)),
					water_required - int(water_supply.get("local_amount", 0))
				)
			lines.append("水网补足：%s x%d" % [water_name, central_amount])
	_catalyst_requirement_label.text = "\n".join(lines)


# 返回指定配方用于界面显示的名称。
# recipe_id：需要查询的配方 ID。
func _get_recipe_display_name(recipe_id: int) -> String:
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	assert(recipe != null, "ProcessingView：加工配置引用了不存在的配方。")

	if not recipe.name.is_empty():
		return recipe.name
	if not recipe.desc.is_empty():
		return recipe.desc
	return "配方 %d" % recipe_id


func _get_water_wait_text() -> String:
	match _processing_comp.get_water_wait_reason():
		WATER_NETWORK_CTRL_SCRIPT.WaitReason.CENTRAL_SHORTAGE:
			return "中央淡水不足"
		WATER_NETWORK_CTRL_SCRIPT.WaitReason.RESERVE_LIMIT:
			return "已达到最低保留量"
		WATER_NETWORK_CTRL_SCRIPT.WaitReason.ROTATION:
			return "等待同级轮转"
		WATER_NETWORK_CTRL_SCRIPT.WaitReason.CAPACITY_EXCEEDED:
			return "单轮供水需求超过水网容量"
		_:
			return "等待水网供水"
