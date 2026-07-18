extends ProgressBar
class_name CollectProgressView

# 玩家头顶的采集进度视图：监听 PlayerCollectCtrl 并显示当前轮进度。
# 它只负责显示，不判断采集条件，也不修改采集状态。

# 当前视图监听的玩家采集控制器。
@export var collect_ctrl: PlayerCollectCtrl = null


# 节点就绪后连接采集信号，并保持空闲状态隐藏。
# 形参：无。
func _ready() -> void:
	assert(collect_ctrl != null, "CollectProgressView：缺少 PlayerCollectCtrl。")

	collect_ctrl.collection_started.connect(_on_collection_started)
	collect_ctrl.collection_progress_changed.connect(_on_collection_progress_changed)
	collect_ctrl.collection_completed.connect(_on_collection_completed)
	collect_ctrl.collection_cancelled.connect(_on_collection_cancelled)
	hide()


# 一轮采集开始时清空进度并显示进度条。
# _ctx：当前轮交互上下文；视图暂不读取。
# _duration：当前轮总耗时；视图使用归一化进度，因此暂不读取。
func _on_collection_started(_ctx: InteractionCtx, _duration: float) -> void:
	value = 0.0
	show()


# 根据归一化采集进度更新百分比值。
# progress：范围为 0.0 到 1.0 的当前轮进度。
func _on_collection_progress_changed(progress: float) -> void:
	value = clampf(progress, 0.0, 1.0) * 100.0


# 一轮采集成功完成后隐藏进度条。
# _ctx：已完成轮次的交互上下文；视图暂不读取。
# _result：已完成轮次的成功结果；视图暂不读取。
func _on_collection_completed(_ctx: InteractionCtx, _result: SystemResult) -> void:
	hide()


# 一轮采集取消后隐藏进度条。
# _ctx：被取消轮次的交互上下文；视图暂不读取。
# _reason：取消原因；由 FeedbackService 显示，进度条暂不读取。
func _on_collection_cancelled(_ctx: InteractionCtx, _reason: String) -> void:
	hide()
