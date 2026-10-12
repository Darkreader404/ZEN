# Native ZEN MVP

The native client is a macOS 14+ SwiftUI application around the existing manifest-driven lifecycle manager. It manages a user-supplied compatibility engine; it does not contain Wine, D3DMetal, a Windows installation, a Python interpreter or an installed Windows application.

## Build the local application

Use an existing macOS Swift toolchain. The Command Line Tools are sufficient for this SwiftPM build; a full Xcode project is not required.

From the repository root:

```sh
bash scripts/build-app.sh
```

The script builds the release `ZEN` product, obtains SwiftPM's binary directory, assembles `.build/app/ZEN.app`, copies the lifecycle manager and app artwork into the application resources, and validates a local ad-hoc signature. It does not install dependencies or launch the application. Rebuilding replaces only the generated app bundle after the staged replacement passes signature verification.

The bundle identifier is `com.zen.runner`, and the minimum declared macOS version is 14.0. This local signature is **not Developer ID signing or notarization**. Distribution, clean-machine compatibility, and required engine entitlements remain separate work.

To launch the built client deliberately after building:

```sh
open .build/app/ZEN.app
```

The supplied artwork is preserved in `Assets/ZENLogo.png`. `Assets/AppIcon.icns` provides Finder and Dock icon sizes from 16 to 1024 pixels, keeping the image's proportions on a white square. The library's empty state also displays the logo. To regenerate the icon after deliberately replacing the source artwork, use the native conversion script:

```sh
swift scripts/generate-app-icon.swift Assets/ZENLogo.png Assets/AppIcon.icns
```

## Supply a Python interpreter and matched engine

Configure an **absolute path to an existing Python 3 executable** in the native client. A Finder-launched application does not reliably receive the same shell PATH as a terminal session. The packaged client uses its bundled lifecycle-manager script with your selected interpreter; it does not download or select a Python toolchain automatically.

Provide a working engine manifest for your separately installed, matched macOS Wine engine. Start with the examples in `starter/manifests/`, then replace their placeholder paths, build identifiers and entrypoint SHA-256 hashes. Every executable path must be absolute. The manifest selects the actual loader, host argv prefix and graphics-backend identity; it is not interchangeable with a different Wine/GPTK/DXMT installation.

The manager checks the declared entrypoint hashes. This is not full runtime-tree verification, proof of graphics ABI compatibility, or permission to distribute third-party libraries. See [the starter setup](../starter/README.md) for the manifest contract and engine preparation boundaries.

Use an absent directory when initializing a new managed prefix. A ready prefix is tied to its engine-manifest fingerprint; changing the manifest requires a new prefix or a deliberate migration. For an application entry, select an existing `.exe`, the matching managed prefix, and a compatible optional profile. MSI installation uses Wine's `msiexec` through the lifecycle manager.

## Select a program folder

Use **Select Program Folder…** in the window toolbar, File menu or empty library. A directory can also be dropped onto the library. ZEN scans the selected folder for EXE files without executing them. If it finds one plausible program, the editor opens with its name, executable and working folder filled in. Several candidates, helper-only results or an incomplete scan produce a selection list.

The draft gets a new prefix path automatically. ZEN reuses the selected entry's engine only when its manifest and runtime entrypoint hashes are valid. An executable inside a known managed prefix can reuse that prefix when its ready marker matches the engine. Otherwise the new prefix remains separate. With no valid saved runtime, choose an engine in the editor. Save adds the entry; Cancel adds nothing.

Discovery is bounded to 12,000 visible entries and six levels, runs off the UI thread, and skips linked files/directories inside the selected folder. A manual EXE choice must remain within the selected folder. Existing direct EXE and MSI import controls are still available.

## What this build establishes

The library supports adding an EXE, editing its engine/prefix/profile, creating a prefix, checking an engine, previewing a launch, running an app and choosing EXE/MSI installers. Settings persist absolute Python/manager paths. The menu bar exposes library launch actions and runtime status. Catalog data is private local JSON; removal affects the catalog only. Launch jobs can wait for all activity in their prefix, rather than assuming the initial loader is the final app process. A completed prefix wait is not a per-game PID monitor.

Run native checks with `swift run --jobs 2 ZENChecks`. This Foundation-only harness works with Command Line Tools without XCTest. The packaging script defaults to two build jobs; set `ZEN_BUILD_JOBS` to change that concurrency. See [executed validation](NATIVE_VALIDATION.md).

The application shell and local packaging make the lifecycle workflow accessible through native controls. Runtime execution still depends on your Python configuration, a valid external engine and the supported application's behavior. An argument-safe dry-run can inspect the intended process invocation before launching it.

The native app is **not App Sandbox enabled**. A Wine prefix or restricted drive mapping is not a security boundary. The local packaging script supplies no additional cross-architecture, JIT, Wine or FEX entitlements; a future engine must use its own documented signed configuration. Do not disable macOS security to make an engine run.

The 500 MB idle and 2 GB base budgets remain architecture targets. Building and signature-checking this native client does not benchmark Wine compatibility, total runtime memory, graphics correctness, swap behavior, shader stutter, sustained game performance or thermal throttling. See [the blueprint](../BLUEPRINT.md) and [starter validation](../starter/VALIDATION.md) for those acceptance gates.

## Review the packaged output

```sh
plutil -lint .build/app/ZEN.app/Contents/Info.plist
codesign --verify --strict --verbose=2 .build/app/ZEN.app
codesign --display --verbose=2 .build/app/ZEN.app
```

Confirm that `Contents/MacOS/ZEN` exists and that `Contents/Resources/starter/zen_runtime.py` matches the repository lifecycle manager. No test fixtures, sample engine manifests, Windows binaries or compatibility runtimes are copied into the app bundle by this script.

If the app reports missing Python or an invalid engine, correct the configured absolute paths and manifest hashes. If prefix validation fails, use the matching manifest and ready managed prefix instead of removing its marker. Preserve failed initialization state for inspection; the reference manager does not silently repair or migrate it.
