from pathlib import Path
from PIL import Image, ImageDraw
import json
import shutil


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "validation" / "world_tree_10x8_layered_style_v2" / "root_wall_combo_v1"
MASKS = OUT / "masks"
MODULES = OUT / "modules"
REFS = OUT / "reference"

TILE = 32
W = 6 * TILE
H = 4 * TILE

COLORS = {
    "transparent": (0, 0, 0, 0),
    "bg": (20, 23, 18, 255),
    "moss": (41, 51, 27, 255),
    "moss_edge": (82, 96, 40, 235),
    "root_shadow": (39, 24, 16, 255),
    "root_mid": (85, 55, 32, 255),
    "root_high": (145, 92, 45, 255),
    "cyan": (33, 188, 197, 235),
    "cyan_dim": (18, 90, 100, 180),
    "decal": (127, 141, 45, 240),
    "stone": (91, 78, 58, 255),
    "footprint": (238, 220, 168, 255),
    "pivot": (220, 62, 55, 255),
    "shadow": (5, 7, 5, 145),
    "grid": (190, 150, 76, 115),
    "white": (232, 224, 196, 255),
}


def rect_tiles(x, y, w, h):
    return (x * TILE, y * TILE, (x + w) * TILE, (y + h) * TILE)


def draw_grid(draw, width, height, step=TILE):
    for x in range(0, width + 1, step):
        draw.line((x, 0, x, height), fill=COLORS["grid"])
    for y in range(0, height + 1, step):
        draw.line((0, y, width, y), fill=COLORS["grid"])


def save_preview(img, path, scale=4):
    preview = img.resize((img.width * scale, img.height * scale), Image.Resampling.NEAREST)
    d = ImageDraw.Draw(preview)
    draw_grid(d, preview.width, preview.height, TILE * scale)
    preview.save(path)


def make_mask(name, rects=None, ellipses=None, size=(W, H)):
    img = Image.new("L", size, 0)
    d = ImageDraw.Draw(img)
    for rect in rects or []:
        d.rectangle(rect, fill=255)
    for ellipse in ellipses or []:
        d.ellipse(ellipse, fill=255)
    img.save(MASKS / f"{name}.png")
    return img


def make_combo_layout():
    img = Image.new("RGBA", (W, H), COLORS["bg"])
    d = ImageDraw.Draw(img)

    # Quiet moss base.
    d.rectangle(rect_tiles(0, 0, 6, 4), fill=COLORS["moss"])

    # Tall root wall visual bounds. It occupies visual height, but only the bottom row is footprint.
    d.rectangle((0, 0, 95, 127), fill=COLORS["root_shadow"])
    d.rectangle((6, 6, 88, 108), outline=COLORS["root_mid"], width=3)
    d.line((18, 0, 30, 60, 22, 126), fill=COLORS["root_mid"], width=4)
    d.line((49, 0, 44, 48, 53, 124), fill=COLORS["root_high"], width=3)
    d.line((75, 8, 63, 62, 78, 126), fill=COLORS["root_mid"], width=4)

    # Moss edge where wall meets walkable ground.
    d.rectangle(rect_tiles(0, 3, 6, 1), fill=COLORS["moss_edge"])
    for x in [8, 18, 33, 51, 69, 84, 106, 129, 151, 170]:
        d.rectangle((x, 91, x + 4, 97), fill=COLORS["decal"])

    # Stone/mud contact on right side to test terrain blending.
    d.rectangle(rect_tiles(3, 2, 3, 1), fill=COLORS["stone"])
    d.rectangle((100, 68, 180, 73), fill=COLORS["shadow"])

    # Cyan life glow embedded in root wall.
    d.ellipse((38, 42, 58, 62), outline=COLORS["cyan"], width=2)
    d.ellipse((44, 48, 52, 56), fill=COLORS["cyan"])
    d.ellipse((20, 78, 34, 94), fill=COLORS["cyan_dim"])
    d.ellipse((24, 82, 30, 90), fill=COLORS["cyan"])

    # Decal anchors, not final art.
    for cx, cy in [(126, 38), (150, 96), (175, 62), (118, 111)]:
        d.ellipse((cx - 5, cy - 5, cx + 5, cy + 5), fill=COLORS["decal"])

    # Footprint/pivot/contact shadow for gameplay integration.
    d.rectangle(rect_tiles(0, 3, 3, 1), outline=COLORS["footprint"], width=1)
    d.line((48 - 5, 127, 48 + 5, 127), fill=COLORS["pivot"])
    d.line((48, 127 - 5, 48, 127), fill=COLORS["pivot"])
    d.ellipse((18, 108, 78, 126), fill=COLORS["shadow"])

    img.save(OUT / "root_wall_combo_layout_192x128.png")
    save_preview(img, OUT / "root_wall_combo_layout_grid_4x.png")


def make_modules():
    # Blank native modules for the future real art pass.
    root = Image.new("RGBA", (96, 128), COLORS["transparent"])
    d = ImageDraw.Draw(root)
    d.rectangle((0, 0, 95, 127), outline=COLORS["root_mid"], width=1)
    d.rectangle((0, 96, 95, 127), outline=COLORS["footprint"], width=1)
    d.line((48 - 5, 127, 48 + 5, 127), fill=COLORS["pivot"])
    d.line((48, 122, 48, 127), fill=COLORS["pivot"])
    draw_grid(d, 96, 128)
    root.save(MODULES / "root_wall_96x128_native_template.png")
    root.resize((384, 512), Image.Resampling.NEAREST).save(MODULES / "root_wall_96x128_native_template_4x.png")

    edge = Image.new("RGBA", (192, 32), COLORS["transparent"])
    d = ImageDraw.Draw(edge)
    d.rectangle((0, 0, 191, 31), outline=COLORS["moss_edge"], width=1)
    d.rectangle((0, 0, 191, 6), fill=COLORS["shadow"])
    draw_grid(d, 192, 32)
    edge.save(MODULES / "moss_contact_edge_strip_192x32_template.png")
    edge.resize((768, 128), Image.Resampling.NEAREST).save(MODULES / "moss_contact_edge_strip_192x32_template_4x.png")

    glow = Image.new("RGBA", (32, 32), COLORS["transparent"])
    d = ImageDraw.Draw(glow)
    d.ellipse((5, 5, 27, 27), outline=COLORS["cyan_dim"], width=1)
    d.ellipse((13, 13, 19, 19), fill=COLORS["cyan"])
    d.rectangle((0, 0, 31, 31), outline=COLORS["white"], width=1)
    glow.save(MODULES / "cyan_life_glow_32x32_template.png")
    glow.resize((128, 128), Image.Resampling.NEAREST).save(MODULES / "cyan_life_glow_32x32_template_4x.png")

    decal = Image.new("RGBA", (16, 16), COLORS["transparent"])
    d = ImageDraw.Draw(decal)
    d.rectangle((0, 0, 15, 15), outline=COLORS["white"], width=1)
    d.polygon([(5, 9), (8, 3), (11, 9), (8, 12)], fill=COLORS["decal"])
    decal.save(MODULES / "leaf_cluster_decal_16x16_template.png")
    decal.resize((64, 64), Image.Resampling.NEAREST).save(MODULES / "leaf_cluster_decal_16x16_template_4x.png")


def make_masks():
    make_mask("mask_root_wall_visual_96x128", [rect_tiles(0, 0, 3, 4)])
    make_mask("mask_root_wall_footprint_96x32", [rect_tiles(0, 3, 3, 1)])
    make_mask("mask_moss_base_192x128", [rect_tiles(0, 0, 6, 4)])
    make_mask("mask_moss_contact_edge_192x32", [rect_tiles(0, 3, 6, 1)])
    make_mask("mask_stone_contact", [rect_tiles(3, 2, 3, 1)])
    make_mask("mask_cyan_life_glow", ellipses=[(38, 42, 58, 62), (20, 78, 34, 94)])
    make_mask("mask_decal_budget", ellipses=[(121, 33, 131, 43), (145, 91, 155, 101), (170, 57, 180, 67), (113, 106, 123, 116)])
    make_mask("mask_contact_shadow", ellipses=[(18, 108, 78, 126)])


def copy_reference_samples():
    sources = [
        ROOT / "assets" / "validation" / "world_tree_10x8_orthographic_art_pass_v1" / "palette_and_material_refs" / "root_bark_glow_96x64.png",
        ROOT / "assets" / "validation" / "world_tree_10x8_orthographic_art_pass_v1" / "palette_and_material_refs" / "stone_moss_transition_96x64.png",
        ROOT / "assets" / "validation" / "world_tree_10x8_orthographic_art_pass_v1" / "palette_and_material_refs" / "moss_quiet_64.png",
        ROOT / "assets" / "validation" / "world_tree_10x8_orthographic_art_pass_v1" / "palette_and_material_refs" / "cyan_device_water_96x64.png",
    ]
    copied = []
    for src in sources:
        if src.exists():
            dst = REFS / src.name
            shutil.copy2(src, dst)
            copied.append(dst)

    if copied:
        widths = [Image.open(p).width for p in copied]
        heights = [Image.open(p).height for p in copied]
        sheet = Image.new("RGBA", (sum(widths), max(heights)), (0, 0, 0, 255))
        x = 0
        for p in copied:
            im = Image.open(p).convert("RGBA")
            sheet.alpha_composite(im, (x, 0))
            x += im.width
        sheet.save(REFS / "root_wall_combo_reference_contact.png")
        sheet.resize((sheet.width * 3, sheet.height * 3), Image.Resampling.NEAREST).save(
            REFS / "root_wall_combo_reference_contact_3x.png"
        )


def make_manifest():
    manifest = {
        "status": "workbench_not_final_art",
        "combo_canvas_px": [192, 128],
        "grid_cells": [6, 4],
        "base_cell_px": [32, 32],
        "primary_module_px": [96, 128],
        "primary_module_footprint_px": [96, 32],
        "view": "orthographic_top_down_square_grid",
        "purpose": "first layered combo test for concept-art quality capacity",
        "contains_final_art": False,
        "no_downscale_final_art": True,
        "next_required_action": "native hand-painted pixel art pass over the workbench templates",
    }
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")


def main():
    for path in [OUT, MASKS, MODULES, REFS]:
        path.mkdir(parents=True, exist_ok=True)
    make_combo_layout()
    make_modules()
    make_masks()
    copy_reference_samples()
    make_manifest()


if __name__ == "__main__":
    main()
