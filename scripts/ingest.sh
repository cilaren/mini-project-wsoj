#!/bin/bash


set -u
source "$(dirname "$0")/lib.sh"


ambil_bmkg() {
    local json="$1"
    local field="$2"
    local slot val

    slot=$(printf '%s' "$json" \
        | tr -d '\r\n' \
        | sed -n 's/.*"cuaca"[[:space:]]*:[[:space:]]*\[[[:space:]]*\[[[:space:]]*{\([^}]*\)}.*/\1/p')

    val=$(printf '%s' "$slot" \
        | grep -o "\"$field\"[[:space:]]*:[[:space:]]*[^,}]*" \
        | head -1 \
        | sed 's/^[^:]*:[[:space:]]*//' \
        | tr -d '"' \
        | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

    [[ "$val" == "null" ]] && val=""
    printf '%s\n' "$val"
}

ambil_udara() {
    local json="$1"
    local field="$2"
    local val

    val=$(printf '%s' "$json" \
        | tr -d '\r\n' \
        | sed -n 's/.*"current"[[:space:]]*:[[:space:]]*{\([^}]*\)}.*/\1/p' \
        | grep -o "\"$field\"[[:space:]]*:[[:space:]]*[^,}]*" \
        | head -1 \
        | sed 's/^[^:]*:[[:space:]]*//' \
        | tr -d '"' \
        | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

    [[ "$val" == "null" ]] && val=""
    printf '%s\n' "$val"
}

cek_koneksi() {
    log INFO "Cek koneksi internet..."

    if ping -c 1 -W 3 8.8.8.8 >/dev/null 2>&1; then
        log INFO "Ping 8.8.8.8 OK"
    elif command -v nc >/dev/null && nc -z -w 3 api.bmkg.go.id 443 >/dev/null 2>&1; then
        log WARN "Ping gagal (ICMP mungkin diblokir), tetapi nc ke api.bmkg.go.id:443 OK"
    else
        log ERROR "Ping & nc gagal: tidak ada koneksi internet."
        exit 1
    fi

    local kode_bmkg kode_udara
    kode_bmkg=$(curl -sL -o /dev/null --max-time 10 -w '%{http_code}' "https://api.bmkg.go.id/publik/prakiraan-cuaca?adm4=35.78.01.1001")
    if [[ "$kode_bmkg" == "000" ]]; then
        log ERROR "api.bmkg.go.id tidak terjangkau."
        exit 1
    fi

    kode_udara=$(curl -sL -o /dev/null --max-time 10 -w '%{http_code}' "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=-7.25&longitude=112.75&current=us_aqi")
    if [[ "$kode_udara" == "000" ]]; then
        log ERROR "air-quality-api.open-meteo.com tidak terjangkau."
        exit 1
    fi

    log INFO "Koneksi OK (BMKG HTTP $kode_bmkg, Open-Meteo HTTP $kode_udara)"
}


ambil_data_api() {
    if [[ ! -f "$KEC_FILE" ]]; then
        log ERROR "File $KEC_FILE tidak ditemukan."
        exit 1
    fi

    local sukses=0 gagal=0
    local waktu kec lat lon adm4 nama_file
    local j_cuaca j_udara f_cuaca f_udara
    local suhu hum hujan awan kode desc pm25 pm10 aqi

    : > "$HASIL_TMP"    
    waktu=$(date '+%F %H:%M:%S')
    log INFO "Mulai ambil data dari $KEC_FILE..."

    while IFS=, read -r kec lat lon adm4; do
        kec=$(printf '%s' "$kec" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        lat=${lat//[[:space:]]/}
        lon=${lon//[[:space:]]/}
        adm4=${adm4//[[:space:]]/}
        adm4=${adm4%$'\r'}

        [[ -z "$kec" || "$kec" == \#* ]] && continue

        if ! [[ "$lat" =~ ^-?[0-9]+(\.[0-9]+)?$ && "$lon" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
            log WARN "Lewati '$kec': lat/lon tidak valid ($lat, $lon)"
            gagal=$((gagal + 1))
            continue
        fi

        if ! [[ "$adm4" =~ ^[0-9]{2}\.[0-9]{2}\.[0-9]{2}\.[0-9]{4}$ ]]; then
            log WARN "Lewati '$kec': kode adm4 kosong atau tidak valid ('$adm4')"
            gagal=$((gagal + 1))
            continue
        fi

        nama_file=${kec// /_}
        f_cuaca="$RAW_DIR/cuaca_${nama_file}_${JAM}.json"
        f_udara="$RAW_DIR/udara_${nama_file}_${JAM}.json"
        local url_cuaca="https://api.bmkg.go.id/publik/prakiraan-cuaca?adm4=$adm4"
        local url_udara="https://air-quality-api.open-meteo.com/v1/air-quality?latitude=$lat&longitude=$lon&current=pm2_5,pm10,us_aqi"

        if ! curl -sfL --max-time 15 "$url_cuaca" -o "$f_cuaca" \
           || ! curl -sfL --max-time 15 "$url_udara" -o "$f_udara"; then
            log WARN "Gagal mengambil data untuk $kec (adm4=$adm4)"
            gagal=$((gagal + 1))
            continue
        fi

        j_cuaca=$(<"$f_cuaca")
        j_udara=$(<"$f_udara")

        # Data cuaca dari BMKG
        suhu=$(ambil_bmkg "$j_cuaca" "t")
        hum=$(ambil_bmkg "$j_cuaca" "hu")
        hujan=$(ambil_bmkg "$j_cuaca" "tp")
        awan=$(ambil_bmkg "$j_cuaca" "tcc")
        kode=$(ambil_bmkg "$j_cuaca" "weather")
        desc=$(ambil_bmkg "$j_cuaca" "weather_desc")
        desc=${desc//,/ }   

        # Data kualitas udara dari Open-Meteo
        pm25=$(ambil_udara "$j_udara" "pm2_5")
        pm10=$(ambil_udara "$j_udara" "pm10")
        aqi=$(ambil_udara "$j_udara" "us_aqi")

        printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
            "$waktu" "$kec" "$adm4" "$lat" "$lon" "$suhu" "$hum" "$pm25" "$pm10" "$aqi" "$hujan" "$awan" "$kode" "$desc" >> "$HASIL_TMP"

        log INFO "[$kec] ($adm4) -> cuaca=${desc:-N/A}, suhu=${suhu:-N/A}C, hum=${hum:-N/A}%, hujan=${hujan:-0}mm, AQI=${aqi:-N/A}, PM2.5=${pm25:-N/A}"

        sukses=$((sukses + 1))
        sleep 1
    done < "$KEC_FILE"

    log INFO "Ambil data selesai: $sukses sukses, $gagal gagal"
    if [[ $sukses -eq 0 ]]; then
        log ERROR "Tidak ada data yang berhasil diambil. Pipeline dihentikan."
        exit 1
    fi
}

ambil_log_apache() {
    local tujuan="$RAW_DIR/apache_access_${JAM}.log"
    local hari_ini

    if [[ ! -r "$APACHE_LOG" ]]; then
        log WARN "Log Apache tidak bisa dibaca: $APACHE_LOG (user pipeline sudah masuk grup adm?)"
        return
    fi

    hari_ini=$(LC_ALL=C date '+%d/%b/%Y')
    LC_ALL=C grep -F "[$hari_ini:" "$APACHE_LOG" > "$tujuan"
    log INFO "Log Apache hari ini disalin: $(wc -l < "$tujuan") baris -> $tujuan"
}

# ---------------------------------------------------------------------
# Eksekusi
# ---------------------------------------------------------------------
cek_koneksi
ambil_data_api
ambil_log_apache