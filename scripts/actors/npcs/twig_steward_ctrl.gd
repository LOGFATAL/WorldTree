extends RegionActorCtrl
class_name TwigStewardCtrl

# 固定枝管家 NPC：持有唯一巢庭引用，不移动、不进入嫩枝名册，也不保存可变状态。

# Main 运行时绑定的唯一嫩枝巢庭控制器。
var twig_nest_ctrl: TwigNestCtrl = null


# 节点就绪时验证固定 NPC 区域身份并关闭物理移动处理。
# 形参：无。
func _ready() -> void:
	super._ready()
	set_physics_process(false)


# 绑定枝管家服务的唯一巢庭。
# nest_ctrl：外部地表巢庭的领域控制器。
func bind_twig_nest(nest_ctrl: TwigNestCtrl) -> SystemResult:
	if not is_instance_valid(nest_ctrl):
		return SystemResult.failure("枝管家不能绑定无效巢庭。")
	if is_instance_valid(twig_nest_ctrl) and twig_nest_ctrl != nest_ctrl:
		return SystemResult.failure("枝管家不能重复绑定不同巢庭。")
	twig_nest_ctrl = nest_ctrl
	return SystemResult.success("枝管家已经绑定巢庭。")


# 返回枝管家当前服务的巢庭控制器。
# 形参：无。
func get_twig_nest_ctrl() -> TwigNestCtrl:
	return twig_nest_ctrl if is_instance_valid(twig_nest_ctrl) else null
