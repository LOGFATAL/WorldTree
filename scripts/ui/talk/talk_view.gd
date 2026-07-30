@abstract
extends Control
class_name TalkView

# TALK 专属内容视图合同：业务 View 只负责内容和命令，不拥有模态状态或玩家冻结。

# 专属内容请求公共 TalkPanel 关闭时发出。
signal close_requested()

# 专属内容请求公共 TalkPanel 显示并结算下一句对白时发出。
signal next_dialog_requested()

# 专属内容请求同步交接到小人管理窗口时发出。
signal twigling_management_requested(source: Node)


# 绑定 TalkComp 提供的业务目标和当前玩家。
# talk_target：具体说话者业务目标。
# player：当前交谈玩家。
@abstract func setup(talk_target: Node, player: PlayerCtrl) -> void


# 断开全部运行时信号并清理内容引用。
# 形参：无。
@abstract func teardown() -> void
