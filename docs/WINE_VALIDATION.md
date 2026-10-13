# Open-source Wine foundation checks

Executed on 12 October 2026 on Apple Silicon, macOS 26.6.2. The separately downloaded test engine is the [Switchyard Wine release at revision 34a09170d37](https://github.com/jungwuk-ryu/switchyard-wine/releases/tag/runtime-34a09170d37), based on Wine 11.12. It is an independent fork, not a ZEN-bundled runtime.

## Executed results

- The ZIP's 771,549,790-byte size and SHA-256 `5494498f72b2b25bbde7cc74ae4e1afca449e76b75f6a1993a3986d34ac09491` matched the publisher's pinned release configuration. Archive paths and all 35 links were checked before extraction.
- Strict signature verification passed for the real Wine loader and wineserver, identifying Developer ID team `M3CULMDKU3`. Local `spctl` execute assessment returned “valid code but does not seem to be an app” for these command-line binaries. This does **not** establish locally verified notarization or acceptance of the complete runtime tree.
- ZEN's `wine` provider verified its pinned wrapper/server hashes. The wrapper supplies the runtime-relative libraries; it was retained rather than bypassed. The version command exited zero and reported `source-2026.07.14-162-g34a09170d37`.
- A fresh, separate managed 64-bit prefix initialized successfully and reached its ready state. Its engine identity was not substituted into a CrossOver prefix.
- Windows `system32/cmd.exe` (PE machine `0x8664`) printed the expected 64-bit check marker. `syswow64/cmd.exe` (`0x014c`) printed the expected 32-bit marker. Both were launched through ZEN's lifecycle manager with prefix waiting and exited zero.
- An independent APFS clone of the installed Ansys application payload was placed inside the new prefix. The source bottle's registry and system DLLs were not copied. Ansys's bundled Windows CPython **3.10.16, 64-bit** started and imported `win32com.client` and `pythoncom`, printing both expected markers and exiting zero.

These establish Wine startup, basic 32/64-bit execution and the external Python/COM foundation. They do not establish Ansys installation completeness, COM server registration, window rendering, geometry creation, project saving or solver operation. The preserved application copy and original bottle were not run under the replacement engine.

## Vendor registration trial

The copied vendor configuration tool's help invocation exited zero without output. It was then launched in the new prefix with a separate registration-only XML recipe and the application directory as its working directory. This recipe excludes shortcut and Windows GPU actions; the vendor files remain unchanged.

The actual registration invocation remained active without output or verified desktop COM ProgIDs. Because the native window connection was unavailable, the trial was stopped using the wineserver bound only to this fresh test prefix, then waited to completion. Partial prefix state was preserved. The manager subsequently returned zero, but **registration is not confirmed**: this was a deliberately stopped trial, not a completed configuration result. No model/save script or solver was executed. Further application testing needs the tool's actual state diagnosed before a registration retry.

## Dependency diagnosis on 13 October

The configuration tool's saved help log identifies `-i` / `--install-dir` / `--install-path`, `--xml-path`, verbosity and output-redirection options. A follow-up supplied the explicit application installation path with the registration-only recipe. It completed with exit code **5**; the vendor log shows `reg_ansysedtsv.exe -RegServer` failing with **3221225781 (`0xC0000135`)**, followed by failed DLL registrations. No successful desktop registration is claimed.

A controlled loader trace of that exact registration command identifies missing **`mfc140.dll`**, required by the copied Ansys binaries. Other missing Ansys DLL messages are part of the resulting dependency cascade. The executable cannot load completely in this fresh prefix; copying application files alone was insufficient. The Ansys media contains a matching Microsoft VC++ x64 redistributable for dependency repair. Its license review and installation are pending, followed by registration and actual project/save checks. No arbitrary DLL download, copied system-DLL workaround or embedded-CLR repair was used.

ZEN was opened again and its process remained present, but the supported native app connection still closed before window inspection. A lightweight Foundation collector reported macOS thermal state `nominal` during this bounded check; this is a state observation, not a temperature measurement or sustained-performance result. Performance work remains unbenchmarked. Current application testing is limited to Ansys as requested.

## Approved VC++ repair and registration

After explicit license approval, the Ansys-supplied Microsoft Visual C++ 2015–2022 x64 runtime **14.38.33130.0** was installed only in the isolated Wine prefix, with quiet operation and no restart. Its approved package hash was verified before execution. Both `vcRuntimeMinimum_x64` and `vcRuntimeAdditional_x64` reported result `0x0`; the bundle's apply and exit results were zero, with no restart requested. Native `mfc140.dll` and `mfc140u.dll` are now present in `system32`.

Repeating the supported registration-only configuration completed with exit code **0**. Its vendor log reports **Done** for all five registration targets, and `Ansoft.ElectronicsDesktopStudent.2025.2` entries now exist in the prefix registry. This resolves the observed MFC dependency and registration failures; it does not establish every installer prerequisite or application feature.

The copied Student application was started using `-Iconic`. A bounded Windows process scan found exactly one executable at the expected installed path and identified its Windows PID. The managed application remains open for the next check. The full external COM geometry/save/reopen script was deliberately deferred when insufficient work-block time remained. A later read-only desktop readiness request was also refused by the deadline guard before starting. **Window response, project creation/saving, solver operation and performance improvement remain unverified under this engine.** The original bottle and preserved application copy were left unchanged.

## Automation attachment check

The user subsequently reported an error before the earlier Ansys window closed; its exact text is still pending. A supervised diagnostic relaunch was started. The first combined startup probe encountered a bounded helper timeout, so a separate foreground supervisor was retained for the next read-only check. That check identified the expected application process but failed when resolving the selected automation name, with **`0x800401F3` (invalid class string)**. No geometry or project-save operation ran.

The registry entries previously identified as `Ansoft.ElectronicsDesktopStudent.2025.2` are **file associations**, containing an icon and shell open command but no CLSID mapping. Their presence does not establish a usable COM automation class. The five vendor registration actions still reported success; the correct supported automation route requires separate verification. No CLSID or registry mapping was invented to force attachment.

Error-only Wine output also mentioned the Visual Studio Setup query class `{177F0C4A-1CD3-4DE7-A32C-71DBBB9FA36D}`. [Microsoft identifies that GUID as the Visual Studio Installer query API](https://devblogs.microsoft.com/setup/workaround-for-0x8007007e-when-trying-to-to-locate-an-instance-of-visual-studio/). This identifies the diagnostic message, not its causal role in Ansys startup. No Visual Studio installation or repair was attempted on that basis. The application startup journal had not appeared when inspected, and actual window rendering remains unverified.

## Storage and compatibility boundaries

Summing regular-file lengths without following symlinks measured **2,297,362,956 bytes** in the extracted runtime and **2,098,554,327 bytes** in the fresh prefix, excluding the copied Ansys payload. Their approximately **4.396 GB logical total fails the 2 GB base target**. This is logical file accounting, not unique APFS allocation or volume growth; clones, hard links and filesystem compression require separate physical-storage measurement. The full signed release remains intact for testing. A smaller purpose-built distribution needs dependency and optional-component analysis, followed by independent validation.

The [fork's pinned CLR implementation](https://github.com/jungwuk-ryu/switchyard-wine/blob/34a09170d3754522dc55416617c6754dd2d9a086/dlls/mscoree/metahost.c#L605) still leaves `CLRRuntimeInfo_IsLoadable` unimplemented. Switching engines therefore does not by itself fix the earlier embedded IronPython host failure. Successful external CPython imports are a separate result.

Next application checks require attachment to the identified, otherwise empty test instance through local COM. A private bounded script is prepared to create one vacuum box, save a fresh HFSS project, close/reopen it and verify geometry. It has not been executed. No gRPC server was enabled.

ZEN's updated process remains present, but native controls still fail to attach with a closed-pipe error on the unlocked Mac. Updated-window verification remains pending. No idle-memory, graphics, power or thermal benchmark is claimed. Runtime binaries, application payloads, private manifests, scripts and raw logs remain outside Git; macOS security and normal licensing were preserved.
