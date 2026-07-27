extends RefCounted
class_name TwiglingUiText

# 小人管理 UI 唯一的结构化状态到中文文本映射点。

static func work_kind_text(work_kind: int) -> String:
	match work_kind:
		GlobalConfig.WorkKind.GATHER:
			return "采集"
		GlobalConfig.WorkKind.CRAFT:
			return "制作"
		GlobalConfig.WorkKind.FARM:
			return "种植"
		GlobalConfig.WorkKind.RANCH:
			return "畜牧"
		GlobalConfig.WorkKind.COMBAT:
			return "战斗"
	return "未知工种"


static func activity_state_text(main_state: int) -> String:
	match main_state:
		TwiglingTaskCtrl.ActivityMainState.IDLE:
			return "空闲"
		TwiglingTaskCtrl.ActivityMainState.FOLLOW_LEARNING:
			return "跟学"
		TwiglingTaskCtrl.ActivityMainState.WORKING:
			return "工作中"
		TwiglingTaskCtrl.ActivityMainState.WAITING:
			return "等待"
		TwiglingTaskCtrl.ActivityMainState.WINDING_DOWN:
			return "收尾中"
	return "未知状态"


static func order_kind_text(order_kind: int) -> String:
	match order_kind:
		TwiglingWorkOrder.OrderKind.TRANSFER:
			return "搬运"
		TwiglingWorkOrder.OrderKind.HARVEST:
			return "采集"
		TwiglingWorkOrder.OrderKind.CRAFT:
			return "制作"
	return "未知任务"


static func order_status_text(status: int) -> String:
	match status:
		TwiglingWorkOrder.Status.PENDING:
			return "待分配"
		TwiglingWorkOrder.Status.ACTIVE:
			return "执行中"
		TwiglingWorkOrder.Status.WAITING:
			return "等待"
	return "未知状态"


static func phase_text(order_kind: int, phase: int) -> String:
	match order_kind:
		TwiglingWorkOrder.OrderKind.TRANSFER:
			match phase:
				TwiglingTransferOrder.Phase.TO_SOURCE:
					return "前往来源"
				TwiglingTransferOrder.Phase.TO_TARGET:
					return "前往目标"
				TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
					return "退回来源"
		TwiglingWorkOrder.OrderKind.HARVEST:
			match phase:
				TwiglingHarvestOrder.Phase.TO_SOURCE:
					return "前往资源点"
				TwiglingHarvestOrder.Phase.HARVESTING:
					return "正在采集"
				TwiglingHarvestOrder.Phase.TO_TARGET:
					return "前往仓库"
				TwiglingHarvestOrder.Phase.DROP_CARGO:
					return "清空背包"
		TwiglingWorkOrder.OrderKind.CRAFT:
			match phase:
				TwiglingCraftOrder.Phase.PLANNING:
					return "准备制作"
				TwiglingCraftOrder.Phase.TO_SOURCE:
					return "前往原料"
				TwiglingCraftOrder.Phase.LOADING_CARGO:
					return "补充原料"
				TwiglingCraftOrder.Phase.TO_FACILITY:
					return "前往工作台"
				TwiglingCraftOrder.Phase.STAGING_INPUT:
					return "投入原料"
				TwiglingCraftOrder.Phase.WAITING_ACCESS:
					return "等待工作台"
				TwiglingCraftOrder.Phase.PROCESSING:
					return "正在加工"
				TwiglingCraftOrder.Phase.COLLECTING_OUTPUT:
					return "取得产物"
				TwiglingCraftOrder.Phase.TO_DESTINATION:
					return "前往成品仓库"
				TwiglingCraftOrder.Phase.CLEANUP, TwiglingCraftOrder.Phase.DROP_CARGO:
					return "清空背包"
	return "未知阶段"


static func wait_reason_text(order_kind: int, reason: int) -> String:
	if reason < 0:
		return ""
	match order_kind:
		TwiglingWorkOrder.OrderKind.TRANSFER:
			match reason:
				TwiglingTransferOrder.WaitReason.SOURCE_EMPTY:
					return "等待来源物品"
				TwiglingTransferOrder.WaitReason.TARGET_FULL:
					return "等待目标容量"
				TwiglingTransferOrder.WaitReason.ACCESS_BUSY:
					return "等待操作位置"
		TwiglingWorkOrder.OrderKind.HARVEST:
			match reason:
				TwiglingHarvestOrder.WaitReason.NO_RESOURCE:
					return "等待资源"
				TwiglingHarvestOrder.WaitReason.INVENTORY_FULL:
					return "等待背包容量"
				TwiglingHarvestOrder.WaitReason.TARGET_FULL:
					return "等待仓库容量"
		TwiglingWorkOrder.OrderKind.CRAFT:
			match reason:
				TwiglingCraftOrder.WaitReason.NO_LEARNED_RECIPE:
					return "等待已学配方"
				TwiglingCraftOrder.WaitReason.INPUT_SHORTAGE:
					return "等待原料"
				TwiglingCraftOrder.WaitReason.CATALYST_SHORTAGE:
					return "等待触媒"
				TwiglingCraftOrder.WaitReason.NETWORK_SHORTAGE:
					return "等待水网供水"
				TwiglingCraftOrder.WaitReason.OUTPUT_FULL, TwiglingCraftOrder.WaitReason.DESTINATION_FULL:
					return "等待输出容量"
	return "未知等待原因"
