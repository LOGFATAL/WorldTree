extends Marker2D
class_name ResourceSpawnSlot

# 资源生成槽位：由地图设计者声明稳定位置，以及固定规则或随机槽位组归属。

# 随机槽位所属分组；固定槽位必须留空。
@export var slot_group: StringName = &""

# 固定槽位绑定的投放规则 ID；0 表示随机槽位。
@export var fixed_rule_id: int = 0


# 把 Marker2D 节点名转换为稳定 snake_case 槽位 ID。
# 形参：无。
func get_slot_id() -> StringName:
	return StringName(String(name).to_snake_case())


# 判断当前槽位是否只服务一个固定投放规则。
# 形参：无。
func is_fixed() -> bool:
	return fixed_rule_id > 0
