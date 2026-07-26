extends RefCounted
class_name FacilityStatusText

const UNAVAILABLE_TEXT: String = "状态不可用"

const STATUS_TEXTS: Dictionary = {
	FacilityStatusSummary.AVAILABLE: "可用",
	FacilityStatusSummary.AUTO_FINISHING: "当前轮完成后停止",
	FacilityStatusSummary.AUTO_RUNNING: "自动加工中",
	FacilityStatusSummary.AWAITING_RELEASE: "等待小人收取",
	FacilityStatusSummary.CRAFT_RUNNING: "小人加工中",
	FacilityStatusSummary.FAULTED: "设施故障",
	FacilityStatusSummary.IDLE: "空闲",
	FacilityStatusSummary.NO_RECIPE: "未选择配方",
	FacilityStatusSummary.OUTPUT_BLOCKED: "输出受阻",
	FacilityStatusSummary.PENDING_UPGRADE: "等待夜晚升级",
	FacilityStatusSummary.RECIPE_UNAVAILABLE: "配方不可用",
	FacilityStatusSummary.WAITING_CATALYST: "等待触媒",
	FacilityStatusSummary.WAITING_INPUT: "等待原料",
	FacilityStatusSummary.WAITING_NETWORK: "等待水网供水",
	FacilityStatusSummary.WAITING_SUPPLY: "等待小人补料",
}


static func format_summary(summary: FacilityStatusSummary) -> String:
	if summary == null or not summary.is_valid():
		GameLog.error(GameLog.UI, "设施状态摘要无效。")
		return UNAVAILABLE_TEXT
	return format_code(summary.code, summary.text_args)


static func format_code(code: StringName, text_args: Dictionary = {}) -> String:
	if not STATUS_TEXTS.has(code):
		GameLog.error(GameLog.UI, "设施状态 code 缺少文本映射。", {"code": String(code)})
		return UNAVAILABLE_TEXT
	var text := String(STATUS_TEXTS[code])
	return text % text_args if not text_args.is_empty() else text
