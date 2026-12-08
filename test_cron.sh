#!/usr/bin/env bash
# Pardus Backup Manager - cron ekleme/kaldirma icin guvenli entegrasyon testleri
# Gercek kullanicinin crontab dosyasina dokunmaz; sahte bir crontab komutu kullanir.
set -Eeuo pipefail

BETIK_DIZINI="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
KAYNAK_BETIK="${BETIK_DIZINI}/yedekleme.sh"
TEST_DIZINI="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIZINI"' EXIT

FAKE_BIN="${TEST_DIZINI}/sahte-komutlar"
CALISMA_DIZINI="${TEST_DIZINI}/proje klasoru"
CRONTAB_KAYDI="${TEST_DIZINI}/crontab_kaydi"
mkdir -p -- "$FAKE_BIN" "$CALISMA_DIZINI"
cp -- "$KAYNAK_BETIK" "${CALISMA_DIZINI}/yedekleme.sh"

cat > "${FAKE_BIN}/crontab" <<'SAHTE_CRONTAB'
#!/usr/bin/env bash
set -euo pipefail
kayit="${PBM_FAKE_CRONTAB_FILE:?Test crontab dosyasi tanimlanmadi}"

if [[ "${1:-}" == "-l" && $# -eq 1 ]]; then
    if [[ -f "$kayit" ]]; then
        cat -- "$kayit"
        exit 0
    fi
    exit 1
fi

if [[ $# -eq 1 && -f "$1" ]]; then
    cp -- "$1" "$kayit"
    exit 0
fi

printf 'Sahte crontab beklenmeyen arguman aldi.\n' >&2
exit 2
SAHTE_CRONTAB
chmod +x "${FAKE_BIN}/crontab"

ayar_yaz() {
    local takvim="$1"
    cat > "${TEST_DIZINI}/ayarlar.conf" <<AYAR
YEDEK_DIZINI="${TEST_DIZINI}/yedekler"
RAPOR_DIZINI="\${YEDEK_DIZINI}/raporlar"
LOG_DOSYASI="\${YEDEK_DIZINI}/test.log"
SAKLAMA_GUNU=30
CRON_TAKVIMI="${takvim}"
AYAR
}

export PBM_FAKE_CRONTAB_FILE="$CRONTAB_KAYDI"
export PBM_CONFIG="${TEST_DIZINI}/ayarlar.conf"
export PATH="${FAKE_BIN}:${PATH}"

gecici_komut="15 10 * * 1 /usr/bin/echo 'diger gorev' # kullanici-gorevi"
printf '%s\n' "$gecici_komut" > "$CRONTAB_KAYDI"
ayar_yaz '0 9 * * *'

# 1) Gorev ekleme, mevcut kullanici satirini korumali.
bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-ekle >/dev/null
[[ -f "$CRONTAB_KAYDI" ]] || { printf 'BASARISIZ: crontab kaydi olusturulmadi.\n' >&2; exit 1; }
grep -Fq "$gecici_komut" "$CRONTAB_KAYDI" || { printf 'BASARISIZ: Var olan cron satiri kayboldu.\n' >&2; exit 1; }
[[ "$(grep -Fc '# PARDUS_BACKUP_MANAGER_REPORT' "$CRONTAB_KAYDI")" -eq 1 ]] || { printf 'BASARISIZ: Uygulama cron satiri eklenmedi veya birden fazla eklendi.\n' >&2; exit 1; }
grep -Fq '0 9 * * *' "$CRONTAB_KAYDI" || { printf 'BASARISIZ: Beklenen zamanlama kaydedilmedi.\n' >&2; exit 1; }
printf 'GECTI: Cron gorevi eklendi ve diger satir korundu.\n'

# 2) Ayni gorev ikinci kez eklenince kopya satir olusmamali.
bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-ekle >/dev/null
[[ "$(grep -Fc '# PARDUS_BACKUP_MANAGER_REPORT' "$CRONTAB_KAYDI")" -eq 1 ]] || { printf 'BASARISIZ: Tekrarlanan ekleme cift cron satiri olusturdu.\n' >&2; exit 1; }
printf 'GECTI: Tekrarlanan ekleme ikinci bir cron satiri olusturmadi.\n'

# 3) Gorev kaldirilirken yalnizca uygulamanin kendi satiri silinmeli.
bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-sil >/dev/null
grep -Fq "$gecici_komut" "$CRONTAB_KAYDI" || { printf 'BASARISIZ: Uygulamaya ait olmayan cron satiri silindi.\n' >&2; exit 1; }
if grep -Fq '# PARDUS_BACKUP_MANAGER_REPORT' "$CRONTAB_KAYDI"; then
    printf 'BASARISIZ: Uygulamanin cron satiri kaldirilamadi.\n' >&2
    exit 1
fi
printf 'GECTI: Cron gorevi kaldirildi, diger gorev korundu.\n'

# 4) Hatalı cron ifadesi reddedilmeli ve mevcut kaydi degistirmemeli.
cp -- "$CRONTAB_KAYDI" "${TEST_DIZINI}/onceki_crontab"
ayar_yaz 'bu-gecersiz-bir-zamanlama'
if bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-ekle >/dev/null 2>&1; then
    printf 'BASARISIZ: Hatali cron zamanlamasi kabul edildi.\n' >&2
    exit 1
fi
cmp -s "$CRONTAB_KAYDI" "${TEST_DIZINI}/onceki_crontab" || { printf 'BASARISIZ: Hatali zamanlama crontab kaydini degistirdi.\n' >&2; exit 1; }
printf 'GECTI: Hatali cron zamanlamasi reddedildi.\n'

printf '\nBASARILI: Cron ekleme, tekrar ekleme, kaldirma ve hatali zamanlama testleri gecti.\n'
