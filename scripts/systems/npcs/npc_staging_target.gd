extends RefCounted
class_name NpcStagingTarget

# B2 与后继 QuestCtrl 之间的最小只读剧情布场值对象。

var npc_id: int
var region_id: StringName
var spawn_id: StringName


func _init(npc_id_value: int, region_id_value: StringName, spawn_id_value: StringName) -> void:
	npc_id = npc_id_value
	region_id = region_id_value
	spawn_id = spawn_id_value
