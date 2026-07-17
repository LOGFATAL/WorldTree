extends Node

# 启动场景脚本：负责验证配置并把最小 Boot 场景切换到永久 AppRoot。

# 应用根场景路径；项目启动后会延迟切换到这个场景。
@export_file("*.tscn") var app_root_scene_path := "res://scenes/app/app_root.tscn"


# Boot 节点进入场景树后，延迟执行主场景切换，避免在父节点忙碌时换场景。
# 形参：无。
func _ready() -> void:
	call_deferred("_change_to_app_root")


# 执行永久 AppRoot 场景切换；配置加载失败时保留在 Boot。
# 形参：无。
func _change_to_app_root() -> void:
	if not ConfigDb.is_loaded():
		GameLog.error(GameLog.CONFIG, "配置加载失败，游戏无法进入应用根场景。", {"app_root": app_root_scene_path})
		return

	var error_code: int = get_tree().change_scene_to_file(app_root_scene_path)
	if error_code != OK:
		GameLog.error(GameLog.SYSTEM, "应用根场景加载失败。", {"app_root": app_root_scene_path, "error_code": error_code})
