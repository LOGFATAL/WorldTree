extends Control
class_name FacilityStatusOverlay

const NORMAL_COLOR: Color = Color(0.82, 0.86, 0.82)
const WARNING_COLOR: Color = Color(0.96, 0.78, 0.32)
const ERROR_COLOR: Color = Color(0.94, 0.42, 0.36)

@onready var _status_panel: PanelContainer = %StatusPanel
@onready var _facility_name_label: Label = %FacilityNameLabel
@onready var _level_label: Label = %LevelLabel
@onready var _status_label: Label = %StatusLabel
@onready var _prompt_label: Label = %PromptLabel

var _interactable: InteractableComp = null
var _facility_ui: FacilityUiComp = null


func _ready() -> void:
	assert(_status_panel != null, "FacilityStatusOverlay：缺少 StatusPanel。")
	assert(_facility_name_label != null, "FacilityStatusOverlay：缺少 FacilityNameLabel。")
	assert(_level_label != null, "FacilityStatusOverlay：缺少 LevelLabel。")
	assert(_status_label != null, "FacilityStatusOverlay：缺少 StatusLabel。")
	assert(_prompt_label != null, "FacilityStatusOverlay：缺少 PromptLabel。")
	visible = false
	set_process(false)


func show_facility(interactable: InteractableComp, facility_ui: FacilityUiComp) -> void:
	assert(interactable != null, "FacilityStatusOverlay：不能绑定空 InteractableComp。")
	assert(facility_ui != null, "FacilityStatusOverlay：不能绑定空 FacilityUiComp。")

	if _interactable == interactable and _facility_ui == facility_ui:
		_refresh()
		visible = true
		set_process(true)
		return

	clear_facility()
	_interactable = interactable
	_facility_ui = facility_ui
	_facility_ui.facility_status_changed.connect(_on_facility_status_changed)
	_interactable.tree_exiting.connect(_on_target_tree_exiting, CONNECT_ONE_SHOT)
	_facility_ui.tree_exiting.connect(_on_target_tree_exiting, CONNECT_ONE_SHOT)
	_facility_ui.status_ui_anchor.tree_exiting.connect(_on_target_tree_exiting, CONNECT_ONE_SHOT)
	_refresh()
	visible = true
	set_process(true)


func clear_facility() -> void:
	if is_instance_valid(_facility_ui):
		if _facility_ui.facility_status_changed.is_connected(_on_facility_status_changed):
			_facility_ui.facility_status_changed.disconnect(_on_facility_status_changed)
		if _facility_ui.tree_exiting.is_connected(_on_target_tree_exiting):
			_facility_ui.tree_exiting.disconnect(_on_target_tree_exiting)
		if is_instance_valid(_facility_ui.status_ui_anchor):
			if _facility_ui.status_ui_anchor.tree_exiting.is_connected(_on_target_tree_exiting):
				_facility_ui.status_ui_anchor.tree_exiting.disconnect(_on_target_tree_exiting)
	if is_instance_valid(_interactable):
		if _interactable.tree_exiting.is_connected(_on_target_tree_exiting):
			_interactable.tree_exiting.disconnect(_on_target_tree_exiting)

	_interactable = null
	_facility_ui = null
	_facility_name_label.text = ""
	_level_label.text = ""
	_status_label.text = ""
	_prompt_label.text = ""
	visible = false
	set_process(false)


func _process(_delta: float) -> void:
	if not _has_valid_target():
		clear_facility()
		return
	WorldOverlayPositioner.update_panel(_status_panel, _facility_ui.status_ui_anchor, get_viewport_rect())


func _refresh() -> void:
	if not _has_valid_target():
		return
	var facility := ConfigDb.facility.get_facility(_facility_ui.facility_comp.facility_id)
	_facility_name_label.text = facility.name if facility != null else "设施"
	_level_label.text = "Lv.%d" % _facility_ui.facility_comp.level
	var summary := _facility_ui.get_facility_status_summary()
	_status_label.text = FacilityStatusText.format_summary(summary)
	_status_label.add_theme_color_override("font_color", _get_severity_color(summary))
	_prompt_label.text = _interactable.get_prompt_text()


func _has_valid_target() -> bool:
	return (
		is_instance_valid(_interactable)
		and is_instance_valid(_facility_ui)
		and is_instance_valid(_facility_ui.facility_comp)
		and is_instance_valid(_facility_ui.status_ui_anchor)
	)


func _get_severity_color(summary: FacilityStatusSummary) -> Color:
	if summary == null or not summary.is_valid():
		return WARNING_COLOR
	match summary.severity:
		FacilityStatusSummary.Severity.WARNING:
			return WARNING_COLOR
		FacilityStatusSummary.Severity.ERROR:
			return ERROR_COLOR
		_:
			return NORMAL_COLOR


func _on_facility_status_changed() -> void:
	_refresh()


func _on_target_tree_exiting() -> void:
	clear_facility()
