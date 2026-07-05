from pathlib import Path

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
VALIDATION = ROOT / "assets" / "validation" / "world_tree_door_player_scale_v1"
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
            raise AssertionError(
                f"{path.name} size is {image.size}, expected {expected}"
            )


def require_reference_crop(path: Path) -> None:
    require_file(path)
    with Image.open(path) as image:
        width, height = image.size
        if width < 80 or height < 140:
            raise AssertionError(
                f"{path.name} is too small for the measured door reference: {image.size}"
            )


def main() -> None:
    require_image_size(PLAYER, (64, 96))
    require_reference_crop(VALIDATION / "door_reference_native_crop.png")
    require_file(VALIDATION / "door_context_native_crop.png")
    require_image_size(
        VALIDATION / "door_player_scale_comparison.png",
        (1024, 576),
    )
    require_image_size(
        VALIDATION / "door_player_scale_ingame_preview.png",
        (1024, 576),
    )

    readme = VALIDATION / "README.md"
    require_file(readme)
    text = readme.read_text(encoding="utf-8")
    required = [
        "reference-only",
        "64x96",
        "32x32",
        "production door",
        "logical footprint",
    ]
    missing = [item for item in required if item not in text]
    if missing:
        raise AssertionError(f"README.md missing required statements: {missing}")

    print("door/player scale validation checks passed")


if __name__ == "__main__":
    main()
