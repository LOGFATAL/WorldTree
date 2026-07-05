# World Tree Treehouse Door 96x160 Model Source V1 Review

Status: accepted as a model source / design reference, not accepted as final runtime art.

## What Worked

- Clear isolated single-door silhouette.
- Strong rounded bark/root arch that fits the World Tree material language.
- Dark vertical plank door reads well.
- Warm amber inner glow supports the treehouse mood without becoming a cyan/magic focus.
- Moss is present but restrained.
- The design is bold enough to guide a native `96x160` redraw.

## Production Concerns

- The source is `971x1619`, so it must not be directly downscaled into `96x160`.
- The image is very front-facing and slightly icon-like; the native pass should adapt it toward the established top-down RPG facade language.
- Hardware details are oversized for `96x160`; hinges and handle need simplification.
- Root highlights and small branch tips should be reduced so they do not collapse into noise.
- The final asset still needs explicit footprint, pivot, collision, and y-sort decisions before Godot integration.

## Native Redraw Guidance

- Keep the heavy root arch and dark plank door as the main design.
- Compress detail into fewer, clearer pixel clusters.
- Use a `96x160` canvas with bottom-center pivot at the threshold/contact line.
- Preserve an implied usable opening of about `32-40px` wide.
- Remove small protruding twig tips if they hurt collision readability.
- Keep the background separate; final runtime art should have proper transparency or project-approved cutout handling.

## Verdict

Use this as the first successful model source for the World Tree treehouse door. The next step should be a native `96x160` redraw/refinement pass, not a resize.
