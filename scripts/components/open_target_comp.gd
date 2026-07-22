extends Node
class_name OpenTargetComp

# 世界交互 OPEN 动作的最小目标合同；具体子类独占自己的面板生命周期。


# 无副作用检查当前交互上下文能否打开目标界面。
# ctx：已经解析为 OPEN 动作的交互上下文。
func can_open(_ctx: InteractionCtx) -> SystemResult:
	return SystemResult.failure("OPEN 目标没有实现打开预检。")


# 请求具体子类提交自己的界面打开事务。
# ctx：已经通过当前目标预检的交互上下文。
func request_open(_ctx: InteractionCtx) -> SystemResult:
	return SystemResult.failure("OPEN 目标没有实现打开请求。")
