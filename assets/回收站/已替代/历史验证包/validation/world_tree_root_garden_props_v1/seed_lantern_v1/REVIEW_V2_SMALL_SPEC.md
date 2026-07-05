# Seed Lantern V2 Small Spec Review

## Status

Accepted as the stronger small-spec model source for the HOME root garden seed lantern.

This is still not final production art and not a native `32x48` or `32x64` sprite.

## What Works

- Keeps the correct front-facing vertical RPG prop direction.
- Much better scale behavior than V1: the lantern occupies a smaller area of the white canvas and reads more like a compact map sprite source.
- The silhouette is simpler and more likely to survive translation into `32x48` or `32x64`.
- The design remains non-human: twisted roots and bark hold a warm amber seed glow.
- White background and padding make it suitable for crop planning.

## Production Notes

- V2 should supersede V1 as the preferred seed lantern source direction.
- Final production should redraw or extract into a transparent native sprite with a bottom-center pivot.
- Recommended target: test both `32x48` and `32x64`; choose the smallest size that keeps the amber seed readable.
- Runtime should separate base sprite and optional warm glow overlay.
