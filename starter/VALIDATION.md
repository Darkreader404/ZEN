# Starter validation

Validated on October 12, 2026 with the locally available Python 3.14.0. These are reference-code checks, not measurements of a Wine engine or Windows game.

- `bash -n bin/zen-run adapters/gptk2-overlay-sample.sh`: passed.
- `python3 -m py_compile zen_runtime.py tests/test_runtime.py`: passed.
- JSON parsing for two example manifests and two example profiles: passed.
- `python3 -m unittest discover -s tests -v`: **30 passed** in 9.726 seconds from the repository path with spaces after adding optional prefix activity waiting.

Coverage includes exact argv forwarding with spaces and shell metacharacters, shell entrypoint forwarding, MSI argument ordering, default and explicit working directories, dry-run cwd reporting, invalid-cwd refusal, malformed manifest-object refusal without a traceback, explicit 64-bit prefix creation, entrypoint checksum refusal, manifest/prefix matching, profile/backend refusal, inherited Wine/graphics-variable isolation, exit-code propagation, managed locks, busy-prefix clone refusal, explicit full-copy fallback, and independent writes after a real macOS `cp -cR` clone of fake fixture data. A racing empty destination was inserted immediately before publication; the real macOS `renamex_np(..., RENAME_EXCL)` call refused replacement and preserved its inode. Unsupported-platform publication was also verified to fail without mutation. The GPTK preparation adapter was exercised only in dry-run and missing-private-marker refusal paths; no Apple payload was copied.

The Darwin exclusive-rename constant/signature was checked against the installed macOS SDK `usr/include/sys/stdio.h` (`RENAME_EXCL = 0x00000004`). The Linux `renameat2(..., RENAME_NOREPLACE)` branch follows the Linux man-pages interface, but was not executed on this macOS host; unsupported libc/filesystem behavior fails closed.

The `--wait-for-exit` checks verify opt-in `wineserver -w` after successful launch and MSI installation, no wait after a failed foreground invocation, dry-run wait metadata without either command starting, waiter error-code propagation, and a lifecycle lock held while fake prefix activity remains alive. A competing launch was refused during the waiter and succeeded after it completed. These checks track per-prefix activity and do not establish an exact game PID or child-game exit status.

No actual Wine runtime was installed or invoked. No `.exe`/`.msi` fixture was executable code. No game, Metal backend, Rosetta performance test, temperature benchmark, or memory-load benchmark was run. All generated test prefixes were temporary and were removed by the test harness. The test harness performs no Git operations.
