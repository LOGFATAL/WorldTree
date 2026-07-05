from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "validation" / "world_tree_door_player_scale_v1"
CONCEPT = (
    ROOT
    / "assets"
    / "vertical_slice"
    / "treehouse_slice_v2_art"
    / "treehouse_vertical_slice_art_target_v2.png"
)
PLAYER = (
    ROOT
    / "assets"
    / "characters"
    / "player_sapling_v2_map_readable"
    / "player_sapling_v2_64x96.png"
)
MOSS = (
    ROOT
    / "assets"
    / "tiles"
    / "world_tree_moss_32"
    / "model_generations"
    / "world_tree_moss_fill_model_source_v1_crop512_center_clean.png"
)

DOOR_LEAF = (326, 283, 391, 413)
DOOR_FRAME = (304, 248, 424, 424)
DOOR_CONTEXT = (188, 156, 548, 520)


def load_font(size: int) -> ImageFont.ImageFont:
    for name in ("arial.ttf", "segoeui.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def paste_centered(base: Image.Image, sprite: Image.Image, foot: tuple[int, int]) -> None:
    x = foot[0] - sprite.width // 2
    y = foot[1] - sprite.height
    base.paste(sprite, (x, y), sprite)


def draw_grid(draw: ImageDraw.ImageDraw, origin: tuple[int, int], size: tuple[int, int]) -> None:
    ox, oy = origin
    width, height = size
    for x in range(ox, ox + width + 1, 32):
        draw.line([(x, oy), (x, oy + height)], fill=(172, 151, 23, 90), width=1)
    for y in range(oy, oy + height + 1, 32):
        draw.line([(ox, y), (ox + width, y)], fill=(172, 151, 23, 90), width=1)


def draw_label(
    draw: ImageDraw.ImageDraw,
    text: str,
    xy: tuple[int, int],
    font: ImageFont.ImageFont,
    fill=(230, 226, 204),
) -> None:
    draw.text(xy, text, font=font, fill=fill)


def build_comparison(
    door_ref: Image.Image,
    player: Image.Image,
    moss: Image.Image,
) -> Image.Image:
    canvas = Image.new("RGB", (1024, 576), (16, 19, 21))
    draw = ImageDraw.Draw(canvas, "RGBA")
    title = load_font(19)
    label = load_font(13)
    small = load_font(11)

    draw_label(draw, "World Tree door/player scale validation", (24, 24), title)
    draw_label(
        draw,
        "Concept crop is reference-only. Player is current native 64x96.",
        (24, 50),
        label,
        (190, 198, 176),
    )

    panel_y = 96
    panel_w = 224
    panel_h = 384
    panels = [
        ("Measured concept door", "native crop 120x176", (304, 248, 424, 424)),
        ("Candidate A", "64x128 door envelope", (0, 0, 64, 128)),
        ("Candidate B", "80x144 door envelope", (0, 0, 80, 144)),
        ("Candidate C", "96x160 door envelope", (0, 0, 96, 160)),
    ]
    x0 = 32
    gap = 24
    for i, (heading, sub, bounds) in enumerate(panels):
        px = x0 + i * (panel_w + gap)
        draw.rectangle([px, panel_y, px + panel_w, panel_y + panel_h], fill=(24, 28, 30, 255))
        draw_grid(draw, (px, panel_y), (panel_w, panel_h))
        draw.rectangle([px, panel_y, px + panel_w, panel_y + panel_h], outline=(108, 98, 39, 220), width=2)
        draw_label(draw, heading, (px, panel_y - 36), label)
        draw_label(draw, sub, (px, panel_y - 18), small, (178, 188, 166))

        ground_y = panel_y + 300
        moss_crop = moss.crop((0, 0, panel_w, 96))
        canvas.paste(moss_crop, (px, ground_y))
        draw.rectangle([px, ground_y, px + panel_w, ground_y + 96], outline=(44, 48, 32, 120), width=1)
        draw.line([(px, ground_y), (px + panel_w, ground_y)], fill=(52, 33, 18, 210), width=3)

        center_x = px + panel_w // 2
        if i == 0:
            door_x = center_x - door_ref.width // 2
            door_y = ground_y - door_ref.height + 8
            canvas.paste(door_ref, (door_x, door_y))
            draw.rectangle(
                [door_x, door_y, door_x + door_ref.width, door_y + door_ref.height],
                outline=(246, 87, 76, 230),
                width=2,
            )
            draw.rectangle(
                [
                    door_x + DOOR_LEAF[0] - DOOR_FRAME[0],
                    door_y + DOOR_LEAF[1] - DOOR_FRAME[1],
                    door_x + DOOR_LEAF[2] - DOOR_FRAME[0],
                    door_y + DOOR_LEAF[3] - DOOR_FRAME[1],
                ],
                outline=(255, 212, 86, 230),
                width=1,
            )
        else:
            width = bounds[2]
            height = bounds[3]
            left = center_x - width // 2
            top = ground_y - height
            draw.rectangle([left, top, left + width, ground_y], fill=(72, 43, 23, 180))
            draw.rectangle([left, top, left + width, ground_y], outline=(236, 177, 76, 255), width=3)
            opening_w = 40 if width >= 80 else 34
            opening_h = int(height * 0.76)
            oleft = center_x - opening_w // 2
            otop = ground_y - opening_h
            draw.rectangle([oleft, otop, oleft + opening_w, ground_y], fill=(18, 13, 11, 220))
            draw.rectangle([oleft, otop, oleft + opening_w, ground_y], outline=(96, 62, 35, 230), width=2)

        foot = (px + panel_w // 2 + 58, ground_y + 2)
        paste_centered(canvas, player, foot)
        draw.rectangle([foot[0] - 12, foot[1] - 6, foot[0] + 12, foot[1] + 6], outline=(113, 207, 218, 230), width=1)
        draw_label(draw, "64x96", (foot[0] - 18, foot[1] + 12), small, (128, 220, 230))

    draw_label(
        draw,
        "Recommendation target to judge: 80x144 or 96x160 visual door; 2x1 cell footprint; 32-40px opening.",
        (24, 530),
        label,
        (230, 214, 150),
    )
    return canvas


def build_ingame_preview(
    context: Image.Image,
    player: Image.Image,
    moss: Image.Image,
) -> Image.Image:
    canvas = Image.new("RGB", (1024, 576), (14, 16, 18))
    draw = ImageDraw.Draw(canvas, "RGBA")
    title = load_font(18)
    label = load_font(13)
    small = load_font(11)

    # Moss ground diagnostic, not final art.
    for y in range(0, 576, moss.height):
        for x in range(0, 1024, moss.width):
            canvas.paste(moss.crop((0, 0, min(moss.width, 1024 - x), min(moss.height, 576 - y))), (x, y))
    draw.rectangle([0, 0, 1024, 576], fill=(0, 0, 0, 80))
    draw_grid(draw, (0, 0), (1024, 576))

    context_x = 320
    context_y = 84
    canvas.paste(context, (context_x, context_y))
    draw.rectangle(
        [context_x, context_y, context_x + context.width, context_y + context.height],
        outline=(245, 82, 73, 230),
        width=2,
    )

    # Place player near the measured threshold line, using concept coordinates translated into the context crop.
    threshold_y = context_y + (DOOR_LEAF[3] - DOOR_CONTEXT[1])
    door_center_x = context_x + ((DOOR_LEAF[0] + DOOR_LEAF[2]) // 2 - DOOR_CONTEXT[0])
    paste_centered(canvas, player, (door_center_x + 72, threshold_y + 2))
    draw.rectangle(
        [door_center_x - 40, threshold_y - 130, door_center_x + 40, threshold_y + 10],
        outline=(255, 210, 82, 210),
        width=2,
    )
    draw.line([(context_x, threshold_y), (context_x + context.width, threshold_y)], fill=(255, 210, 82, 180), width=1)

    draw.rectangle([16, 16, 438, 104], fill=(12, 14, 16, 210))
    draw_label(draw, "Door + player scale slice", (24, 38), title)
    draw_label(draw, "Reference-only concept crop over 32px grid", (24, 64), label, (190, 198, 176))
    draw_label(draw, "Judge proportion only; do not use crop as production art", (24, 84), small, (165, 174, 154))
    draw_label(draw, "measured door zone", (door_center_x - 42, threshold_y - 144), small, (255, 210, 82))
    return canvas


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    concept = Image.open(CONCEPT).convert("RGB")
    player = Image.open(PLAYER).convert("RGBA")
    moss = Image.open(MOSS).convert("RGB")

    door_ref = concept.crop(DOOR_FRAME)
    context = concept.crop(DOOR_CONTEXT)
    door_ref.save(OUT / "door_reference_native_crop.png")
    context.save(OUT / "door_context_native_crop.png")

    comparison = build_comparison(door_ref, player, moss)
    comparison.save(OUT / "door_player_scale_comparison.png")

    ingame = build_ingame_preview(context, player, moss)
    ingame.save(OUT / "door_player_scale_ingame_preview.png")

    readme = f"""# Door Player Scale Validation V1

Status: scale validation only. All concept-image crops in this folder are reference-only and must not be used as production art.

## Source

- Concept source: `{CONCEPT.relative_to(ROOT).as_posix()}`
- Player source: `{PLAYER.relative_to(ROOT).as_posix()}`
- Moss diagnostic fill: `{MOSS.relative_to(ROOT).as_posix()}`

## Measurements

- Source concept size: `{concept.width}x{concept.height}`
- Door leaf bounds: `{DOOR_LEAF}` -> `{DOOR_LEAF[2] - DOOR_LEAF[0]}x{DOOR_LEAF[3] - DOOR_LEAF[1]}`
- Door/frame reference crop: `{DOOR_FRAME}` -> `{DOOR_FRAME[2] - DOOR_FRAME[0]}x{DOOR_FRAME[3] - DOOR_FRAME[1]}`
- Current player: `64x96`
- Base logical grid: `32x32`

## Verdict

The concept door reads larger than the current player, which is correct. A production door should not be squeezed into one `32x32` cell.

Recommended production door target:

- visual bounds: `80x144` as the first practical target
- upper allowance: `96x160` if the arch, lantern trim, or bark frame need more detail
- logical footprint: `2x1` cells for placement
- opening: about `32-40px` wide
- pivot: bottom center of the threshold/contact line

The current `64x96` player remains valid. Enlarging the player is not required for this scale relationship.

## Files

- `door_reference_native_crop.png`: no-scaling measured concept door crop, reference-only
- `door_context_native_crop.png`: no-scaling concept context crop, reference-only
- `door_player_scale_comparison.png`: size candidate comparison on a `32x32` grid
- `door_player_scale_ingame_preview.png`: in-game proportion preview using current player

## Next Step

After user review, produce one native production door asset at `80x144` or `96x160`. Do not build the whole treehouse before this door scale is accepted.
"""
    (OUT / "README.md").write_text(readme, encoding="utf-8")

    print(OUT)


if __name__ == "__main__":
    main()
