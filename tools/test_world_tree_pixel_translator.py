from __future__ import annotations

import unittest
from pathlib import Path
import sys

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import world_tree_pixel_translator as translator


class PixelTranslatorV2Tests(unittest.TestCase):
    def test_alpha_mask_uses_existing_transparency_before_white_threshold(self) -> None:
        image = Image.new("RGBA", (6, 6), (255, 255, 255, 0))
        for y in range(2, 4):
            for x in range(1, 5):
                image.putpixel((x, y), (120, 70, 35, 255))
        image.putpixel((0, 0), (10, 10, 10, 0))

        normalized, mask, source_kind = translator.prepare_source_and_mask(image)

        self.assertEqual(source_kind, "alpha")
        self.assertEqual(normalized.size, (4, 2))
        self.assertEqual(mask.getbbox(), (0, 0, 4, 2))
        self.assertEqual(mask.getpixel((0, 0)), 255)

    def test_paste_fit_ignores_transparent_padding(self) -> None:
        image = Image.new("RGBA", (12, 12), (0, 0, 0, 0))
        for y in range(4, 8):
            for x in range(4, 8):
                image.putpixel((x, y), (100, 60, 30, 255))
        normalized, mask, _ = translator.prepare_source_and_mask(image)

        fitted = translator.paste_fit(normalized, mask, (8, 8), Image.Resampling.NEAREST)

        self.assertEqual(fitted.getchannel("A").getbbox(), (0, 0, 8, 8))

    def test_palette_lock_maps_opaque_pixels_to_given_palette(self) -> None:
        image = Image.new("RGBA", (3, 1), (0, 0, 0, 0))
        image.putpixel((0, 0), (80, 41, 22, 255))
        image.putpixel((1, 0), (168, 126, 62, 255))
        image.putpixel((2, 0), (16, 12, 10, 0))

        palette = [(64, 32, 16), (180, 132, 72)]
        locked = translator.lock_rgba_to_palette_oklab(image, palette)

        self.assertEqual(locked.getpixel((0, 0)), (64, 32, 16, 255))
        self.assertEqual(locked.getpixel((1, 0)), (180, 132, 72, 255))
        self.assertEqual(locked.getpixel((2, 0))[3], 0)

    def test_alpha_component_cleanup_removes_tiny_islands(self) -> None:
        image = Image.new("RGBA", (8, 8), (0, 0, 0, 0))
        for y in range(2, 5):
            for x in range(2, 5):
                image.putpixel((x, y), (80, 40, 20, 255))
        image.putpixel((7, 7), (80, 40, 20, 255))

        cleaned = translator.remove_small_alpha_components(image, min_pixels=3)

        self.assertEqual(cleaned.getpixel((3, 3))[3], 255)
        self.assertEqual(cleaned.getpixel((7, 7))[3], 0)

    def test_largest_alpha_component_keeps_largest_region(self) -> None:
        image = Image.new("RGBA", (10, 6), (0, 0, 0, 0))
        for y in range(1, 5):
            for x in range(1, 5):
                image.putpixel((x, y), (80, 40, 20, 255))
        for y in range(1, 3):
            for x in range(7, 9):
                image.putpixel((x, y), (80, 40, 20, 255))

        kept = translator.keep_largest_alpha_component(image)

        self.assertEqual(kept.getchannel("A").getbbox(), (1, 1, 5, 5))
        self.assertEqual(kept.getpixel((8, 2))[3], 0)

    def test_keep_alpha_components_at_least_keeps_multiple_large_regions(self) -> None:
        image = Image.new("RGBA", (12, 6), (0, 0, 0, 0))
        for y in range(1, 5):
            for x in range(1, 4):
                image.putpixel((x, y), (80, 40, 20, 255))
        for y in range(1, 5):
            for x in range(7, 10):
                image.putpixel((x, y), (80, 40, 20, 255))
        image.putpixel((11, 5), (80, 40, 20, 255))

        kept = translator.keep_alpha_components_at_least(image, min_pixels=4)

        self.assertEqual(kept.getchannel("A").getbbox(), (1, 1, 10, 5))
        self.assertEqual(kept.getpixel((2, 2))[3], 255)
        self.assertEqual(kept.getpixel((8, 2))[3], 255)
        self.assertEqual(kept.getpixel((11, 5))[3], 0)


if __name__ == "__main__":
    unittest.main()
