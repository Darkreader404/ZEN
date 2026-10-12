import {
  Card, CardBody, CardHeader, Divider, Grid, H1, H2, H3,
  Link, Pill, Row, Select, Stack, Table, Text, useCanvasState, useHostTheme,
} from "cursor/canvas";

const memoryRows = [
  { name: "macOS, background apps and display buffers", eight: 3.0, sixteen: 3.5 },
  { name: "Runner and Wine compatibility overhead", eight: 0.35, sixteen: 0.4 },
  { name: "Game CPU heaps and assets", eight: 1.6, sixteen: 4.0 },
  { name: "GPU textures and geometry", eight: 1.5, sixteen: 4.5 },
  { name: "Render, upscale and transient resources", eight: 0.25, sixteen: 0.5 },
  { name: "Safety allowance; available for variability", eight: 1.3, sixteen: 3.1 },
];

const diskRows = [
  ["Native launcher and process supervisor", "50 MB", "Native SwiftUI/AppKit; no web UI runtime"],
  ["One Wine package and required host dependencies", "650 MB", "One tested runtime version; stripped release artifacts"],
  ["Clean initialized template prefix", "220 MB", "No optional Mono/Gecko unless required"],
  ["Selected graphics backend", "100 MB", "Per-profile allocation; audit actual package"],
  ["Registry, manifests and profile metadata", "20 MB", "Small writable per-app state"],
  ["Selected prerequisite allowance", "110 MB", "Install only the app's required redistributables"],
  ["Initial bounded shader cache", "150 MB", "Grow only within a separately displayed cache quota"],
  ["Modeled base total", "1,300 MB = 1.30 GB", "Engineering estimate; release gate <2.00 GB"],
];

const flow = [
  { title: "1. Launch manifest", detail: "Native SwiftUI client selects the app, prefix, runtime, graphics profile and approved file roots." },
  { title: "2. Mach-O host", detail: "Supervisor starts the compatible x86_64 Wine Mach-O loader. Rosetta translates the Intel process to Apple Silicon instructions." },
  { title: "3. Windows PE loader", detail: "Wine maps the EXE and PE DLLs, applies relocations, resolves imports and supplies the Windows ABI. The EXE is not converted into a standalone Mach-O app." },
  { title: "4. API boundary", detail: "Win32/NT calls enter Wine implementations. wineserver coordinates Windows process, handle and synchronization semantics." },
  { title: "5. Native services", detail: "macOS syscalls, Cocoa windows, clipboard, file access, controller state and CoreAudio serve the compatibility layer." },
  { title: "6. Draw and present", detail: "Select one backend: D3DMetal → Metal, DXMT → Metal, or macOS-compatible DXVK → MoltenVK → Metal. Metal command buffers reach the Apple GPU and a Cocoa-backed presentation surface." },
];

const sources = [
  { name: "Apple: Game Porting Toolkit", url: "https://developer.apple.com/games/game-porting-toolkit/", use: "D3DMetal and porting/evaluation tooling" },
  { name: "Wine source and project", url: "https://gitlab.winehq.org/wine/wine", use: "PE loader, Win32/NT implementation, macOS drivers" },
  { name: "MoltenVK project", url: "https://github.com/KhronosGroup/MoltenVK", use: "Vulkan-to-Metal compatibility backend" },
  { name: "DXVK-macOS release", url: "https://github.com/Gcenx/DXVK-macOS/releases/tag/v1.10.3", use: "D3D10/11 support; not a drop-in replacement for bundled CrossOver libraries" },
  { name: "DXMT customization", url: "https://github.com/3Shain/dxmt/blob/main/docs/CUSTOMIZATION.md", use: "Open D3D10/11-to-Metal path; spatial upscaling and FPS configuration" },
  { name: "CrossOver 26 graphics and upscaling", url: "https://support.codeweavers.com/en_US/advanced-settings-in-crossover-mac-26", use: "Licensed DLSS-powered MetalFX provider integration; in-game DLSS selection required" },
  { name: "Apple: Rosetta transition update", url: "https://developer.apple.com/news/?id=w5ngl9k2", use: "macOS 27 is the final general-purpose Rosetta release" },
  { name: "CodeWeavers: macOS ARM64/FEX preview", url: "https://www.codeweavers.com/blog/mjohnson/2026/7/31/crossover-preview-the-right-to-bear-arm64-on-mac", use: "July 2026 ARM64EC/FEX preview, OS requirements and initial compatibility limits" },
  { name: "Apple XNU: memory-pressure notifications", url: "https://github.com/apple-oss-distributions/xnu/blob/main/doc/vm/memorystatus_notify.md", use: "OS-controlled compression, cache reclamation and swap" },
  { name: "Apple: GPU resource storage modes", url: "https://developer.apple.com/documentation/metal/choosing-a-resource-storage-mode-for-apple-gpus", use: "Unified memory, shared/private/memoryless storage" },
  { name: "Apple: purgeable Metal resources", url: "https://developer.apple.com/documentation/metal/mtlresource/setpurgeablestate(_:)", use: "Discardable resource state and reconstruction" },
  { name: "Apple: heap purgeability", url: "https://developer.apple.com/documentation/metal/mtlheap/1771281-setpurgeablestate", use: "Purgeability covers the entire heap" },
  { name: "Apple: recommended GPU working set", url: "https://developer.apple.com/documentation/metal/mtldevice/recommendedmaxworkingsetsize", use: "Advisory GPU allocation threshold" },
  { name: "Apple: memory analysis", url: "https://developer.apple.com/documentation/xcode/analyzing-the-memory-usage-of-your-metal-app", use: "VM Tracker and Metal resource attribution" },
  { name: "Apple: APFS clones", url: "https://developer.apple.com/documentation/foundation/about-apple-file-system", use: "Copy-on-write cloning on the same volume" },
  { name: "Apple: APFS FAQ", url: "https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/APFS_Guide/FAQ/FAQ.html", use: "APFS does not automatically deduplicate independent files" },
  { name: "Apple: power and thermal notifications", url: "https://developer.apple.com/documentation/xcode/responding-to-power-notifications", use: "ProcessInfo thermal and Low Power Mode adaptation" },
  { name: "Apple: sandboxed file access", url: "https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox", use: "Bookmarks and cross-process file grants" },
  { name: "Apple: GameController extended gamepad", url: "https://developer.apple.com/documentation/gamecontroller/gcextendedgamepad", use: "Native controller state for the XInput bridge" },
  { name: "Apple: real-time CoreAudio IOProc", url: "https://developer.apple.com/documentation/coreaudio/audiohardwaredevice/start(ioprocid:)", use: "C callback implementation and real-time safety" },
  { name: "Apple: MetalFX", url: "https://developer.apple.com/documentation/metalfx", use: "Spatial and temporal scaler APIs" },
];

export default function RunnerBlueprint() {
  const theme = useHostTheme();
  const [hardware, setHardware] = useCanvasState("runner-blueprint-hardware", "8");
  const selected8 = hardware !== "16";
  const selectedMemory = selected8 ? "8 GiB" : "16 GiB";
  const activeColumn = selected8 ? "eight" : "sixteen";
  const plannedWorkingSet = memoryRows.slice(0, 5).reduce((sum, row) => sum + row[activeColumn], 0);

  return (
    <Stack gap={22} style={{ padding: 24, maxWidth: 1120, margin: "0 auto", color: theme.text.primary }}>
      <Stack gap={8}>
        <Row wrap align="center" justify="space-between" gap={12}>
          <H1>Windows runner for a fanless Apple Silicon Air</H1>
          <Pill>Architecture blueprint</Pill>
        </Row>
        <Text tone="secondary">A native macOS manager around a tested Wine runtime, with Rosetta execution and a selectable Metal graphics backend. No full Windows guest or fixed multi-gigabyte VM allocation.</Text>
        <Text size="small" tone="tertiary">Prepared 12 October 2026 · All resource figures are engineering estimates and release targets, not measurements or universal compatibility promises.</Text>
      </Stack>

      <Grid columns="repeat(auto-fit, minmax(220px, 1fr))" gap={20}>
        <Stack gap={4}>
          <Text weight="semibold" style={{ fontSize: 20, color: theme.accent.primary }}>250–450 MiB</Text>
          <Text>Warm idle runtime target</Text>
          <Text size="small" tone="secondary">262–472 MB decimal; below the 500 MB ceiling.</Text>
        </Stack>
        <Stack gap={4}>
          <Text weight="semibold" style={{ fontSize: 20 }}>1.2–1.5 GB</Text>
          <Text>Modeled compact base</Text>
          <Text size="small" tone="secondary">Runtime + one clean prefix + initial cache. Audit below 2 GB.</Text>
        </Stack>
        <Stack gap={4}>
          <Text weight="semibold" style={{ fontSize: 20 }}>30 FPS / 720p–900p</Text>
          <Text>Starting fanless profile</Text>
          <Text size="small" tone="secondary">Sustained performance test decides each app's profile.</Text>
        </Stack>
      </Grid>

      <Divider />

      <Stack gap={12}>
        <H2>Execution: PE binary to native services and Metal</H2>
        <Grid columns="repeat(auto-fit, minmax(275px, 1fr))" gap={18}>
          {flow.map((step) => (
            <div key={step.title}>
              <Stack gap={6} style={{ borderLeft: `2px solid ${theme.stroke.secondary}`, paddingLeft: 12 }}>
                <H3>{step.title}</H3>
                <Text tone="secondary">{step.detail}</Text>
              </Stack>
            </div>
          ))}
        </Grid>
        <Text size="small" tone="secondary">Execution order: manifest → Mach-O host / Rosetta → Wine PE loader → compatibility APIs → native services or selected graphics backend → Metal presentation. Rosetta is instruction translation; Wine is Windows API/ABI compatibility.</Text>
        <Text>Use a runtime with proven macOS WoW64 support for 32-bit PE apps. Do not assume a 32-bit macOS host executable can run. Keep Windows 4 KiB virtual-page semantics inside the tested runtime; query host page granularity rather than hardcoding 16 KiB in native helper code.</Text>
        <Text tone="secondary">Plan an execution-adapter boundary: Apple identifies macOS 27 as the final general-purpose Rosetta release. A July 2026 FEX/CodeWeavers macOS ARM64EC preview provides an experimental successor path, with macOS 26.5+ and entitlement requirements; its initial graphics support did not include D3DMetal/D3D12. Test it separately before selecting a production profile.</Text>
      </Stack>

      <Stack gap={12}>
        <Row wrap gap={12} justify="space-between" align="center">
          <H2>Unified-memory plan for {selectedMemory}</H2>
          <Row gap={8} align="center">
            <Text size="small">Selected Air</Text>
            <Select value={hardware} onChange={setHardware} options={[{ value: "8", label: "8 GiB unified memory" }, { value: "16", label: "16 GiB unified memory" }]} />
          </Row>
        </Row>
        <Text>Modeled active working set: <Text weight="semibold">{plannedWorkingSet.toFixed(2)} GiB</Text>, leaving <Text weight="semibold">{(selected8 ? 1.3 : 3.1).toFixed(2)} GiB</Text> as a safety allowance. The selected profile affects the suggested app budget; both hardware cases remain visible below.</Text>
        <Table
          headers={["Disjoint allocation category", "8 GiB Air (GiB)", "16 GiB Air (GiB)"]}
          rows={[
            ...memoryRows.map((row) => [row.name, row.eight.toFixed(2), row.sixteen.toFixed(2)]),
            ["Total hardware capacity", "8.00", "16.00"],
          ]}
          columnAlign={["left", "right", "right"]}
          striped
        />
        <Text size="small" tone="tertiary">Source: architecture planning model · simultaneous gaming scenario · 1 GiB = 1,073,741,824 bytes. CPU/GPU categories are attribution buckets, not independent process-footprint counters. The safety allowance is not a system reservation.</Text>
        <Text tone="secondary">macOS display buffers are included in the first row. Metal GPU allocations share the same memory pool and may already appear in the owning process's footprint. Do not add them again to summed process footprints. Browser-heavy launchers and large games can exceed this plan; admission and per-app quality profiles must account for them.</Text>

        <Table
          headers={["Runtime state", "Modeled memory", "What the figure includes"]}
          rows={[
            ["Manager open, apps closed", "60–120 MiB", "Native UI + lightweight supervisor; Wine stopped"],
            ["Warm idle", "250–450 MiB", "UI, helper, wineserver, translated host and loaded DLLs with a trivial app"],
            ["Idle release ceiling", "<500 MB decimal (<476.84 MiB)", "Complete idle process tree; test after settling"],
            ["Gaming", "App-specific working set above", "Game memory + Metal resources + runtime; idle ceiling does not apply"],
          ]}
          columnAlign={["left", "left", "left"]}
        />
        <Text size="small" tone="tertiary">Source: engineering targets · idle test after 60 seconds · exclude game assets from compatibility-overhead reporting, but include them in total system pressure.</Text>
        <Text tone="secondary">Representative warm-idle allocation: UI 60 MiB + supervisor 15 MiB + Wine/server/DLLs 110 MiB + translated code 35 MiB + lazily loaded graphics glue 30 MiB = 250 MiB. Measure the selected package rather than assuming these individual allocations.</Text>
      </Stack>

      <Grid columns="repeat(auto-fit, minmax(320px, 1fr))" gap={18}>
        <Card>
          <CardHeader>Pressure-aware reclamation</CardHeader>
          <CardBody>
            <Stack gap={8}>
              <Text>Observe memory-pressure events. On warning, release manager caches, defer background work and shrink reconstructible staging/graphics caches where the backend allows it.</Text>
              <Text>macOS controls compression and swapping. Release memory early; avoid broad locking of pages. A zero-swap guarantee is unavailable for arbitrary games.</Text>
              <Text>Only mark idle reconstructible Metal resources volatile after GPU work completes. Before reuse, make nonvolatile and rebuild if discarded. A purgeable heap affects every resource in that heap.</Text>
              <Text size="small" tone="secondary">Opaque D3DMetal resources cannot be purged safely by a separate launcher. Fine-grained management requires backend ownership or explicit hooks.</Text>
            </Stack>
          </CardBody>
        </Card>
        <Card>
          <CardHeader>Thermal and power governor</CardHeader>
          <CardBody>
            <Stack gap={8}>
              <Text>Start at a stable 30 FPS with a 720p–900p render target and moderate textures. At fair thermal state, defer optional work. At sustained serious state, reduce frame rate and rendering cost where controllable.</Text>
              <Text>At critical state, pause or substantially reduce work. Restore quality only after a sustained cooler interval. Read thermal state before registering for the current notification API.</Text>
              <Text>Neural Engine offload is appropriate only for a supported Core ML workload deliberately added to the product. It does not run Wine APIs, Rosetta translation or general shader compilation.</Text>
              <Text size="small" tone="secondary">Thermal states are advisory. Test sustained sessions on each actual Air model; throttling cannot be universally prevented.</Text>
            </Stack>
          </CardBody>
        </Card>
      </Grid>

      <Stack gap={12}>
        <H2>Compact base storage and cloned prefixes</H2>
        <Table headers={["Base component", "Planning allocation (decimal)", "Storage policy"]} rows={diskRows} columnAlign={["left", "right", "left"]} striped />
        <Text size="small" tone="tertiary">Source: engineering allocation model · clean installed base · 1 GB = 1,000,000,000 bytes. The 1.30 GB example is a budget, not a measured Wine/GPTK package size.</Text>
        <Text>Keep one immutable, versioned runtime and a clean template prefix. Clone the template on the same APFS volume for each app; writes diverge without duplicating unchanged blocks. APFS does not automatically deduplicate separately installed identical files. A content-addressed store can supply explicit clones for identical immutable files.</Text>
        <Text tone="secondary">Game data, extra redistributables, .NET/Mono/Gecko, source trees, SDKs, downloaded installers, obsolete runtime versions and growing shader caches require separate accounting. No hardlinks for mutable registry or DLL files. Cloning does not constrain eventual divergence.</Text>
      </Stack>

      <Stack gap={12}>
        <H2>Graphics backend capabilities and integration boundaries</H2>
        <Table
          headers={["Backend", "Intended application path", "Integration constraint"]}
          rows={[
            ["Wine + D3DMetal", "Direct3D 11 / 12 → Metal", "GPTK 2 is the requested pinned baseline; current Apple page describes GPTK 4. Verify the matching host and license"],
            ["Gcenx DXVK-macOS 1.10.3 + MoltenVK", "Direct3D 10 / 11 → Vulkan → Metal", "The release supports D3D10/11 and is not a drop-in replacement for bundled CrossOver libraries; test the whole engine tuple"],
            ["DXMT", "Direct3D 10 / 11 → Metal", "Open native Metal backend with documented spatial-upscaling and frame-rate configuration; test host compatibility"],
            ["WineD3D fallback", "Legacy Direct3D → host graphics implementation", "Compatibility fallback; benchmark before choosing for performance"],
            ["Native MetalFX spatial stage", "Final low-resolution color → presentation size", "Needs a Metal texture and presentation/command-buffer integration; no motion vectors required"],
            ["Native MetalFX temporal stage", "Low-resolution frame + depth + motion history → output", "Requires app-aware depth, motion vectors, jitter, exposure conventions and reset handling"],
          ]}
          columnAlign={["left", "left", "left"]}
        />
        <Text size="small" tone="tertiary">Source: component architecture and Apple MetalFX API requirements · capabilities depend on pinned runtime, OS and app. Select one D3D backend per profile; do not stack D3DMetal and DXVK for the same calls.</Text>

        <Grid columns="repeat(auto-fit, minmax(300px, 1fr))" gap={18}>
          <Stack gap={8}>
            <H3>Spatial pipeline</H3>
            <Text>Game render at 720p/900p → low-resolution color texture → MetalFX spatial scaler → output texture → native presentation.</Text>
            <Text tone="secondary">DXMT offers a documented spatial configuration for supported D3D10/11 apps. Other backends need a compatible presentation hook. Scaling a finished frame also scales the HUD. Keep input coordinates aligned with output and reduce actual render resolution, not merely the size of the macOS window.</Text>
          </Stack>
          <Stack gap={8}>
            <H3>Temporal pipeline</H3>
            <Text>Jittered low-resolution color + depth + motion vectors + exposure → MetalFX temporal scaler and history → output → correctly ordered HUD/presentation.</Text>
            <Text tone="secondary">A game-aware feature requiring verified motion/depth conventions and history reset on resize, camera cut and profile changes. An arbitrary launcher flag cannot supply these inputs. An opaque D3DMetal backend limits custom insertion.</Text>
            <Text tone="secondary">A licensed provider route exists in CrossOver 26: its documented DLSS-powered MetalFX option uses D3DMetal or DXMT with DLSS enabled in the game. Reuse only a supported provider integration under its terms; this is not a universal GPTK 2 toggle.</Text>
          </Stack>
        </Grid>
        <Text>Persist shader and pipeline caches where the chosen backend exposes them. Key binary pipeline caches by app build, shader content, runtime/backend, actual GPU identity/model and exact OS/driver build. GPU-family keys are suitable only for portable intermediates. Warm representative scenes before play; precompilation reduces known stalls but cannot cover undiscovered shaders or every pipeline specialization.</Text>
      </Stack>

      <Divider />

      <Stack gap={12}>
        <H2>Native integration and release gates</H2>
        <Grid columns="repeat(auto-fit, minmax(300px, 1fr))" gap={18}>
          <Stack gap={8}>
            <H3>Launcher, files and windows</H3>
            <Text>SwiftUI manager + AppKit window integration + process supervisor. Use one-click app manifests, per-app launch bundles for Dock icons, drag-and-drop installers and per-app dependency records.</Text>
            <Text size="small" tone="secondary">Keep profiles external to an immutable signed launcher: modifying a bundle invalidates its seal. Generated local wrappers need an explicit ad-hoc/signing strategy, and Wine-window/Dock association requires an adapter test.</Text>
            <Text>Expose only user-selected folders through Wine drive mappings. Pass bookmarks to receiving helpers and resolve access there. A drive whitelist alone is not a process security boundary for an unsandboxed engine.</Text>
          </Stack>
          <Stack gap={8}>
            <H3>Controller and audio bridges</H3>
            <Text>GameController state → normalized timestamped input → low-overhead shared state → XInput shim. Treat DualSense adaptive triggers, motion and touchpad as explicit extensions.</Text>
            <Text>Start with Wine's existing CoreAudio driver. A custom bridge uses preallocated buffers and C/C++ real-time callbacks. At 48 kHz, 128–256 frames is 2.67–5.33 ms per buffer, not end-to-end latency.</Text>
          </Stack>
        </Grid>
        <Table
          headers={["Release gate", "Evidence required"]}
          rows={[
            ["Idle memory and base disk", "Full idle process tree <500 MB; installed base <2.00 GB decimal; record actual measurements"],
            ["APFS clones", "Create two prefixes, mutate one registry/DLL, verify independent contents and incremental container growth"],
            ["8 / 16 GiB gameplay", "30–60 minute sessions; memory pressure, swap growth, VM/Metal attribution and frame-time percentiles"],
            ["Fanless sustained performance", "Actual Air model, power source and ambient conditions; steady FPS, thermal state and power tracing"],
            ["Shader cache correctness", "Cold/warm sessions and invalidation after app, runtime, GPU/OS changes"],
            ["Native integration", "Focus/fullscreen/DPI/IME, file access after restart, controller reconnect, audio route changes and underruns"],
          ]}
          columnAlign={["left", "left"]}
        />
        <Text size="small" tone="tertiary">Source: proposed engineering acceptance plan · release validation remains to be performed on the actual runtime and target hardware.</Text>
      </Stack>

      <Stack gap={10}>
        <H2>Primary references</H2>
        <Text size="small" tone="secondary">The links support API behavior and component roles. Resource budgets and product policies above are explicitly modeled engineering decisions.</Text>
        <Table headers={["Reference", "Supports"]} rows={sources.map((source) => [<Link href={source.url}>{source.name}</Link>, source.use])} columnAlign={["left", "left"]} framed={false} />
        <Text size="small" tone="tertiary">This artifact contains inline research data only; it makes no network requests and does not launch or modify a Windows application.</Text>
      </Stack>
    </Stack>
  );
}
