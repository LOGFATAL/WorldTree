extends Node
class_name AppRootCtrl

# 应用根控制器：独占标题导航、固定槽位选择，以及 Main 会话的创建、交付和销毁。

# 前端和会话切换的正式状态。
enum State {
	TITLE,
	SAVE_SLOTS_NEW,
	SAVE_SLOTS_LOAD,
	CREDITS,
	SESSION_TRANSITION,
	IN_GAME,
}

# 正式 Main 会话场景。
@export var main_scene: PackedScene = null

# 同时最多容纳一个 Main 的永久宿主。
@export var session_host: Node = null

# 应用前端使用的永久 CanvasLayer。
@export var frontend_root: CanvasLayer = null

# 标题界面。
@export var title_screen: Control = null

# 五槽位选择界面。
@export var save_slot_screen: SaveSlotScreenCtrl = null

# 制作人员界面。
@export var credits_screen: Control = null

# 当前应用状态。
var _state: State = State.TITLE

# 当前已经交付的唯一 Main；标题界面时为 null。
var _active_main: Node = null

# 标题界面的四个命令按钮。
@onready var _continue_button := title_screen.get_node("%ContinueButton") as Button
@onready var _new_game_button := title_screen.get_node("%NewGameButton") as Button
@onready var _credits_button := title_screen.get_node("%CreditsButton") as Button
@onready var _exit_button := title_screen.get_node("%ExitButton") as Button

# 制作人员界面的返回按钮。
@onready var _credits_back_button := credits_screen.get_node("%BackButton") as Button


# 节点就绪时验证前端合同、连接按钮并停留在无 Main 的标题界面。
# 形参：无。
func _ready() -> void:
	assert(main_scene != null, "AppRootCtrl：缺少 Main 场景。")
	assert(is_instance_valid(session_host), "AppRootCtrl：缺少 SessionHost。")
	assert(is_instance_valid(frontend_root), "AppRootCtrl：缺少 FrontendRoot。")
	assert(is_instance_valid(title_screen), "AppRootCtrl：缺少 TitleScreen。")
	assert(is_instance_valid(save_slot_screen), "AppRootCtrl：缺少 SaveSlotScreen。")
	assert(is_instance_valid(credits_screen), "AppRootCtrl：缺少 CreditsScreen。")
	assert(session_host.get_child_count() == 0, "AppRootCtrl：标题启动时 SessionHost 必须为空。")

	_continue_button.pressed.connect(func() -> void: show_save_slots(SaveSlotScreenCtrl.Mode.LOAD_GAME))
	_new_game_button.pressed.connect(func() -> void: show_save_slots(SaveSlotScreenCtrl.Mode.NEW_GAME))
	_credits_button.pressed.connect(show_credits)
	_exit_button.pressed.connect(_request_exit)
	save_slot_screen.back_requested.connect(show_title)
	save_slot_screen.mode_changed.connect(show_save_slots)
	save_slot_screen.slot_requested.connect(_on_slot_requested)
	_credits_back_button.pressed.connect(show_title)
	show_title()


# 在槽位或制作人员界面消费 Esc 并返回标题；标题 Esc 不退出。
# event：Godot 传入的未处理输入事件。
func _unhandled_input(event: InputEvent) -> void:
	if _state not in [State.SAVE_SLOTS_NEW, State.SAVE_SLOTS_LOAD, State.CREDITS]:
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		show_title()


# 请求在指定槽位创建新游戏；非空槽位必须已经确认覆盖。
# slot_id：固定槽位编号 1 至 5。
# overwrite_confirmed：玩家是否明确确认覆盖非空槽位。
func request_new_game(slot_id: int, overwrite_confirmed: bool) -> SystemResult:
	if not _can_start_session_request():
		return SystemResult.failure("当前不能创建游戏会话。")
	if save_slot_screen.get_mode() != SaveSlotScreenCtrl.Mode.NEW_GAME:
		save_slot_screen.setup(SaveSlotScreenCtrl.Mode.NEW_GAME, SaveService.inspect_slots())
	var slot_info := _get_slot_info(slot_id)
	if slot_info == null:
		return SystemResult.failure("存档槽位编号无效。")
	if slot_info.status != SaveSlotInfo.Status.EMPTY and not overwrite_confirmed:
		return SystemResult.failure("覆盖现有存档前需要确认。")

	_begin_transition()
	var clear_result := SaveService.clear_slot(slot_id)
	if not clear_result.succeeded:
		return _fail_session_transition(clear_result.message)
	var activate_result := SaveService.activate_slot(slot_id, false)
	if not activate_result.succeeded:
		return _fail_session_transition(activate_result.message)

	_reset_session_autoloads()
	var candidate_result := _create_candidate_main()
	if not candidate_result.succeeded:
		return _fail_session_transition(candidate_result.message)
	var main_save_ctrl := candidate_result.changes["main_save_ctrl"] as MainSaveCtrl
	var initialization := main_save_ctrl.initialize_new_session()
	if not initialization.succeeded:
		_release_candidate(candidate_result.changes["main"] as Node)
		return _fail_session_transition(initialization.message)

	return _deliver_candidate(candidate_result.changes["main"] as Node)


# 请求读取指定槽位，并在隐藏候选 Main 中完成完整预检和静默恢复。
# slot_id：固定槽位编号 1 至 5。
func request_load_game(slot_id: int) -> SystemResult:
	if not _can_start_session_request():
		return SystemResult.failure("当前不能读取游戏会话。")
	if save_slot_screen.get_mode() != SaveSlotScreenCtrl.Mode.LOAD_GAME:
		save_slot_screen.setup(SaveSlotScreenCtrl.Mode.LOAD_GAME, SaveService.inspect_slots())
	_begin_transition()

	var read_result := SaveService.read_slot(slot_id)
	if not read_result.succeeded:
		return _fail_session_transition(read_result.message)
	var source := String(read_result.changes.get("source", ""))
	var activate_result := SaveService.activate_slot(slot_id, source == SaveService.SOURCE_BACKUP)
	if not activate_result.succeeded:
		return _fail_session_transition(activate_result.message)

	_reset_session_autoloads()
	var candidate_result := _create_candidate_main()
	if not candidate_result.succeeded:
		return _fail_session_transition(candidate_result.message)
	var candidate := candidate_result.changes["main"] as Node
	var main_save_ctrl := candidate_result.changes["main_save_ctrl"] as MainSaveCtrl
	var snapshot := read_result.changes["snapshot"] as Dictionary
	var session_data := snapshot["session"] as Dictionary
	var prepare_result := main_save_ctrl.region_host_ctrl.prepare_visited_regions(session_data["visited_region_ids"])
	if not prepare_result.succeeded:
		GameLog.error(GameLog.SAVE, "读档区域准备失败。", {"reason": prepare_result.message})
		_release_candidate(candidate)
		return _fail_session_transition("当前版本无法恢复该存档")
	var resource_prepare := main_save_ctrl.region_host_ctrl.prepare_resource_restore(int(session_data["world_seed"]))
	if not resource_prepare.succeeded:
		GameLog.error(GameLog.SAVE, "读档资源准备失败。", {"reason": resource_prepare.message})
		_release_candidate(candidate)
		return _fail_session_transition("当前版本无法恢复该存档")

	var validation := main_save_ctrl.can_restore_snapshot(snapshot)
	if not validation.succeeded:
		GameLog.error(GameLog.SAVE, "读档领域预检失败。", {"reason": validation.message})
		_release_candidate(candidate)
		return _fail_session_transition("当前版本无法恢复该存档")
	var restore_result := main_save_ctrl.restore_snapshot(snapshot)
	if not restore_result.succeeded:
		GameLog.error(GameLog.SAVE, "读档领域提交失败。", {"reason": restore_result.message})
		_release_candidate(candidate)
		return _fail_session_transition("当前版本无法恢复该存档")
	return _deliver_candidate(candidate)


# 显示标题界面并刷新“继续”是否可用。
# 形参：无。
func show_title() -> void:
	if _state == State.SESSION_TRANSITION or _state == State.IN_GAME:
		return
	_state = State.TITLE
	frontend_root.visible = true
	title_screen.show()
	save_slot_screen.hide()
	credits_screen.hide()
	_continue_button.disabled = not _has_readable_slot(SaveService.inspect_slots())


# 显示指定模式的五槽位界面，并重新检查磁盘状态。
# mode：新游戏或读取游戏模式。
func show_save_slots(mode: SaveSlotScreenCtrl.Mode) -> void:
	if _state == State.SESSION_TRANSITION or _state == State.IN_GAME:
		return
	_state = State.SAVE_SLOTS_NEW if mode == SaveSlotScreenCtrl.Mode.NEW_GAME else State.SAVE_SLOTS_LOAD
	title_screen.hide()
	credits_screen.hide()
	save_slot_screen.setup(mode, SaveService.inspect_slots())
	save_slot_screen.show()


# 显示制作人员界面。
# 形参：无。
func show_credits() -> void:
	if _state == State.SESSION_TRANSITION or _state == State.IN_GAME:
		return
	_state = State.CREDITS
	title_screen.hide()
	save_slot_screen.hide()
	credits_screen.show()


# 返回当前 AppRoot 状态，供专项测试验证会话边界。
# 形参：无。
func get_state() -> State:
	return _state


# 返回当前已经交付的 Main；标题阶段返回 null。
# 形参：无。
func get_active_main() -> Node:
	return _active_main if is_instance_valid(_active_main) else null


# 根据槽位界面当前模式路由新游戏或读取请求，并显示失败反馈。
# slot_id：玩家选择的固定槽位编号。
# overwrite_confirmed：非空新游戏槽位的覆盖确认结果。
func _on_slot_requested(slot_id: int, overwrite_confirmed: bool) -> void:
	if save_slot_screen.get_mode() == SaveSlotScreenCtrl.Mode.LOAD_GAME:
		var load_result := request_load_game(slot_id)
		if not load_result.succeeded:
			save_slot_screen.set_error(load_result.message)
		return
	var result := request_new_game(slot_id, overwrite_confirmed)
	if not result.succeeded:
		save_slot_screen.set_error(result.message)


# 判断当前是否能够开始唯一的同步会话切换事务。
# 形参：无。
func _can_start_session_request() -> bool:
	return _state != State.SESSION_TRANSITION and _state != State.IN_GAME and session_host.get_child_count() == 0


# 进入会话切换状态并禁用全部前端按钮。
# 形参：无。
func _begin_transition() -> void:
	_state = State.SESSION_TRANSITION
	_set_frontend_buttons_disabled(true)


# 实例化不可见、禁止处理的候选 Main，并验证唯一存档控制器。
# 形参：无。
func _create_candidate_main() -> SystemResult:
	var candidate := main_scene.instantiate()
	if candidate == null:
		return SystemResult.failure("Main 场景实例化失败。")
	candidate.process_mode = Node.PROCESS_MODE_DISABLED
	session_host.add_child(candidate)

	var main_save_ctrl := candidate.get_node_or_null("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not is_instance_valid(main_save_ctrl):
		_release_candidate(candidate)
		return SystemResult.failure("Main 缺少唯一 MainSaveCtrl。")
	main_save_ctrl.set_session_visible(false)
	if not NightService.validate_world_tree_registration() or not NightService.validate_world_unlock_registration():
		_release_candidate(candidate)
		return SystemResult.failure("Main 的世界树注册无效。")
	if not NightService.validate_npc_roster_registration():
		_release_candidate(candidate)
		return SystemResult.failure("Main 的 NPC 名册注册无效。")
	if not NightService.validate_npc_schedule_registration():
		_release_candidate(candidate)
		return SystemResult.failure("Main 的 NPC 日程注册无效。")
	if not NightService.validate_twig_nest_registration(true):
		_release_candidate(candidate)
		return SystemResult.failure("Main 的嫩枝巢庭注册无效。")
	return SystemResult.success("候选 Main 已准备。", {"main": candidate, "main_save_ctrl": main_save_ctrl})


# 交付已经初始化或恢复成功的候选 Main，并隐藏永久前端。
# candidate：仍处于禁止处理和不可见状态的候选 Main。
func _deliver_candidate(candidate: Node) -> SystemResult:
	if not is_instance_valid(candidate) or candidate.get_parent() != session_host:
		return _fail_session_transition("候选 Main 已经失效。")
	var main_save_ctrl := candidate.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	_active_main = candidate
	main_save_ctrl.set_session_visible(true)
	candidate.process_mode = Node.PROCESS_MODE_INHERIT
	frontend_root.visible = false
	_set_frontend_buttons_disabled(false)
	_state = State.IN_GAME
	return SystemResult.success("游戏会话已经开始。")


# 同步释放未交付候选 Main，确保 NightService 注销已完成。
# candidate：准备整体销毁的隐藏 Main。
func _release_candidate(candidate: Node) -> void:
	if is_instance_valid(candidate):
		candidate.free()
	_active_main = null


# 清理失败会话、单局 Autoload 和活动槽位，并返回槽位界面。
# message：面向玩家的失败说明。
func _fail_session_transition(message: String) -> SystemResult:
	if session_host.get_child_count() > 0:
		var child := session_host.get_child(0)
		if is_instance_valid(child):
			child.free()
	_reset_session_autoloads()
	SaveService.clear_active_slot()
	_set_frontend_buttons_disabled(false)
	_state = State.SAVE_SLOTS_NEW
	if save_slot_screen.get_mode() == SaveSlotScreenCtrl.Mode.LOAD_GAME:
		_state = State.SAVE_SLOTS_LOAD
	frontend_root.visible = true
	save_slot_screen.setup(save_slot_screen.get_mode(), SaveService.inspect_slots())
	save_slot_screen.set_error(message)
	save_slot_screen.show()
	return SystemResult.failure(message)


# 按固定顺序静默重置全部单局 Autoload 状态。
# 形参：无。
func _reset_session_autoloads() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()


# 返回一次最新检查中的指定槽位结果。
# slot_id：固定槽位编号。
func _get_slot_info(slot_id: int) -> SaveSlotInfo:
	for info: SaveSlotInfo in SaveService.inspect_slots():
		if info.slot_id == slot_id:
			return info
	return null


# 判断五个槽位中是否至少存在一个可读取存档。
# slot_infos：SaveService 最新槽位检查结果。
func _has_readable_slot(slot_infos: Array[SaveSlotInfo]) -> bool:
	for info: SaveSlotInfo in slot_infos:
		if info.status in [SaveSlotInfo.Status.VALID, SaveSlotInfo.Status.BACKUP_RECOVERABLE]:
			return true
	return false


# 统一启用或禁用全部前端命令按钮。
# disabled：true 用于会话切换期间阻止重复请求。
func _set_frontend_buttons_disabled(disabled: bool) -> void:
	for button: Button in [_continue_button, _new_game_button, _credits_button, _exit_button]:
		button.disabled = disabled


# 仅在无活动 Main 的标题界面退出应用。
# 形参：无。
func _request_exit() -> void:
	if _state == State.TITLE and not is_instance_valid(_active_main):
		get_tree().quit()
