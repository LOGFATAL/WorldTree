extends ResourceBank
class_name ResourceBankService

# 全局资源库存服务：复用 ResourceBank 的数量读写逻辑，并作为跨地图、室内外切换后的唯一资源状态来源。
# 当前仍只有 MVP 四种资源；后续扩展资源种类时优先扩展 ResourceBank / ResourceDef，而不是在地图脚本里新增变量。


# 服务就绪后沿用 ResourceBank 的初始化广播。
# 形参：无。
func _ready() -> void:
	super._ready()