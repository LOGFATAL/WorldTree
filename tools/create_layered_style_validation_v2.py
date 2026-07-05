from pathlib import Path
from PIL import Image, ImageDraw
import json


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "validation" / "world_tree_10x8_layered_style_v2"
MASKS = OUT / "masks"
MODULES = OUT / "modules"

TILE = 32
W = 10 * TILE
H = 8 * TILE

COLORS = {
    "bg": (18, 21, 17, 255),
    "base": (42, 50, 26, 255),
    "edge": (84, 94, 39, 230),
    "stone": (92, 82, 62, 255),
    "mud": (63, 48, 30, 255),
    "water": (18, 80, 92, 235),
    "corrupt": (70, 28, 103, 235),
    "root": (74, 48, 29, 255),
    "module": (143, 95, 45, 210),
    "decal": (130, 145, 46, 230),
    "cyan": (36, 180, 190, 230),
    "amber": (230, 158, 52, 220),
    "shadow": (6, 8, 7, 150),
    "grid": (185, 150, 75, 105),
    "white": (235, 226, 188, 255),
    "red": (198, 55, 51, 255),
    "quiet": (45, 66, 34, 255),
    "medium": (111, 100, 49, 255),
    "high": (181, 123, 43, 255),
}


def rect_from_tiles(x, y, w, h):
    return (x * TILE, y * TILE, (x + w) * TILE, (y + h) * TILE)


def draw_grid(draw, size=(W, H), step=TILE):
    for x in range(0, size[0] + 1, step):
        draw.line([(x, 0), (x, size[1])], fill=COLORS["grid"])
    for y in range(0, size[1] + 1, step):
        draw.line([(0, y), (size[0], y)], fill=COLORS["grid"])


def save_preview(img, path, scale=4, grid=True):
    preview = img.resize((img.width * scale, img.height * scale), Image.Resampling.NEAREST)
    if grid:
        d = ImageDraw.Draw(preview)
        draw_grid(d, preview.size, TILE * scale)
    preview.save(path)


def make_mask(rects, name):
    img = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(img)
    for rect in rects:
        d.rectangle(rect, fill=255)
    img.save(MASKS / f"{name}.png")
    return img


def draw_soft_rect(draw, rect, fill, outline=None, width=1):
    draw.rectangle(rect, fill=fill)
    if outline:
        for i in range(width):
            inset = (rect[0] + i, rect[1] + i, rect[2] - 1 - i, rect[3] - 1 - i)
            draw.rectangle(inset, outline=outline)


def make_layer_responsibility_map():
    img = Image.new("RGBA", (W, H), COLORS["bg"])
    d = ImageDraw.Draw(img)

    draw_soft_rect(d, rect_from_tiles(0, 0, 10, 8), COLORS["base"])

    stone_cells = [
        (3, 0), (4, 0), (5, 0),
        (3, 1), (4, 1), (5, 1), (6, 1),
        (2, 2), (3, 2), (4, 2), (5, 2),
        (2, 3), (3, 3), (4, 3),
        (1, 4), (2, 4), (3, 4), (4, 4),
        (2, 5), (3, 5), (4, 5), (5, 5),
        (3, 6), (4, 6), (5, 6),
        (4, 7), (5, 7),
    ]
    for x, y in stone_cells:
        draw_soft_rect(d, rect_from_tiles(x, y, 1, 1), COLORS["stone"])

    mud_cells = [(1, 2), (1, 3), (5, 3), (6, 4), (6, 5), (7, 5), (2, 6)]
    for x, y in mud_cells:
        draw_soft_rect(d, rect_from_tiles(x, y, 1, 1), COLORS["mud"])

    draw_soft_rect(d, rect_from_tiles(0, 5, 3, 3), COLORS["water"])
    draw_soft_rect(d, rect_from_tiles(8, 5, 2, 3), COLORS["corrupt"])

    root_rects = [rect_from_tiles(0, 0, 3, 3), rect_from_tiles(6, 0, 4, 2), rect_from_tiles(7, 2, 2, 3)]
    for rect in root_rects:
        draw_soft_rect(d, rect, COLORS["root"], COLORS["module"], 2)

    edge_rects = [
        rect_from_tiles(0, 4, 7, 1),
        rect_from_tiles(3, 2, 4, 1),
        rect_from_tiles(7, 4, 3, 1),
        rect_from_tiles(2, 5, 5, 1),
    ]
    for rect in edge_rects:
        draw_soft_rect(d, rect, COLORS["edge"])

    decal_points = [(6, 3), (5, 4), (7, 6), (1, 1), (1, 6), (8, 4), (4, 2)]
    for tx, ty in decal_points:
        cx = tx * TILE + 16
        cy = ty * TILE + 16
        d.ellipse((cx - 5, cy - 5, cx + 5, cy + 5), fill=COLORS["decal"])

    glow_points = [(1, 5, "cyan"), (5, 1, "cyan"), (7, 2, "cyan"), (6, 4, "amber"), (8, 6, "corrupt")]
    for tx, ty, key in glow_points:
        cx = tx * TILE + 16
        cy = ty * TILE + 16
        color = COLORS["cyan"] if key == "cyan" else COLORS["amber"] if key == "amber" else COLORS["corrupt"]
        d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), outline=color, width=2)
        d.ellipse((cx - 3, cy - 3, cx + 3, cy + 3), fill=color)

    player = rect_from_tiles(4, 5, 1, 1)
    d.rectangle(player, outline=COLORS["white"], width=1)
    d.ellipse((player[0] + 8, player[1] + 18, player[0] + 24, player[1] + 28), fill=COLORS["shadow"])

    img.save(OUT / "layer_responsibility_map_320x256.png")
    save_preview(img, OUT / "layer_responsibility_map_grid_4x.png", 4)


def make_density_budget():
    img = Image.new("RGBA", (W, H), COLORS["quiet"])
    d = ImageDraw.Draw(img)

    medium = [
        rect_from_tiles(2, 0, 5, 3),
        rect_from_tiles(1, 3, 7, 3),
        rect_from_tiles(0, 5, 3, 3),
    ]
    high = [
        rect_from_tiles(0, 0, 3, 3),
        rect_from_tiles(6, 0, 4, 5),
        rect_from_tiles(8, 5, 2, 3),
        rect_from_tiles(4, 4, 3, 2),
    ]

    for rect in medium:
        draw_soft_rect(d, rect, COLORS["medium"])
    for rect in high:
        draw_soft_rect(d, rect, COLORS["high"])

    draw_grid(d)
    img.save(OUT / "style_density_budget_320x256.png")
    save_preview(img, OUT / "style_density_budget_grid_4x.png", 4, grid=False)


def make_masks():
    make_mask([rect_from_tiles(0, 0, 10, 8)], "mask_base_terrain")
    make_mask([rect_from_tiles(0, 4, 7, 1), rect_from_tiles(3, 2, 4, 1), rect_from_tiles(7, 4, 3, 1), rect_from_tiles(2, 5, 5, 1)], "mask_dual_grid_edges")
    make_mask([rect_from_tiles(0, 0, 3, 3), rect_from_tiles(6, 0, 4, 2), rect_from_tiles(7, 2, 2, 3)], "mask_tall_modules")
    make_mask([rect_from_tiles(0, 5, 3, 3)], "mask_water")
    make_mask([rect_from_tiles(8, 5, 2, 3)], "mask_corruption")
    make_mask([rect_from_tiles(4, 5, 1, 1)], "mask_player_footprint")
    make_mask([rect_from_tiles(1, 1, 1, 1), rect_from_tiles(5, 1, 1, 1), rect_from_tiles(7, 2, 1, 1), rect_from_tiles(6, 4, 1, 1), rect_from_tiles(8, 6, 1, 1)], "mask_light_anchors")
    make_mask([rect_from_tiles(6, 3, 1, 1), rect_from_tiles(5, 4, 1, 1), rect_from_tiles(7, 6, 1, 1), rect_from_tiles(1, 1, 1, 1), rect_from_tiles(1, 6, 1, 1), rect_from_tiles(8, 4, 1, 1), rect_from_tiles(4, 2, 1, 1)], "mask_decal_budget")


def module_template(size, name, footprint_tiles=(1, 1), pivot=None):
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    d.rectangle((0, 0, w - 1, h - 1), outline=COLORS["module"], width=1)

    fp_w = footprint_tiles[0] * TILE
    fp_h = footprint_tiles[1] * TILE
    fp_x0 = (w - fp_w) // 2
    fp_y0 = h - fp_h
    d.rectangle((fp_x0, fp_y0, fp_x0 + fp_w - 1, h - 1), outline=COLORS["white"], width=1)

    if pivot is None:
        pivot = (w // 2, h - 1)
    px, py = pivot
    d.line((px - 4, py, px + 4, py), fill=COLORS["red"])
    d.line((px, py - 4, px, py + 4), fill=COLORS["red"])

    for x in range(0, w + 1, TILE):
        d.line((x, 0, x, h), fill=COLORS["grid"])
    for y in range(0, h + 1, TILE):
        d.line((0, y, w, y), fill=COLORS["grid"])

    img.save(MODULES / f"{name}.png")
    save_preview(img, MODULES / f"{name}_preview_4x.png", 4, grid=False)


def make_modules():
    module_template((32, 96), "root_wall_32x96_template", (1, 1))
    module_template((32, 96), "lantern_or_purifier_post_32x96_template", (1, 1))
    module_template((64, 96), "root_bank_64x96_template", (2, 1))
    module_template((96, 128), "treehouse_support_96x128_template", (3, 2))
    module_template((32, 32), "small_decal_32x32_template", (1, 1), (16, 28))
    module_template((16, 16), "tiny_decal_16x16_template", (0.5, 0.5), (8, 14))


def make_scale_capacity_comparison():
    img = Image.new("RGBA", (960, 360), (20, 22, 22, 255))
    d = ImageDraw.Draw(img)
    routes = [
        ("32px route", 32, 32, 18, "Best map overview. Needs modules/decals for richness."),
        ("48px route", 48, 21, 12, "Best compromise if 32px feels too thin."),
        ("64px route", 64, 16, 9, "Highest asset room. Smallest visible world."),
    ]
    panel_w = 300
    for i, (title, tile, cols, rows, note) in enumerate(routes):
        ox = 20 + i * 315
        oy = 24
        d.text((ox, oy), title, fill=COLORS["white"])
        d.text((ox, oy + 18), f"{cols}x{rows} visible cells", fill=COLORS["white"])
        view_w = 256
        view_h = 144
        rx0 = ox
        ry0 = oy + 48
        d.rectangle((rx0, ry0, rx0 + view_w, ry0 + view_h), outline=COLORS["white"])
        scale_x = view_w / cols
        scale_y = view_h / rows
        for x in range(cols + 1):
            px = int(rx0 + x * scale_x)
            d.line((px, ry0, px, ry0 + view_h), fill=(80, 75, 55, 120))
        for y in range(rows + 1):
            py = int(ry0 + y * scale_y)
            d.line((rx0, py, rx0 + view_w, py), fill=(80, 75, 55, 120))
        d.rectangle((rx0 + view_w // 2 - 8, ry0 + view_h // 2 - 18, rx0 + view_w // 2 + 8, ry0 + view_h // 2 + 12), fill=COLORS["decal"])
        d.text((ox, ry0 + view_h + 16), note, fill=COLORS["white"])
        d.text((ox, ry0 + view_h + 34), f"Native cell: {tile}x{tile}", fill=COLORS["white"])
        d.rectangle((ox, 300, ox + min(tile * 3, panel_w - 20), 330), fill=COLORS["module"])
    img.save(OUT / "scale_capacity_comparison.png")


def make_manifest():
    manifest = {
        "status": "validation_package_not_final_art",
        "canvas_px": [320, 256],
        "grid_cells": [10, 8],
        "base_tile_px": [32, 32],
        "view": "orthographic_top_down_square_grid",
        "purpose": "test layer responsibility before deciding whether to increase visual unit size",
        "layers": [
            "base terrain",
            "dual-grid transition edges",
            "tall modules",
            "decals",
            "light and shadow overlays",
        ],
        "fallback_routes": [
            {"cell_px": 48, "visible_cells": [21, 12], "logical_viewport_px": [1008, 576]},
            {"cell_px": 64, "visible_cells": [16, 9], "logical_viewport_px": [1024, 576]},
        ],
        "no_downscale_final_art": True,
        "generated_files_are_not_final_art": True,
    }
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    MASKS.mkdir(parents=True, exist_ok=True)
    MODULES.mkdir(parents=True, exist_ok=True)
    make_layer_responsibility_map()
    make_density_budget()
    make_masks()
    make_modules()
    make_scale_capacity_comparison()
    make_manifest()


if __name__ == "__main__":
    main()
