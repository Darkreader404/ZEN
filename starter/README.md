# Zen runner starter: reference lifecycle manager

This is reviewable starter code, not a finished Wine engine or a verified game runner. It installs nothing, bundles no Wine/Apple/Microsoft binaries, and makes no FPS, thermal, RAM, or compatibility claims. Development requires Python 3; supply an absolute `ZEN_PYTHON` path if `python3` is not on your PATH.

## Select and pin an engine

Use a privately installed, version-pinned macOS Wine engine with new WoW64, or the **exact matched historical GPTK 2 evaluation environment**. Read its own release notes and Apple's package Read Me. The manifest explicitly names the actual executable: modern Wine 11 uses `wine`, while the selected GPTK 2 engine may use `wine64`. Do not infer one from the other.

Copy an example manifest to a working JSON file. Replace every placeholder with absolute paths, an exact build/version identifier, and actual executable SHA-256 values (`shasum -a 256 /absolute/path`). Pin and audit the complete runtime and dependency tree; these examples verify **entrypoint hashes only**, not every loaded DLL/framework or a downloaded archive. A production distribution needs signed bundle/library validation, a full immutable artifact inventory, licenses, and notarization. A new manifest fingerprint requires a new prefix or a deliberate migration tool; this manager does not silently migrate prefixes.

`host_argv_prefix` is an argv array. The Rosetta examples use `/usr/bin/arch -x86_64`; it is not a PE-to-Mach-O compiler. A permitted native ARM64EC/FEX runtime would need a separate manifest, signed capabilities, ABI/page-size setup, and validation. Do not disable SIP or assume an ordinary upstream FEX package is a ready macOS engine.

## Opt-in installed CrossOver provider

`manifests/crossover.example.json` describes the user's separately installed CrossOver using `provider: "crossover"` and explicit `bottle_template: "win10_64"`. Pin the exact installed version and hashes of its public `wine` wrapper, public `wineserver`, and supported `cxbottle` creator. No CrossOver binaries, libraries, license data, or configuration are bundled or copied by this provider. Normal vendor licensing remains in effect; the manager uses the supported public wrapper rather than a private Wine loader.

CrossOver's wrapper derives `WINEPREFIX` from its bottle selection, so setting raw `WINEPREFIX` alone does not bind a requested bottle. Every managed Wine invocation therefore supplies `--bottle ABSOLUTE_PREFIX --scope private --no-gui`, and the manager controls `CX_BOTTLE`, `CX_BOTTLE_PATH`, and a separate unused managed-bottle path. It removes inherited `CX_*` state and refuses manifest/profile attempts to override the binding or initialization markers. The user's `HOME` and normal installed-product licensing are preserved.

Initialization calls `cxbottle --create --bottle ABSOLUTE_PREFIX --scope private --template win10_64`. It locks the private parent while keeping the prefix absent for the vendor creator, verifies the resulting bottle configuration and registry, then adds the managed marker. Existing prefixes are refused. It never selects `default`, sets a default bottle, exports associations with `--install`, or invokes an existing bottle for a smoke test. Prefix waiting uses the public wineserver entrypoint with that exact requested `WINEPREFIX`. The generic Wine provider remains the default for manifests without a `provider` field.

## Lifecycle examples

All paths below are placeholders to replace. Each application argument is forwarded as a separate argv element. There is no `eval`, shell string execution, Homebrew install, download, registry rewrite, or process kill.

Launches default to the executable's parent as their working directory; MSI installation defaults to the installer's parent. Use `--cwd /existing/absolute/directory` before `--` to override it. Dry-run JSON reports the actual intended `cwd`, argv, and runtime environment.

Add `--wait-for-exit` to `launch` or `install-msi` before `--` to keep the manager running after the foreground invocation until `wineserver -w` reports that the **prefix's Wine activity** has exited. Its lifecycle lock remains held through this wait, including when the foreground command fails: a failed launcher can leave helpers alive. This can include launchers, child applications, and background Wine services; it does not identify an exact game PID or establish the game's exit status. A nonzero foreground exit status is preserved after waiting; otherwise the waiter's exit status is returned. There is no wait timeout, stop, or kill command in this mode: close applications normally. Default launches still return after the foreground invocation.

With `--dry-run`, neither command starts. JSON adds `wait_for_exit`, `wait_scope` (`"prefix"` when requested), and `wait_argv`; this wait would execute after the foreground invocation regardless of its exit status. These fields are false/null when waiting was not requested.

```bash
export ZEN_PYTHON=/absolute/path/to/python3
export ZEN_STARTER=/absolute/path/to/this/starter
export ZEN_ENGINE=/absolute/path/to/your/pinned-engine.json
export ZEN_PREFIX=/absolute/path/to/new-prefix

"$ZEN_STARTER/bin/zen-run" --engine "$ZEN_ENGINE" check
"$ZEN_STARTER/bin/zen-run" --engine "$ZEN_ENGINE" init --prefix "$ZEN_PREFIX" --dry-run
"$ZEN_STARTER/bin/zen-run" --engine "$ZEN_ENGINE" init --prefix "$ZEN_PREFIX"

"$ZEN_STARTER/bin/zen-run" --engine "$ZEN_ENGINE" launch \
  --prefix "$ZEN_PREFIX" --exe '/absolute/path/Game Folder/game.exe' \
  --profile "$ZEN_STARTER/profiles/default.json" -- --example-option 'one argument with spaces'

"$ZEN_STARTER/bin/zen-run" --engine "$ZEN_ENGINE" install-msi \
  --prefix "$ZEN_PREFIX" --msi '/absolute/path/installer.msi' -- /qn

"$ZEN_STARTER/bin/zen-run" --engine "$ZEN_ENGINE" clone \
  --source "$ZEN_PREFIX" --destination /absolute/path/to/absent-clone --wait-timeout 5
```

Cloning requires a ready managed prefix, no competing managed operation, and an exited Wine server. The manager probes `wineserver -w` and refuses if it times out. **It never uses `wineserver -k`.** A timed-out wait stops only the local waiting probe. Close Wine applications normally. All prefix launches and mutations must go through this manager: an external launcher can race the quiescence check. Prefixes are organizational separation, not a security sandbox for Windows programs.

The APFS path uses macOS `/bin/cp -cR` on the same volume. It refuses an automatic full-copy fallback. `--allow-full-copy` explicitly selects an ordinary copy for development/portability and may consume the prefix's full logical size. Destination publication happens after copying completes using atomic exclusive rename: macOS `renamex_np(..., RENAME_EXCL)` or Linux `renameat2(..., RENAME_NOREPLACE)`. An existing or racing destination is preserved, including an empty directory. If the OS/libc/filesystem lacks that primitive, publication fails without a replacing-rename fallback. Source/destination must be separate non-nested directories. Confirm actual physical allocation separately; `du` and logical file sizes alone do not prove APFS sharing. Keep clone copies on a single APFS volume; APFS cloning is explicit copy-on-write, not automatic content-based deduplication.

The lifecycle lock covers the foreground Wine invocation and, when requested, the subsequent prefix activity wait. Wine can leave children/services active after a default foreground-only launch returns; the server probe independently protects cloning. This reference does not provide exact game process-tree management or stop buttons.

## Historical GPTK 2 preparation adapter

`adapters/gptk2-overlay-sample.sh` prints the exact, quoted preparation command by default. It accepts two explicit absolute paths: an **unused private copy of the matched GPTK Wine root**, and the selected Apple GPTK 2 package's `redist/lib`. The supplied Apple Read Me and wrapper instructions take precedence over this example. Do not overlay GPTK 2 onto arbitrary current Wine, rename loaders, or run a latest Homebrew formula expecting a historical pairing.

```bash
"$ZEN_STARTER/adapters/gptk2-overlay-sample.sh" \
  /absolute/private/MatchedGPTKWine '/Volumes/Your Verified GPTK2/redist/lib'
```

If the exact package instructs this historical layout, prepare a private matched engine outside any active prefix; create its `.zen-private-build` marker deliberately and add `--apply`. The adapter then uses `ditto` to copy the entire `redist/lib` tree into the private engine's `lib`. Compute the final inventory/hashes and sign after preparing. This script checks paths and layout only; it cannot establish DLL ABI compatibility, permission to distribute D3DMetal, or backend functionality. It makes no DLL override or ESYNC/MSYNC assumptions. The `gptk2.example.json` manifest is a direct-launch template for an engine whose supplied wrapper permits that invocation.

## DXMT profile: documented spatial upscaling only

Use the DXMT example only with a separately validated DXMT engine/prefix and a manifest declaring `graphics_backend: "dxmt"`. Install/select matching DXMT DLLs using that engine's documented per-prefix recipe; the manager does not apply universal `WINEDLLOVERRIDES`. Point `DXMT_CONFIG_FILE` at an absolute copy of `profiles/dxmt-30-spatial.conf`.

The only DXMT tuning keys used here are documented upstream: `d3d11.preferredMaxFrameRate = 30`, `d3d11.metalSpatialUpscaleFactor = 2.0`, and environment `DXMT_METALFX_SPATIAL_SWAPCHAIN=1`. Choose a frame-rate divisor of your display's refresh. The 2.0 scale gives 720p-to-1440p output; it is not automatically the MacBook display's native resolution. It scales the finished swapchain including UI, does not force a game to render internally at 720p, and does not provide temporal motion/depth data. Configure the game's render resolution separately.

Primary references: [DXMT customization](https://github.com/3Shain/dxmt/blob/main/docs/CUSTOMIZATION.md), [DXMT config reference](https://github.com/3Shain/dxmt/blob/main/dxmt.conf), [Wine 11.0 release notes](https://github.com/wine-mirror/wine/blob/wine-11.0/ANNOUNCE.md), [Wine ARM64 macOS developer discussion](https://list.winehq.org/hyperkitty/list/wine-devel@list.winehq.org/thread/CKG5CEN2BE5VRXZ7O7NX4YUSBH3247WH/?sort=thread), [Apple exclusive-rename support](https://developer.apple.com/documentation/foundation/urlresourcekey/volumesupportsexclusiverenamingkey), [Linux renameat2 reference](https://man7.org/linux/man-pages/man2/rename.2.html).

## Checks

```bash
bash -n bin/zen-run adapters/gptk2-overlay-sample.sh
python3 -m py_compile zen_runtime.py tests/test_runtime.py
python3 -m unittest discover -s tests -v
```

The tests use a fake Wine executable, fixture `.exe`/`.msi` files, and temporary prefixes. They verify argument integrity, hashes, prefix architecture, profile matching, inherited-variable isolation, exit codes, lifecycle exclusion, quiescence refusal, and independent cloned-file writes. The macOS test exercises the real `cp -cR` primitive only with fake prefix data. They are not Wine compatibility, GPU, frame-time, memory, or thermal benchmarks.
