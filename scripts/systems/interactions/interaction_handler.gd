@abstract
class_name InteractionHandler
extends RefCounted

# 交互动作处理器契约。
# 每种动作都必须分别实现无副作用预检和正式执行。


# 检查当前交互是否满足执行条件，不修改游戏状态。
# ctx：已经解析出动作的交互上下文。
@abstract func can_execute(ctx: InteractionCtx) -> SystemResult


# 正式执行交互并返回结果。
# ctx：已经解析出动作的交互上下文。
@abstract func execute(ctx: InteractionCtx) -> SystemResult
