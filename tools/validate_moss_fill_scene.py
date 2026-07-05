from pathlib import Path
from PIL import Image


ROOT = Path(__file__).resolve().parents[1]

SCENE = ROOT / "scenes" / "moss_fill_mask_validation.tscn"
SCRIPT = ROOT / "scripts" / "moss_fill_mask_validation.gd"
MASK = ROOT / "assets" / "tiles" / "world_tree_moss_32" / "_templates" / "moss_512_map_mask_validation_32x32.png"
FILL = ROOT / "assets" / "tiles" / "world_tree_moss_32" / "model_generations" / "world_tree_moss_fill_model_source_v1_crop512_center_clean.png"
SHADER = ROOT / "assets" / "tiles" / "world_tree_moss_32" / "world_tree_texture_overlay.gdshader"
PLAYER = ROOT / "assets" / "characters" / "player_sapling_v2_map_readable" / "player_sapling_v2_64x96.png"


def require_file(path: Path) -> None:
    if not path.is_file():
        raise AssertionError(f"Missing required file: {path}")


def require_png_size(path: Path, expected_size: tuple[int, int]) -> None:
    require_file(path)
    with Image.open(path) as image:
        if image.size != expected_size:
            raise AssertionError(f"{path.name} size is {image.size}, expected {expected_size}")


def require_text(path: Path, snippets: list[str]) -> None:
    require_file(path)
    text = path.read_text(encoding="utf-8")
    missing = [snippet for snippet in snippets if snippet not in text]
    if missing:
        raise AssertionError(f"{path.name} missing snippets: {missing}")


def main() -> None:
    require_png_size(FILL, (512, 512))
    require_png_size(MASK, (512, 512))
    require_file(SHADER)
    require_file(PLAYER)

    require_text(
        SCENE,
        [
            'path="res://scripts/moss_fill_mask_validation.gd"',
            'path="res://assets/tiles/world_tree_moss_32/_templates/moss_512_map_mask_validation_32x32.png"',
            'path="res://assets/tiles/world_tree_moss_32/world_tree_texture_overlay.gdshader"',
            'path="res://assets/tiles/world_tree_moss_32/model_generations/world_tree_moss_fill_model_source_v1_crop512_center_clean.png"',
            'shader_parameter/overlay_scale = 0.001953125',
            'name="MaskFilledTerrain"',
            'name="PlayerScaleReference"',
            'name="DiagnosticsOverlay"',
        ],
    )

    require_text(
        SCRIPT,
        [
            "const TILE_SIZE := 32",
            "const FILL_SIZE := 512",
            "const MAP_CELLS := 16",
            "const TERRAIN_ORIGIN := Vector2(256, 32)",
            "func _draw() -> void:",
        ],
    )

    print("moss fill validation scene checks passed")


if __name__ == "__main__":
    main()
