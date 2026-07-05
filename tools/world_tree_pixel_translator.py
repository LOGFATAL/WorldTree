from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageStat


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SOURCE = (
    ROOT
    / "assets"
    / "validation"
    / "world_tree_door_asset_workbench_v1"
    / "world_tree_treehouse_door_96x160_model_source_v1.png"
)
DEFAULT_PLAYER = (
    ROOT
    / "assets"
    / "characters"
    / "player_sapling_v2_map_readable"
    / "player_sapling_v2_64x96.png"
)
DEFAULT_OUT = ROOT / "assets" / "validation" / "world_tree_pixel_translator_v1"
DEFAULT_OUT_V2 = ROOT / "assets" / "validation" / "world_tree_pixel_translator_v2"
DEFAULT_OUT_V3 = ROOT / "assets" / "validation" / "world_tree_pixel_translator_v3"


TARGET_SIZE = (96, 160)
PREVIEW_SCALE = 4
GRID = 32
V2_PALETTE_SIZES = (32, 48, 64)


def load_font(size: int) -> ImageFont.ImageFont:
    for name in ("segoeui.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def make_checker(size: tuple[int, int], cell: int = 8) -> Image.Image:
    image = Image.new("RGB", size, (38, 41, 43))
    draw = ImageDraw.Draw(image)
    for y in range(0, size[1], cell):
        for x in range(0, size[0], cell):
            if (x // cell + y // cell) % 2 == 0:
                draw.rectangle([x, y, x + cell - 1, y + cell - 1], fill=(58, 62, 64))
    return image


def white_background_mask(image: Image.Image) -> Image.Image:
    """Return a soft foreground mask for the white-background model source."""
    rgb = image.convert("RGB")
    arr = np.asarray(rgb, dtype=np.int16)
    maxc = arr.max(axis=2)
    minc = arr.min(axis=2)
    saturation = maxc - minc
    mean = arr.mean(axis=2)

    # The door source has an almost-white studio background. This keeps pale
    # edge antialiasing out of the sprite while preserving dark outline pixels.
    bg = (maxc >= 218) & (mean >= 222) & (saturation <= 44)
    fg = (~bg).astype(np.uint8) * 255
    mask = Image.fromarray(fg, "L")
    mask = mask.filter(ImageFilter.MinFilter(3))
    mask = mask.filter(ImageFilter.MedianFilter(3))
    return mask


def prepare_source_and_mask(image: Image.Image) -> tuple[Image.Image, Image.Image, str]:
    rgba = image.convert("RGBA")
    alpha = rgba.getchannel("A")
    alpha_min, alpha_max = alpha.getextrema()
    if alpha_max == 0:
        raise ValueError("Source image is fully transparent")

    if alpha_min < 255:
        alpha_mask = alpha.point(lambda value: 255 if value >= 16 else 0)
        bbox = alpha_mask.getbbox()
        if bbox is None:
            raise ValueError("Source image has no visible alpha foreground")
        cropped = rgba.crop(bbox)
        mask = alpha_mask.crop(bbox)
        return cropped, mask, "alpha"

    rgb = image.convert("RGB")
    return rgb, white_background_mask(rgb), "white-background"


def mask_bbox(mask: Image.Image, padding: int = 10) -> tuple[int, int, int, int]:
    bbox = mask.getbbox()
    if bbox is None:
        raise ValueError("No foreground found in source image")
    left, top, right, bottom = bbox
    return (
        max(0, left - padding),
        max(0, top - padding),
        min(mask.width, right + padding),
        min(mask.height, bottom + padding),
    )


def paste_fit(
    source: Image.Image,
    mask: Image.Image,
    target_size: tuple[int, int],
    resample: int,
) -> Image.Image:
    bbox = mask_bbox(mask)
    crop_rgb = source.convert("RGB").crop(bbox)
    crop_mask = mask.crop(bbox)

    scale = min(target_size[0] / crop_rgb.width, target_size[1] / crop_rgb.height)
    fit_size = (
        max(1, round(crop_rgb.width * scale)),
        max(1, round(crop_rgb.height * scale)),
    )
    resized_rgb = crop_rgb.resize(fit_size, resample)
    resized_mask = crop_mask.resize(fit_size, Image.Resampling.LANCZOS)
    resized_mask = resized_mask.point(lambda value: 255 if value >= 96 else 0)

    canvas = Image.new("RGBA", target_size, (0, 0, 0, 0))
    x = (target_size[0] - fit_size[0]) // 2
    y = target_size[1] - fit_size[1]
    canvas.paste(resized_rgb.convert("RGBA"), (x, y), resized_mask)
    return canvas


def quantize_rgba(image: Image.Image, colors: int = 30) -> Image.Image:
    alpha = image.getchannel("A")
    rgb = image.convert("RGB")
    bg = Image.new("RGB", image.size, (0, 0, 0))
    bg.paste(rgb, mask=alpha)
    quantized = bg.quantize(colors=colors, method=Image.Quantize.MEDIANCUT)
    result = quantized.convert("RGBA")
    result.putalpha(alpha.point(lambda value: 255 if value >= 128 else 0))
    return result


def cleanup_isolated_pixels(image: Image.Image, passes: int = 2) -> Image.Image:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    for _ in range(passes):
        original = arr.copy()
        h, w = arr.shape[:2]
        for y in range(1, h - 1):
            for x in range(1, w - 1):
                if original[y, x, 3] == 0:
                    continue
                neighbors = original[y - 1 : y + 2, x - 1 : x + 2]
                opaque = neighbors[neighbors[:, :, 3] > 0]
                if len(opaque) < 5:
                    continue
                center = tuple(original[y, x])
                same = np.all(opaque == original[y, x], axis=1).sum()
                if same > 2:
                    continue
                colors, counts = np.unique(opaque, axis=0, return_counts=True)
                dominant = colors[counts.argmax()]
                if tuple(dominant) != center and counts.max() >= 3:
                    arr[y, x] = dominant
    return Image.fromarray(arr, "RGBA")


def rgb_to_oklab(rgb: np.ndarray) -> np.ndarray:
    values = np.asarray(rgb, dtype=np.float32) / 255.0
    linear = np.where(values <= 0.04045, values / 12.92, ((values + 0.055) / 1.055) ** 2.4)
    r, g, b = linear[..., 0], linear[..., 1], linear[..., 2]
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_, m_, s_ = np.cbrt(l), np.cbrt(m), np.cbrt(s)
    return np.stack(
        [
            0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_,
        ],
        axis=-1,
    )


def lock_rgba_to_palette_oklab(image: Image.Image, palette: list[tuple[int, int, int]]) -> Image.Image:
    if not palette:
        raise ValueError("Palette must contain at least one RGB color")

    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    opaque = arr[:, :, 3] > 0
    if not opaque.any():
        return Image.fromarray(arr, "RGBA")

    palette_rgb = np.asarray(palette, dtype=np.uint8)
    palette_lab = rgb_to_oklab(palette_rgb.astype(np.float32))
    pixels_rgb = arr[:, :, :3][opaque]
    pixels_lab = rgb_to_oklab(pixels_rgb.astype(np.float32))
    mapped = np.empty_like(pixels_rgb)

    chunk_size = 4096
    for start in range(0, len(pixels_lab), chunk_size):
        chunk = pixels_lab[start : start + chunk_size]
        distances = ((chunk[:, None, :] - palette_lab[None, :, :]) ** 2).sum(axis=2)
        mapped[start : start + chunk_size] = palette_rgb[distances.argmin(axis=1)]

    arr[:, :, :3][opaque] = mapped
    return Image.fromarray(arr, "RGBA")


def remove_small_alpha_components(image: Image.Image, min_pixels: int = 3) -> Image.Image:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    alpha = arr[:, :, 3] > 0
    h, w = alpha.shape
    seen = np.zeros((h, w), dtype=bool)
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
            if len(component) < min_pixels:
                for cx, cy in component:
                    arr[cy, cx, 3] = 0
    return Image.fromarray(arr, "RGBA")


def keep_largest_alpha_component(image: Image.Image) -> Image.Image:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    alpha = arr[:, :, 3] > 0
    h, w = alpha.shape
    seen = np.zeros((h, w), dtype=bool)
    neighbors = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
    largest: list[tuple[int, int]] = []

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
            if len(component) > len(largest):
                largest = component

    if not largest:
        return Image.fromarray(arr, "RGBA")

    keep = np.zeros((h, w), dtype=bool)
    for x, y in largest:
        keep[y, x] = True
    arr[~keep, 3] = 0
    return Image.fromarray(arr, "RGBA")


def keep_alpha_components_at_least(image: Image.Image, min_pixels: int) -> Image.Image:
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
            if len(component) >= min_pixels:
                for cx, cy in component:
                    keep[cy, cx] = True

    arr[~keep, 3] = 0
    return Image.fromarray(arr, "RGBA")


def palette_from_rgba(image: Image.Image, colors: int) -> list[tuple[int, int, int]]:
    quantized = quantize_rgba(image, colors=colors)
    arr = np.asarray(quantized.convert("RGBA"))
    opaque = arr[arr[:, :, 3] > 0]
    if len(opaque) == 0:
        return [(0, 0, 0)]
    rgb, counts = np.unique(opaque[:, :3], axis=0, return_counts=True)
    order = np.argsort(-counts)
    return [tuple(int(v) for v in rgb[i]) for i in order[:colors]]


def remove_pale_edge_fringes(image: Image.Image) -> Image.Image:
    arr = np.array(image.convert("RGBA"), dtype=np.uint8)
    alpha = arr[:, :, 3] > 0
    h, w = alpha.shape
    rgb = arr[:, :, :3].astype(np.int16)
    maxc = rgb.max(axis=2)
    minc = rgb.min(axis=2)
    saturation = maxc - minc
    mean = rgb.mean(axis=2)

    padded = np.pad(alpha, 1, mode="constant", constant_values=False)
    neighbor_count = np.zeros_like(alpha, dtype=np.uint8)
    for dy in range(3):
        for dx in range(3):
            if dx == 1 and dy == 1:
                continue
            neighbor_count += padded[dy : dy + h, dx : dx + w]
    edge = alpha & (neighbor_count < 8)
    pale_fringe = edge & (mean > 196) & (saturation < 55)
    arr[pale_fringe, 3] = 0
    return Image.fromarray(arr, "RGBA")


def translated_draft(source: Image.Image, mask: Image.Image) -> Image.Image:
    fitted = paste_fit(source, mask, TARGET_SIZE, Image.Resampling.LANCZOS)
    sharpened_rgb = fitted.convert("RGB").filter(
        ImageFilter.UnsharpMask(radius=0.8, percent=140, threshold=4)
    )
    sharpened = Image.merge("RGBA", (*sharpened_rgb.split(), fitted.getchannel("A")))
    quantized = quantize_rgba(sharpened, colors=48)
    return cleanup_isolated_pixels(quantized, passes=1)


def translated_draft_v2(source: Image.Image, mask: Image.Image, colors: int) -> Image.Image:
    fitted = paste_fit(source, mask, TARGET_SIZE, Image.Resampling.LANCZOS)
    fitted = remove_pale_edge_fringes(fitted)
    sharpened_rgb = fitted.convert("RGB").filter(
        ImageFilter.UnsharpMask(radius=0.7, percent=170, threshold=3)
    )
    sharpened = Image.merge("RGBA", (*sharpened_rgb.split(), fitted.getchannel("A")))
    palette = palette_from_rgba(sharpened, colors=colors)
    locked = lock_rgba_to_palette_oklab(sharpened, palette)
    cleaned = cleanup_isolated_pixels(locked, passes=1)
    return remove_small_alpha_components(cleaned, min_pixels=3)


def flatten_on_white(image: Image.Image) -> Image.Image:
    if image.mode == "RGBA":
        base = Image.new("RGB", image.size, (255, 255, 255))
        base.paste(image, mask=image.getchannel("A"))
        return base
    return image.convert("RGB")


def color_count(image: Image.Image) -> int:
    if image.mode == "RGBA":
        arr = np.asarray(image)
        opaque = arr[arr[:, :, 3] > 0]
        if len(opaque) == 0:
            return 0
        return int(len(np.unique(opaque[:, :3], axis=0)))
    return int(len(image.convert("RGB").getcolors(maxcolors=1_000_000) or []))


def opaque_bbox(image: Image.Image) -> tuple[int, int, int, int] | None:
    if image.mode != "RGBA":
        return image.convert("RGBA").getchannel("A").getbbox()
    return image.getchannel("A").getbbox()


def draw_grid(draw: ImageDraw.ImageDraw, rect: tuple[int, int, int, int]) -> None:
    left, top, right, bottom = rect
    for x in range(left, right + 1, GRID):
        draw.line([(x, top), (x, bottom)], fill=(184, 163, 70, 80), width=1)
    for y in range(top, bottom + 1, GRID):
        draw.line([(left, y), (right, y)], fill=(184, 163, 70, 80), width=1)


def label(draw: ImageDraw.ImageDraw, text: str, xy: tuple[int, int], size: int = 14) -> None:
    draw.text(xy, text, font=load_font(size), fill=(228, 224, 205))


def make_comparison_sheet(
    source: Image.Image,
    nearest: Image.Image,
    lanczos: Image.Image,
    draft: Image.Image,
    out_path: Path,
) -> None:
    canvas = Image.new("RGB", (1320, 760), (16, 18, 19))
    draw = ImageDraw.Draw(canvas, "RGBA")
    label(draw, "World Tree Pixel Translator V3 - experimental translated draft, not final art", (24, 20), 20)
    label(draw, "Purpose: compare ordinary resize against mask/quantize/cleanup translation.", (24, 48), 13)

    source_preview = source.copy()
    source_preview.thumbnail((280, 470), Image.Resampling.LANCZOS)
    canvas.paste(flatten_on_white(source_preview), (32, 102))
    label(draw, "model source", (32, 76), 14)
    label(draw, f"{source.width}x{source.height}, reference only", (32, 592), 12)

    panels = [
        ("nearest baseline", nearest.convert("RGBA"), "ordinary resize; jagged/no alpha"),
        ("lanczos baseline", lanczos.convert("RGBA"), "ordinary resize; soft/dirty edge"),
        ("translated draft", draft, "masked, quantized, cleaned"),
    ]
    x = 350
    for title, image, note in panels:
        checker = make_checker((TARGET_SIZE[0] * 4, TARGET_SIZE[1] * 4), 16)
        preview = image.resize((TARGET_SIZE[0] * 4, TARGET_SIZE[1] * 4), Image.Resampling.NEAREST)
        checker.paste(preview, (0, 0), preview if preview.mode == "RGBA" else None)
        canvas.paste(checker, (x, 102))
        draw.rectangle([x, 102, x + TARGET_SIZE[0] * 4, 102 + TARGET_SIZE[1] * 4], outline=(111, 103, 58), width=2)
        label(draw, title, (x, 76), 14)
        label(draw, note, (x, 102 + TARGET_SIZE[1] * 4 + 12), 12)
        label(draw, f"colors: {color_count(image)}", (x, 102 + TARGET_SIZE[1] * 4 + 32), 12)
        x += 260

    label(
        draw,
        "Verdict note: output may guide a native redraw, but it is not acceptable final runtime art.",
        (24, 718),
        14,
    )
    canvas.save(out_path)


def make_v2_palette_sheet(
    source: Image.Image,
    v1_draft: Image.Image,
    variants: dict[int, Image.Image],
    out_path: Path,
    mask_source: str,
) -> None:
    canvas = Image.new("RGB", (1460, 720), (16, 18, 19))
    draw = ImageDraw.Draw(canvas, "RGBA")
    label(draw, "World Tree Pixel Translator V3 palette-lock comparison - experimental, not final art", (24, 20), 20)
    label(draw, f"V3 first removes transparent background when alpha exists; mask source: {mask_source}.", (24, 48), 13)

    source_preview = source.copy()
    source_preview.thumbnail((240, 430), Image.Resampling.LANCZOS)
    canvas.paste(flatten_on_white(source_preview), (32, 98))
    label(draw, "model source", (32, 76), 14)
    label(draw, f"{source.width}x{source.height}", (32, 542), 12)

    panels: list[tuple[str, Image.Image, str]] = [
        ("V1 draft", v1_draft, f"{color_count(v1_draft)} colors"),
    ]
    panels.extend(
        (f"V3 {colors} colors", variants[colors], f"{color_count(variants[colors])} locked colors")
        for colors in V2_PALETTE_SIZES
    )

    x = 300
    preview_size = (TARGET_SIZE[0] * 3, TARGET_SIZE[1] * 3)
    for title, image, note in panels:
        checker = make_checker(preview_size, 12)
        preview = image.resize(preview_size, Image.Resampling.NEAREST)
        checker.paste(preview, (0, 0), preview if preview.mode == "RGBA" else None)
        canvas.paste(checker, (x, 98))
        draw.rectangle([x, 98, x + preview_size[0], 98 + preview_size[1]], outline=(111, 103, 58), width=2)
        label(draw, title, (x, 76), 14)
        label(draw, note, (x, 98 + preview_size[1] + 12), 12)
        bbox = opaque_bbox(image)
        label(draw, f"bbox: {bbox}", (x, 98 + preview_size[1] + 32), 12)
        x += 285

    label(draw, "Best use: choose a draft for redraw guidance. Do not ship any of these as runtime art.", (24, 680), 14)
    canvas.save(out_path)


def make_scale_validation(draft: Image.Image, player_path: Path, out_path: Path) -> None:
    canvas = Image.new("RGB", (1024, 576), (21, 24, 24))
    draw = ImageDraw.Draw(canvas, "RGBA")

    for y in range(0, 576, GRID):
        for x in range(0, 1024, GRID):
            fill = (31, 39, 32) if (x // GRID + y // GRID) % 2 else (27, 34, 30)
            draw.rectangle([x, y, x + GRID - 1, y + GRID - 1], fill=fill)
    draw_grid(draw, (0, 0, 1024, 576))

    label(draw, "Experimental translated draft scale check - not final art", (24, 20), 20)
    label(draw, "96x160 door target, 64x96 player, 32x32 logic grid, 2x1 footprint guide.", (24, 48), 13)

    player = Image.open(player_path).convert("RGBA") if player_path.is_file() else None
    ground_y = 392
    door_x = 432
    door_y = ground_y - draft.height
    canvas.paste(draft, (door_x, door_y), draft)

    draw.rectangle([door_x, door_y, door_x + 95, door_y + 159], outline=(245, 190, 75, 220), width=2)
    draw.rectangle([door_x + 16, ground_y - 32, door_x + 80, ground_y], outline=(99, 207, 219, 220), width=2)
    draw.line([(door_x + 48, door_y), (door_x + 48, ground_y + 20)], fill=(245, 190, 75, 110), width=1)
    label(draw, "96x160 translated draft", (door_x - 24, door_y - 28), 13)
    label(draw, "2x1 footprint guide", (door_x + 6, ground_y + 8), 12)

    if player is not None:
        px = door_x + 160
        py = ground_y - player.height
        canvas.paste(player, (px, py), player)
        draw.rectangle([px, py, px + player.width - 1, py + player.height - 1], outline=(125, 221, 231, 220), width=1)
        label(draw, "64x96 player", (px - 2, ground_y + 8), 12)

        px2 = door_x - 128
        py2 = ground_y - player.height
        canvas.paste(player, (px2, py2), player)
        label(draw, "threshold read", (px2 - 10, ground_y + 8), 12)

    label(
        draw,
        "Use this sheet only to judge proportion/readability. The door image remains an algorithmic draft.",
        (24, 532),
        13,
    )
    canvas.save(out_path)


def write_stats(
    out_dir: Path,
    original_source: Image.Image,
    source: Image.Image,
    mask_source: str,
    nearest: Image.Image,
    lanczos: Image.Image,
    draft: Image.Image,
    variants: dict[int, Image.Image] | None = None,
) -> None:
    bbox = opaque_bbox(draft)
    alpha = draft.getchannel("A")
    opaque_pixels = int((np.asarray(alpha) > 0).sum())
    stat = ImageStat.Stat(flatten_on_white(draft))
    payload = {
        "status": "experimental translated draft / not final art",
        "original_source_size": original_source.size,
        "normalized_source_size": source.size,
        "mask_source": mask_source,
        "target_size": TARGET_SIZE,
        "ordinary_nearest_colors": color_count(nearest),
        "ordinary_lanczos_colors": color_count(lanczos),
        "translated_draft_colors": color_count(draft),
        "translated_draft_opaque_bbox": bbox,
        "translated_draft_opaque_pixels": opaque_pixels,
        "translated_draft_rgb_mean_on_white": [round(v, 2) for v in stat.mean],
    }
    if variants:
        payload["v3_palette_variants"] = {
            str(colors): {
                "colors": color_count(image),
                "opaque_bbox": opaque_bbox(image),
                "opaque_pixels": int((np.asarray(image.getchannel("A")) > 0).sum()),
            }
            for colors, image in variants.items()
        }
    (out_dir / "translator_stats.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")


def run(source_path: Path, player_path: Path, out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    original_source = Image.open(source_path)
    source, mask, mask_source = prepare_source_and_mask(original_source)

    nearest = source.resize(TARGET_SIZE, Image.Resampling.NEAREST)
    lanczos = source.resize(TARGET_SIZE, Image.Resampling.LANCZOS)
    draft = translated_draft(source, mask)
    v2_variants = {colors: translated_draft_v2(source, mask, colors) for colors in V2_PALETTE_SIZES}
    selected_v2 = v2_variants[48]

    mask_preview = Image.new("RGB", source.size, (255, 255, 255))
    mask_preview.paste((48, 52, 55), mask=mask)
    mask_preview.thumbnail((420, 700), Image.Resampling.LANCZOS)

    nearest.save(out_dir / "ordinary_resize_nearest_96x160_baseline.png")
    lanczos.save(out_dir / "ordinary_resize_lanczos_96x160_baseline.png")
    mask_preview.save(out_dir / "foreground_mask_preview_experimental.png")
    draft.save(out_dir / "world_tree_door_96x160_translated_draft_v1_reference_experimental_not_final.png")
    for colors, image in v2_variants.items():
        image.save(out_dir / f"world_tree_door_96x160_translated_draft_v3_palette_{colors}_experimental_not_final.png")

    checker = make_checker(TARGET_SIZE, 8)
    checker.paste(selected_v2, (0, 0), selected_v2)
    checker.save(out_dir / "world_tree_door_96x160_translated_draft_on_checker.png")

    selected_v2.resize((TARGET_SIZE[0] * PREVIEW_SCALE, TARGET_SIZE[1] * PREVIEW_SCALE), Image.Resampling.NEAREST).save(
        out_dir / "world_tree_door_96x160_translated_draft_v3_palette_48_4x_nearest_preview.png"
    )
    for colors, image in v2_variants.items():
        image.resize((TARGET_SIZE[0] * PREVIEW_SCALE, TARGET_SIZE[1] * PREVIEW_SCALE), Image.Resampling.NEAREST).save(
            out_dir / f"world_tree_door_96x160_translated_draft_v3_palette_{colors}_4x_nearest_preview.png"
        )
    make_comparison_sheet(source, nearest, lanczos, selected_v2, out_dir / "translator_comparison_sheet.png")
    make_v2_palette_sheet(source, draft, v2_variants, out_dir / "translator_v3_palette_comparison_sheet.png", mask_source)
    make_scale_validation(selected_v2, player_path, out_dir / "translated_draft_player_grid_scale_validation.png")
    write_stats(out_dir, original_source, source, mask_source, nearest, lanczos, selected_v2, v2_variants)

    print(f"World Tree Pixel Translator V3 outputs written to: {out_dir}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Experimental World Tree AI-source pixel translator.")
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--player", type=Path, default=DEFAULT_PLAYER)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT_V3)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    run(args.source, args.player, args.out)


if __name__ == "__main__":
    main()
