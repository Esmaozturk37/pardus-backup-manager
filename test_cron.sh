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

if [[ "${1:-}" == "-l" && "${PBM_FAKE_CRONTAB_MODE:-normal}" == "read-error" ]]; then
    printf 'Sahte crontab okuma izni hatasi.\n' >&2
    exit 2
fi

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

# Bes alanin sayisal araliklari da kontrol edilmeli; 99 dakika kabul edilmemeli.
ayar_yaz '99 9 * * *'
if bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-ekle >/dev/null 2>&1; then
    printf 'BASARISIZ: Aralik disindaki dakika degeri kabul edildi.\n' >&2
    exit 1
fi
cmp -s "$CRONTAB_KAYDI" "${TEST_DIZINI}/onceki_crontab" || { printf 'BASARISIZ: Aralik disindaki zamanlama crontab kaydini degistirdi.\n' >&2; exit 1; }
printf 'GECTI: Alan degerlerinin sayisal aralik kontrolu calisti.\n'

# Standart adim ve aralik kullanan gecerli bir ifade kabul edilmeli.
ayar_yaz '*/15 8-17 * * 1-5'
bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-ekle >/dev/null
grep -Fq '*/15 8-17 * * 1-5' "$CRONTAB_KAYDI" || { printf 'BASARISIZ: Gecerli adimli cron ifadesi eklenmedi.\n' >&2; exit 1; }
bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-sil >/dev/null
grep -Fq "$gecici_komut" "$CRONTAB_KAYDI" || { printf 'BASARISIZ: Son cron testi diger kullanici gorevini sildi.\n' >&2; exit 1; }
printf 'GECTI: Gecerli aralik ve adim kullanan cron ifadesi kabul edildi.\n'

# Crontab okuma komutu izin/servis hatasi verirse mevcut gorevler korunmali.
cp -- "$CRONTAB_KAYDI" "${TEST_DIZINI}/okuma_hatasi_onceki_crontab"
ayar_yaz '0 9 * * *'
if PBM_FAKE_CRONTAB_MODE=read-error bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-ekle >/dev/null 2>&1; then
    printf 'BASARISIZ: Crontab okuma hatasi varken gorev ekleme kabul edildi.\n' >&2
    exit 1
fi
cmp -s "$CRONTAB_KAYDI" "${TEST_DIZINI}/okuma_hatasi_onceki_crontab" || {
    printf 'BASARISIZ: Crontab okuma hatasinda mevcut gorevler degisti.\n' >&2
    exit 1
}
if PBM_FAKE_CRONTAB_MODE=read-error bash "${CALISMA_DIZINI}/yedekleme.sh" --cron-sil >/dev/null 2>&1; then
    printf 'BASARISIZ: Crontab okuma hatasi varken gorev silme kabul edildi.\n' >&2
    exit 1
fi
cmp -s "$CRONTAB_KAYDI" "${TEST_DIZINI}/okuma_hatasi_onceki_crontab" || {
    printf 'BASARISIZ: Crontab silme okuma hatasinda mevcut gorevler degisti.\n' >&2
    exit 1
}
[[ -f "${TEST_DIZINI}/yedekler/test.log" ]] && grep -Fq 'CRONTAB_OKUMA_HATASI' "${TEST_DIZINI}/yedekler/test.log" || {
    printf 'BASARISIZ: Crontab okuma hatasi log dosyasina yazilmadi.\n' >&2
    exit 1
}
printf 'GECTI: Crontab okuma hatalarinda mevcut kullanici gorevleri korundu ve loglandi.\n'

printf '\nBASARILI: Cron ekleme, tekrar ekleme, kaldirma, ifade bicimi, alan araligi ve okuma hatasi testleri gecti.\n'
