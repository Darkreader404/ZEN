#!/bin/bash
# Developer preparation example, not an installer or an ABI compatibility test.
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo 'Usage: gptk2-overlay-sample.sh /private/matched/WineRoot /mounted/GPTK2/redist/lib [--apply]' >&2
  exit 2
fi
wine_root=$1
redist_lib=$2
mode=${3:---dry-run}
case "$wine_root" in /*) ;; *) echo 'Wine root must be absolute' >&2; exit 2 ;; esac
case "$redist_lib" in /*) ;; *) echo 'redist/lib path must be absolute' >&2; exit 2 ;; esac
if [[ ! -d "$wine_root/lib" || ! -d "$wine_root/bin" || ! -d "$redist_lib" ]]; then
  echo 'Expected a private matched Wine root with bin/lib and an existing GPTK2 redist/lib' >&2
  exit 2
fi
case "$mode" in
  --dry-run)
    printf 'Preparation only: /usr/bin/ditto %q %q\n' "$redist_lib" "$wine_root/lib"
    echo 'Read the selected Apple package instructions and verify the Wine pairing first.'
    ;;
  --apply)
    if [[ ! -f "$wine_root/.zen-private-build" ]]; then
      echo 'Create .zen-private-build only in an unused private copy of the verified matched engine.' >&2
      exit 2
    fi
    if [[ ! -x /usr/bin/ditto ]]; then
      echo 'This preparation example requires macOS ditto' >&2
      exit 2
    fi
    /usr/bin/ditto "$redist_lib" "$wine_root/lib"
    echo 'Overlay copied. Audit/sign the full tree and compute manifest hashes after preparation.'
    ;;
  *) echo 'Only --dry-run (default) and --apply are supported' >&2; exit 2 ;;
esac
