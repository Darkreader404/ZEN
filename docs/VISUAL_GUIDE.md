# Architecture and resource guide

`runner-blueprint.canvas.tsx` is a single-file interactive view of the execution model, graphics choices, idle/storage targets and simultaneous 8/16 GiB gaming budgets in `BLUEPRINT.md`. The hardware selector changes the working-set summary while keeping both memory cases visible for comparison.

The file requires a compatible Canvas host providing `cursor/canvas`. This repository stores its source; it is not a standalone browser page or a React application with bundled dependencies. Place the source in the host's managed canvas directory when that host supports it. All research and budget data is inline, and the canvas makes no network requests or runtime launches.

## Validation and limits

- TypeScript 5.9.3 strict, no-emit validation passed against installed Canvas SDK/React declarations.
- The modeled disjoint memory categories sum to 8.0 and 16.0 GiB respectively.
- The fresh base-storage allocation sums to 1,300 MB decimal (1.30 GB); 450 MiB idle is approximately 472 MB decimal and therefore below 500 MB.
- These figures are engineering targets, not measured Wine/GPTK or game results. Compatibility and physical resource measurements require the selected runtime and actual Air hardware.
- Rendering in a live Canvas host has not been verified. The full design remains available as Markdown and its execution flow as Mermaid in `BLUEPRINT.md`.

Sources are linked inside the canvas and blueprint. Prepared 12 October 2026.
