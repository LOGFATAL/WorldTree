extends Node

# 公共物品 UI 会话的生命周期、绑定替换和安全归还集成测试。

# 测试使用的真实玩家。
@onready var _player: PlayerCtrl = $Player

# 玩家真实物品容器。
@onready var _player_container: ItemContainerComp = $Player/Inventory

# 首次打开面板时使用的玩家背包视图。
@onready var _player_view: ItemContainerView = $PlayerView

# 恢复模式下替换使用的玩家背包视图。
@onready var _recovery_view: ItemContainerView = $RecoveryView

# 测试使用的公共物品 UI 会话。
@onready var _item_ui_session: ItemUiSessionCtrl = $ItemUiSession

# 公共会话中真实保存鼠标物品的单槽容器。
@onready var _cursor_container: ItemContainerComp = $ItemUiSession/CursorContainer


# 验证会话开始、绑定替换、关闭归还和玩家恢复。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在物品会话测试前完成加载。"):
		return

	_player_view.bind_container(_player_container)
	_recovery_view.bind_container(_player_container)
	if not _expect(_player_container.try_add_item(1000, 40), "测试玩家背包应该能够加入一组污水。"):
		return

	var previous_process_mode := _player.process_mode
	var initial_bindings: Array[ItemContainerBinding] = [
		ItemContainerBinding.new(_player_view, _player_container, true, true, false),
	]
	var begun := _item_ui_session.begin_session(_player, initial_bindings)
	if not _expect(begun.succeeded and _item_ui_session.is_active(), "公共物品会话应该成功开始。"):
		return
	if not _expect(_player.process_mode == Node.PROCESS_MODE_DISABLED, "会话开始后应该冻结玩家。"):
		return

	var no_quick_target := _item_ui_session.try_left_click(_player_container, 0, true, false)
	if not _expect(not no_quick_target.succeeded and _player_container.get_amount(1000) == 40, "没有快捷目标时 Ctrl 点击不能移动物品。"):
		return

	var picked := _item_ui_session.try_primary_click(_player_container, 0)
	if not _expect(picked.succeeded and _cursor_container.get_amount(1000) == 40, "普通点击应该把整组物品拿到公共鼠标容器。"):
		return

	var recovery_bindings: Array[ItemContainerBinding] = [
		ItemContainerBinding.new(_recovery_view, _player_container, true, true, false),
	]
	var replaced := _item_ui_session.replace_bindings(recovery_bindings)
	if not _expect(replaced.succeeded and _cursor_container.get_amount(1000) == 40, "替换绑定时必须保留鼠标物品。"):
		return
	if not _expect(_player.process_mode == Node.PROCESS_MODE_DISABLED, "替换绑定时必须保持玩家冻结。"):
		return

	var prepared := _item_ui_session.try_prepare_close()
	if not _expect(prepared.succeeded and _item_ui_session.is_cursor_empty(), "关闭预检应该把鼠标物品安全归还玩家背包。"):
		return
	if not _expect(_player_container.get_amount(1000) == 40, "安全归还后玩家背包物品数量必须保持不变。"):
		return

	_item_ui_session.end_session()
	if not _expect(not _item_ui_session.is_active(), "结束后不应保留活动物品会话。"):
		return
	if not _expect(_player.process_mode == previous_process_mode, "结束会话后应该恢复玩家原进程模式。"):
		return

	print("[WorldTreeTest] item ui session ctrl passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
