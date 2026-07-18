extends Resource
class_name ResourcePointSceneCatalog

# 资源点场景目录：显式维护 resource_point_id 到 PackedScene 的映射。

# 全部资源点场景映射条目。
@export var entries: Array[ResourcePointSceneEntry] = []


# 返回指定资源点类型对应的场景；未登记时返回 null。
# resource_point_id：稳定资源点配置 ID。
func get_scene(resource_point_id: int) -> PackedScene:
	for entry: ResourcePointSceneEntry in entries:
		if entry != null and entry.resource_point_id == resource_point_id:
			return entry.scene
	return null


# 验证目录条目完整、ID 唯一且场景非空。
# 形参：无。
func validate_catalog() -> SystemResult:
	var seen: Dictionary[int, bool] = {}
	for entry: ResourcePointSceneEntry in entries:
		if entry == null or entry.resource_point_id <= 0 or entry.scene == null:
			return SystemResult.failure("资源点场景目录包含无效条目。")
		if seen.has(entry.resource_point_id):
			return SystemResult.failure("资源点场景目录包含重复 ID。")
		seen[entry.resource_point_id] = true
	return SystemResult.success()
