# 存档槽位检查结果：保存一个槽位的状态和标题界面所需摘要，不负责文件读写。

extends RefCounted
class_name SaveSlotInfo

# 存档槽位经过文件检查后的正式状态。
enum Status {
	EMPTY,
	VALID,
	BACKUP_RECOVERABLE,
	CORRUPTED,
	UNSUPPORTED,
}

# 固定槽位编号，合法范围为 1 至 5。
var slot_id: int = 0

# 当前槽位的文件检查状态。
var status: Status = Status.EMPTY

# 存档信封记录的 UTC 保存时间；空槽位或坏档为空。
var saved_at_utc: String = ""

# 标题界面显示的当前天数。
var day: int = 0

# 标题界面显示的世界树等级。
var world_tree_level: int = 0

# 正式读取来源，只允许为空、save 或 backup。
var load_source: String = ""

# 面向玩家显示的槽位状态说明。
var display_message: String = ""


# 配置一次完整槽位检查结果并返回自身。
# slot_id_value：固定槽位编号。
# status_value：文件检查后的槽位状态。
# saved_at_utc_value：存档记录的 UTC 保存时间。
# day_value：存档摘要中的当前天数。
# world_tree_level_value：存档摘要中的世界树等级。
# load_source_value：正式读取来源。
# display_message_value：面向玩家的槽位状态说明。
func setup(
	slot_id_value: int,
	status_value: Status,
	saved_at_utc_value: String = "",
	day_value: int = 0,
	world_tree_level_value: int = 0,
	load_source_value: String = "",
	display_message_value: String = ""
) -> SaveSlotInfo:
	slot_id = slot_id_value
	status = status_value
	saved_at_utc = saved_at_utc_value
	day = day_value
	world_tree_level = world_tree_level_value
	load_source = load_source_value
	display_message = display_message_value
	return self