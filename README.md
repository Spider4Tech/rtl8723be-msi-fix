# rtl8723be-msi-fix

Fix for the **RTL8723BE "silent radio" Wi-Fi bug on Linux**: a lost-MSI race in the in-kernel
`rtlwifi` driver. Includes the kernel patch, a DKMS module, and diagnostic tools.

> **Symptoms**
> - Wi-Fi drops at random: right after boot, after resume, or a few minutes into a session.
> - `wlpXsY: disassociated ... (Reason: 4=DISASSOC_DUE_TO_INACTIVITY)`, then endless `authentication ... timed out`.
> - `iw dev wlpXsY scan` finds **no network at all**, although the access point is next to the laptop.
> - Nothing in `dmesg`, no PCIe AER error. The card is still on the bus. Windows works fine.
>
> Typical hardware: Realtek RTL8723BE, PCI ID `10ec:b723` (often subsystem `11ad:1723`, Lite-On), in many ASUS/Acer/HP laptops.

## Root cause

`rtl8723be_enable_interrupt()` arms the interrupt mask **before** setting the driver's `irq_enabled` flag:

```c
rtl_write_dword(rtlpriv, REG_HIMR,  ...);   // chip may raise the MSI right here
rtl_write_dword(rtlpriv, REG_HIMRE, ...);
rtlpci->irq_enabled = true;                 // too late
```

If a status bit is already pending in `HISR` (a received frame, very likely on a busy 2.4 GHz band), the
edge-triggered MSI fires as soon as `HIMR` is written. The handler runs on another CPU, sees
`irq_enabled == false` and returns **without acknowledging `HISR`**. The bit stays latched, the chip never
raises another MSI, and the host stops seeing any frame. **The radio keeps receiving; the driver is deaf.**

The same window exists on every pass through the handler (`disable_interrupt()` then `enable_interrupt()`),
which is why it also strikes in the middle of a session.

### Signature of the stuck state
| | healthy | stuck |
|---|---|---|
| `HISR` (BAR2 + 0xB4) | `0x07100000` / `0x00100000` | `0x00100041` (ROK pending) |
| interrupt count of the device (`/proc/interrupts`) | keeps growing | frozen (stays at 1 after init) |
| `iw dev <if> scan` | all neighbours | nothing |

Writing `0xffffffff` to `HISR` in the stuck state wakes the card up instantly (0 → 12 networks, IRQ count 1 → 13).

## Results

Measured on an ASUS X540LJ (RTL8723BE `10ec:b723`, subsystem `11ad:1723`), Ubuntu HWE kernel `7.0.0-44-generic`.

| | stock driver | patched |
|---|---|---|
| silent radio after a driver reload | **30 / 93** (≈ 32 %) | **0 / 70** |
| cold boots without any watchdog | ≈ 1 in 4 | 0 / 9 |
| 15 min soak (ping every 0.5 s + continuous download) | | 1800 sent, 7 lost isolated, no disconnection, ≈ 4.8 MB/s |

See [`docs/investigation.md`](docs/investigation.md) for everything that was tested and ruled out
(antenna selection, ASPM, firmware, power saving, Bluetooth coexistence, kernel versions...).

## Install (DKMS)

Replaces **only** `rtl8723be.ko`; it is rebuilt on each new kernel and takes precedence over the in-tree module.

```sh
git clone https://github.com/Spider4Tech/rtl8723be-msi-fix && cd rtl8723be-msi-fix
sudo ./install.sh                                   # installs dkms/gcc/make/headers if missing (apt, dnf, pacman)
sudo modprobe -r rtl8723be && sudo modprobe rtl8723be   # or reboot
modinfo -F filename rtl8723be                       # should end with updates/dkms/rtl8723be.ko[.zst]
```

Uninstall: `sudo ./uninstall.sh`.

**Kernel support.** The DKMS source is the upstream v7.0 `rtlwifi` tree plus the patch, so the build is restricted
to `7.0.x` kernels (`BUILD_EXCLUSIVE_KERNEL` in `dkms/rtl8723be-irqfix-1.0/dkms.conf`): the module must match the
`rtlwifi` core of the running kernel. On any other kernel, apply the patch to that kernel's own source instead:# rtl8723be-msi-fix

Fix for the **RTL8723BE "silent radio" Wi-Fi bug on Linux**: a lost-MSI race in the in-kernel
`rtlwifi` driver. Includes the kernel patch, a DKMS module, and diagnostic tools.

> **Symptoms**
> - Wi-Fi drops at random: right after boot, after resume, or a few minutes into a session.
> - `wlpXsY: disassociated ... (Reason: 4=DISASSOC_DUE_TO_INACTIVITY)`, then endless `authentication ... timed out`.
> - `iw dev wlpXsY scan` finds **no network at all**, although the access point is next to the laptop.
> - Nothing in `dmesg`, no PCIe AER error. The card is still on the bus. Windows works fine.
>
> Typical hardware: Realtek RTL8723BE, PCI ID `10ec:b723` (often subsystem `11ad:1723`, Lite-On), in many ASUS/Acer/HP laptops.

## Root cause

`rtl8723be_enable_interrupt()` arms the interrupt mask **before** setting the driver's `irq_enabled` flag:

```c
rtl_write_dword(rtlpriv, REG_HIMR,  ...);   // chip may raise the MSI right here
rtl_write_dword(rtlpriv, REG_HIMRE, ...);
rtlpci->irq_enabled = true;                 // too late
```

If a status bit is already pending in `HISR` (a received frame, very likely on a busy 2.4 GHz band), the
edge-triggered MSI fires as soon as `HIMR` is written. The handler runs on another CPU, sees
`irq_enabled == false` and returns **without acknowledging `HISR`**. The bit stays latched, the chip never
raises another MSI, and the host stops seeing any frame. **The radio keeps receiving; the driver is deaf.**

The same window exists on every pass through the handler (`disable_interrupt()` then `enable_interrupt()`),
which is why it also strikes in the middle of a session.

### Signature of the stuck state
| | healthy | stuck |
|---|---|---|
| `HISR` (BAR2 + 0xB4) | `0x07100000` / `0x00100000` | `0x00100041` (ROK pending) |
| interrupt count of the device (`/proc/interrupts`) | keeps growing | frozen (stays at 1 after init) |
| `iw dev <if> scan` | all neighbours | nothing |

Writing `0xffffffff` to `HISR` in the stuck state wakes the card up instantly (0 → 12 networks, IRQ count 1 → 13).

## Results

Measured on an ASUS X540LJ (RTL8723BE `10ec:b723`, subsystem `11ad:1723`), Ubuntu HWE kernel `7.0.0-44-generic`.

| | stock driver | patched |
|---|---|---|
| silent radio after a driver reload | **30 / 93** (≈ 32 %) | **0 / 70** |
| cold boots without any watchdog | ≈ 1 in 4 | 0 / 9 |
| 15 min soak (ping every 0.5 s + continuous download) | | 1800 sent, 7 lost isolated, no disconnection, ≈ 4.8 MB/s |

See [`docs/investigation.md`](docs/investigation.md) for everything that was tested and ruled out
(antenna selection, ASPM, firmware, power saving, Bluetooth coexistence, kernel versions...).

## Install (DKMS)

Replaces **only** `rtl8723be.ko`; it is rebuilt on each new kernel and takes precedence over the in-tree module.

```sh
git clone https://github.com/Spider4Tech/rtl8723be-msi-fix && cd rtl8723be-msi-fix
sudo ./install.sh                                   # installs dkms/gcc/make/headers if missing (apt, dnf, pacman)
sudo modprobe -r rtl8723be && sudo modprobe rtl8723be   # or reboot
modinfo -F filename rtl8723be                       # should end with updates/dkms/rtl8723be.ko[.zst]
```

Uninstall: `sudo ./uninstall.sh`.

**Kernel support.** The DKMS source is the upstream v7.0 `rtlwifi` tree plus the patch, so the build is restricted
to `7.0.x` kernels (`BUILD_EXCLUSIVE_KERNEL` in `dkms/rtl8723be-irqfix-1.0/dkms.conf`): the module must match the
`rtlwifi` core of the running kernel. On any other kernel, apply the patch to that kernel's own source instead:

```sh
cd linux && git am /path/to/patches/0001-*.patch      # or: patch -p1 < ...
```

The bug is still present in v7.3 and in `master` at the time of writing.

## Diagnose without rebooting

```sh
sudo tools/rtl8723be-irq-check          # reports OK / STUCK
sudo tools/rtl8723be-irq-check --fix    # if STUCK, acknowledges HISR and the card resumes
```

`--fix` uses the acknowledgement method validated by hand during the investigation. The `STUCK` detection path itself could
not be exercised after the fix was installed, since the fixed driver no longer gets into that state; the healthy path was tested.
`tools/poke.py` and `tools/regdump.py` read/write registers through BAR2 for debugging (use at your own risk).



## License

GPL-2.0-only, like the Linux kernel code it is derived from. See `LICENSE`.


