# Investigation notes

Machine: ASUS X540LJ, RTL8723BE (`10ec:b723`, subsystem `11ad:1723`), Ubuntu 24.04 HWE, kernel `7.0.0-44-generic`.
Starting point: intermittent Wi-Fi loss, a long list of mitigations already in place (antenna selection, ASPM off,
power saving off, watchdog that reloads the driver, several kernels tried), roughly one boot in four ending with a silent radio.

## Method

1. **Make it reproducible.** The watchdog was stopped, then the driver was reloaded in a loop
   (`modprobe -r`, PCI function reset, `modprobe`) and each cycle classified by an active scan (0 BSS = silent).
   Result: 30 silent radios out of 93 cycles (5/15, 8/24, 7/24, 10/30), i.e. ≈ 32 %, the boot-time rate.
2. **Compare registers.** BAR2 (16 KiB of MMIO) can be mapped from user space; dumping 0x000–0xFFF in every cycle and
   diffing silent vs healthy cycles removed association noise (counters, TSF). Antenna-switch registers
   (0x948, 0x92c, 0x4c) were identical in both groups.
3. **Instrument the driver.** `rtlwifi` was rebuilt out of tree with `CONFIG_RTLWIFI_DEBUG` to trace the whole init
   (efuse, firmware, coex, IQK, LCK). Traces of silent and healthy cycles were structurally identical.
4. **Find the discriminator.** In every silent cycle `HISR` (0xB4) was `0x00100041` instead of `0x00100000`:
   a "frame received" interrupt was pending and never serviced. `/proc/interrupts` showed the device's MSI had fired exactly once.
5. **Prove it.** In a silent state, writing `0xffffffff` to `HISR` made the scan return 12 networks and the IRQ count
   go from 1 to 13, with no re-initialisation.
6. **Locate it.** `_rtl_pci_interrupt()` returns early when `irq_enabled == 0` without acknowledging `HISR`, and
   `rtl8723be_enable_interrupt()` sets that flag after writing `HIMR`.

## Ruled out (tested)

| Hypothesis | Test | Outcome |
|---|---|---|
| Antenna switch left on the BT side | registers 0x948 / 0x92c / 0x4c, forced writes in a silent state | identical, no effect |
| Dead RF / baseband | BB reset toggle, RF state | the radio receives (HISR shows ROK) |
| Cold chip state | PCI FLR + `ip link up` without reloading the module, 24 cycles | 24/24 healthy |
| Fragile power-on sequence | forced full power-off before `init_mac` (module parameter), 30 cycles | 10/30 silent, unchanged |
| ASPM | link control checked before/after unload and reset | stayed disabled, no correlation |
| Bluetooth coexistence | init traces, `HISR`/priority counters | identical in silent/healthy cycles |
| Firmware | alternative `rtl8723befw.bin` (previous session) | no change |
| Kernel version | 6.18.68 and 7.3.8 (previous session) | same bug |
| Register `0x1c` as an indicator | looked correlated over 7 cycles | also varies in healthy cycles, coincidence |

Interesting observation: `ip link down/up` (hardware re-init without reloading the driver) hit the bug only 2 times in about 90 cycles,
and always cured it. The race needs a pending `HISR` bit at the instant the mask is armed, which depends on the traffic
around the card at that moment.

## Validation of the fix

- 40/40 healthy reloads with a test build, then 30/30 with the DKMS module through plain `modprobe`.
- 9 cold boots without watchdog, link up and gateway ping answered continuously from t≈18 s to 100 s.
- 15 min soak: 1800 pings at 0.5 s with a concurrent download (≈ 4.8 MB/s): 7 lost pings (isolated), no disconnection,
  `HISR` clean, ≈ 1.1 M interrupts serviced.

## Caveats

- Verified on one machine (one RTL8723BE variant, one AP, one kernel series).
- The few isolated ping losses during the soak look like missed beacons, a separate (probably RF/antenna) matter.
- An external "watchdog" that pings the gateway can false-trigger during a normal scan, which briefly takes the radio
  off-channel; with the fix a watchdog should not be needed.
