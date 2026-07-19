extends Node

# ConfigDb：Luban 生成配置入口，负责加载 scripts/config/config.gd 与 data/json/*.json。

# 配置数据库加载状态。
enum LoadState {
	UNINITIALIZED,
	LOADING,
	READY,
	FAILED,
}

# Luban JSON 数据目录。
const JSON_DIR: String = "res://data/json/"

# 是否在 Autoload 就绪时自动加载配置。
@export var load_on_ready: bool = true

# Luban 生成的完整配置表，仅供 ConfigDb 内部和查询仓库使用。
var _tables: GlobalConfig.ConfigTables = null

# 当前配置数据库加载状态。
var _load_state: LoadState = LoadState.UNINITIALIZED

# 本轮加载过程中发现的错误；任意必要 JSON 失败都会阻止进入 READY。
var _load_errors: Array[String] = []

#----------------------------------------------------------------------------#
# 物品领域的配置查询仓库。
var item: ItemConfigRepo = null

# 配方领域的配置查询仓库。
var recipe: RecipeConfigRepo = null

# 设施领域的配置查询仓库。
var facility: FacilityConfigRepo = null

# 公共交互领域的配置查询仓库。
var interaction: InteractionConfigRepo = null

# 资源点领域的配置查询仓库。
var resource_point: ResourcePointConfigRepo = null

# 世界领域的配置查询仓库。
var world: WorldConfigRepo = null

# 嫩枝类型的配置查询仓库。
var twigling: TwiglingConfigRepo = null

# 嫩枝巢庭等级与培育成本的配置查询仓库。
var twig_nest: TwigNestConfigRepo = null
#----------------------------------------------------------------------------#


# Autoload 就绪时按配置自动加载 Luban 数据。
# 形参：无。
func _ready() -> void:
	if load_on_ready and not reload_config():
		GameLog.error(GameLog.CONFIG, "配置加载失败，游戏配置不可用。")


# 重新加载 Luban 配置并刷新所有查询仓库。
# 形参：无。
func reload_config() -> bool:
	_load_state = LoadState.LOADING
	_load_errors.clear()
	item = null
	recipe = null
	facility = null
	interaction = null
	resource_point = null
	world = null
	twigling = null
	twig_nest = null

	_tables = GlobalConfig.ConfigTables.new(Callable(self, "_load_json_table"))
	if _tables == null or not _load_errors.is_empty():
		_tables = null
		_load_state = LoadState.FAILED
		return false

	item = ItemConfigRepo.new(_tables.TbItem)
	recipe = RecipeConfigRepo.new(_tables.TbRecipe)
	facility = FacilityConfigRepo.new(_tables)
	interaction = InteractionConfigRepo.new(_tables.TbInteraction)
	resource_point = ResourcePointConfigRepo.new(_tables)
	world = WorldConfigRepo.new(_tables)
	twigling = TwiglingConfigRepo.new(_tables.TbType)
	var twigling_validation := twigling.validate_catalog()
	if not twigling_validation.succeeded:
		_load_errors.append(twigling_validation.message)
		GameLog.error(GameLog.CONFIG, twigling_validation.message)
		_tables = null
		item = null
		recipe = null
		facility = null
		interaction = null
		resource_point = null
		world = null
		twigling = null
		twig_nest = null
		_load_state = LoadState.FAILED
		return false

	twig_nest = TwigNestConfigRepo.new(_tables.TbNest, _tables.TbBreeding)
	var nest_validation := twig_nest.validate_catalog(twigling, item)
	if not nest_validation.succeeded:
		_load_errors.append(nest_validation.message)
		GameLog.error(GameLog.CONFIG, nest_validation.message)
		_tables = null
		item = null
		recipe = null
		facility = null
		interaction = null
		resource_point = null
		world = null
		twigling = null
		twig_nest = null
		_load_state = LoadState.FAILED
		return false

	_load_state = LoadState.READY
	return true


# 判断配置数据库是否已经完成加载。
# 形参：无。
func is_loaded() -> bool:
	return _load_state == LoadState.READY


# 读取并解析一个 Luban JSON 表。
# file_name：Luban 请求加载的不含扩展名的表文件名。
func _load_json_table(file_name: String) -> Variant:
	var path: String = JSON_DIR + file_name + ".json"
	var json_file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if json_file == null:
		_load_errors.append("缺少文件：%s" % path)
		GameLog.error(GameLog.CONFIG, "缺少 Luban JSON 文件。", {"path": path})
		return []

	var json_text: String = json_file.get_as_text()
	json_file.close()

	var data: Variant = JSON.parse_string(json_text)
	if data == null:
		_load_errors.append("JSON 解析失败：%s" % path)
		GameLog.error(GameLog.CONFIG, "Luban JSON 解析失败。", {"path": path})
		return []

	return data
