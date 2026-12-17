#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
project=$(cd "$(dirname "$0")/.." && pwd)
nss_profile=NSS_MEM_PROFILE_LOW
if [[ ${1:-} == --nss-medium ]]; then
    nss_profile=NSS_MEM_PROFILE_MEDIUM
    shift
fi
if [[ $# != 1 && $# != 3 ]]; then
    echo "Usage: $0 [--nss-medium] <new-build-directory> [<IPQ5018 board-2.bin> <QCN6122 board-2.bin>]" >&2
    exit 2
fi
work=$(realpath -m "$1")
if [[ $# = 3 ]]; then
    bdf_2g=$(realpath "$2")
    bdf_5g=$(realpath "$3")
    test -s "$bdf_2g"
    test -s "$bdf_5g"
fi
mkdir "$work"

checkout() {
    local url=$1 pin=$2 dir=$3
    git init -q "$dir"
    git -C "$dir" fetch --depth=1 "$url" "$pin"
    git -C "$dir" switch --detach FETCH_HEAD
    test "$(git -C "$dir" rev-parse HEAD)" = "$pin"
}

tree="$work/openwrt"
port="$work/sply-ax23-port"
ref="$work/nss-reference"
research="$work/wifi-research"
checkout https://github.com/openwrt/openwrt.git 98b1185d039344553aaf8270d0661cfad4f0a54d "$tree"
checkout https://github.com/Sply-Dev/openwrt-archer-ax23-v2.git 6e5774c1473468fb2a0b0dc8a9c7c513e1f32150 "$port"
checkout https://github.com/kuncy7/openwrt-nss-edma.git 13b4ecfdaf944be08f4bc467b88ef5744e155f4d "$ref"
checkout https://github.com/john35413/openwrt-archer-ax23-v2.git e4c13739566df4edf6a65cd5dceb443ffa3de21a "$research"

bash "$port/tools/prepare-openwrt.sh" "$port" "$tree"
bash "$research/tools/stage-wifi-nss-ref-b.sh" "$tree" "$ref"
dts=target/linux/qualcommax/dts
sh "$research/research/wifi-nss-ref-b/dts-candidate/make-candidate.sh" \
    "$port/$dts/ipq5018-archer-ax23-v2.dts" "$ref" "$work/candidate-dts" a
cp "$work"/candidate-dts/*.dts* "$tree/$dts/"
cp -a "$research/package/nss/nss-tools/." "$tree/package/nss/nss-tools/"
cp "$project"/patches/999-999-06-*.patch "$tree/package/kernel/mac80211/patches/nss-extra/ath11k/"
for patch in wifi-nss-guard-runtime ax23-wifi-nss-persistent-slot preserve-saved-wifi-mode ax23-arm-upgrade-trial; do
    patch -d "$tree" -p1 --no-backup-if-mismatch < "$project/patches/$patch.patch"
done
mkdir -p "$tree/files"
cp -a "$project/overlay/." "$tree/files/"
if [[ $nss_profile == NSS_MEM_PROFILE_MEDIUM ]]; then
    patch -d "$tree" -p1 --no-backup-if-mismatch < "$project/patches/ax23-nss-medium-comparison.patch"
    printf '%s\n' 'Force the Medium NSS driver memory profile at boot.' > "$tree/files/etc/ax23-nss-medium-comparison"
fi
mkdir -p "$tree/files/usr/share/licenses/ax23-wifi-nss"
cp "$project"/licenses/*.txt "$tree/files/usr/share/licenses/ax23-wifi-nss/"
if [[ $# = 3 ]]; then
    bdf="$tree/package/firmware/ipq-wifi-tplink-archer-ax23-v2/files"
    cp "$bdf_2g" "$bdf/board-tplink_archer-ax23-v2.ipq5018"
    cp "$bdf_5g" "$bdf/board-tplink_archer-ax23-v2.qcn6122"
fi

cd "$tree"
cp "$project/config/feeds.conf" feeds.conf
./scripts/feeds update -a
./scripts/feeds install -a
cp "$project/config/ax23-wifi-nss.diffconfig" .config
if [[ $nss_profile == NSS_MEM_PROFILE_MEDIUM ]]; then
    sed -i 's/^CONFIG_NSS_MEM_PROFILE_LOW=y$/CONFIG_NSS_MEM_PROFILE_MEDIUM=y/' .config
fi
make defconfig
for symbol in TARGET_qualcommax_ipq50xx_DEVICE_tplink_archer-ax23-v2 TARGET_ROOTFS_SQUASHFS \
    ATH11K_NSS_SUPPORT ATH11K_NSS_MEM_PROFILE_256M NSS_DRV_WIFIOFFLOAD_ENABLE \
    "$nss_profile" NSS_FIRMWARE_VERSION_12_2 PACKAGE_kmod-ath11k-ahb \
    PACKAGE_nss-tools-dwmac PACKAGE_kmod-qca-nss-ecm PACKAGE_kmod-qca-nss-drv-pppoe; do
    grep -qxF "CONFIG_$symbol=y" .config
done
make -j"${JOBS:-$(nproc)}"
printf 'Sysupgrade output: %s/bin/targets/qualcommax/ipq50xx/\n' "$tree"
