# Native MVP validation

Validated 12 October 2026 on Apple Silicon with the installed Command Line Tools, Swift 6.3.3 and Python 3.14.

- Debug and release native builds passed.
- `swift run --jobs 2 ZENChecks`: **21 checks passed**. These cover private catalog persistence, schema/duplicate rejection, exact argv, dry-run behavior, installer option isolation, invalid paths, corrupt-catalog preservation, non-destructive library removal, and real process output/exit handling. Follow-up checks exercise progress before child exit, UTF-8 split across pipe reads, malformed output at EOF, restoration of intentionally blank settings, transactional save failure/retry, and unchanged state after failed app/settings saves.
- The Command Line Tools lack XCTest; the native check harness uses Foundation and needs no full Xcode installation.
- `bash scripts/build-app.sh` produced `.build/app/ZEN.app`; Info.plist lint and strict local ad-hoc signature verification passed.
- The application was actually launched. Accessibility inspection showed its library, onboarding, profile editor, settings control and activity area. Further UI automation was interrupted by the native automation connection closing, so the full click-through is not claimed as passed.
- The lifecycle manager's opt-in installed CrossOver provider passed 37 fake-runtime checks, including retention of the prefix lock after a failed foreground loader leaves helpers running. A real isolated `win10_64` bottle initialized successfully using the installed CrossOver 26.3; its initial disk usage was approximately 309 MiB.

## Requested Windows application

The downloaded `winx64` media is the Ansys 2025 R2 installer. It was launched through the isolated installed-CrossOver provider. The installer log subsequently reported completion **with warnings/errors**. Selected Electronics Desktop Student files are present; prerequisite logs reported successful VC++ and .NET installation. The installed test prefix occupies approximately 36 GiB including application files and installer temporary data. This application payload is separate from the blank-prefix and runner-base budgets in the blueprint.

The decisive configuration failure occurred in `ConfigureThisMachine.exe` while creating a Windows Start Menu shortcut through COM. It was the first configuration action, so later binary registration and GPU configuration did not run. The installation-directory registry value exists; later environment and MATLAB integration steps were not reached. File presence and prerequisite completion do not establish that Electronics Desktop works.

A cooperative `wineboot.exe --end-session --shutdown` request did not finish. After confirming the installer completion record and that its log had been unchanged for over ten minutes, the test prefix was stopped with its explicitly bound `wineserver -k`. The managed installer job and shutdown request then exited. Other CrossOver bottles were left running.

Two ordinary `-Iconic -RunScriptAndExit` attempts started Electronics Desktop Student and produced application batch logs. Both logs reported `Error executing script`; neither produced an entry marker, success marker or saved project. The second script used builtins only and attempted to write a marker before model commands, which narrows the failure to script initialization or initial path access. The bundled `ipy64.exe` separately executed a one-line print successfully through the same manager. A missing or completely unusable IronPython interpreter is therefore not established as the cause. The application's logs returned through a process that exited zero; this demonstrates why process status alone is insufficient to report compatibility.

The smoke tests use the documented [2025 R2 command-line interface](https://ansyshelp.ansys.com/public/Views/Secured/Electronics/v252/en/Subsystems/HFSS/Content/GettingStarted/RunningANSYSElectronicsDesktopfromacommandline.htm) and [HFSS scripting APIs](https://ansyshelp.ansys.com/public/Views/Secured/Electronics/v252/en/Subsystems/HFSS/Subsystems/HFSS%20Scripting/Content/CreateBox.htm). No modeler, save or solver success is claimed. A private registration-only XML recipe is prepared for the vendor configuration tool if diagnosis shows that repair is needed; it leaves vendor files unchanged and omits Windows GPU setup. That repair remains unexecuted.

The Mac was unlocked and native UI access recovered, but the user requested a pause before interactive application verification. The native app's complete click-through and Ansys's interactive main window remain unverified. The rebuilt native bundle passed release packaging and signature checks with the current fixes.

No existing CrossOver bottle was modified and no third-party runtime binaries were bundled or committed. Native process memory, Windows compatibility, graphics, sustained performance and thermal measurements remain to be completed.


## Follow-up verification

The rebuilt app was restarted and an Ansys entry was created through the native editor. Saving persisted the entry in the private catalog, and ZEN remained running. The native-control connection closed during save; full interactive verification is still incomplete. Registration repair succeeded in the isolated Ansys prefix, but the project scripts remain blocked by an unimplemented CLR host method. See [the application verification report](ANSYS_VALIDATION.md) for the latest results and the prepared, unexecuted native .NET Framework trial.

The user subsequently confirmed that launching Ansys from the saved ZEN entry opened a responding main window. The approved native Framework trial skipped because a newer compatibility release was advertised, including after the registered Mono-support uninstall; the original support MSI was restored. Scripting and project-save verification remain incomplete. See the application report for the executed dependency trial.


## Folder-import follow-up

All 21 native checks pass after adding directory discovery and draft autofill. The added coverage includes ambiguous/helper-only results, bounded scans, linked path refusal, engine checksum validation, accepted engine-entrypoint symlinks, invalid host-command directories, matching managed-prefix inference and separate-prefix defaults. Debug products and release packaging passed. The updated ZEN process was launched on the desktop; the native-control connection closed before its updated window could be inspected, so the new controls are verified by code/checks rather than a completed automated click-through.

A reboot cleared the former temporary test prefix. A new persistent APFS test clone was made from the existing ANSYS bottle without modifying the original. During subsequent work, the installed CrossOver executable paths became unavailable. Windows execution is blocked until a usable engine is restored or replaced; earlier successful launch results remain historical observations. Private test state is now ignored under `.local-tests/`.

The user subsequently selected open-source Wine. A separate runtime and fresh prefix passed basic 32/64-bit execution and Ansys's external Python/COM imports. This test setup exceeds the base storage target, and actual Ansys project/window verification remains pending. See [the executed Wine foundation checks](WINE_VALIDATION.md).
