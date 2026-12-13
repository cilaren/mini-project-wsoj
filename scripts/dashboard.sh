#!/bin/bash
# =====================================================================
# dashboard.sh
# Tahap 4: Generate dashboard HTML dari template web/dashboard.template.html
#          Placeholder __XXX__ diganti data terbaru: CSV, status pipeline,
#          serta isi tiga panel log (resource, pipeline, status).
#
# Keluaran ($WEB_DIR):
#   - index.html                  dashboard (data & log tertanam di dalamnya)
#   - data/latest.csv             CSV bersih terbaru (tombol "Unduh CSV")
#   - data/latest_ringkasan.txt   ringkasan statistik
# =====================================================================

set -u
source "$(dirname "$0")/lib.sh"

TEMPLATE="$BASE_DIR/web/dashboard.template.html"

if [[ ! -f "$TEMPLATE" ]]; then
    log ERROR "Template dashboard tidak ditemukan: $TEMPLATE"
    exit 1
fi
if ! mkdir -p "$WEB_DIR/data" 2>/dev/null; then
    log ERROR "Tidak bisa menulis ke $WEB_DIR"
    exit 1
fi

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

# Buang karakter yang bisa merusak HTML/JavaScript pada nilai pendek
bersih() { printf '%s' "$1" | tr -d '`$<>\\&|'; }
# Escape HTML untuk isi log
html_esc() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }

# ---------------------------------------------------------------------
# 1. Status kesehatan pipeline (ditulis run_pipeline.sh)
# ---------------------------------------------------------------------
st_waktu="-" st_status="BELUM ADA" st_ket="Pipeline belum pernah selesai dijalankan"
if [[ -f "$STATUS_FILE" ]]; then
    IFS='|' read -r st_waktu st_status st_ket < "$STATUS_FILE"
fi
case "$st_status" in
    SUKSES)     st_dot="bg-emerald-500"; warna="emerald"
                badge_cls="bg-emerald-500/15 text-emerald-800 dark:text-emerald-300 border border-emerald-500/25" ;;
    PERINGATAN) st_dot="bg-amber-500";   warna="amber"
                badge_cls="bg-amber-500/15 text-amber-800 dark:text-amber-300 border border-amber-500/25" ;;
    GAGAL)      st_dot="bg-rose-500";    warna="rose"
                badge_cls="bg-rose-500/15 text-rose-800 dark:text-rose-300 border border-rose-500/25" ;;
    *)          st_dot="bg-slate-400";   warna="slate"
                badge_cls="inner-box text-ink-secondary" ;;
esac
durasi=$(printf '%s' "$st_ket" | sed -n 's/.*durasi \([0-9]*s\).*/\1/p')
status_badge="$st_status${durasi:+ • $durasi}"

# Panel 3: status pipeline
printf '%s|<span class="text-%s-400 font-semibold">%s</span>|%s\n' \
    "$(printf '%s' "$st_waktu" | html_esc)" "$warna" \
    "$(printf '%s' "$st_status" | html_esc)" "$(printf '%s' "$st_ket" | html_esc)" > "$TMPD/status.html"

# ---------------------------------------------------------------------
# 2. Panel log pipeline: hanya run terakhir (dari "Pipeline mulai")
# ---------------------------------------------------------------------
: > "$TMPD/pipeline.txt"
if [[ -f "$LOG_FILE" ]]; then
    awk '/Pipeline mulai/ { n = NR } { l[NR] = $0 }
         END { if (!n) n = 1; for (i = n; i <= NR; i++) print l[i] }' "$LOG_FILE" > "$TMPD/pipeline.txt"
fi
html_esc < "$TMPD/pipeline.txt" | awk '
    function bungkus(cls,   i) {
        i = RSTART
        $0 = substr($0, 1, i - 1) "<span class=\"" cls " font-semibold\">" substr($0, i) "</span>"
    }
    /\[ERROR\]/ { match($0, /\[ERROR\].*$/); bungkus("text-rose-400"); print; next }
    /\[WARN\]/  { match($0, /\[WARN\].*$/);  bungkus("text-amber-400"); print; next }
    /Pipeline selesai: SUKSES/     { match($0, /\[INFO\].*$/); bungkus("text-emerald-400"); print; next }
    /Pipeline selesai: PERINGATAN/ { match($0, /\[INFO\].*$/); bungkus("text-amber-400");   print; next }
    /Pipeline selesai: GAGAL/      { match($0, /\[INFO\].*$/); bungkus("text-rose-400");    print; next }
    { print }' > "$TMPD/pipeline.html"

ringkas=$(grep -o 'Ambil data selesai: [0-9]* sukses, [0-9]* gagal' "$TMPD/pipeline.txt" | tail -1)
if [[ -n "$ringkas" ]]; then
    n_ok=$(printf '%s' "$ringkas" | sed 's/.*: \([0-9]*\) sukses.*/\1/')
    n_gagal=$(printf '%s' "$ringkas" | sed 's/.*, \([0-9]*\) gagal/\1/')
    pipeline_badge="$n_ok sukses • $n_gagal gagal • $st_status"
else
    pipeline_badge="$st_status"
fi

# ---------------------------------------------------------------------
# 3. Panel resource log: tahap run terakhir + snapshot top/ps
# ---------------------------------------------------------------------
: > "$TMPD/resource.txt"
if [[ -f "$RESOURCE_LOG" ]]; then
    awk '{ l[NR] = $0 }
         /^--- snapshot/ { s = NR }
         END {
             if (!s) { for (i = 1; i <= NR; i++) print l[i]; exit }
             p = 0
             for (i = 1; i < s; i++) if (l[i] ~ /dashboard\.sh rc=/) p = i
             for (i = p + 1; i <= NR; i++) print l[i]
         }' "$RESOURCE_LOG" > "$TMPD/resource.txt"
fi
html_esc < "$TMPD/resource.txt" > "$TMPD/resource.html"

snap_waktu=$(sed -n 's/^--- snapshot \(.*\) ---$/\1/p' "$TMPD/resource.txt" | tail -1)
rc_bad=$(grep -oE ' rc=[0-9]+' "$TMPD/resource.txt" | grep -v ' rc=0$' | head -1 | tr -d ' ')
resource_badge="snapshot ${snap_waktu:--} • ${rc_bad:-rc=0}"

logs_meta="run $TGL ${JAM:0:2}:${JAM:2:2} • pipeline"

# ---------------------------------------------------------------------
# 4. Data CSV terbaru
# ---------------------------------------------------------------------
waktu_data="-" jumlah=0 csv_name="belum ada data"
: > "$TMPD/csv.txt"
if [[ -e "$LATEST_CSV" ]]; then
    cp -L "$LATEST_CSV" "$WEB_DIR/data/latest.csv"
    cp -L "$LATEST_RINGKASAN" "$WEB_DIR/data/latest_ringkasan.txt" 2>/dev/null
    tr -d '`$<>\\&' < "$LATEST_CSV" > "$TMPD/csv.txt"
    waktu_data=$(awk -F, 'NR == 2 { print $1; exit }' "$LATEST_CSV")
    jumlah=$(( $(wc -l < "$LATEST_CSV") - 1 ))
    csv_name=$(basename "$(readlink -f "$LATEST_CSV")")
else
    log WARN "Belum ada CSV terbaru, dashboard dibuat tanpa data"
fi

# ---------------------------------------------------------------------
# 5. Isi template
# ---------------------------------------------------------------------
tmp_html=$(mktemp "$WEB_DIR/.index.XXXXXX")

awk -v st="$(bersih "$st_status")" -v ket="$(bersih "$st_ket")" \
    -v dot="$st_dot" -v bcls="$badge_cls" \
    -v wrun="$(bersih "$st_waktu")" -v wdata="$(bersih "$waktu_data")" \
    -v jml="$jumlah" -v nama="$(bersih "$csv_name")" \
    -v meta="$(bersih "$logs_meta")" \
    -v b_res="$(bersih "$resource_badge")" \
    -v b_pip="$(bersih "$pipeline_badge")" \
    -v b_st="$(bersih "$status_badge")" \
    -v f_csv="$TMPD/csv.txt" -v f_res="$TMPD/resource.html" \
    -v f_pip="$TMPD/pipeline.html" -v f_st="$TMPD/status.html" '
    # ganti semua kemunculan ph dengan val (tanpa regex, aman untuk isi apa pun)
    function rep(s, ph, val,    i, out) {
        out = ""
        while ((i = index(s, ph)) > 0) {
            out = out substr(s, 1, i - 1) val
            s = substr(s, i + length(ph))
        }
        return out s
    }
    # baca seluruh isi file, tanpa newline terakhir
    function baca(path,    x, s) {
        s = ""
        while ((getline x < path) > 0) s = s (s == "" ? "" : "\n") x
        close(path)
        return s
    }
    BEGIN { csv = baca(f_csv); res = baca(f_res); pip = baca(f_pip); sts = baca(f_st) }
    {
        line = $0
        line = rep(line, "__CSV_DATA__", csv)
        line = rep(line, "__RESOURCE_LOG__", res)
        line = rep(line, "__PIPELINE_LOG__", pip)
        line = rep(line, "__STATUS_LOG__", sts)
        line = rep(line, "__RESOURCE_BADGE__", b_res)
        line = rep(line, "__PIPELINE_BADGE__", b_pip)
        line = rep(line, "__STATUS_BADGE__", b_st)
        line = rep(line, "__BADGE_CLS__", bcls)
        line = rep(line, "__LOGS_META__", meta)
        line = rep(line, "__CSV_NAME__", nama)
        line = rep(line, "__STATUS_DOT__", dot)
        line = rep(line, "__STATUS_KET__", ket)
        line = rep(line, "__STATUS__", st)
        line = rep(line, "__WAKTU_RUN__", wrun)
        line = rep(line, "__WAKTU_DATA__", wdata)
        line = rep(line, "__JUMLAH_KEC__", jml)
        print line
    }' "$TEMPLATE" > "$tmp_html"

chmod 640 "$tmp_html"
mv "$tmp_html" "$WEB_DIR/index.html"
log INFO "Dashboard diperbarui: $WEB_DIR/index.html ($jumlah kecamatan, data $waktu_data)"