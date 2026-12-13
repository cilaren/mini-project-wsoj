#!/bin/bash

set -u
source "$(dirname "$0")/lib.sh"

batas=$(date -d "$RETENSI_HARI days ago" +%F)
jumlah=0 gagal=0

for jenis in raw clean; do
    for d in "$DATA_DIR/$jenis"/*/; do
        [[ -d "$d" ]] || continue
        tgl=$(basename "$d")
        [[ "$tgl" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
        [[ "$tgl" < "$batas" ]] || continue

        arsip="$ARCHIVE_DIR/${jenis}_${tgl}.tar.gz"
        if tar czf "$arsip" -C "$DATA_DIR/$jenis" "$tgl"; then
            rm -rf "$d"
            log INFO "Diarsipkan: $jenis/$tgl -> $arsip"
            jumlah=$((jumlah + 1))
        else
            log WARN "Gagal mengarsipkan $jenis/$tgl"
            gagal=$((gagal + 1))
        fi
    done
done

log INFO "Arsip selesai: $jumlah folder diarsipkan (batas < $batas)"
[[ $gagal -eq 0 ]]
