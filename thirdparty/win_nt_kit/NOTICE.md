# win_nt_kit — vendored freestanding NT kernel headers

These files are copied unmodified from:

- Upstream: https://github.com/SharkyWoA/SM8550Kit
- Commit: `beffc49` (2026-12-08)
- Files: `win_nt_min.h`, `win_hid_irq.h`, `winsheng_klog.h`, `string.h`
- License: GNU Affero General Public License v3.0 or later (see `COPYING-AGPL-3.0`)

## Why they are here

`kmd/QcomIris.c` and `kmd/uke_arb_bridge.h` include `win_nt_min.h`, `win_hid_irq.h` and
`winsheng_klog.h`. These are SharkyWoA's freestanding Windows ARM64 kernel headers that let the
driver be cross-compiled with clang/LLD **without a local WDK**. Vendoring just these four generic
headers keeps `tools/build_kmd.ps1` reproducible from a clean checkout; the SM8550 platform-specific
headers of the upstream kit (`sm8550_*.h`, `win_file_log.h`) are **not** used by this uke/SM7675 port
and are therefore not included.

The upstream distribution notice applies: do not redistribute this project or its release files via
Ku'an (酷安) or any Chinese network drive.
