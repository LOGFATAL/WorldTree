extends Node

# 启动场景脚本：负责把最小 Boot 场景切换到真正的 Main 场景。

# 主场景路径；项目启动后会延迟切换到这个场景。
@export_file("*.tscn") var main_scene_path := "res://scenes/app/main.tscn"


# Boot 节点进入场景树后，延迟执行主场景切换，避免在父节点忙碌时换场景。
# 形参：无。
func _ready() -> void:
	call_deferred("_change_to_main_scene")


# 执行真正的主场景切换；配置加载失败时保留在 Boot。
# 形参：无。
func _change_to_main_scene() -> void:
	if not ConfigDb.is_loaded():
		GameLog.error(GameLog.CONFIG, "配置加载失败，游戏无法进入主场景。", {"main_scene": main_scene_path})
		return

	var error_code: int = get_tree().change_scene_to_file(main_scene_path)
	if error_code != OK:
		GameLog.error(GameLog.SYSTEM, "主场景加载失败。", {"main_scene": main_scene_path, "error_code": error_code})
