# Notice — QcomIris (UKE fork, Xiaomi Pad 7)

This repository is a device-specific fork of the QcomIris Iris VPU driver for the **Xiaomi Pad 7
(`uke`, SM7675 / Cliffs, Iris v3 `vpu30_2v`)**.

## Upstream chain

```text
SharkyWoA/QcomIris           (original project, AGPL-3.0-or-later)
  -> Allenwdk/QcomIris       (uke port development branch: feat/uke-sm7675-iris)
    -> wangmxy-design/QcomIris, branch uke/sm7675-iris-2.6.1   (this fork)
```

All upstream copyrights remain with their respective authors. This fork keeps the upstream
`AGPL-3.0-or-later` license (see [LICENSE](LICENSE)).

## uke modifications in this branch

1. **Rebased onto QcomIris `v2.6.1.0`** while keeping the SM7675 `vpu30_2v` (Iris v3) hardware adaptations
   from the `feat/uke-sm7675-iris` branch.
2. **Restored `iris_smmu_resume_restore()`** for the SM7675 Apps-SMMU route. The function was lost while
   rebasing the uke port; without it the VPU fails to resume and the driver reports SMMU errors.
3. Replaced the remaining `sm8550_apps_smmu_route` references inherited from the SM8550 baseline with the
   uke/SM7675 route.
4. **`uke-soc-arb` connect retry**: `UkeArbConnect` is retried (`UkeArbBridgeConnect` ×20, 500 ms each, with
   `sleep_ms(250)`) because the Windows boot ordering can start the VPU device before the uke-soc-arb driver
   is ready, producing `IRIS_ARB_CONNECT st=0xC00000A3` (`STATUS_DEVICE_NOT_READY`).
5. ACPI/INF adapted for the Pad 7: `ACPI\QCOM0733` (and `ACPI\UKEV0001`), DriverVer `12/09/2026, 2.6.1.0`.
6. AV1 hardware decode is explicitly disabled on SM7675 `vpu30_2v` (not supported by this VPU revision);
   `QcomIrisCoreError` recovery is handled synchronously.
7. D3D11VA / Media Foundation bridge (`mft/`) paired with the Adreno 732 D3D11 UMD for hardware decode on
   the Pad 7.

## Firmware and redistribution

The VPU firmware is Qualcomm material extracted from the stock Xiaomi Pad 7 firmware and is **not**
distributed in this repository, consistent with the upstream project.

## License

AGPL-3.0-or-later. See [LICENSE](LICENSE) for the full text.
