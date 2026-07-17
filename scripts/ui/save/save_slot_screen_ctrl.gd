extends Control
class_name SaveSlotScreenCtrl

# 五槽位界面控制器：只负责模式、显示、覆盖确认和玩家选择意图。

# 槽位界面请求返回标题时发出。
signal back_requested()

# 玩家确认选择槽位时发出。
# slot_id：固定槽位编号。
# overwrite_confirmed：新游戏覆盖非空槽位时为 true。
signal slot_requested(slot_id: int, overwrite_confirmed: bool)

# 玩家切换新游戏或读取游戏标签时发出。
# mode：切换后的界面模式。
signal mode_changed(mode: Mode)

# 槽位界面的两个正式模式。
enum Mode {
	NEW_GAME,
	LOAD_GAME,
}

# 当前显示模式。
var _mode: Mode = Mode.NEW_GAME

# 当前五个槽位的最新只读检查结果。
var _slot_infos: Array[SaveSlotInfo] = []

# 等待覆盖确认的槽位编号；零表示没有待确认请求。
var _pending_overwrite_slot_id: int = 0

# 场景中固定的五个槽位显示行。
@onready var _rows: Array[SaveSlotRow] = [%Slot1, %Slot2, %Slot3, %Slot4, %Slot5]


# 节点就绪时连接返回、标签、确认框和五个槽位行。
# 形参：无。
func _ready() -> void:
	%BackButton.pressed.connect(func() -> void: back_requested.emit())
	%ModeTabs.tab_changed.connect(_on_tab_changed)
	%OverwriteConfirm.confirmed.connect(_on_overwrite_confirmed)
	%OverwriteConfirm.canceled.connect(_clear_pending_overwrite)
	for row: SaveSlotRow in _rows:
		row.slot_selected.connect(_on_slot_selected)


# 使用指定模式和最新五槽位检查结果刷新界面。
# mode：新游戏或读取游戏模式。
# slot_infos：SaveService.inspect_slots() 的结果。
func setup(mode: Mode, slot_infos: Array[SaveSlotInfo]) -> void:
	_mode = mode
	_slot_infos.assign(slot_infos)
	_pending_overwrite_slot_id = 0
	%ModeTabs.current_tab = int(_mode)
	%TitleLabel.text = "选择新游戏槽位" if _mode == Mode.NEW_GAME else "选择要读取的存档"
	set_error("")
	for index: int in mini(_rows.size(), _slot_infos.size()):
		_rows[index].setup(_slot_infos[index], int(_mode))


# 设置槽位界面底部的玩家可见错误文本。
# message：空字符串会隐藏错误标签。
func set_error(message: String) -> void:
	%ErrorLabel.text = message
	%ErrorLabel.visible = not message.is_empty()


# 返回当前槽位界面模式。
# 形参：无。
func get_mode() -> Mode:
	return _mode


# 响应标签切换并交给 AppRoot 刷新最新槽位状态。
# tab_index：TabBar 当前选择的标签下标。
func _on_tab_changed(tab_index: int) -> void:
	var next_mode := Mode.NEW_GAME if tab_index == int(Mode.NEW_GAME) else Mode.LOAD_GAME
	if next_mode != _mode:
		mode_changed.emit(next_mode)


# 根据当前模式直接请求读取，或为非空新游戏槽位弹出覆盖确认。
# slot_id：玩家选择的固定槽位编号。
# status：本次界面刷新时的槽位状态。
func _on_slot_selected(slot_id: int, status: SaveSlotInfo.Status) -> void:
	if _mode == Mode.LOAD_GAME:
		slot_requested.emit(slot_id, false)
		return
	if status == SaveSlotInfo.Status.EMPTY:
		slot_requested.emit(slot_id, false)
		return

	_pending_overwrite_slot_id = slot_id
	%OverwriteConfirm.dialog_text = "槽位 %d 的现有存档将被永久覆盖。" % slot_id
	%OverwriteConfirm.popup_centered()


# 玩家确认覆盖后发出带确认标记的新游戏槽位请求。
# 形参：无。
func _on_overwrite_confirmed() -> void:
	if _pending_overwrite_slot_id <= 0:
		return
	var slot_id := _pending_overwrite_slot_id
	_pending_overwrite_slot_id = 0
	slot_requested.emit(slot_id, true)


# 取消覆盖确认时清理待处理槽位。
# 形参：无。
func _clear_pending_overwrite() -> void:
	_pending_overwrite_slot_id = 0
