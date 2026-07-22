extends TwiglingDetailPanelCtrl

# GameInputCtrl 独立测试使用的最小小人详情关闭替身。
var close_count: int = 0


func _ready() -> void:
	pass


func try_close_panel() -> SystemResult:
	close_count += 1
	return UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_DETAIL)
