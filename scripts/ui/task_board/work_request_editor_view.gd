extends Control
class_name WorkRequestEditorView

# 请求宿主提交当前编辑器候选。
signal submit_requested

# 请求宿主取消当前编辑。
signal cancel_requested

# 草稿脏状态发生变化。
signal dirty_state_changed(dirty: bool)

# 当前编辑器查询候选和提交命令使用的唯一任务控制器。
var _task_ctrl: TwiglingTaskCtrl = null

# 编辑已有需求时保存的只读快照；新建时为空。
var _source_snapshot: Dictionary = {}

# 当前控件是否包含尚未提交的变化。
var _dirty: bool = false

# 编辑期间源需求是否已被外部修改。
var _expired: bool = false


# 初始化编辑器会话；具体子类负责把快照加载到控件。
# task_ctrl：唯一任务控制器；request_snapshot：编辑快照，新建时为空。
func setup(task_ctrl: TwiglingTaskCtrl, request_snapshot: Dictionary = {}) -> void:
	assert(is_instance_valid(task_ctrl), "WorkRequestEditorView：缺少 TwiglingTaskCtrl。")
	_task_ctrl = task_ctrl
	_source_snapshot = request_snapshot.duplicate(true)
	_expired = false
	_set_dirty(false)


# 清理当前编辑器会话引用和本地状态。
# 形参：无。
func teardown() -> void:
	_task_ctrl = null
	_source_snapshot.clear()
	_expired = false
	_set_dirty(false)


# 构建尚未占用稳定 ID 的具体 Request 候选。
# 形参：无。
func build_candidate() -> SystemResult:
	return SystemResult.failure("当前编辑器没有实现候选构建。")


# 返回当前是否编辑已经存在的需求。
# 形参：无。
func is_editing_existing() -> bool:
	return not get_edit_request_id().is_empty()


# 返回当前编辑需求的稳定 ID；新建时为空。
# 形参：无。
func get_edit_request_id() -> StringName:
	return StringName(_source_snapshot.get("request_id", ""))


# 返回当前是否有未保存草稿。
# 形参：无。
func has_dirty_draft() -> bool:
	return _dirty


# 返回编辑源是否已经被外部领域提交修改。
# 形参：无。
func is_expired() -> bool:
	return _expired


# 判断最新领域快照的可编辑字段是否仍与打开编辑器时一致。
# latest_snapshot：TaskCtrl 最新返回的同一需求快照。
func is_source_current(latest_snapshot: Dictionary) -> bool:
	var original := _source_snapshot.duplicate(true)
	var latest := latest_snapshot.duplicate(true)
	for key: String in ["active_order_count", "pending_order_count", "blocked", "waiting_reason"]:
		original.erase(key)
		latest.erase(key)
	return original == latest


# 标记编辑源已经过期；具体子类可以同步禁用提交按钮。
# 形参：无。
func mark_expired() -> void:
	_expired = true


# 提交成功后把当前控件状态作为新的干净基线。
# 形参：无。
func accept_submit_success() -> void:
	_set_dirty(false)


# 更新草稿脏状态并仅在真实变化时发出通知。
# dirty：新的草稿状态。
func _set_dirty(dirty: bool) -> void:
	if _dirty == dirty:
		return
	_dirty = dirty
	dirty_state_changed.emit(_dirty)
