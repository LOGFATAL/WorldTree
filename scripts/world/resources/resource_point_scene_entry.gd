extends Resource
class_name ResourcePointSceneEntry

# 单条资源点场景目录映射：把配置 ID 关联到可实例化的 PackedScene。

# 稳定资源点配置 ID。
@export var resource_point_id: int = 0

# 对应的正式资源点场景。
@export var scene: PackedScene = null
