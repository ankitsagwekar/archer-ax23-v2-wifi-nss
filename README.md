# Archer AX23 v2 Wi-Fi NSS

An OpenWrt build for the **TP-Link Archer AX23 v2** with Qualcomm IPQ5018, 256 MiB RAM and a QCN6122 5 GHz radio. It combines the [Sply device port](https://github.com/Sply-Dev/openwrt-archer-ax23-v2), [kuncy7's NSS stack](https://github.com/kuncy7/openwrt-nss-edma) and [john35413's Wi-Fi NSS research](https://github.com/john35413/openwrt-archer-ax23-v2/tree/research/dec11-run3-validation).

## Wi-Fi on builds with ART board-file generation

During preinit, before the regular Wi-Fi modules load, the firmware creates any missing radio board files by reading the AX23 v2's factory `0:ART` partition. The installed firmware runs this after the overlay and any saved settings are restored. Initramfs runs it through its own preinit hook. Both validate the factory checksums before creating the files. Existing board files take precedence. The firmware never writes to `0:ART`.

Use Ethernet for setup, then enable and configure Wi-Fi in **Network → Wireless** in LuCI. Ordinary Wi-Fi starts in host mode on a fresh configuration. Wi-Fi NSS still requires the device-specific validation checks. If factory data is missing, unreadable, or invalid, the firmware keeps wired access available and holds Wi-Fi until valid board files are restored.

The published v1.0.0 images predate automatic generation and still require both board files in a backup. [v1.0.0 release notes](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.0)

## Reinstall while preserving slot 1

Use this procedure on an **Archer AX23 v2 already running OpenWrt**. To install into **slot 0**, boot **slot 1** before flashing. Sysupgrade writes the inactive slot. Starting the flash from slot 0 would write slot 1. [v1.0.3 PPPoE release](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.3-pppoe)

1. **Back up the settings you want to keep.** Connect your PC to an AX23 LAN port. If you want to keep slot 0's settings, run this on slot 0, then copy the archive from the router to your PC. Keep it private because it can contain settings and SSH keys.

   ```sh
   sysupgrade -b /tmp/ax23-settings.tar.gz
   ```

2. **Boot slot 1.** If you are currently in slot 0, run the following over SSH. Skip the switch if slot 1 is already running. Reconnect over Ethernet after boot. The LAN address may differ between slots.

   ```sh
   fw_setenv tp_boot_idx 1 && reboot
   ```

3. **Check both slot indicators before flashing.** Continue only when the first command prints `ubi.mtd=rootfs_1` and the second prints `1`.

   ```sh
   tr ' ' '\n' </proc/cmdline | grep '^ubi.mtd='
   fw_printenv -n tp_boot_idx
   ```

4. **Install the ART sysupgrade image from slot 1.** Download the `-sysupgrade.bin` and `SHA256SUMS`. On your PC, run `sha256sum -c SHA256SUMS` in the download directory. Copy the verified image and your chosen backup to `/tmp` on the router. These commands check the model, running slot, next-boot selector, and image compatibility before restoring the selected settings archive and flashing slot 0.

   ```sh
   image=/tmp/ax23-v2-wifi-nss-v1.0.3-pppoe-sysupgrade.bin
   test "$(cat /tmp/sysinfo/board_name)" = tplink,archer-ax23-v2 &&
       grep -qw ubi.mtd=rootfs_1 /proc/cmdline &&
       test "$(fw_printenv -n tp_boot_idx)" = 1 &&
       sysupgrade -T -f /tmp/ax23-settings.tar.gz "$image" &&
       sysupgrade -f /tmp/ax23-settings.tar.gz "$image"
   ```

   If you use LuCI instead, upload the same sysupgrade file from slot 1 and leave **Force upgrade** off. LuCI's **Keep settings** carries over the settings of slot 1. Use the SSH method above to restore settings explicitly from slot 0.

5. **Verify slot 0 after the radios initialize.** The running slot should be `ubi.mtd=rootfs`, the next-boot selector should print `0`, and `iw phy` should show both radios.

   ```sh
   tr ' ' '\n' </proc/cmdline | grep '^ubi.mtd='
   fw_printenv -n tp_boot_idx
   iw phy | grep '^Wiphy'
   ```

   With current source builds on both slots, upgrading into slot 0 arms a one-shot trial. During that trial, early boot selects slot 1 as fallback. The health check selects slot 0 again once LAN and the host-mode Wi-Fi radios are ready. Experimental Wi-Fi NSS uses its own health checks. A normal reboot leaves the boot selector alone.

   An older updater, including the published v1.0.1 ART image, cannot arm that marker. If you are installing a newer build from an older slot 1 and want the one-shot fallback check, run `fw_setenv ax23_trial_pending 1` on slot 1 after verifying the image and before starting the upgrade. To explicitly trial an already installed slot 0, set that marker and select slot 0 before rebooting.

After flashing, check that your saved settings carried over. On the hardware upgrade test, the first boot came up with default wireless settings. If that happens, reconnect over Ethernet, confirm that slot 0 is running, copy your saved archive back to `/tmp`, and run `sysupgrade -r /tmp/ax23-settings.tar.gz` followed by a reboot. This restored the saved network and wireless settings on the test router.

A fresh setup can have both radios detected and both access points disabled. To broadcast an SSID, configure the network name and password in **LuCI → Network → Wireless** and enable the desired network.

## Preinit and reboot test results

On a physical AX23 v2, the normal reboot test started with both board files moved aside. The files regenerated byte-for-byte, and both access points came up. The raw U-Boot environment had the same SHA-256 before and after reboot, and the trial did not activate. The hash comparison measures stored bytes and cannot catch a write of identical data.

For the armed upgrade, slot 1's older updater was armed manually before flashing slot 0. The new build booted in slot 0, consumed the pending marker, generated both files from ART, and returned the boot selector to slot 0. The wireless configuration required the explicit restore above. After restoring it, a second boot stayed on slot 0 and both access points came up. Automatic arming by a new updater was tested in simulation.

## U-Boot RAM image and factory UBI

The v1.0.2 preinit release provides both files. Its read-only initramfs `.itb` boots from RAM via the AX23 v2 U-Boot console over UART/TFTP. All 16 flash partitions in its device tree are read-only. The matching factory `.ubi` is the inactive-slot payload for the factory installation procedure. Use the `-sysupgrade.bin` for LuCI and SSH sysupgrade. The RAM FIT and factory UBI passed offline checks. Hardware boot of the RAM FIT still needs UART access. [v1.0.2 preinit assets](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.2-preinit) · [AX23 v2 U-Boot and factory installation guide](https://github.com/Sply-Dev/openwrt-archer-ax23-v2/blob/nss/docs/RFC.md)

## Wired WAN benchmark

Three runs per mode from the same Ethernet-connected PC. OpenWrt software flow offloading was disabled in both modes.

| Median | Wired NSS off | Wired NSS on |
| --- | ---: | ---: |
| Download | 226.4 Mbps | 809.7 Mbps |
| Upload | 144.1 Mbps | 262.8 Mbps |
| Router CPU during download | 66.0% | 5.8% |
| Router CPU during upload | 45.0% | 6.3% |

Wired NSS made downloads 3.6× faster on this setup. Firmware IPv4 lookup counters advanced during the ON runs and stayed flat during the OFF runs. [Method and raw measurements](benchmarks/README.md#wired-wan)

## PPPoE NSS offload test

The v1.0.3 public sysupgrade includes `kmod-qca-nss-drv-pppoe`. On the test AX23 v2, the v1.0.2 build without that module recorded zero accelerated IPv4 flows and zero firmware IPv4 lookup hits during an 8 MiB wired download over PPPoE.

After installing the module on v1.0.2 and rebooting, NSS automatically registered `pppoe-wan`. During a 15.8 MiB IPv4 HTTPS download from a wired client, the firmware counters advanced as follows.

| NSS counter | Before | After | Increase |
| --- | ---: | ---: | ---: |
| IPv4 lookup hits | 15,178 | 28,003 | 12,825 |
| PPPoE RX bytes | 10,473,260 | 27,730,987 | 17,257,727 |

The counters include any other traffic during the download interval. The test verified IPv4 PPPoE offload and automatic module loading after reboot. The router's settings, slot 1 and stored boot environment had matching SHA-256 hashes before and after the test. The full v1.0.3 image passed the router's sysupgrade compatibility check and contains the same module binary tested on v1.0.2. If you already installed that module on v1.0.2, it stays installed across ordinary reboots. The new image includes it in the base firmware so it is available after a factory reset.

## 5 GHz benchmark

Three wired-to-internet test rounds per Wi-Fi NSS mode, using the same phone on channel 149 at 80 MHz. Wired NSS was enabled for both modes.

| Median | Wi-Fi NSS off | Wi-Fi NSS on |
| --- | ---: | ---: |
| Download | 114.1 Mbps | 241.8 Mbps |
| Upload | 95.8 Mbps | 178.5 Mbps |
| Router CPU during download | 63.3% | 17.5% |
| Router CPU during upload | 52.8% | 20.4% |

The QCN6122 NSS counters increased by 96,769 transmitted packets and 50,890 delivered receive packets during the ON run. [Method and raw results](benchmarks/README.md)

## Measure the Low NSS profile's memory savings

Use the [v1.0.0 Low-profile release](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.0) as the baseline and the [Medium-profile comparison release](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.0-nss-medium) for the second measurement. Both use the same 256 MiB ath11k Wi-Fi profile with the default saved settings. The comparison image forces Medium for `qca-nss-drv` at each boot because automatic selection uses Low on the AX23 v2. Medium is expected to consume more memory and may leave too little for Wi-Fi NSS to start on a 256 MiB device.

Follow the slot 1 reinstall procedure above using the comparison image's filename. Take both readings after the same time from boot, with the same radios, clients and workload. Record the NSS status alongside the memory figures to make sure both readings include the same offloads.

```sh
nss-status
cat /sys/module/qca_nss_drv/parameters/mem_profile
dmesg | grep -i 'memory profile'
grep -E '^(MemTotal|MemAvailable|Slab|SUnreclaim):' /proc/meminfo
```

The driver parameter should read `2` for Medium. In the baseline, `0` means automatic and the kernel startup log reports the selected profile. Subtract Medium's `MemAvailable` from Low's and divide by 1024 for the estimated MiB Low saves.

## Build from source

On a Linux host with the [OpenWrt build prerequisites](https://openwrt.org/docs/guide-developer/toolchain/install-buildsystem):

```sh
./scripts/build.sh ./build-public
./scripts/build.sh ./build-local /path/to/IPQ5018-board-2.bin /path/to/QCN6122-board-2.bin
./scripts/build.sh --nss-medium ./build-medium-public
```

The script checks out the pinned OpenWrt, device-port, NSS and research revisions and package feeds. The public build generates missing board files from the router’s factory ART data. The optional private build embeds the supplied files.

To select a future upstream stable release, run:

```sh
./scripts/build.sh --stable latest ./build-stable
```

Use `--stable v25.12.7` to select OpenWrt v25.12.7 userspace with the AX23 v2 Linux 6.18 NSS port. Low is the default NSS memory profile. Add `--nss-medium` for Medium. The script puts the versioned sysupgrade and `SHA256SUMS` in the build directory. If the selected tag has no matching profile, the script stops before building. Use modules built alongside the custom firmware. [v25.12.7 sysupgrade](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/openwrt-v25.12.7-nss) · [Stable build profiles and test results](config/stable/README.md)

The source changes are GPL-2.0. The Qualcomm redistributable firmware in the binary is covered by the notices in [licenses](licenses/).
