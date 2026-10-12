# ZEN

A proposed native macOS runner for selected Windows applications and games on Apple Silicon, using Wine compatibility engines and Metal graphics translation.

Start with [the technical blueprint](BLUEPRINT.md). It covers execution, 8/16 GiB resource budgets, GPTK/D3DMetal, DXMT/MetalFX, native integration, implementation phases and measurable release gates.

Use [the starter setup](starter/README.md) for manifest-driven prefix initialization, EXE/MSI launch, APFS cloning, GPTK2 preparation and DXMT profiles. [Validation results](starter/VALIDATION.md) distinguish reference-code tests from the runtime and game measurements still required.

The [visual resource guide](docs/VISUAL_GUIDE.md) describes the interactive Canvas source for comparing the architecture and budgets.

This repository currently contains design and starter scaffolding. Performance budgets are engineering targets, not measured results; a production runtime and SwiftUI GUI remain to be implemented.
