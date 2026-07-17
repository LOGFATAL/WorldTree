extends PanelContainer
class_name SaveSlotRow

# 单个存档槽位显示行：只负责呈现 SaveSlotInfo 并发出选择意图。

# 玩家选择当前槽位时发出。
# slot_id：固定槽位编号。
# status：本次刷新时的槽位状态。
signal slot_selected(slot_id: int, status: SaveSlotInfo.Status)

# 新游戏槽位选择模式。
const MODE_NEW_GAME: int = 0

# 读取游戏槽位选择模式。
const MODE_LOAD_GAME: int = 1

# 当前固定槽位编号。
var _slot_id: int = 0

# 当前槽位文件状态。
var _status: SaveSlotInfo.Status = SaveSlotInfo.Status.EMPTY

# 当前行右侧的选择按钮。
@onready var _select_button: Button = %SelectButton


# 节点就绪时连接选择按钮。
# 形参：无。
func _ready() -> void:
	_select_button.pressed.connect(_on_select_pressed)


# 使用一次槽位检查结果刷新完整显示和可选状态。
# info：SaveService 生成的只读槽位摘要。
# mode：SaveSlotScreenCtrl 当前的新游戏或读取模式。
func setup(info: SaveSlotInfo, mode: int) -> void:
	_slot_id = info.slot_id
	_status = info.status
	%SlotLabel.text = "槽位 %d" % info.slot_id
	%SummaryLabel.text = _build_summary(info)
	%StatusLabel.text = info.display_message
	_select_button.text = "开始" if mode == MODE_NEW_GAME else "读取"
	_select_button.disabled = mode == MODE_LOAD_GAME and not _is_readable(info.status)


# 构造标题界面显示的天数、世界树等级和保存时间摘要。
# info：当前槽位检查结果。
func _build_summary(info: SaveSlotInfo) -> String:
	if info.status == SaveSlotInfo.Status.EMPTY:
		return "尚未开始"
	if not _is_readable(info.status):
		return "无法读取摘要"
	return "第 %d 天  |  世界树 Lv%d  |  %s" % [info.day, info.world_tree_level, info.saved_at_utc]


# 判断槽位状态是否允许进入正式读档流程。
# status：当前槽位状态。
func _is_readable(status: SaveSlotInfo.Status) -> bool:
	return status == SaveSlotInfo.Status.VALID or status == SaveSlotInfo.Status.BACKUP_RECOVERABLE


# 把当前槽位编号和状态发送给上层槽位界面。
# 形参：无。
func _on_select_pressed() -> void:
	slot_selected.emit(_slot_id, _status)
