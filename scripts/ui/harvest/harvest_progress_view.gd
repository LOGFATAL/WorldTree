extends ProgressBar
class_name HarvestProgressView

# 通用采集进度视图：可绑定玩家控制器或一轮 HarvestRound，只负责显示。

@export var player_collect_ctrl: PlayerCollectCtrl = null

var _round: HarvestRound = null


func _ready() -> void:
	if is_instance_valid(player_collect_ctrl):
		_bind_player(player_collect_ctrl)
	hide()


func _exit_tree() -> void:
	teardown()


# 绑定小人或未来自动设施正在执行的采集轮。
func bind_round(round: HarvestRound) -> void:
	teardown()
	if not is_instance_valid(round):
		return
	_round = round
	_round.progress_changed.connect(_on_round_progress_changed)
	_round.completed.connect(_on_round_completed)
	_round.cancelled.connect(_on_round_cancelled)
	value = _round.get_progress() * 100.0
	show()


# 断开当前采集轮，玩家静态绑定保持到节点退出。
func clear_round() -> void:
	if is_instance_valid(_round):
		if _round.progress_changed.is_connected(_on_round_progress_changed):
			_round.progress_changed.disconnect(_on_round_progress_changed)
		if _round.completed.is_connected(_on_round_completed):
			_round.completed.disconnect(_on_round_completed)
		if _round.cancelled.is_connected(_on_round_cancelled):
			_round.cancelled.disconnect(_on_round_cancelled)
	_round = null
	hide()


func teardown() -> void:
	clear_round()
	if not is_instance_valid(player_collect_ctrl):
		return
	if player_collect_ctrl.collection_started.is_connected(_on_player_started):
		player_collect_ctrl.collection_started.disconnect(_on_player_started)
	if player_collect_ctrl.collection_progress_changed.is_connected(_on_player_progress):
		player_collect_ctrl.collection_progress_changed.disconnect(_on_player_progress)
	if player_collect_ctrl.collection_completed.is_connected(_on_player_completed):
		player_collect_ctrl.collection_completed.disconnect(_on_player_completed)
	if player_collect_ctrl.collection_cancelled.is_connected(_on_player_cancelled):
		player_collect_ctrl.collection_cancelled.disconnect(_on_player_cancelled)


func _bind_player(source: PlayerCollectCtrl) -> void:
	source.collection_started.connect(_on_player_started)
	source.collection_progress_changed.connect(_on_player_progress)
	source.collection_completed.connect(_on_player_completed)
	source.collection_cancelled.connect(_on_player_cancelled)


func _on_player_started(_ctx: InteractionCtx, _duration: float) -> void:
	value = 0.0
	show()


func _on_player_progress(progress: float) -> void:
	value = clampf(progress, 0.0, 1.0) * 100.0


func _on_player_completed(_ctx: InteractionCtx, _result: SystemResult) -> void:
	hide()


func _on_player_cancelled(_ctx: InteractionCtx, _reason: String) -> void:
	hide()


func _on_round_progress_changed(progress: float) -> void:
	value = clampf(progress, 0.0, 1.0) * 100.0


func _on_round_completed(_result: SystemResult) -> void:
	clear_round()


func _on_round_cancelled(_reason: String) -> void:
	clear_round()
