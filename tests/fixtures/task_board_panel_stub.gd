extends TaskBoardPanelCtrl

# GameInputCtrl 独立测试使用的最小 TASK_BOARD 关闭替身。
var close_count: int = 0


# 独立输入测试不装配真实 TaskBoardView。
# 形参：无。
func _ready() -> void:
	pass


# 记录关闭命令并提交测试模态状态。
# 形参：无。
func try_close_panel() -> SystemResult:
	close_count += 1
	return UiStateService.commit_close(UiStateService.ModalUi.TASK_BOARD)


# 独立输入测试没有确认框，Esc 与 E 都提交同一关闭。
# 形参：无。
func try_cancel_or_close_panel() -> SystemResult:
	return try_close_panel()
