from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
WORKBENCH = ROOT / "assets" / "validation" / "world_tree_door_asset_workbench_v1"
PLAYER = (
    ROOT
    / "assets"
    / "characters"
    / "player_sapling_v2_map_readable"
    / "player_sapling_v2_64x96.png"
)


def require_file(path: Path) -> None:
    if not path.is_file():
        raise AssertionError(f"Missing required file: {path}")


def require_image_size(path: Path, expected: tuple[int, int]) -> None:
    require_file(path)
    with Image.open(path) as image:
        if image.size != expected:
            raise AssertionError(f"{path.name} size is {image.size}, expected {expected}")


def require_text(path: Path, snippets: list[str]) -> None:
    require_file(path)
    text = path.read_text(encoding="utf-8")
    missing = [snippet for snippet in snippets if snippet not in text]
    if missing:
        raise AssertionError(f"{path.name} missing snippets: {missing}")


def main() -> None:
    require_image_size(PLAYER, (64, 96))
    require_image_size(WORKBENCH / "door_reference_target_96x160_native_crop.png", (96, 160))
    require_image_size(WORKBENCH / "door_reference_target_80x144_native_crop.png", (80, 144))
    require_image_size(WORKBENCH / "door_target_96x160_template_guides.png", (96, 160))
    require_image_size(WORKBENCH / "door_asset_workbench_96x160_player_preview.png", (1024, 576))

    require_text(
        WORKBENCH / "README.md",
        [
            "96x160",
            "64x96",
            "32x32",
            "reference-only",
            "not a production asset",
            "Do not downscale",
        ],
    )
    require_text(
        WORKBENCH / "world_tree_treehouse_door_96x160_model_source_v1_PROMPT_PENDING.md",
        [
            "96x160",
            "64x96 player",
            "Perfectly flat solid white background",
            "Do not downscale",
        ],
    )

    print("door asset workbench checks passed")


if __name__ == "__main__":
    main()
