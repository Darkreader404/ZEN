# ZEN: Windows application runner for Apple Silicon

Technical design • researched 12 October 2026 • proposed architecture, not measured performance

## 1. Architectural decision

Build a native ARM64 SwiftUI/AppKit manager around **versioned Wine compatibility engines**, with Rosetta executing the initial x86_64 engine. Make DXMT the open graphics extension point, use a matched D3DMetal/GPTK engine for Direct3D 12 evaluation, and offer a tested DXVK-macOS/MoltenVK engine as a Direct3D 10/11 fallback. Allocate resources on demand; stop compatibility processes when the last application exits.

This meets the memory/storage architecture better than a full Windows VM because it avoids a guest kernel, guest services, virtual desktop and duplicate OS caches. It does not establish higher FPS for every application: API coverage, CPU translation, graphics conversion and game behavior determine the result. Parallels on Apple Silicon normally runs Windows on ARM, which supplies its own x86 application translation. A VM remains a separate fallback for software requiring Windows kernel facilities. [Wine architecture](https://github.com/wine-mirror/wine), [Parallels platform limitations](https://kb.parallels.com/en/129497).

The support contract should be explicit: an initial corpus of 64-bit Win32 applications and selected D3D11 games, followed by verified D3D12 titles. Kernel anti-cheat, Windows drivers, arbitrary DRM and every Windows launcher are outside the initial compatibility promise. A prefix is a compatibility environment, not a security boundary or a stripped Windows installation.

Four requirements need qualified acceptance criteria:

- **Under 500 MB idle:** a release gate for launcher plus a settled, trivial compatibility process; excludes an installed game actually running and its launcher.
- **Under 1.5–2.0 GB base:** an audited installation budget for one engine, one blank prefix and bounded runner caches; excludes games and developer tools.
- **Swap avoidance and sustained cooling:** controlled workload/profile targets. macOS decides compression, swapping and hardware throttling.
- **Native MetalFX:** spatial scaling is implementable in an owned renderer; temporal scaling needs valid engine/upscaler inputs. A launcher cannot universally inject these capabilities into opaque D3DMetal.

## 2. Execution blueprint

```mermaid
flowchart TD
  UI[ARM64 SwiftUI and AppKit manager] --> M[Validated app and engine manifests]
  M --> S[Process supervisor: argv, prefix, environment, lifecycle]
  S --> H[x86_64 Mach-O Wine host]
  H --> P[Wine PE loader: map EXE, DLLs, imports, TLS and relocations]
  R[macOS Rosetta instruction translation] -. executes x86 host and guest code .-> H
  R -. executes mapped PE instructions .-> P
  P --> W[Wine NT and Win32 API implementations]
  W --> U[PE to Unix call boundary]
  U --> N[macdrv, CoreAudio, filesystem, sockets and wineserver]
  N --> OS[Darwin kernel and native macOS services]
  W --> G[Per-engine Direct3D and DXGI owner]
  G --> D[D3DMetal: D3D11 and D3D12]
  G --> X[DXMT: D3D10 and D3D11]
  G --> V[DXVK-macOS: D3D10 and D3D11]
  V --> VK[Vulkan portability path: MoltenVK]
  D --> MT[Metal command buffers and Apple GPU]
  X --> MT
  VK --> MT
  MT --> F[Owned presenter or backend presentation]
  F --> C[CAMetalLayer and native Cocoa windows]
```

**The PE file stays a PE file.** There is no general PE-to-Mach-O conversion step. macOS loads the Mach-O Wine process; Wine maps Windows code and implements its ABI. Rosetta supplies instruction translation, while Wine supplies API compatibility and the selected renderer supplies graphics translation. These are distinct mechanisms. [Wine Unix host loader](https://github.com/wine-mirror/wine/blob/master/dlls/ntdll/unix/loader.c), [Wine PE loader](https://github.com/wine-mirror/wine/blob/master/dlls/ntdll/loader.c), [Wine PE/Unix and WoW64 boundary](https://github.com/wine-mirror/wine/blob/wine-9.0/ANNOUNCE.md).

At launch, validate the manifest and executable, resolve the pinned engine, clone or locate its compatible prefix, set an explicit working directory and environment, then spawn with an argument array. Track the whole prefix process tree rather than assuming the initial Wine loader lives as long as the application. Keep UI activity outside game presentation and audio callbacks. Never execute a shell string assembled from a dragged filename.

### CPU translation and 32-bit support

The MVP uses a validated x86_64 Wine/new-WoW64 engine under OS-provided Rosetta. Use 64-bit prefixes, including for supported 32-bit installers. Wine 11 documents full support for the new WoW64 mode and removal of the separate `wine64` loader; historical GPTK engines can still use `wine64`. The engine manifest therefore chooses the executable instead of hardcoding its name. Test both PE32 and PE32+ in the supported corpus. [Wine 11 release notes](https://github.com/wine-mirror/wine/blob/wine-11.0/ANNOUNCE.md).

Rosetta is a near-term dependency with a migration deadline. Apple's September 2026 notice identifies macOS 27 as the final general-purpose release, with a restricted exception for older, unmaintained games afterward. That exception does not establish that a new Wine runner qualifies. Maintain a renderer/runtime abstraction and do not promise general Rosetta support beyond macOS 27. [Apple support horizon](https://developer.apple.com/news/?id=w5ngl9k2).

The longer-term engine is **native ARM64/ARM64EC Wine plus FEX for x86 application blocks**, leaving compatible Wine API code native. ARM64EC support and its emulation interface are documented upstream. This mode does not require shipping the Linux root filesystem used by standalone Linux FEX, since Wine handles Windows system calls. [Wine ARM64EC support](https://github.com/wine-mirror/wine/blob/wine-10.0/ANNOUNCE.md), [FEX ARM64EC design](https://wiki.fex-emu.com/index.php/Development:ARM64EC).

This is active R&D, not an interchangeable production switch: CodeWeavers' July 2026 macOS ARM64/FEX preview requires macOS 26.5+, includes native DXMT, and its announcement explicitly lacks D3DMetal/D3D12 and working support for several launchers. Keep separate engine/prefix families and validate migration rather than reusing an Intel prefix blindly. [CodeWeavers preview](https://www.codeweavers.com/blog/mjohnson/2026/7/31/crossover-preview-the-right-to-bear-arm64-on-mac).

### 4 KB versus 16 KB pages

Do not build an allocator and assume it solves Windows page semantics. Windows-compatible 4 KB granularity includes reservation/commit, page protections, guard pages, faults, mapping alignment and low-address layouts. Four suballocations inside one host page cannot generally have independent hardware protection.

Use the mature engine's existing semantics for the Rosetta path. For native Wine, the 2026 Wine developer discussion documents macOS 26.5's `posix_spawnattr_set_4k_page_size_np()`, custom x18 ABI support, and per-thread TSO through `thread_set_x86_64_compat()`; TSO must be established for new threads too. The macOS/Xcode 26.4 linker option `-Wl,-x86_64_layout_emulation` addresses low-address/PAGEZERO requirements. Access to the restricted cross-architecture entitlements and provisioning is an explicit feasibility gate. Adopt permitted signed upstream builds; preserve SIP/AMFI. [Wine developer implementation discussion](https://list.winehq.org/hyperkitty/list/wine-devel@list.winehq.org/thread/CKG5CEN2BE5VRXZ7O7NX4YUSBH3247WH/?sort=thread).

## 3. Component boundaries and package layout

The native manager owns catalog search, installation, bookmarks, per-app profiles, menu-bar status and Dock launcher generation. A small supervisor owns process launch, prefix serialization, process-tree observation, crash reports and resource signals. An engine adapter owns its launch environment, supported DLL installation method, synchronization implementation and renderer capabilities. Graphics integration belongs inside the renderer; it is not an XPC service on every draw call.

```text
ZEN.app/                              SwiftUI/AppKit manager and supervisor
~/Library/Application Support/ZEN/
  Runtimes/<engine-id>/               Immutable, complete compatibility tuple
  Templates/<engine-id>/<recipe-id>/  Initialized, quiescent prefix
  Prefixes/<app-id>/                  App-specific writable clone
  Profiles/<app-id>.json              Engine, executable, argv and policy
  DependencyStore/<content-hash>/     Immutable approved dependency payloads
~/Library/Caches/ZEN/<app-id>/         Bounded shader, thumbnail and temporary caches
~/Applications/ZEN/<app-name>.app/    Small independently launchable Dock bundle
```

An engine is pinned as `{Wine revision, host patches, architectures, renderer revision, macOS range, launch executable, ABI, DLL policy, hashes, licenses}`. Update it atomically beside the old version; smoke-test a cloned prefix and roll back by changing the app's engine binding. Never mutate the only installed engine during an active game.

Provide dependency recipes with version, architecture, source URL/hash, install arguments and detection rules. Download Microsoft's VC++ redistributables or required legacy DirectX helper DLLs only when a recipe needs them; run `.msi` through `msiexec`. Modern D3D11/D3D12 implementations come from the translation backend, not a Windows GPU driver installer. Mono, Gecko, .NET and embedded browser stacks are optional. Avoid background shell/services unrelated to the support corpus.

Retain required Wine core DLLs, `ntdll`, kernel/user/GDI/COM implementations, installer support, fonts used by supported apps, macOS window/audio drivers and the server. Remove development artifacts, debug symbols from the shipping payload, installer archives, duplicate engine versions and optional packages. Keep symbols separately for diagnostics. Blindly deleting `system32` DLLs produces a small broken runtime rather than an optimized one.

## 4. Resource budgets

RAM below uses MiB/GiB; disk uses decimal MB/GB. **500 MB is approximately 477 MiB**, so the warm-idle ceiling is 450 MiB, leaving measurement margin. All allocations below are planning models, not benchmark results.

### Idle and gaming memory

With no game open, terminate Wine processes and target **60–120 MiB** for the native manager/helper. With one trivial supported PE open and settled for 60 seconds, target **250–450 MiB** for the full launcher/compatibility process tree. A representative 250 MiB allocation is UI 60, supervisor 15, Wine/server/DLLs 110, translated code 35 and lazily loaded graphics glue 30. Verify these numbers against the actual package.

An illustrative 8 GiB gaming allocation is: macOS/background/display 3.0 GiB; compatibility overhead 0.35; game CPU heaps/assets 1.6; GPU textures/geometry 1.5; render/upscale/transient buffers 0.25; uncommitted safety allowance 1.3. Total: **8.0 GiB**.

The corresponding 16 GiB allocation is: macOS/background/display 3.5 GiB; compatibility 0.4; game CPU 4.0; GPU textures/geometry 4.5; transients 0.5; safety allowance 3.1. Total: **16.0 GiB**. These are profile/admission targets rather than system-enforced quotas. Steam, WebView launchers, .NET and background macOS apps consume additional room; many AAA games will exceed an 8 GiB machine's practical budget.

Treat these categories as disjoint attribution. CPU-visible upload textures and GPU-private textures both occupy unified memory. Do not add resource sizes to process `phys_footprint` when those resources are already included. Compare baseline/global pressure with process VM, compressed dirty memory and Metal Resource Events in Instruments. [Apple Metal memory analysis](https://developer.apple.com/documentation/xcode/analyzing-the-memory-usage-of-your-metal-app).

### Storage allocation

A representative first-install budget is native UI/helper **50 MB**, one Wine engine/required host dependencies **650 MB**, one blank prefix **220 MB**, selected graphics libraries **100 MB**, metadata **20 MB**, dependency allowance **110 MB** and initial cache allowance **150 MB**. Total: **1.30 GB**, with **0.70 GB** margin before the hard 2.0 GB ceiling. The preferred fresh-install envelope is 1.2–1.5 GB.

The actual engine may exceed an individual allocation. Audit uncompressed installed bytes before release and narrow the engine/support corpus if it cannot meet the cap. Games, SDKs/source trees, downloaded installers and OS-provided Rosetta are outside the base-runtime accounting; display them separately. If installed dependencies and shader caches push the runner itself over 2 GB, report that honestly and offer cleanup. A 256 GB SSD cannot absorb unconstrained caches.

### APFS cloning and deliberate content reuse

APFS provides copy-on-write clones on the same volume; it does **not** automatically deduplicate independent installations. Clone a stopped, initialized template with `FileManager.copyItem` or explicit clone APIs, then install the application's dependencies into its writable copy. Share the immutable engine once. Index immutable dependency payloads by content hash and clone existing payloads rather than independently copying them. Never hardlink mutable registry or DLL files across prefixes. [APFS behavior](https://developer.apple.com/documentation/foundation/about-apple-file-system), [Apple APFS FAQ](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/APFS_Guide/FAQ/FAQ.html).

Serialize prefix installation and cloning. Verify the source is quiescent and not in use; never silently kill an active app to take a clone. Clones diverge as blocks are written. Show logical file sizes and measured volume growth separately: ordinary per-directory `du` is not a reliable unique-block bill for clones. Bound caches, discard successful installer downloads, and prune unused engine versions after rollback retention expires.

## 5. Memory and power policy

### Compression and swap avoidance

macOS owns compression and swap. ZEN can reduce demand and react to `DispatchSource.makeMemoryPressureSource`, but it cannot select a public aggressive-compressor mode or guarantee zero swap for arbitrary games. [XNU pressure and reclamation](https://github.com/apple-oss-distributions/xnu/blob/main/doc/vm/memorystatus_notify.md).

On normal pressure, allow bounded prefetch and keep a small staging pool. On warning, discard thumbnails, cancel prefetch, shrink unused upload pools and evict reconstructable translation caches after GPU completion. On critical pressure, stop optional compilation/install work and request a lower texture/resolution profile where an app-specific integration exists. If pressure persists, offer orderly application closure. Avoid disabling swap, broadly pinning memory with `mlock`, or polling every frame.

If additional compression helps measured cold runner data, use a bounded background LZFSE/other suitable cache codec; never compress live game heaps, GPU textures or audio buffers in the frame path. Compressed assets still need decode memory and consume CPU/energy. Prefer file-backed, demand-loaded data and short resource lifetimes first.

### GPU ownership and purgeability

Use shared storage for CPU/GPU exchange and private storage for GPU-owned objects; both consume system memory on Apple Silicon. Use memoryless attachments only when render-pass semantics permit contents to exist within the tile/pass. Keep upload rings bounded and start with two frames in flight where compatibility permits. The GPU's `recommendedMaxWorkingSetSize` is advisory, not free RAM. [Apple GPU storage modes](https://developer.apple.com/documentation/metal/choosing-a-resource-storage-mode-for-apple-gpus), [working-set advisory](https://developer.apple.com/documentation/metal/mtldevice/recommendedmaxworkingsetsize).

Only make idle, reconstructable resources purgeable: wait for referencing command buffers to complete, set `.volatile`, and restore `.nonVolatile` before reuse. If the previous state is `.empty`, rebuild or reload the data. Heap purgeability applies to the whole heap, so isolate discardable caches from live resources. Never discard game-visible contents merely because a texture appears inactive. Opaque D3DMetal prevents general launcher-level asset control; implement these hooks in an owned/open backend. [Resource purgeability](https://developer.apple.com/documentation/metal/mtlresource/setpurgeablestate(_:)), [heap behavior](https://developer.apple.com/documentation/metal/mtlheap/1771281-setpurgeablestate).

### Fanless thermal governor

Default to a **30 FPS cap on the Air's 60 Hz panel**, 720p/900p-class internal resolution, low/medium textures, no ray tracing and no background pipeline warmup while playing. Prefer sustained frame-time stability over a brief peak FPS. A 45/60 FPS profile requires a per-game, per-device sustained test; 45 FPS is not an even divisor of 60 Hz and needs a suitable presentation strategy.

Observe `ProcessInfo.thermalState`, Low Power Mode and power-source changes. Nominal retains the selected profile; fair defers optional work; sustained serious pressure reduces renderer-owned frame rate/resolution; critical substantially reduces work or requests a game-supported pause. Restore with hysteresis after a cooler interval. A suggested 10-second reduction/60-second recovery policy is a tuning proposal. Do not suspend random Wine threads or use SIGSTOP as a universal pause: GPU/audio/network state and launchers can break. [Apple power notifications](https://developer.apple.com/documentation/xcode/responding-to-power-notifications).

A fanless laptop can still throttle under sustained workloads, ambient heat or charging. Native GPU compute can help actual graphics work; it cannot automatically replace x86 game logic. The Neural Engine is useful only for a compatible Core ML model deliberately introduced by ZEN. It does not execute Rosetta/FEX, Win32 API calls or general shader compilation. Leave it out of the MVP critical path. [Core ML compute selection](https://developer.apple.com/documentation/coreml/mlcomputeunits/cpuandneuralengine).

## 6. Graphics and MetalFX design

### Backend selection

**D3DMetal:** use the complete, matched Wine/GPTK tuple for D3D11/12. The user-requested GPTK 2 is a pinned compatibility baseline; Apple's live page now advertises GPTK 4. Version the evaluation runtime independently and do not substitute newer libraries into an older engine without validation. [Apple toolkit](https://developer.apple.com/games/game-porting-toolkit/), [GPTK 2 presentation](https://developer.apple.com/videos/play/wwdc2024/10089/).

**DXMT:** open D3D10/11-to-Metal path and preferred place for presenter/resource work. It requires its associated Wine/macdrv integration, including winemetal; use its documented native-DLL or Wine-builtin installation method. Overrides differ by method. [DXMT installation contract](https://github.com/3Shain/dxmt/wiki/DXMT-Installation-Guide-for-Geeks).

**DXVK-macOS/MoltenVK:** a separate D3D10/11 fallback engine. Gcenx's macOS v1.10.3 release explicitly supports D3D10/11 only and is not a drop-in replacement for CrossOver's shipped DXVK. Follow its matched engine/DXGI installation recipe; do not assume upstream Linux DXVK/vkd3d is interchangeable. Vulkan runs through MoltenVK's portability subset; test actual feature/extension support. Use Wine's tested legacy graphics path for a separately supported D3D9 corpus. [macOS DXVK release](https://github.com/Gcenx/DXVK-macOS/releases/tag/v1.10.3), [MoltenVK scope](https://github.com/KhronosGroup/MoltenVK).

Select one implementation for each process's D3D/DXGI entry points. D3DMetal and DXVK/DXMT are alternative owners, not successive stages. Do not install competing `dxgi.dll`/`d3d11.dll` overrides together. An engine capability manifest determines which UI options are enabled. [CrossOver backend descriptions](https://support.codeweavers.com/en_US/advanced-settings-in-crossover-mac-26).

### Concrete GPTK 2 configuration contract

Acquire the exact evaluation image from Apple's developer downloads and read its included Read Me and license. Select the Wine host revision expected by that package. Copy the complete permitted redistributable layout into a private, matched engine; preserve its framework structure and dependent libraries. Choose its actual Wine loader in the manifest and initialize a 64-bit prefix. Run the package's documented configuration/launch sequence with no competing graphics overrides.

The starter setup includes a parameterized historical GPTK2 import recipe. It is **not executed or ABI-verified here**; the selected image's instructions take precedence. Apple's historical Homebrew formula still reflects an older toolkit/CrossOver foundation, so it is not a guaranteed current quickstart. [Apple historical formula](https://raw.githubusercontent.com/apple/homebrew-apple/main/Formula/game-porting-toolkit.rb).

Treat D3DMetal as an opaque backend. There is no verified universal GPTK2 environment variable that enables MetalFX or lets the manager attach a custom final presenter. The toolkit's shader converter serves native porting workflows; it does not make an arbitrary Windows executable a native MetalFX game.

### Spatial upscaling: implementable MVP

DXMT documents these settings:

```sh
export DXMT_METALFX_SPATIAL_SWAPCHAIN=1
export DXMT_CONFIG_FILE="/absolute/path/to/dxmt-air.conf"
```

```ini
d3d11.preferredMaxFrameRate = 30
d3d11.metalSpatialUpscaleFactor = 2.0
```

Choose the lower resolution **inside the game**: a 1280×720 swapchain at factor 2 targets 2560×1440; 1280×800 targets 2560×1600 for 16:10. These keys scale the swapchain output, not arbitrary internal render passes. Confirm window/fullscreen behavior on each engine. [DXMT documented customization](https://github.com/3Shain/dxmt/blob/main/docs/CUSTOMIZATION.md), [config reference](https://github.com/3Shain/dxmt/blob/main/dxmt.conf).

For exact panel output in the custom backend, decouple the game-visible source dimensions from `CAMetalLayer.drawableSize`; derive the latter from the display/window's backing pixels. Aspect-fit or letterbox instead of stretching. Handle notched display geometry and window resize explicitly.

```text
Low-resolution render -> game AA and tonemap -> Metal color texture
  -> MTLFXSpatialScaler -> native-size output texture -> drawable/present
```

At initialization or resize, check device support, create the scaler descriptor with source/output dimensions and matching pixel formats/color processing, allocate reusable textures with the scaler-required usage flags, and create the scaler once. For each frame, set input/output textures, encode on the renderer's Metal command buffer and present after completion ordering. Keep textures on GPU; no CPU image readback or extra process transport. A final-color hook also enlarges the HUD; crisp native UI requires an engine-specific insertion point before UI composition.

Rendering 1280×800 instead of 2560×1600 reduces source pixel count by 75%; it does not reduce total game power/memory by 75%. Assets, geometry and CPU simulation remain. A full-size RGBA16F texture at 2560×1600 is about 31.25 MiB before alignment; several buffered outputs and history surfaces consume meaningful memory even with low-resolution rendering.

### Temporal upscaling: engine integration

```text
Low-resolution HDR color + depth + motion vectors + projection jitter
  + exposure/history state -> MTLFXTemporalScaler
  -> tonemap/postprocess -> native-resolution UI -> present
```

Use an engine upscaler API or supported DLSS bridge to supply valid resources. Specify motion-vector direction/units, jitter convention, depth orientation, exposure and reset state. Reset history after camera cuts, resolution changes and lost state; verify disocclusions, particles and transparent surfaces. Query supported scale ranges and buffer usage. A generic DXGI Present interception cannot reliably derive this information. Apple's MetalFX integration material describes the needed pipeline placement. [MetalFX integration](https://developer.apple.com/videos/play/wwdc2022/10103/).

A current licensed engine offers a concrete alternative: CrossOver 26 documents DLSS powered by MetalFX with D3DMetal/DXMT when DLSS is enabled in-game. Reuse a supported provider integration under its terms, or implement the open backend's title-specific bridge. Do not label this capability as a universal GPTK2 toggle. [Supported CrossOver upscaling](https://support.codeweavers.com/en_US/advanced-settings-in-crossover-mac-26).

### Shader and pipeline warmup

In an owned Metal renderer, persist `MTLBinaryArchive` entries for actual pipeline permutations and preload known PSOs before entering gameplay. Key binary caches by game/shader hash, renderer revision, actual GPU identity/model, exact macOS/driver build, specialization constants and pipeline formats/state. Family-level reuse applies only to compatible portable intermediate artifacts, not an assumption about executable pipelines. An unseen runtime-generated shader or PSO can still compile on first encounter. [Apple binary archive workflow](https://developer.apple.com/videos/play/wwdc2020/10615/).

For the Vulkan path, persist validated `vkGetPipelineCacheData` and recreate its cache on the next run; MoltenVK documents caching translated shader data. Handle corrupt/version-incompatible entries and bounded disk storage. Prefer title-provided pipeline lists or a recorded warmup pass; background compilation must not contend with an already constrained fanless game. An external launcher cannot directly control proprietary D3DMetal PSO construction, so use its supported cache behavior and report the limit. [MoltenVK cache documentation](https://github.com/KhronosGroup/MoltenVK/blob/main/Docs/MoltenVK_Runtime_UserGuide.md).

## 7. Native integration

SwiftUI handles the library and profile editor; AppKit handles launch/open events, Dock/menu-bar lifecycle and Wine's native window integration. Start with Wine macdrv rather than embedding a virtual Windows desktop or copying rendered frames. Test focus, Alt/Command-Tab, modal dialogs, Retina DPI, fullscreen/borderless transitions, IME, relative mouse/cursor capture and multiple monitors.

Generate a small local `.app` launcher per installed Windows app with its icon, stable bundle identifier and app manifest. It calls an immutable signed stub/shared supervisor without copying the engine/prefix. Customizing a signed bundle's Info.plist or icons invalidates its seal; users cannot recreate the developer's signature. Use locally generated, optionally ad-hoc-signed outer wrappers with documented local trust behavior, or an immutable distributed launcher with profiles outside its signed bundle. Prebuilt distributable wrappers must be signed/notarized before delivery. [Apple signing and sealed resources](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).

Finder/LaunchServices shortcuts and the identity of running Wine windows are separate integrations. Associate child windows with the per-app identity through a tested engine/macdrv adapter; merely spawning Wine from a stub does not establish that Dock association. Dock tiles alone do not create independent launchable entries. Dropped `.exe`/`.msi` files flow through PE/installer inspection, engine/recipe choice, prefix clone, dependency installation and a launch shortcut. Show unsupported dependencies and progress, not Wine internals in normal product screens.

For files, store user-selected folder bookmarks and explicit Wine drive maps. Remove the general `Z:` root map; expose the chosen game/save/import paths. A sandboxed receiving helper must resolve the bookmark and start access itself; a path string does not transfer dynamic file permissions. An unsandboxed Wine process runs with the user's access, so restrictive drive letters are convenience controls rather than a sandbox. A full App Sandbox runtime requires a separate feasibility test for children, plugins, executable memory and entitlements; don't promise it from UI bookmarks alone. [Sandbox file access](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox), [inheritance rules](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html).

Use Wine's existing pasteboard bridge for clipboard text/images, then test promised-data and large-file behavior. Keep file access user-selected and show per-app sharing settings. Developer ID signing/notarization and App Sandbox are separate properties.

### Input

GameController callbacks produce timestamped normalized controller state in a shared-memory/ring-buffer bridge. The Wine XInput/DirectInput shim reads it without a per-poll XPC round trip. Map standard Xbox buttons, sticks, triggers, dead zones and rumble; test reconnects and multiple controllers. DualSense touchpad/motion/adaptive triggers need explicit extensions because ordinary XInput emulation cannot represent them. Preserve game-compatible keyboard layouts and raw/relative mouse semantics. [Apple extended gamepad](https://developer.apple.com/documentation/gamecontroller/gcextendedgamepad), [DualSense profile](https://developer.apple.com/documentation/gamecontroller/gcdualsensegamepad).

### Audio

Reuse Wine's CoreAudio driver with its WASAPI/XAudio/DirectSound compatibility first. For a custom bridge, use preallocated bounded rings, audio-format conversion outside the real-time callback and C/C++ callback code without allocation, locks, Swift/UI calls, logging or file I/O. Target 128–256 frames at 48 kHz where the device supports them: 2.67–5.33 ms per buffer, not end-to-end latency. Account for game queues, device/safety offsets, conversion and Bluetooth. Test route changes, sample-rate changes, underruns and long-session drift. [Apple real-time audio rules](https://developer.apple.com/library/archive/documentation/MusicAudio/Conceptual/AudioUnitProgrammingGuide/TheAudioUnit/TheAudioUnit.html).

## 8. Foundations and distribution gates

Use upstream Wine plus selected, benchmarked Wine Staging patches or independently built compatible components from published CrossOver source. Keep upstream diffs small and documented. Wine/Staging are LGPL-licensed; deliver required notices and corresponding source/modifications for redistributed components. Published CrossOver open source is separate from its proprietary client and Apple graphics terms. [Wine license](https://github.com/wine-mirror/wine/blob/master/LICENSE), [Staging license](https://github.com/wine-staging/wine-staging/blob/master/LICENSE.md), [CrossOver source portal](https://www.codeweavers.com/crossover/source).

Whisky is a useful historical SwiftUI/bottle-management reference, but its original repository is archived and declares it is no longer maintained. Its GPL-3.0 code and older CrossOver ancestry require a conscious fork/license choice rather than casual copying into an unrelated proprietary app. Prefer a fresh native client or a vetted maintained fork with explicit obligations. Proton offers useful compatibility techniques, but its Linux/Steam tool is not a drop-in macOS runtime. [Whisky repository](https://github.com/Whisky-App/Whisky), [Proton scope](https://github.com/ValveSoftware/Proton).

For D3DMetal, review the **exact chosen image's license** before distributing it. Do not infer general commercial end-user rights from toolkit download access, or state a categorical redistribution ban across all versions. Some license texts distinguish noncommercial redistribution from the development/testing/evaluation use grant. A commercial general-purpose runner needs appropriate Apple/provider terms. Keep a source/license bill of materials and provide an open D3D11 engine while D3D12 distribution is unresolved. The starter recipe assumes local authorized evaluation and does not bundle Apple's framework.

For executable memory, signatures, WoW64 and future native ARM64EC permissions, follow each engine's documented hardened-runtime entitlements. Do not solve signing problems by disabling system security. Validate a signed/notarized build on a clean machine, not only an unsigned developer checkout.

## 9. Implementation roadmap and acceptance gates

**Phase 0 — feasibility and support corpus (roughly one week).** Pin two engine tuples, define 5–10 representative applications/games including one installer, and record licenses/OS/GPU requirements. Measure blank package sizes and a trivial PE's settled footprint. Gate: at least one supported engine fits 2.0 GB and 500 MB idle, with a lawful distribution route or clearly bounded evaluation use.

**Phase 1 — headless lifecycle (one to two weeks).** Implement engine manifests, prefix initialization/clone transactions, argument-safe launch/install, per-prefix locks, process-tree tracking and crash logs. Keep engines immutable. Gate: installers and child processes run, clones stay independent, app exit leaves no unintended daemon. The provided starter manager illustrates these contracts; it is not a production supervisor.

**Phase 2 — graphics (two to four weeks).** Validate D3DMetal evaluation; integrate DXMT spatial scaling and frame cap; test a separate DXVK fallback. Implement an owned aspect-correct presenter, warm caches and capability-driven profiles. Gate: visual correctness, reliable resize/fullscreen, cold/warm frame-time evidence. Temporal integration follows only for games with valid upscaler inputs.

**Phase 3 — resource control (one to two weeks).** Add memory-pressure response, bounded staging/caches, APFS content reuse, telemetry and thermal/power hysteresis. Gate: representative 30–60 minute sessions fit the selected 8/16 GiB profiles without uncontrolled cache growth or sustained critical pressure.

**Phase 4 — native UX (two to three weeks, partly parallel).** Build SwiftUI catalog, drag/drop installers, dependencies, per-app Dock bundles, bookmarks, profiles, menu-bar state, controller handling and CoreAudio QA. Gate: new users can install/launch the supported corpus without terminal use; focus/input/audio/files survive restarts and route changes.

**Phase 5 — release and platform transition (ongoing).** Sign/notarize complete packages, test updates/rollback, publish compatibility reports, and develop the entitled ARM64EC/FEX engine separately. Do not make D3D12 or post-Rosetta compatibility a release promise until verified. A small experienced team can aim for an MVP in a few months; broad CrossOver-level compatibility is ongoing product engineering.

### Measurements that decide release

- Warm idle: launch a trivial supported PE, settle 60 seconds, measure the full process tree and attributable physical memory; enforce <500 MB decimal and record startup peaks separately.
- Disk: audit fresh installed runtime + blank prefix + included caches; enforce <2.0 GB decimal. Check cloned-prefix mutation isolation and actual APFS volume growth.
- Gaming: record CPU/GPU times, frame-time p50/p95/p99, memory pressure, swap delta, Metal allocations and thermal state on actual 8 and 16 GiB Airs over 30–60 minutes, on battery and mains. Existing system swap is not game-created swap.
- Shader caches: compare cold and warm runs, verify invalidation after game/renderer/OS changes, and include unseen pipeline behavior. No zero-stutter claim.
- Correctness: D3D feature tests and screenshots, window/DPI/IME/cursor behavior, installer recovery, bookmarks after restart, controller reconnect and audio route/underrun checks.
- Distribution: clean-host launch, required entitlements, license/source notices, update rollback, and no leaked Windows processes after closure.

## 10. Starter setup

See `starter/README.md` for the manifest-driven lifecycle manager, a safe prefix clone workflow, EXE/MSI launch examples, the parameterized GPTK2 evaluation import and documented DXMT configuration. No runtime or copyrighted Windows/Apple binaries are included. The repository supplies an architecture and runnable management scaffolding; it does not yet contain a completed GUI runner or a validated compatibility engine.
