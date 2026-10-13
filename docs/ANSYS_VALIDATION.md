# Ansys 2025 R2 compatibility verification

The CrossOver results below were obtained on 12 October 2026 using its 26.3 public wrappers and an isolated managed win10_64 prefix. The downloaded media installs Electronics Desktop Student; the application identifies itself as 2025.2.4.

**Current follow-up:** a reboot removed that temporary test prefix and its baseline. CrossOver later became unavailable. The user selected open-source Wine; a new separate prefix runs basic Windows commands and Ansys's bundled external Python/COM imports. The approved VC++ x64 repair and all five vendor registration steps now pass. The application process has started and its Windows identity is verified; window response and model/save/solver checks remain pending. See [the replacement runtime checks](WINE_VALIDATION.md). References below to the former test prefix and baseline describe historical state, not currently available recovery points.

**Result: basic interactive launch is user confirmed; scripting and project workflow remain unverified.** The user reported that the main window was open and responding after launching it from ZEN. Automated script checks still fail before an HFSS project is created or saved. A zero loader/wineserver exit status is not sufficient evidence of application success.

## Installation and repair

The installer completed with warnings/errors. VC++ and .NET 8 prerequisites reported success, and the selected application files are present. ConfigureThisMachine failed at its first Start Menu shortcut COM action, before binary registration and Windows GPU configuration. Later environment and MATLAB integration steps were also not reached.

The test prefix's registry was backed up. The unmodified vendor configuration tool was then invoked using its supported XML-path option with a separate recipe containing only RegisterBinary. It completed with return code zero, and all five registration targets reported success: reg_ansysedtsv.exe, MathMod.dll, SDBCtrl.dll, Sim2000.dll and SimplorerCompEngine.dll. Electronics Desktop Student COM ProgIDs appeared afterward. The vendor XML and executable were left unchanged; Windows GPU actions were omitted. This repairs the registration omission without claiming that the whole original configuration sequence completed.

## Executed application checks

Ordinary documented -Iconic -RunScriptAndExit launches produced Electronics Desktop batch logs. A fresh HFSS geometry/save script failed without producing a project. A builtins-only diagnostic, followed by a one-line marker script, also failed before writing an entry marker. Moving the scripts and output to the prefix's C: drive did not change this result. The marker still failed after registration repair.

The bundled standalone ipy64.exe successfully executed a print command. This proves that standalone IronPython can start; it does not establish that the application's native CLR host works.

A controlled CLR trace showed CLRCreateInstance, GetRuntime for v4.0.30319, and CLRRuntimeInfo_IsLoadable, with no subsequent runtime-host interface or script startup. Read-only disassembly of the installed CrossOver mscoree.dll confirmed that IsLoadable returns E_NOTIMPL (0x80004001). [Wine 11's source has the same unimplemented method](https://github.com/wine-mirror/wine/blob/wine-11.0/dlls/mscoree/metahost.c#L605). The trace and binary inspection identify a CLR-host compatibility blocker before Python executes; registration alone cannot resolve it.

CrossOver's public Wine wrapper overrides WINEDEBUG using its CX_DEBUGMSG/--debugmsg setting. The first WINEDEBUG-only profile therefore yielded an empty trace. A private profile supplying CX_DEBUGMSG captured the relevant calls; this is an engine-specific diagnostic setting.

Direct VBScript was not used as a workaround: the [2025 R2 scripting guide](https://ansyshelp.ansys.com/public/Views/Secured/Electronics/v252/en/PDFs/MaxwellScriptingGuide.pdf) states that direct VBScript/JavaScript support was removed. The test uses the ordinary [Ansys command-line scripting interface](https://ansyshelp.ansys.com/public/Views/Secured/Electronics/v252/en/Subsystems/HFSS/Content/GettingStarted/RunningANSYSElectronicsDesktopfromacommandline.htm), without Student beta scripting features or license edits.

## Native launcher and remaining verification

The rebuilt ZEN application was restarted. Its entry editor was observed, populated through native controls, and saved successfully; the private catalog contains the requested Ansys entry. ZEN remained running afterward. The native-control connection closed during save and reconnecting did not restore it, so complete click-through, Ansys window rendering and interactive input remain unverified.

A quiescent APFS copy-on-write clone of the test prefix was created successfully before further dependency changes. Microsoft's official .NET Framework 4.8 offline installer was downloaded and its included English license extracted for review. The user reviewed and confirmed the license terms and authorized a Framework 4.8 installation trial. Its actual results are below. The [official runtime download](https://dotnet.microsoft.com/en-us/download/dotnet-framework/net48) is separate from the .NET 8 prerequisite already installed by Ansys.

The installed test prefix uses approximately 36 GiB including application payload and installer temporary data, compared with about 309 MiB when blank. These application files are outside the runner-base budget. No idle-memory, graphics, solver, sustained-performance or thermal success is claimed. Existing CrossOver bottles were preserved. Private manifests, registries, license documents, raw logs and proprietary binaries are outside Git.


## Native Framework trial and restored dependency state

The approved official offline installer was run quietly with no restart. It returned success, but its actual log reported a success blocker: a Framework 4.8 or later release was already installed. The existing compatibility registration advertised Release 533320. No native Framework CLR was installed.

Wine Mono Windows Support 10.4.1 was then removed through its registered MSI product, bound only to this private prefix, following [Wine Mono's native-Framework preparation guidance](https://github.com/wine-mono/wine-mono#composition). A launch from ZEN temporarily held the prefix lock; dependency changes were correctly refused until the user closed that application. The user confirmed that Ansys's main window was open and responding during that launch. This is user-reported window behavior, not an automated rendering/modeler check.

Retrying Microsoft's installer after Mono's removal produced the same newer-Framework success blocker. A code-zero result again meant skip, not native installation. The original support MSI was reinstalled from the existing CrossOver distribution, and its product registration was verified present. The trial leaves the prefix's original support package restored; the quiescent APFS baseline remains available and unchanged. No whole-prefix rollback discarded application files, settings or user projects.

The remaining repair requires diagnosing the engine's Framework detection and its supported native-.NET recipe, then repeating the marker/project test with an actual native CLR. The existing DLL-host stub was not patched, and registry keys were not hand-deleted to force a claimed success. Native UI automation still reports a closed connection despite renewed access; automated interactive validation remains pending.
