# Native MVP validation

Validated 12 October 2026 on Apple Silicon with the installed Command Line Tools, Swift 6.3.3 and Python 3.14.

- Debug and release native builds passed.
- `swift run --jobs 2 ZENChecks`: nine native checks passed. These cover private catalog persistence, schema/duplicate rejection, exact argv, dry-run behavior, installer option isolation, invalid paths, corrupt-catalog preservation, non-destructive library removal, and real process output/exit handling.
- The Command Line Tools lack XCTest; the native check harness uses Foundation and needs no full Xcode installation.
- `bash scripts/build-app.sh` produced `.build/app/ZEN.app`; Info.plist lint and strict local ad-hoc signature verification passed.
- The application was actually launched. Accessibility inspection showed its library, onboarding, profile editor, settings control and activity area. Further UI automation was interrupted by the native automation connection closing, so the full click-through is not claimed as passed.
- The lifecycle manager's opt-in installed CrossOver provider passed 36 fake-runtime checks. A real isolated `win10_64` bottle initialized successfully using the installed CrossOver 26.3; its initial disk usage was approximately 309 MiB.

The requested Ansys 2025 R2 `setup.exe` launch was attempted from the downloaded installer package through the isolated provider. The managed process remained active and emitted an `UGII\\ug_inspect.exe` command-recognition diagnostic. Installer-window verification and further diagnosis remain pending; this is not evidence that the full Ansys suite installed or ran successfully.

No existing CrossOver bottle was modified and no third-party runtime binaries were bundled or committed. Native process memory, Windows compatibility, graphics, sustained performance and thermal measurements remain to be completed.
