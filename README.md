# Mini Project: Pipeline Cuaca & Kualitas Udara Kecamatan Surabaya

Sumber data: BMKG (prakiraan cuaca) dan Open-Meteo (kualitas udara).

## Struktur

```
run_pipeline.sh          entry point (cron & git hook)
config/                  pipeline.conf, kecamatan.txt, apache_pipeline.conf
scripts/01_ingest.sh     Tahap 1: cek jaringan, curl API, ambil log Apache
scripts/02_clean.sh      Tahap 2: CSV bersih + ringkasan statistik
scripts/03_archive.sh    Tahap 2: arsip data lama (tar.gz)
scripts/04_backup.sh     Tahap 3: rsync via SSH key
scripts/05_dashboard.sh  Tahap 4: generate index.html
hooks/post-merge         Tahap 5: auto-run saat main diperbarui
cron/pipeline.cron       Tahap 3: jadwal cron
```

## Setup (sekali saja, sebagai user dengan sudo)

```bash
# 1. User khusus pipeline + izin baca log Apache
sudo useradd -m -s /bin/bash pipeline
sudo usermod -aG adm pipeline
sudo apt install -y curl rsync netcat-openbsd apache2

# 2. Letakkan repo di /home/pipeline/mini-project, lalu hak akses
sudo chown -R pipeline:pipeline /home/pipeline/mini-project
cd /home/pipeline/mini-project
sudo chmod 750 run_pipeline.sh scripts/*.sh hooks/post-merge
sudo chmod 640 scripts/lib.sh config/*
sudo -u pipeline mkdir -p data logs && sudo chmod 700 data logs

# 3. Folder web (pipeline menulis, Apache/www-data hanya membaca)
sudo mkdir -p /var/www/pipeline/data
sudo chown -R pipeline:www-data /var/www/pipeline
sudo chmod 2750 /var/www/pipeline /var/www/pipeline/data
sudo cp config/apache_pipeline.conf /etc/apache2/conf-available/pipeline.conf
sudo a2enconf pipeline && sudo systemctl reload apache2

# 4. Backup via SSH key ke user backup (atau VM lain)
sudo useradd -m -s /bin/bash backup
sudo -u pipeline ssh-keygen -t ed25519 -f /home/pipeline/.ssh/id_pipeline -N ""
sudo mkdir -p /home/backup/.ssh
sudo cp /home/pipeline/.ssh/id_pipeline.pub /home/backup/.ssh/authorized_keys
sudo chown -R backup:backup /home/backup/.ssh
sudo chmod 700 /home/backup/.ssh && sudo chmod 600 /home/backup/.ssh/authorized_keys
sudo -u pipeline ssh -i /home/pipeline/.ssh/id_pipeline backup@localhost true   # tes

# 5. Uji manual, lalu pasang cron
sudo -u pipeline ./run_pipeline.sh
sudo -u pipeline crontab -e      # tempel isi cron/pipeline.cron
```

## Git (sebagai user pipeline)

```bash
git init && git config core.hooksPath hooks
git add . && git commit -m "Versi awal pipeline"
git branch -M main && git tag v1.0
git checkout -b dev                 # pengembangan
git checkout -b fitur/ringkasan     # fitur baru dari dev
# ... selesai: merge fitur -> dev -> main
git checkout main && git merge dev  # hook post-merge menjalankan pipeline
git tag v1.1
```
