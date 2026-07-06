# 正式 TileMapLayer 工作流

本文记录 `PROD-MAP-02` 的结果：根部地表正式场景开始使用可在 Godot 编辑器中维护的 TileSet 与 TileMapLayer 分层。

## 当前资源

- `assets/tilesets/root_surface_formal_terrain.tres`：根部地表正式 TileSet 资源。
- `scenes/world/root_surface/root_surface_formal_map_layers.tscn`：根部地表正式地图层场景。
- `scripts/world/root_surface_formal_map_layers.gd`：地图层根脚本，提供地图像素尺寸接口。
- `tools/tiles/generate_root_surface_formal_map.gd`：使用占位 tile 生成 TileSet 与地图层场景的工具脚本。

当前 TileSet 仍引用工程占位贴图：

- `assets/art/placeholder/tiles/terrain_moss_32.png`
- `assets/art/placeholder/tiles/terrain_dirt_32.png`
- `assets/art/placeholder/tiles/terrain_stone_path_32.png`
- `assets/art/placeholder/tiles/terrain_pollution_32.png`
- `assets/art/placeholder/tiles/terrain_water_32.png`
- `assets/art/placeholder/tiles/terrain_revival_32.png`

## 地图分层

`root_surface_formal_map_layers.tscn` 当前包含：

- `TerrainBase`：基础地表层，铺满整张地图。
- `TerrainPath`：道路层。
- `TerrainWater`：水体层。
- `TerrainPollution`：污染覆盖层。
- `TerrainRevival`：复苏地表层。
- `TerrainDetail`：细节覆盖层，当前用于废墟周边提示。
- `MapBoundsGuide`：地图边界参考节点，供调试和后续工具扩展。

这些层都绑定同一个 `root_surface_formal_terrain.tres`。后续正式美术到位时，优先替换或扩展这个 TileSet，而不是重新发明一套地图入口。

## 尺寸规则

- tile 基线：`32x32 px`。
- 当前地图：`96x48 tile`。
- 当前地图像素尺寸：`3072x1536 px`。
- 相机通过 `MapLayers.get_map_size_pixels()` 读取地图边界。
- 大型建筑、世界树、树屋、遗迹入口仍应作为独立场景，不做成 tile。

## 重新生成

如果需要从当前占位布局重新生成地图层，可以运行：

```powershell
D:\Godot\Godot_v4.7-stable_win64_console.exe --headless --path C:\Users\LOGFATAL\Documents\WorldTree --script tools/tiles/generate_root_surface_formal_map.gd
```

注意：该脚本会覆盖：

- `assets/tilesets/root_surface_formal_terrain.tres`
- `scenes/world/root_surface/root_surface_formal_map_layers.tscn`

如果已经在编辑器里手工绘制了地图，不要随意运行生成脚本，除非确认要用生成布局覆盖手工结果。

## 正式美术替换方式

正式地形资源到位后，优先按这个顺序处理：

1. 把正式 tile 放入 `assets/art/tiles/root_surface/` 或后续确认的正式目录。
2. 在 `root_surface_formal_terrain.tres` 中替换贴图或新增 atlas source。
3. 在 Godot 编辑器中打开 `root_surface_formal_map_layers.tscn`，检查各 TileMapLayer 是否仍能正常绘制。
4. 运行启动验证，确认 `root_surface_formal.tscn` 能正常加载。

## 当前限制

- 当前 tile 仍是工程占位图，不代表最终视觉质量。
- 当前地图布局是第一正式切片的生产底板，不是最终关卡设计。
- 生成工具输出时可能出现已有数据定义的 UID fallback warning；这类 warning 会使用文本路径兜底，不影响本次地图层生成，但后续可单独清理资源 UID。
