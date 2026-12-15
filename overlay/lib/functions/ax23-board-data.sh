#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only

ax23_board_u32() {
    local value=$1 shift
    for shift in 0 8 16 24; do
        printf '%b' "\\0$(printf '%03o' "$(( (value >> shift) & 255 ))")" || return 1
    done
}

ax23_board_entry() {
    local name="bus=ahb,qmi-chip-id=0,qmi-board-id=$1,variant=TP-Link-Archer-AX23-v2"
    local raw="$2" padding
    padding=$(( (4 - ${#name} % 4) % 4 ))

    # Each selector has its own outer BOARD entry. The NAME length excludes
    # its zero padding and DATA is the unchanged 128 KiB factory payload.
    ax23_board_u32 0 &&
    ax23_board_u32 "$((16 + ${#name} + padding + 131072))" &&
    ax23_board_u32 0 &&
    ax23_board_u32 "${#name}" &&
    printf '%s' "$name" &&
    case "$padding" in
        0) : ;;
        3) printf '\000\000\000' ;;
        *) return 1 ;;
    esac &&
    ax23_board_u32 1 &&
    ax23_board_u32 131072 &&
    cat "$raw"
}

ax23_board_pack() {
    local raw="$1" selector="$2"
    [ "$(wc -c < "$raw")" -eq 131072 ] || return 1
    # The vendor checksum makes the XOR of all 16-bit words 0xffff.
    # Count each bit's parity so this also works with BusyBox awk.
    hexdump -v -e '8/2 "%u " "\n"' "$raw" | awk '
        { for (i = 1; i <= NF; i++) {
            word = $i
            for (bit = 0; word; bit++) {
                parity[bit] += word % 2
                word = int(word / 2)
            }
            count++
        } }
        END {
            if (count != 65536) exit 1
            for (bit = 0; bit < 16; bit++)
                if (parity[bit] % 2 != 1) exit 1
        }
    ' || return 1
    printf 'QCA-ATH11K-BOARD\000\000\000\000' &&
    ax23_board_entry 255 "$raw" &&
    ax23_board_entry "$selector" "$raw"
}

ax23_board_prepare() (
    local art="$1" firmware="$2" chip offset selector destination staged work
    umask 077
    work=$(mktemp -d /tmp/ax23-board-data.XXXXXX) || exit 1
    trap 'rm -rf "$work"' EXIT
    trap 'exit 1' HUP INT TERM

    # Validate both missing payloads before installing either output.
    for chip in IPQ5018 QCN6122; do
        [ ! -s "$firmware/$chip/hw1.0/board-2.bin" ] || continue
        case "$chip" in
            IPQ5018) offset=0x1000; selector=36 ;;
            QCN6122) offset=0x26800; selector=96 ;;
        esac
        dd if="$art" of="$work/raw" bs=2048 skip="$((offset / 2048))" count=64 2>/dev/null &&
            ax23_board_pack "$work/raw" "$selector" > "$work/$chip.bin" || {
                logger -p user.err -t ax23-wifi-nss "Invalid or unreadable $chip calibration in 0:ART"
                exit 1
            }
    done

    for chip in IPQ5018 QCN6122; do
        [ -s "$work/$chip.bin" ] || continue
        destination="$firmware/$chip/hw1.0/board-2.bin"
        [ ! -s "$destination" ] || continue
        mkdir -p "${destination%/*}" || exit 1
        staged=$(mktemp "${destination}.XXXXXX") || exit 1
        if ! cat "$work/$chip.bin" > "$staged" || ! mv "$staged" "$destination"; then
            rm -f "$staged"
            exit 1
        fi
        logger -t ax23-wifi-nss "Generated $chip board-2.bin from 0:ART" || :
    done
)

ax23_board_files_present() {
    local firmware=/lib/firmware/ath11k
    [ -s "$firmware/IPQ5018/hw1.0/board-2.bin" ] &&
        [ -s "$firmware/QCN6122/hw1.0/board-2.bin" ]
}

ax23_board_data() {
    local index art
    ax23_board_files_present && return 0

    index=$(find_mtd_index '0:ART')
    case "$index" in ''|*[!0-9]*) return 1 ;; esac
    art="/dev/mtd${index}ro"
    [ -c "$art" ] || return 1
    ax23_board_prepare "$art" /lib/firmware/ath11k
}
