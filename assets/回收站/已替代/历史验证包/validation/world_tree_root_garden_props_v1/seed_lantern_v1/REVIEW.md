# Seed Lantern V1 Review

## Status

Accepted as a first white-background model source for the HOME root garden seed lantern.

This is not final production art, not a native `32x48` sprite, and not ready for direct Godot integration.

## What Works

- Strong non-human identity: the lantern reads as roots and bark growing around a warm seed light rather than a normal metal lantern.
- Clean white background and generous padding make it easy to inspect and plan extraction.
- Warm amber glow supports the HOME root garden's private, safe, lived-in feeling.
- Moss and twisted-root material language match the World Tree direction.
- The silhouette is memorable enough to become a recurring root garden prop.

## Production Caveats

- The model source is much larger than the intended game sprite and must not be directly downscaled into final art.
- The pose leans more front-facing vertical prop than strict orthographic top-down. A production pass should flatten the perspective and clarify the footprint.
- The glow is visually strong. Final runtime should separate the base sprite from a light/glow overlay.
- The final target should likely be `32x48` or `32x64`, with a small ground footprint and bottom-center pivot.

## Next Direction

Generate or redraw V2 with:

- Lower, more top-down body angle.
- Wider root base and clearer floor contact.
- Simpler silhouette that survives at `32x48`.
- Optional withered/unlit state for pre-revival root garden.
