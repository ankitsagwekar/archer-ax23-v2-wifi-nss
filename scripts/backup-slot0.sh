#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "Usage: $0 <root@router> <new-settings.tar.gz>" >&2
    exit 2
fi
router=$1
output=$(realpath -m "$2")
test ! -e "$output"
umask 077
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
remote=(ssh -o BatchMode=yes -o StrictHostKeyChecking=yes)
if [[ -n "${AX23_KNOWN_HOSTS_FILE:-}" ]]; then
    remote+=(-o "UserKnownHostsFile=$AX23_KNOWN_HOSTS_FILE")
fi
remote+=(-- "$router")

"${remote[@]}" 'sh -s' > "$temp/base.tar.gz" <<'SH'
set -eu
test "$(cat /tmp/sysinfo/board_name)" = tplink,archer-ax23-v2
grep -qw ubi.mtd=rootfs /proc/cmdline
umask 077
archive=$(mktemp /tmp/ax23-settings.XXXXXX)
trap 'rm -f "$archive"' EXIT
sysupgrade -b "$archive" >&2
cat "$archive"
SH

"${remote[@]}" 'sh -s' > "$temp/extra.tar.gz" <<'SH'
set -eu
cd /
set -- lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin \
    lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin
for name in "$@"; do test -s "$name"; done
for name in etc/nss/wifi-stage4a-gates etc/nss/wifi-experiment-config.backup etc/nss/keep-slot0-after-wifi-nss; do
    if test -f "$name"; then set -- "$@" "$name"; fi
done
tar -czhf - "$@"
SH

python3 - "$temp" "$output" <<'PY'
import sys
import tarfile
from pathlib import Path

temp, output = map(Path, sys.argv[1:])
files = {}
with tarfile.open(temp / "base.tar.gz", "r:gz") as base, \
     tarfile.open(temp / "extra.tar.gz", "r:gz") as extra:
    for archive in (base, extra):
        for entry in archive:
            name = entry.name.removeprefix("./")
            if name.startswith("/") or ".." in name.split("/"):
                raise ValueError(f"Unexpected archive path {entry.name!r}")
            entry.name = name
            files[name] = (archive, entry)
    for name in ("etc/config/wireless", "etc/config/network",
                 "lib/firmware/ath11k/IPQ5018/hw1.0/board-2.bin",
                 "lib/firmware/ath11k/QCN6122/hw1.0/board-2.bin"):
        if name not in files:
            raise ValueError(f"Missing {name}")
    with output.open("xb") as handle, tarfile.open(fileobj=handle, mode="w:gz") as result:
        for archive, entry in files.values():
            if entry.isfile():
                with archive.extractfile(entry) as content:
                    result.addfile(entry, content)
            else:
                result.addfile(entry)
PY
printf 'Private settings archive: %s\n' "$output"
