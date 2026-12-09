# QcomIris (UKE fork — Xiaomi Pad 7)

> [!CAUTION]
> **分发声明：请勿将本项目及其发布文件发布或转载至酷安，严禁使用任何中国的网盘进行分发。**

Qualcomm **Iris v3** VPU hardware video decode/encode kernel driver (`QcomIris.sys`) and Media Foundation Transform (`WinQcomIrisMft.dll`, ARM64X hybrid + x86 WOW64) for **Windows 11 ARM64 on Xiaomi Pad 7 (`uke`, SM7675 / Cliffs)**.

This repository is the device-specific fork that actually runs on the Pad 7 today. It is derived from
[`Allenwdk/QcomIris`](https://github.com/Allenwdk/QcomIris), which in turn derives from
[`SharkyWoA/QcomIris`](https://github.com/SharkyWoA/QcomIris) (AGPL-3.0-or-later). Provenance and the exact
uke modifications are listed in [NOTICE.md](NOTICE.md).

## Target hardware

| Item | Value |
|---|---|
| Device | Xiaomi Pad 7 (`uke`), Windows 11 ARM64 |
| SoC | Qualcomm SM7675 (Cliffs) |
| VPU | Iris v3, `vpu30_2v` hardware (ACPI `QCOM0733` / `UKEV0001`) |
| Driver version | `2.6.1.0-uke` |
| Companion GPU | [`MuxYang/uke-woa-adreno732`](https://github.com/MuxYang/uke-woa-adreno732) (`Adreno732.sys`) |
| Companion D3D11 UMD | [`wangmxy-design/Adreno740-D3D11-DXVK`](https://github.com/wangmxy-design/Adreno740-D3D11-DXVK) branch `uke/d3d11-hevc-config` |

## Highlights

- **Iris v3 kernel driver** (`kmd/`, `include/`, `kits/ArmSmmu4K/`, `kits/sm7675/`):
  - HFI command/buffer protocol, 4 KiB ARM SMMU IOVA mapping (`ArmSmmu4K`) on the SM7675 Apps-SMMU,
    up to 24 output buffers, DRC / rate-control paths.
  - Hardware decode of `H.264`, `HEVC` 8-bit and 10-bit (`P010`), `VP9`.
    **AV1 hardware decode is disabled on `vpu30_2v`** (unsupported on this VPU revision).
- **Media Foundation / D3D11VA interop**:
  - `MF_SA_D3D11_AWARE` MFT (`WinQcomIrisMft.dll` ARM64X + `WinQcomIrisMft_x86.dll`) paired with the
    Adreno 732 D3D11 UMD for zero-copy hardware decode paths (D3D11VA) and Media Foundation apps.
- **uke platform adaptation** (what makes this fork device-specific):
  - Rebased onto `v2.6.1.0`; SM7675 `vpu30_2v` register/timing adaptations preserved.
  - Restored `iris_smmu_resume_restore()` for the SM7675 Apps-SMMU route (lost during the upstream rebase).
  - `uke-soc-arb` connect retry loop (`UkeArbBridgeConnect` ×20 + backoff) to survive the Windows boot
    race that otherwise fails `IRIS_ARB_CONNECT` with `0xC00000A3` (`STATUS_DEVICE_NOT_READY`).
  - ACPI match `ACPI\QCOM0733` and `ACPI\UKEV0001`; INF `DriverVer 12/09/2026, 2.6.1.0`.
  - Chinese redistribution notice kept from upstream.

## Building (clean checkout)

Requirements: Windows x64 host with **llvm-mingw** 20261117+ (UCRT, x86_64 host, `aarch64-w64-mingw32` and
`i686-w64-mingw32` targets) and Python 3. A local WDK is **not** required: the freestanding NT kernel
headers live in [`thirdparty/win_nt_kit/`](thirdparty/win_nt_kit) (vendored from
[`SharkyWoA/SM8550Kit`](https://github.com/SharkyWoA/SM8550Kit), AGPL-3.0-or-later, see its NOTICE).

```powershell
# Kernel driver (ARM64, KMDF/WDM): build/out/QcomIris.sys
powershell -ExecutionPolicy Bypass -File tools/build_kmd.ps1 -LlvmMingwBin C:\llvm-mingw\bin

# Test-signed (development device)
powershell -ExecutionPolicy Bypass -File tools/build_kmd.ps1 -LlvmMingwBin C:\llvm-mingw\bin `
    -Sign -CertThumbprint <SHA1>

# Media Foundation Transform: build/mft/WinQcomIrisMft.dll (ARM64X)
#                            build/mft/WinQcomIrisMft_x86.dll (x86 WOW64)
powershell -ExecutionPolicy Bypass -File tools/build_mft.ps1 -LlvmMingwBin C:\llvm-mingw\bin
```

Reference (unsigned) results on this device's toolchain:

| Artifact | Size |
|---|---|
| `build/out/QcomIris.sys` (unsigned) | 143,360 B |
| `build/mft/WinQcomIrisMft.dll` (ARM64X) | 192,512 B |
| `build/mft/WinQcomIrisMft_x86.dll` (x86) | 83,456 B |

The MFT build recipe is the same one used by `.github/workflows/ci.yml`.

### Packaging

For a driver package, stage `QcomIris.inf`, `QcomIris.sys`, `WinQcomIrisMft.dll` and
`WinQcomIrisMft_x86.dll` in one directory, generate a catalog with the WDK `Inf2Cat`
(`/os:10_VB_ARM64`), then sign the `.cat` (and the `.sys`) with your test certificate.
`pnputil /add-driver ... /install` will then bind the package to `ACPI\QCOM0733`.

## Firmware (not distributed)

The VPU firmware is Qualcomm material extracted from the stock Xiaomi Pad 7 firmware and is **not**
part of this repository. `kmd/QcomIris.c` loads it from:

```text
C:\Windows\System32\drivers\WinUkeFw\fw_video\vpu30_2v.mbn
```

Stage that file (PAS 9, SM7675 `vpu30_2v`) before the first start of the driver.

## Installing on the Pad 7

1. Copy `QcomIris.inf`, `QcomIris.cat`, `QcomIris.sys`, `WinQcomIrisMft.dll`, `WinQcomIrisMft_x86.dll` to the device.
2. `pnputil /add-driver QcomIris.inf /install`
3. **Check the service `ImagePath`**: the installed package may point at the DriverStore copy
   (`\SystemRoot\System32\DriverStore\FileRepository\qcomiris.inf_*\QcomIris.sys`). For repeated in-place
   driver swaps on this device the service must load the file you replace:
   ```text
   HKLM\SYSTEM\CurrentControlSet\Services\QcomIris
       ImagePath = \SystemRoot\System32\drivers\QcomIris.sys
   ```
4. Reboot (kernel driver). If the VPU comes up with `IRIS_ARB_CONNECT st=0xC00000A3`, restart the device once:
   `pnputil /restart-device "ACPI\QCOM0733\0"` (or rely on the uke-soc-arb retry loop / boot task).

## Verified on Xiaomi Pad 7 (Dec 2026)

- `IRIS_ARB_CONNECT st=0x00000000 ch=1`, `IRIS_SMMU rc=0x00000000`, `IRIS_IRQ_CONNECT=0 ok`, `hw_ready=1`
- HEVC 10-bit (`p010`) hardware decode at 1920×1080 and 4K in `mpv` with
  `ADRENO_D3D11_VIDEO_ENABLE_IRIS_DECODE=1` (`d3d11[p010]`, Iris HW session `codec=1`, `dec_order=1`)
- D3D11VA hardware decoder configuration accepted by FFmpeg-based players (paired with the Adreno 732 UMD)
- Zero-copy (ZC) path still reports `E_INVALIDARG` on the first frame with this UMD pair; legacy hardware
  decode (`ADRENO_D3D11_VIDEO_ZC=0`, VPU decode + CPU copy) is the currently validated path.
- Known open issue: VLC 3.0.24 HEVC 10-bit playback can crash (`0xC0000005`) — under investigation.

## License

This project is free software: you can redistribute it and/or modify it under the terms of the
**GNU Affero General Public License** as published by the Free Software Foundation, either **version 3** of
the License, or (at your option) any later version (`AGPL-3.0-or-later`).

This program is distributed in the hope that it will be useful, but **WITHOUT ANY WARRANTY**; without even
the implied warranty of **MERCHANTABILITY** or **FITNESS FOR A PARTICULAR PURPOSE**. See [LICENSE](LICENSE)
for the full GNU Affero General Public License v3.0 text and [NOTICE.md](NOTICE.md) for provenance.
