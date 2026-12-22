#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
project=$(cd "$(dirname "$0")/.." && pwd)
upstream=https://github.com/openwrt/openwrt.git
nss_profile=NSS_MEM_PROFILE_LOW
stable=
usage() {
    echo "Usage: $0 [--stable latest|vYY.MM.PATCH] [--nss-medium] <new-build-directory> [<IPQ5018 board-2.bin> <QCN6122 board-2.bin>]"
}
fail() {
    printf '%s\n' "$*" >&2
    exit 1
}
while [[ ${1:-} == -* ]]; do
    case $1 in
        --stable)
            [[ $# -ge 2 ]] || fail '--stable requires latest or a stable OpenWrt tag.'
            stable=$2
            [[ $stable == latest || $stable =~ ^v[0-9]{2}\.[0-9]{2}\.[0-9]+$ ]] ||
                fail "Invalid stable OpenWrt tag: $stable"
            shift 2
            ;;
        --nss-medium)
            nss_profile=NSS_MEM_PROFILE_MEDIUM
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
done
if [[ $# != 1 && $# != 3 ]]; then
    usage >&2
    exit 2
fi

profile="$project/config"
diffconfig="$project/config/ax23-wifi-nss.diffconfig"
patches="$project/patches"
if [[ -n $stable ]]; then
    if [[ $stable == latest ]]; then
        stable=$(git ls-remote --refs --tags "$upstream" 'v*' |
            awk '$2 ~ /^refs\/tags\/v[0-9][0-9]\.[0-9][0-9]\.[0-9]+$/ { sub(/^refs\/tags\//, "", $2); print $2 }' |
            LC_ALL=C sort -V | tail -n 1) || fail 'Could not list OpenWrt release tags.'
        [[ -n $stable ]] || fail 'No stable OpenWrt release tags found.'
    fi
    printf 'Selected OpenWrt stable tag %s\n' "$stable"
    profile="$project/config/stable/$stable"
    [[ -f $profile/sources.conf ]] ||
        fail "No AX23 v2 NSS source profile for $stable. See config/stable/README.md."
    if [[ -f $profile/ax23-wifi-nss.diffconfig ]]; then
        diffconfig="$profile/ax23-wifi-nss.diffconfig"
    fi
    if [[ -d $profile/patches ]]; then
        patches="$profile/patches"
    fi
fi
# Source profiles are maintained alongside the patches in this repository.
source "$profile/sources.conf"
kernel_pin=${kernel_pin:-$openwrt_pin}
for pin in "$openwrt_pin" "$kernel_pin" "$port_pin" "$nss_pin" "$research_pin"; do
    [[ $pin =~ ^[0-9a-f]{40}$ ]] || fail "Invalid commit in $profile/sources.conf: $pin"
done
[[ -s $profile/feeds.conf ]] || fail "Missing feed pins in $profile/feeds.conf"

work=$(realpath -m "$1")
if [[ $# = 3 ]]; then
    bdf_2g=$(realpath "$2")
    bdf_5g=$(realpath "$3")
    test -s "$bdf_2g"
    test -s "$bdf_5g"
fi
mkdir "$work"

checkout() {
    local url=$1 pin=$2 dir=$3 ref=${4:-$2}
    git init -q "$dir"
    git -C "$dir" fetch --depth=1 "$url" "$ref"
    git -C "$dir" switch --detach FETCH_HEAD
    [[ $(git -C "$dir" rev-parse HEAD) == "$pin" ]] ||
        fail "$url ref $ref did not resolve to the pinned commit $pin."
}

base="$work/openwrt"
tree="$base"
port="$work/sply-ax23-port"
ref="$work/nss-reference"
research="$work/wifi-research"
openwrt_ref=$openwrt_pin
if [[ -n $stable ]]; then
    openwrt_ref="refs/tags/$stable"
fi
checkout "$upstream" "$openwrt_pin" "$base" "$openwrt_ref"
if [[ $kernel_pin != "$openwrt_pin" ]]; then
    tree="$work/openwrt-kernel-source"
    checkout "$upstream" "$kernel_pin" "$tree"
fi
checkout https://github.com/Sply-Dev/openwrt-archer-ax23-v2.git "$port_pin" "$port"
checkout https://github.com/kuncy7/openwrt-nss-edma.git "$nss_pin" "$ref"
checkout https://github.com/john35413/openwrt-archer-ax23-v2.git "$research_pin" "$research"

bash "$port/tools/prepare-openwrt.sh" "$port" "$tree" ||
    fail "Could not apply the AX23 v2 device port for ${stable:-$openwrt_pin}."
bash "$research/tools/stage-wifi-nss-ref-b.sh" "$tree" "$ref" ||
    fail "Could not stage Wi-Fi NSS for ${stable:-$openwrt_pin}."
dts=target/linux/qualcommax/dts
sh "$research/research/wifi-nss-ref-b/dts-candidate/make-candidate.sh" \
    "$port/$dts/ipq5018-archer-ax23-v2.dts" "$ref" "$work/candidate-dts" a
cp "$work"/candidate-dts/*.dts* "$tree/$dts/"
cp -a "$research/package/nss/nss-tools/." "$tree/package/nss/nss-tools/"
cp "$patches"/999-999-06-*.patch "$tree/package/kernel/mac80211/patches/nss-extra/ath11k/"
for patch in wifi-nss-guard-runtime ax23-wifi-nss-persistent-slot preserve-saved-wifi-mode ax23-arm-upgrade-trial; do
    patch -d "$tree" -p1 --batch --forward --no-backup-if-mismatch < "$patches/$patch.patch"
done
if [[ $tree != "$base" ]]; then
    bash "$profile/stage-kernel.sh" "$base" "$tree" ||
        fail "Could not stage the AX23 v2 kernel for $stable."
    tree="$base"
fi
mkdir -p "$tree/files"
cp -a "$project/overlay/." "$tree/files/"
if [[ $nss_profile == NSS_MEM_PROFILE_MEDIUM ]]; then
    patch -d "$tree" -p1 --batch --forward --no-backup-if-mismatch < "$patches/ax23-nss-medium-comparison.patch"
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
cp "$profile/feeds.conf" feeds.conf
./scripts/feeds update -a
./scripts/feeds install -a
cp "$diffconfig" .config
if [[ $nss_profile == NSS_MEM_PROFILE_MEDIUM ]]; then
    sed -i 's/^CONFIG_NSS_MEM_PROFILE_LOW=y$/CONFIG_NSS_MEM_PROFILE_MEDIUM=y/' .config
fi
make defconfig
for symbol in TARGET_qualcommax_ipq50xx_DEVICE_tplink_archer-ax23-v2 TARGET_ROOTFS_SQUASHFS \
    ATH11K_NSS_SUPPORT ATH11K_NSS_MEM_PROFILE_256M NSS_DRV_WIFIOFFLOAD_ENABLE \
    "$nss_profile" NSS_FIRMWARE_VERSION_12_2 NSS_DRV_PPPOE_ENABLE PACKAGE_kmod-ath11k-ahb \
    PACKAGE_nss-tools-dwmac PACKAGE_kmod-qca-dwmac-nss PACKAGE_kmod-qca-nss-ecm \
    PACKAGE_kmod-qca-nss-drv-pppoe; do
    grep -qxF "CONFIG_$symbol=y" .config || fail "Build configuration lost CONFIG_$symbol=y."
done
make -j"${JOBS:-$(nproc)}"
shopt -s nullglob
images=(bin/targets/qualcommax/ipq50xx/*-tplink_archer-ax23-v2-squashfs-sysupgrade.bin)
[[ ${#images[@]} == 1 && -s ${images[0]} ]] ||
    fail 'Expected one AX23 v2 squashfs sysupgrade in bin/targets/qualcommax/ipq50xx/.'
image=${images[0]}
if [[ -n $stable ]]; then
    manifest="${image%-squashfs-sysupgrade.bin}.manifest"
    for package in kmod-ath11k-ahb kmod-qca-dsa-nss kmod-qca-dwmac-nss kmod-qca-nss-drv \
        kmod-qca-nss-drv-pppoe kmod-qca-nss-ecm nss-tools-dwmac; do
        grep -q "^$package - " "$manifest" ||
            fail "Sysupgrade manifest is missing $package."
    done
    staging_dir/host/bin/fwtool -i "$work/sysupgrade-metadata.json" "$image"
    python3 - "$work/sysupgrade-metadata.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as metadata:
    image = json.load(metadata)
if "tplink,archer-ax23-v2" not in image.get("supported_devices", []):
    sys.exit("Sysupgrade metadata is missing the Archer AX23 v2 device ID.")
PY
    # Keep the release tag visible even if the OpenWrt version string changes.
    output="ax23-v2-wifi-nss-openwrt-$stable-${nss_profile##*_}"
    if [[ $# = 3 ]]; then
        output="$output-private"
    fi
    output="${output,,}-sysupgrade.bin"
    cp "$image" "$work/$output"
    (cd "$work" && sha256sum "$output" > SHA256SUMS)
    image="$work/$output"
else
    image="$tree/$image"
fi
printf 'Sysupgrade output: %s\n' "$image"
