extends TwiglingManagementPanelCtrl

# GameInputCtrl 独立测试使用的最小小人管理关闭替身。
var close_count := 0


func _ready() -> void:
	pass


func try_close_panel() -> SystemResult:
	close_count += 1
	return UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_MANAGEMENT)


func try_cancel_or_close_panel() -> SystemResult:
	return try_close_panel()
