# ZEN

A proposed native macOS runner for selected Windows applications and games on Apple Silicon, using Wine compatibility engines and Metal graphics translation.

Start with [the technical blueprint](BLUEPRINT.md). It covers execution, 8/16 GiB resource budgets, GPTK/D3DMetal, DXMT/MetalFX, native integration, implementation phases and measurable release gates.

Use [the starter setup](starter/README.md) for manifest-driven prefix initialization, EXE/MSI launch, APFS cloning, GPTK2 preparation and DXMT profiles. [Validation results](starter/VALIDATION.md) distinguish reference-code tests from the runtime and game measurements still required.

The [visual resource guide](docs/VISUAL_GUIDE.md) describes the interactive Canvas source for comparing the architecture and budgets.

Build the [native macOS MVP](docs/NATIVE_MVP.md) with `bash scripts/build-app.sh`. It provides a SwiftUI library, program-folder selection with automatic entry details, app profiles, installer controls, engine checks and launches through the existing manager. See [native validation](docs/NATIVE_VALIDATION.md) for executed checks and remaining integration tests.

Performance budgets remain engineering targets. The client requires an external Python interpreter and compatible engine; production runtime packaging, graphics integration and broader application validation remain on the roadmap.
