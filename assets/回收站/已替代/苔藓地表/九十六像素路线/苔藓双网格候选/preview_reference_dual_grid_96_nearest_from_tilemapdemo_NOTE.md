# preview_reference_dual_grid_96_nearest_from_tilemapdemo

Status: `preview reference`, `not-final`
Created: 2026-06-07

## Source

`D:/godot_project/repeated-texture-on-tilemap-demo-godot-main/Assets/TilemapDemo.png`

Source size:

`64x64 RGBA`

Output:

`assets/tiles/world_tree_moss_dual_grid_96/preview_reference_dual_grid_96_nearest_from_tilemapdemo.png`

Output size:

`384x384 RGBA`

Scale:

`6x nearest`

## Purpose

This file is the correct `96x96` dual-grid topology reference. It preserves the original 16-tile mask and edge shapes from the working Godot demo tileset.

The previously generated marching-squares mask atlas was rejected because it used a mathematically reasonable but incorrect topology. Future edge art must inherit this reference shape, not the rejected marching-squares template.

## Rule

Use this file to preserve:

- the 16 tile order
- the red fill mask topology
- edge occupancy
- inner/outer transition layout
- Godot autotile compatibility

Do not use ImageGen to invent the tile shapes. ImageGen may only help with moss edge style sources or texture detail that is applied while preserving this topology.
