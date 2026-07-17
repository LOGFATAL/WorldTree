extends Node

# ConfigDb 加载失败时 Boot 阻止永久 AppRoot 实例化的集成测试。

# 正式 Boot 场景使用的启动脚本。
const BOOT_SCRIPT = preload("res://scripts/core/boot.gd")


# 模拟两类配置失败并验证启动门始终保留当前场景。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在启动门测试前正常加载。"):
		return

	var original_state: ConfigDb.LoadState = ConfigDb._load_state
	var original_errors := ConfigDb._load_errors.duplicate()
	var original_scene := get_tree().current_scene
	var failure_reasons: Array[String] = ["缺少必要 Luban JSON。", "Luban JSON 解析失败。"]

	for failure_reason: String in failure_reasons:
		ConfigDb._load_state = ConfigDb.LoadState.FAILED
		ConfigDb._load_errors.clear()
		ConfigDb._load_errors.append(failure_reason)

		var boot := BOOT_SCRIPT.new()
		boot.app_root_scene_path = "res://scenes/app/app_root.tscn"
		add_child(boot)
		boot._change_to_app_root()
		if not _expect(get_tree().current_scene == original_scene, "%s Boot 不得进入 AppRoot。" % failure_reason):
			boot.free()
			_restore_config_state(original_state, original_errors)
			return
		boot.free()

	_restore_config_state(original_state, original_errors)
	if not _expect(ConfigDb.is_loaded(), "启动门测试结束后必须恢复正式配置状态。"):
		return

	print("[WorldTreeTest] boot config gate passed")
	get_tree().quit(0)


# 恢复测试前 ConfigDb 的加载状态和错误快照。
# state：测试前的加载状态。
# errors：测试前记录的配置错误。
func _restore_config_state(state: ConfigDb.LoadState, errors: Array) -> void:
	ConfigDb._load_state = state
	ConfigDb._load_errors.clear()
	for error_message: String in errors:
		ConfigDb._load_errors.append(error_message)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
