extends Object
class_name GameIds

# 游戏稳定 ID 常量：集中保存跨系统都会用到的资源、交互和对象 ID。
# 这里不保存运行时状态，只避免各系统为了拿 ID 而互相依赖具体服务类。

# 污水资源 ID。
const RESOURCE_POLLUTED_WATER: StringName = &"polluted_water"

# 淡水资源 ID。
const RESOURCE_CLEAN_WATER: StringName = &"clean_water"

# 世界树今日储水资源 ID。
const RESOURCE_TREE_WATER: StringName = &"tree_water"

# 生命芽资源 ID。
const RESOURCE_LIFE_SPROUTS: StringName = &"life_sprouts"

# 污水池采集交互 ID。
const INTERACTION_POLLUTED_POOL: StringName = &"polluted_pool_01"

# 简易净化器交互 ID。
const INTERACTION_SIMPLE_PURIFIER: StringName = &"simple_purifier"

# 世界树供水 / 成长交互点 ID。
const INTERACTION_WORLD_TREE_FEED_POINT: StringName = &"world_tree_feed_point"

# 树屋床交互 ID。
const INTERACTION_TREEHOUSE_BED: StringName = &"treehouse_bed"

# 净化池废墟交互 / 建筑 ID。
const INTERACTION_PURIFICATION_BASIN_RUIN: StringName = &"purification_basin_ruin_01"

# 当前 MVP 污水池采集规则 ID。
const GATHERING_POLLUTED_POOL_BASIC: StringName = &"polluted_pool_basic"

# 当前 MVP 简易净化器定义 ID。
const PURIFIER_SIMPLE: StringName = &"simple_purifier"

# 当前 MVP 世界树供水规则 ID。
const WORLD_TREE_FEED_ROOT_SURFACE_BASIC: StringName = &"root_surface_basic_feed"

# 根部地表首次复苏规则 ID。
const RESTORATION_RULE_ROOT_SURFACE_FIRST_REVIVAL: StringName = &"root_surface_first_revival"

# 根部地表世界树 1 阶段：根须沉睡。
const WORLD_TREE_STAGE_ROOT_DORMANT: StringName = &"root_surface_stage_01_dormant"

# 根部地表世界树 2 阶段：根须苏醒。
const WORLD_TREE_STAGE_ROOT_AWAKENED: StringName = &"root_surface_stage_02_awakened"
