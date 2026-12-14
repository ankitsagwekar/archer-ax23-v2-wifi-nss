# Archer AX23 v2 Wi-Fi NSS

Experimental OpenWrt firmware with Qualcomm NSS acceleration for the **TP-Link Archer AX23 v2**. Check that the label on your router says **v2** before using these images.

**Read this before flashing.** The public download needs two radio board files before Wi-Fi can work. Plan to use Ethernet for installation and recovery. The files are named `board-2.bin`, one for the IPQ5018 2.4 GHz radio and one for the QCN6122 5 GHz radio.

## Choose the right image

| Image | Who should use it | How Wi-Fi gets its board files |
| --- | --- | --- |
| **Public sysupgrade** | AX23 v2 owners upgrading from OpenWrt | Restore a private backup that contains both board files. |
| **Public factory UBI** | AX23 v2 owners starting from stock or using the UART/TFTP installation procedure | Prepare both board files from your own router's factory data and restore them after installation. |
| **Private build** | Owners who want the files to survive a factory reset | Supply both files at build time. The build embeds them in the read-only firmware. |

The radio board files contain vendor board data. Keep your own copies and any settings backup private. Download [Low v1.0.0](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.0) or the [Medium comparison build](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/releases/tag/v1.0.0-nss-medium).

### Starting from TP-Link stock firmware

Follow the AX23 v2 device port's UART/TFTP procedure. The public factory UBI is the firmware payload for the inactive slot in that procedure. Prepare your two board files before starting if you need Wi-Fi on the first OpenWrt boot, and follow the recovery section below if you need to install them afterward. [First-install guide](https://github.com/Sply-Dev/openwrt-archer-ax23-v2/blob/nss/docs/RFC.md) · [Preparing the radio board files](https://github.com/Sply-Dev/openwrt-archer-ax23-v2/blob/nss/docs/BUILD.md#supplying-local-board-2bin-files-for-ipq-wifi-tplink_archer-ax23-v2-patch-0015)

### What happens after a factory reset?

- **Public image.** A factory reset erases board files that were restored into writable storage. Keep a copy on your PC and [restore them again](#recover-wi-fi-after-flashing-the-public-image).
- **Private build.** The included board files survive a reset of that firmware slot. A reset still clears your wireless settings, so you may need to enable Wi-Fi again and reconfigure the network name and password.

Ordinary Wi-Fi can run in host mode once the radios have their board files. Wi-Fi NSS offload requires a separate, device-specific validation step.

## Reinstall while preserving slot 1

Use this procedure if the AX23 v2 is already running OpenWrt and you want to keep slot 1 as your fallback. Run the upgrade from a working **slot 1** so it writes **slot 0**. A normal upgrade from slot 0 writes slot 1.

1. From the PC, save settings and the radio board files from the working slot 0. The archive contains private router settings and keys.

   ```sh
   ./scripts/backup-slot0.sh root@ROUTER_IP ./ax23-private-settings.tar.gz
   ```

   The helper uses the SSH known-hosts store. Set `AX23_KNOWN_HOSTS_FILE` to use a separate trusted file. The archive also saves any existing Wi-Fi NSS validation record and the boot-confirmation marker.

2. From slot 0, select the existing fallback and reboot. Confirm that SSH works on slot 1 before uploading the image and the private archive. Its LAN address may differ.

   ```sh
   fw_setenv tp_boot_idx 1
   reboot
   ```

3. On slot 1, verify that `/proc/cmdline` contains `ubi.mtd=rootfs_1` and that `fw_printenv -n tp_boot_idx` prints `1`. Upload the release image and the backup to `/tmp`. Verify the release SHA-256 before upgrading. These commands use the Low public image filename. If you downloaded Medium, substitute its filename.

   ```sh
   sysupgrade -T /tmp/ax23-v2-wifi-nss-v1.0.0-public-sysupgrade.bin
   sysupgrade -f /tmp/ax23-private-settings.tar.gz /tmp/ax23-v2-wifi-nss-v1.0.0-public-sysupgrade.bin
   ```

4. After reboot, verify `ubi.mtd=rootfs` (slot 0), then run `nss-status` and `fw_printenv -n tp_boot_idx`. The startup service selects slot 1 as the next boot early in Linux startup. With a restored, previously validated Wi-Fi NSS configuration, passing wired ECM and Wi-Fi startup checks selects slot 0 again. A failure after the early selector leaves slot 1 selected for the next reset. For early boot recovery, see the [AX23 v2 recovery guide](https://github.com/Sply-Dev/openwrt-archer-ax23-v2/blob/nss/docs/RFC.md#4-recovery-plan-three-hardware-validated-layers).

Afterward, check **Network → Wireless** in LuCI. A fresh setup starts with Wi-Fi NSS off. Before enabling experimental Wi-Fi NSS, the firmware requires a validation record for this router, both radios, and successful firmware, buffer, memory, and flow-ownership checks.

## Recover Wi-Fi after flashing the public image

Use this section after a clean install or factory reset of the public image if Wi-Fi is missing. Connect your PC to a LAN port. If the router log says `Wi-Fi is held because the AX23 v2 board files are missing`, restore the files from this router's backup.

### Verify a changed SSH host key without UART

If SSH still recognizes the router, skip this step. If SSH reports a changed host key, use LuCI to check it. On a trusted Ethernet connection, sign in to the router's LuCI interface. Open **System → Backup / Flash Firmware** and choose **Generate archive** to download a fresh settings backup. Keep that backup private because it includes SSH keys and other settings. [OpenWrt backup documentation](https://openwrt.org/docs/guide-user/troubleshooting/backup_restore)

With the Dropbear tools installed on your PC, derive the fingerprint from the fresh archive:

```sh
umask 077
key=$(mktemp)
tar -xOzf ./fresh-router-backup.tar.gz etc/dropbear/dropbear_ed25519_host_key > "$key" &&
    dropbearkey -y -f "$key"
rm -f "$key"
```

Compare the `SHA256:` fingerprint with the one SSH reports. Update the saved SSH key only if the fingerprints match. If the backup uses a leading `./` on its paths, use the exact entry name listed by `tar -tzf`.

### Restore only the radio board files

Use the **older backup that contains the working radio files**, such as the archive made by `scripts/backup-slot0.sh`. For a first install, use the board files prepared from this router's factory data. The example below uses an older backup with the files already at their OpenWrt paths. Run it on your PC.

```sh
router=root@ROUTER_IP
backup=./ax23-private-settings.tar.gz
board_2g=lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin
board_5g=lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin
work=$(mktemp -d)
tar -xzf "$backup" -C "$work" "$board_2g" "$board_5g" &&
    tar -C "$work" -czf "$work/boards.tar.gz" "$board_2g" "$board_5g" &&
    ssh "$router" 'umask 077; cat > /tmp/ax23-boards.tar.gz' < "$work/boards.tar.gz"
```

Run the next commands on the router over SSH. They check the router model and restore the files for ordinary Wi-Fi. If either board file is already present and differs from your backup, stop and inspect it before replacing it.

```sh
test "$(cat /tmp/sysinfo/board_name)" = tplink,archer-ax23-v2 &&
    tar -xzf /tmp/ax23-boards.tar.gz -C / &&
    test -s /lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin &&
    test -s /lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin &&
    uci set nss.general.wifi_autoload=1 &&
    uci set nss.general.wifi_offload=0 &&
    uci commit nss
```

When those commands succeed and `iw phy` shows no radios, use the public v1.0.0 firmware's host-mode loader without rebooting:

```sh
. /etc/init.d/nss
. /lib/nss/functions.sh
wifi_load 0
wifi reload
iw dev
```

Check **Network → Wireless** in LuCI and enable the desired radio or access point if the saved configuration has it disabled. Confirm that a client can connect. Wi-Fi NSS is a separate activation step that requires the device-specific validation checks. The board-file recovery leaves the firmware slots and boot selector alone.

## Build from source

The `medium` branch builds the Medium NSS driver profile by default and forces it at boot. The [`main` branch](https://github.com/ankitsagwekar/archer-ax23-v2-wifi-nss/tree/main#build-from-source) defaults to Low with the same build command.

Install the [OpenWrt build prerequisites](https://openwrt.org/docs/guide-developer/toolchain/install-buildsystem) on a Linux host. Run the first command for a public build. Run the second with your board files for a private build.

```sh
./scripts/build.sh ./build-medium-public
./scripts/build.sh ./build-medium-local /path/to/IPQ5018-board-2.bin /path/to/QCN6122-board-2.bin
```

The script checks out the pinned OpenWrt, device-port, NSS and research revisions and package feeds. The public build expects the two device-specific board files in the settings archive. The local build embeds your supplied board files.

This project combines the [Sply device port](https://github.com/Sply-Dev/openwrt-archer-ax23-v2), [kuncy7's NSS stack](https://github.com/kuncy7/openwrt-nss-edma), and [john35413's Wi-Fi NSS research](https://github.com/john35413/openwrt-archer-ax23-v2/tree/research/dec11-run3-validation). The source changes are GPL-2.0. The Qualcomm redistributable firmware in the binary is covered by the notices in [licenses](licenses/).

---

## Wired WAN benchmark

Three runs per mode from the same Ethernet-connected PC. OpenWrt software flow offloading was disabled in both modes.

| Median | Wired NSS off | Wired NSS on |
| --- | ---: | ---: |
| Download | 226.4 Mbps | 809.7 Mbps |
| Upload | 144.1 Mbps | 262.8 Mbps |
| Router CPU during download | 66.0% | 5.8% |
| Router CPU during upload | 45.0% | 6.3% |

Wired NSS made downloads 3.6× faster on this setup. Firmware IPv4 lookup counters advanced during the ON runs and stayed flat during the OFF runs. [Method and raw measurements](benchmarks/README.md#wired-wan)

## 5 GHz benchmark

Three internet test rounds per Wi-Fi NSS mode using the same phone on 5 GHz channel 149 at 80 MHz. Wired NSS was enabled for both modes.

| Median | Wi-Fi NSS off | Wi-Fi NSS on |
| --- | ---: | ---: |
| Download | 114.1 Mbps | 241.8 Mbps |
| Upload | 95.8 Mbps | 178.5 Mbps |
| Router CPU during download | 63.3% | 17.5% |
| Router CPU during upload | 52.8% | 20.4% |

The QCN6122 NSS counters increased by 96,769 transmitted packets and 50,890 delivered receive packets during the ON run. [Method and raw results](benchmarks/README.md)

## Low vs Medium NSS benchmarks

Both profiles ran on the same 256 MiB Archer AX23 v2 with wired NSS and Wi-Fi NSS active. Both selected the 256 MiB `ath11k` profile. The driver boot log reported a configured capacity of 512 connections per IP family on Low and 2,048 on Medium. These tests did not measure connection capacity under saturation.

### Available RAM

| Median `MemAvailable` | Low | Medium | RAM saved by Low |
| --- | ---: | ---: | ---: |
| Idle | 68.8 MiB | 57.5 MiB | 11.3 MiB |
| Under wired download load | 68.9 MiB | 57.4 MiB | 11.5 MiB |

The load comparison uses two completed rounds per profile with the phone connected and four parallel rate-limited wired downloads. The test server rate-limited Medium's third round, so both third rounds were excluded. The profiles were sampled at different uptimes.

### Wired WAN speed and router CPU

| Median | Low | Medium |
| --- | ---: | ---: |
| Download | 687.7 Mbps | 648.8 Mbps |
| Upload | 518.5 Mbps | 388.5 Mbps |
| Router CPU during download | 5.4% | 5.3% |
| Router CPU during upload | 9.8% | 6.7% |

The Ethernet-connected PC used four parallel transfers per direction. Low ran three rounds. Medium ran three before Low and three after it. The firmware's IPv4 lookup-hit counter advanced during every completed transfer block on both profiles, confirming wired NSS offload. Upload throughput varied substantially, and Medium's lower upload CPU coincided with lower throughput.

### Local 5 GHz speed and router CPU

| Median | Low | Medium |
| --- | ---: | ---: |
| Download to phone | 236.3 Mbps | 198.4 Mbps |
| Upload from phone | 139.3 Mbps | 134.3 Mbps |
| Router CPU during download | 3.4% | 3.8% |
| Router CPU during upload | 2.4% | 2.0% |

The same phone used channel 149 at 80 MHz and transferred data to and from a wired PC on the LAN. Low had three rounds. Medium had six rounds across two runs. The phone's reported signal was **−57 dBm at the start of Low** and **−72 and −74 dBm at the start of Medium's two runs**. All runs ended at approximately −80 dBm. Low's stronger starting signal limits what the download difference says about the NSS profile itself.

Wi-Fi NSS was active on both profiles. The QCN6122 firmware counted about **46,000 transmitted packets per download round** and **47,000 received packets delivered per upload round** on each profile.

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
