from __future__ import annotations

import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import world_tree_pixel_translator as translator


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (
    ROOT
    / "assets"
    / "vertical_slice"
    / "treehouse_slice_v2_art"
    / "treehouse_modular_asset_sheet_source_v2.png"
)
PLAYER = (
    ROOT
    / "assets"
    / "characters"
    / "player_sapling_v2_map_readable"
    / "player_sapling_v2_64x96.png"
)
OUT = ROOT / "assets" / "validation" / "world_tree_pixel_translator_treehouse_v4b"

TREEHOUSE_ROUGH_CROP = (120, 560, 1416, 984)
TARGETS = {
    "512x192": (512, 192),
    "640x240": (640, 240),
    "768x288": (768, 288),
}
SELECTED_TARGET = "640x240"
PALETTE_COLORS = 96
GRID = 32


def dark_background_mask(image: Image.Image) -> Image.Image:
    rgb = image.convert("RGB")
    arr = np.asarray(rgb, dtype=np.int16)
    maxc = arr.max(axis=2)
    minc = arr.min(axis=2)
    saturation = maxc - minc
    mean = arr.mean(axis=2)

    # The sheet background is a dark blue/black gradient. Treehouse pixels are
    # brighter, more saturated, or warm/cyan accents.
    fg = ((mean > 33) & (saturation > 8)) | (maxc > 64)
    mask = Image.fromarray(fg.astype(np.uint8) * 255, "L")
    mask = mask.filter(ImageFilter.MaxFilter(3))
    mask = mask.filter(ImageFilter.MedianFilter(3))
    return mask


def apply_mask(image: Image.Image, mask: Image.Image) -> Image.Image:
    rgba = image.convert("RGBA")
    rgba.putalpha(mask.point(lambda value: 255 if value >= 96 else 0))
    return rgba


def keep_treehouse_components(image: Image.Image, min_pixels: int = 180, min_bottom: int = 105) -> Image.Image:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    alpha = arr[:, :, 3] > 0
    h, w = alpha.shape
    seen = np.zeros((h, w), dtype=bool)
    keep = np.zeros((h, w), dtype=bool)
    neighbors = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]

    for y in range(h):
        for x in range(w):
            if not alpha[y, x] or seen[y, x]:
                continue
            stack = [(x, y)]
            component: list[tuple[int, int]] = []
            seen[y, x] = True
            while stack:
                cx, cy = stack.pop()
                component.append((cx, cy))
                for dx, dy in neighbors:
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h and alpha[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((nx, ny))
            bottom = max(cy for _, cy in component) + 1
            if len(component) >= min_pixels and bottom >= min_bottom:
                for cx, cy in component:
                    keep[cy, cx] = True

    arr[~keep, 3] = 0
    return Image.fromarray(arr, "RGBA")


def fit_to_canvas(image: Image.Image, target: tuple[int, int], colors: int) -> Image.Image:
    mask = image.getchannel("A")
    fitted = translator.paste_fit(image, mask, target, Image.Resampling.LANCZOS)
    fitted = translator.remove_pale_edge_fringes(fitted)
    sharpened_rgb = fitted.convert("RGB").filter(
        ImageFilter.UnsharpMask(radius=0.65, percent=150, threshold=4)
    )
    sharpened = Image.merge("RGBA", (*sharpened_rgb.split(), fitted.getchannel("A")))
    palette = translator.palette_from_rgba(sharpened, colors=colors)
    locked = translator.lock_rgba_to_palette_oklab(sharpened, palette)
    cleaned = translator.cleanup_isolated_pixels(locked, passes=1)
    return translator.remove_small_alpha_components(cleaned, min_pixels=4)


def draw_grid(draw: ImageDraw.ImageDraw, size: tuple[int, int]) -> None:
    w, h = size
    for x in range(0, w + 1, GRID):
        draw.line([(x, 0), (x, h)], fill=(190, 170, 72, 70), width=1)
    for y in range(0, h + 1, GRID):
        draw.line([(0, y), (w, y)], fill=(190, 170, 72, 70), width=1)


def make_comparison(source_crop: Image.Image, cutout: Image.Image, variants: dict[str, Image.Image]) -> Image.Image:
    canvas = Image.new("RGB", (1480, 760), (15, 17, 19))
    draw = ImageDraw.Draw(canvas, "RGBA")
    translator.label(draw, "World Tree treehouse translator V4b - experimental translated draft, not final art", (24, 22), 20)
    translator.label(draw, "Dark-background mask + large component filter + palette locking. Source sheet crop is reference-only.", (24, 50), 13)

    preview = source_crop.copy()
    preview.thumbnail((360, 310), Image.Resampling.LANCZOS)
    canvas.paste(preview, (24, 92))
    translator.label(draw, "rough source crop", (24, 70), 14)

    checker = translator.make_checker((360, 220), 12)
    cut_preview = cutout.copy()
    cut_preview.thumbnail((360, 220), Image.Resampling.NEAREST)
    checker.paste(cut_preview, ((360 - cut_preview.width) // 2, (220 - cut_preview.height) // 2), cut_preview)
    canvas.paste(checker, (24, 430))
    translator.label(draw, "masked treehouse large components", (24, 408), 14)

    x = 420
    for name, image in variants.items():
        panel = translator.make_checker((image.width, image.height), 16)
        panel.paste(image, (0, 0), image)
        scale = min(300 / panel.width, 220 / panel.height)
        panel = panel.resize((round(panel.width * scale), round(panel.height * scale)), Image.Resampling.NEAREST)
        canvas.paste(panel, (x, 120))
        draw.rectangle([x, 120, x + panel.width, 120 + panel.height], outline=(116, 103, 58), width=2)
        translator.label(draw, f"V4b {name}", (x, 92), 14)
        translator.label(draw, f"{translator.color_count(image)} colors, bbox {translator.opaque_bbox(image)}", (x, 355), 12)

        full = image.resize((image.width, image.height), Image.Resampling.NEAREST)
        grid_panel = Image.new("RGB", (image.width, image.height), (23, 28, 25))
        grid_draw = ImageDraw.Draw(grid_panel, "RGBA")
        draw_grid(grid_draw, image.size)
        grid_panel.paste(full, (0, 0), full)
        scale2 = min(300 / grid_panel.width, 260 / grid_panel.height)
        grid_panel = grid_panel.resize((round(grid_panel.width * scale2), round(grid_panel.height * scale2)), Image.Resampling.NEAREST)
        canvas.paste(grid_panel, (x, 430))
        translator.label(draw, "32px grid preview", (x, 410), 12)
        x += 340

    translator.label(draw, "Verdict must be based on structure readability; these are not runtime assets.", (24, 716), 14)
    return canvas


def make_player_scale_sheet(selected: Image.Image) -> Image.Image:
    canvas = Image.new("RGB", (1280, 720), (22, 27, 24))
    draw = ImageDraw.Draw(canvas, "RGBA")
    for y in range(0, canvas.height, GRID):
        for x in range(0, canvas.width, GRID):
            fill = (30, 38, 31) if (x // GRID + y // GRID) % 2 else (25, 32, 29)
            draw.rectangle([x, y, x + GRID - 1, y + GRID - 1], fill=fill)
    draw_grid(draw, canvas.size)

    translator.label(draw, "Treehouse V4b scale validation - experimental translated draft, not final art", (24, 24), 20)
    translator.label(draw, f"Selected target {selected.width}x{selected.height}; 64x96 player; 32x32 grid.", (24, 52), 13)

    ground_y = 545
    x = (canvas.width - selected.width) // 2
    y = ground_y - selected.height
    canvas.paste(selected, (x, y), selected)
    draw.rectangle([x, y, x + selected.width - 1, y + selected.height - 1], outline=(239, 190, 72, 220), width=2)

    if PLAYER.is_file():
        player = Image.open(PLAYER).convert("RGBA")
        for px in (x + selected.width // 2 - 48, x + selected.width // 2 + 56, x + 110):
            canvas.paste(player, (px, ground_y - player.height), player)
            draw.rectangle([px, ground_y - player.height, px + player.width - 1, ground_y - 1], outline=(113, 214, 224, 190), width=1)
    translator.label(draw, "Use only for scale/readability. The treehouse remains algorithmic draft.", (24, 680), 13)
    return canvas


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    sheet = Image.open(SOURCE).convert("RGB")
    rough_crop = sheet.crop(TREEHOUSE_ROUGH_CROP)
    rough_crop.save(OUT / "treehouse_source_rough_crop_no_scaling_reference_only.png")

    mask = dark_background_mask(rough_crop)
    masked = apply_mask(rough_crop, mask)
    kept_components = keep_treehouse_components(masked, min_pixels=180, min_bottom=105)
    kept_components = translator.remove_small_alpha_components(kept_components, min_pixels=12)
    bbox = translator.opaque_bbox(kept_components)
    if bbox is None:
        raise ValueError("Could not isolate treehouse component")
    cutout = kept_components.crop(bbox)
    cutout.save(OUT / "treehouse_large_components_cutout_experimental_not_final.png")

    variants = {name: fit_to_canvas(cutout, target, PALETTE_COLORS) for name, target in TARGETS.items()}
    for name, image in variants.items():
        image.save(OUT / f"treehouse_translated_draft_v4b_{name}_palette_{PALETTE_COLORS}_experimental_not_final.png")
        image.resize((image.width * 2, image.height * 2), Image.Resampling.NEAREST).save(
            OUT / f"treehouse_translated_draft_v4b_{name}_2x_nearest_preview.png"
        )

    comparison = make_comparison(rough_crop, cutout, variants)
    comparison.save(OUT / "treehouse_translator_v4b_comparison_sheet.png")
    make_player_scale_sheet(variants[SELECTED_TARGET]).save(OUT / "treehouse_translated_draft_v4b_player_grid_scale_validation.png")

    stats = {
        "status": "experimental translated draft / not final art",
        "source_sheet": str(SOURCE.relative_to(ROOT)),
        "rough_crop_xyxy": TREEHOUSE_ROUGH_CROP,
        "rough_crop_size": rough_crop.size,
        "cutout_size": cutout.size,
        "cutout_bbox_within_rough_crop": bbox,
        "mask_source": "dark-background threshold + components >= 180 px with bbox bottom >= 105 px",
        "palette_colors": PALETTE_COLORS,
        "targets": {
            name: {
                "size": image.size,
                "colors": translator.color_count(image),
                "opaque_bbox": translator.opaque_bbox(image),
                "opaque_pixels": int((np.asarray(image.getchannel("A")) > 0).sum()),
            }
            for name, image in variants.items()
        },
    }
    (OUT / "treehouse_translator_v4b_stats.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(f"Treehouse translator V4b outputs written to: {OUT}")


if __name__ == "__main__":
    main()
