#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
release=$1
donor=$2

# Carry the 6.18 kernel and its matching OpenWrt patches together.
generic=target/linux/generic
for path in kernel-6.18 config-6.18 backport-6.18 pending-6.18 hack-6.18 files; do
    cp -a "$donor/$generic/$path" "$release/$generic/"
done

# Linux 6.18 can record module names relative to the external module tree.
# Preserve the donor's modules.order lookup when collecting ABI symbols.
python3 - "$release/include/kernel.mk" "$donor/include/kernel.mk" <<'PY'
from pathlib import Path
import sys

release, donor = map(Path, sys.argv[1:])
marker = '\t\t\tgrep -F $$$$realdir '
lines = release.read_text().splitlines(keepends=True)
assert sum(line.startswith(marker) for line in lines) == 1
upstream = donor.read_text().splitlines(keepends=True)
index = next(i for i, line in enumerate(upstream) if line.startswith(marker))
fallback = upstream[index + 1:index + 4]
assert len(fallback) == 3 and "modules.order" in fallback[1]
index = next(i for i, line in enumerate(lines) if line.startswith(marker))
lines[index + 1:index + 1] = fallback
release.write_text("".join(lines))
PY

qualcommax=target/linux/qualcommax
cp -a "$donor/$qualcommax/"{config-6.18,patches-6.18,files,dts} "$release/$qualcommax/"
sed -i -e 's/^KERNEL_PATCHVER:=6.12$/KERNEL_PATCHVER:=6.18/' \
    -e 's/^SUBTARGETS:=.*/SUBTARGETS:=ipq50xx/' \
    -e 's/kmod-qca-nss-dp kmod-ath11k-ahb/kmod-ath11k-ahb/' "$release/$qualcommax/Makefile"
cp -a "$donor/$qualcommax/ipq50xx/." "$release/$qualcommax/ipq50xx/"
device=$(sed -n '/^define Device\/tplink_archer-ax23-v2$/,/^TARGET_DEVICES += tplink_archer-ax23-v2$/p' \
    "$donor/$qualcommax/image/ipq50xx.mk")
grep -qx 'TARGET_DEVICES += tplink_archer-ax23-v2' <<< "$device"
{
    printf '%s\n\n' 'DTS_DIR := $(DTS_DIR)/qcom'
    sed '/^\s*DEVICE_DTS :=/a\	DEVICE_DTS_DIR := ../dts' <<< "$device"
} > "$release/$qualcommax/image/ipq50xx.mk"

# Keep the AX23-specific port and the NSS-compatible wireless stack.
for path in package/ax23-radio package/firmware/ipq-wifi-tplink-archer-ax23-v2 \
    package/kernel/qca-dsa-nss package/kernel/qca-dwmac-nss package/kernel/qca8337-nss \
    package/kernel/rtl8367s-nss package/nss; do
    cp -a "$donor/$path" "$release/$(dirname "$path")/"
done
# Copy the wireless stack as a unit so each patch applies to its matching source.
mv "$release/package/kernel/mac80211" "$(dirname "$release")/release-mac80211"
cp -a "$donor/package/kernel/mac80211" "$release/package/kernel/"
cp -a "$donor/package/firmware/ath11k-firmware/Makefile" "$release/package/firmware/ath11k-firmware/"
cp -a "$donor/package/kernel/gpio-button-hotplug/." "$release/package/kernel/gpio-button-hotplug/"
# Pull the 6.18-aware package definitions for netfilter and CRC dependencies.
for module in crypto lib netfilter; do
    cp "$donor/package/kernel/linux/modules/$module.mk" "$release/package/kernel/linux/modules/"
done
cp "$donor/include/netfilter.mk" "$release/include/"
mkdir -p "$release/package/network/config/firewall4/patches"
cp "$donor/package/network/config/firewall4/patches/100-nss-ecm-flowtable-guard.patch" \
    "$release/package/network/config/firewall4/patches/"

for path in package/base-files/files/lib/functions/caldata.sh \
    package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/hostapd.uc; do
    git -C "$donor" diff -- "$path" | git -C "$release" apply -
done
envtools=package/boot/uboot-tools/uboot-envtools/files/qualcommax_ipq50xx
sed -i '/^glinet,gl-b3000)$/i tplink,archer-ax23-v2|\\' "$release/$envtools"
grep -q '^tplink,archer-ax23-v2|' "$release/$envtools"

# The stock target repository contains modules for the release's 6.12 ABI.
# Keep the release userspace feeds and omit the stock target and custom NSS feeds.
python3 - "$release/include/feeds.mk" <<'PY'
from pathlib import Path
import sys

feeds = Path(sys.argv[1])
before, apk = feeds.read_text().split("define FeedSourcesAppendAPK\n", 1)
apk, after = apk.split("\nendef", 1)
target = "  echo '%U/targets/%S/packages/packages.adb'; \\\n"
loop = "$(foreach feed,$(FEEDS_AVAILABLE),"
assert apk.count(target) == apk.count(loop) == 1
apk = apk.replace(target, "").replace(loop, "$(foreach feed,$(filter-out nss,$(FEEDS_AVAILABLE)),")
feeds.write_text(before + "define FeedSourcesAppendAPK\n" + apk + "\nendef" + after)
PY
