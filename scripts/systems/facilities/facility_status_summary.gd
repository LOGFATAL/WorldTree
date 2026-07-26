extends RefCounted
class_name FacilityStatusSummary

enum Severity {
	NORMAL,
	WARNING,
	ERROR,
}

const AVAILABLE: StringName = &"AVAILABLE"
const AUTO_FINISHING: StringName = &"AUTO_FINISHING"
const AUTO_RUNNING: StringName = &"AUTO_RUNNING"
const AWAITING_RELEASE: StringName = &"AWAITING_RELEASE"
const CRAFT_RUNNING: StringName = &"CRAFT_RUNNING"
const FAULTED: StringName = &"FAULTED"
const IDLE: StringName = &"IDLE"
const NO_RECIPE: StringName = &"NO_RECIPE"
const OUTPUT_BLOCKED: StringName = &"OUTPUT_BLOCKED"
const PENDING_UPGRADE: StringName = &"PENDING_UPGRADE"
const RECIPE_UNAVAILABLE: StringName = &"RECIPE_UNAVAILABLE"
const WAITING_CATALYST: StringName = &"WAITING_CATALYST"
const WAITING_INPUT: StringName = &"WAITING_INPUT"
const WAITING_NETWORK: StringName = &"WAITING_NETWORK"
const WAITING_SUPPLY: StringName = &"WAITING_SUPPLY"

var code: StringName
var priority: int
var severity: Severity
var text_args: Dictionary


func _init(
	code_value: StringName = &"",
	priority_value: int = -1,
	severity_value: Severity = Severity.NORMAL,
	text_args_value: Dictionary = {}
) -> void:
	code = code_value
	priority = priority_value
	severity = severity_value
	text_args = text_args_value.duplicate(true)


func is_valid() -> bool:
	return not code.is_empty() and priority >= 0 and severity in [Severity.NORMAL, Severity.WARNING, Severity.ERROR]


func duplicate_summary() -> FacilityStatusSummary:
	return FacilityStatusSummary.new(code, priority, severity, text_args)
