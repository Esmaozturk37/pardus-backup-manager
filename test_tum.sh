#!/usr/bin/env bash
# Pardus Backup Manager - butun otomatik testleri sirasiyla calistirir.
set -Eeuo pipefail

BETIK_DIZINI="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TESTLER=(test_et.sh test_cron.sh test_arayuz.sh)
basarisiz=0

printf '%s\n' 'Pardus Backup Manager - Otomatik Test Paketi'
printf '%s\n' '============================================='

for test_dosyasi in "${TESTLER[@]}"; do
    test_yolu="${BETIK_DIZINI}/${test_dosyasi}"
    printf '\n%s\n' "[TEST] ${test_dosyasi}"

    if [[ ! -f "$test_yolu" ]]; then
        printf 'BASARISIZ: Test dosyasi bulunamadi: %s\n' "$test_dosyasi" >&2
        basarisiz=1
        continue
    fi

    if bash "$test_yolu"; then
        printf 'SONUC: %s tamamlandi.\n' "$test_dosyasi"
    else
        kod=$?
        printf 'SONUC: %s basarisiz oldu (cikis kodu: %s).\n' "$test_dosyasi" "$kod" >&2
        basarisiz=1
    fi
done

printf '\n%s\n' '============================================='
if (( basarisiz == 0 )); then
    printf '%s\n' 'BASARILI: Tum otomatik testler gecti.'
else
    printf '%s\n' 'BASARISIZ: En az bir test tamamlanamadi. Ayrintilar yukarida.' >&2
    exit 1
fi
