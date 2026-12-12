#!/usr/bin/env bash
# Pardus Backup Manager icin temel otomatik CLI testleri
set -Eeuo pipefail

BETIK_DIZINI="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
UYGULAMA="${BETIK_DIZINI}/yedekleme.sh"
TEST_DIZINI="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIZINI"' EXIT

export PBM_TEST_DIZINI="$TEST_DIZINI"
export PBM_CONFIG="${TEST_DIZINI}/test_ayarlar.conf"
cat > "$PBM_CONFIG" <<'AYAR'
YEDEK_DIZINI="${PBM_TEST_DIZINI}/yedekler"
RAPOR_DIZINI="${YEDEK_DIZINI}/raporlar"
LOG_DOSYASI="${YEDEK_DIZINI}/test.log"
SAKLAMA_GUNU=30
AZAMI_YEDEK_SAYISI=2
CRON_TAKVIMI="0 9 * * *"
AYAR

kaynak="${TEST_DIZINI}/ornek klasor"
hedef="${TEST_DIZINI}/geri yuklenen"
mkdir -p -- "$kaynak"
printf 'Pardus Backup Manager test dosyasi\n' > "${kaynak}/ornek.txt"

bash -n "$UYGULAMA"
"$UYGULAMA" --yedek-al "$kaynak" >/dev/null

shopt -s nullglob
arsivler=("${TEST_DIZINI}/yedekler"/*.tar.gz)
(( ${#arsivler[@]} == 1 )) || { printf 'BASARISIZ: Yedek dosyasi olusmadi.\n' >&2; exit 1; }
arsiv="${arsivler[0]}"
[[ -f "${arsiv}.sha256" ]] || { printf 'BASARISIZ: SHA-256 dosyasi olusmadi.\n' >&2; exit 1; }

"$UYGULAMA" --listele | grep -q '\.tar\.gz'
"$UYGULAMA" --icerik "$arsiv" | grep -q 'ornek.txt'
"$UYGULAMA" --geri-yukle "$arsiv" "$hedef" >/dev/null
[[ -f "${hedef}/ornek klasor/ornek.txt" ]] || { printf 'BASARISIZ: Geri yuklenen dosya bulunamadi.\n' >&2; exit 1; }

rapor="$("$UYGULAMA" --rapor)"
[[ -f "$rapor" ]] || { printf 'BASARISIZ: Rapor olusturulmadi.\n' >&2; exit 1; }
grep -q 'DISK DOLULUK' "$rapor"
grep -q 'INODE DOLULUK' "$rapor"

# Acik CLI modu da ayni rapor islevini pencere acmadan calistirmalidir.
rapor_cli="$("$UYGULAMA" --cli --rapor)"
[[ -f "$rapor_cli" ]] || { printf 'BASARISIZ: Acik CLI kipi rapor uretmedi.\n' >&2; exit 1; }

# SHA-256 kontrolu degistirilmis arsivleri reddetmelidir.
bozuk_arsiv="${TEST_DIZINI}/yedekler/bozuk_test_20200101_000000.tar.gz"
cp -- "$arsiv" "$bozuk_arsiv"
printf 'arsiv degistirildi\n' >> "$bozuk_arsiv"
sha256sum "$arsiv" | sed "s|$arsiv|$bozuk_arsiv|" > "${bozuk_arsiv}.sha256"
if "$UYGULAMA" --icerik "$bozuk_arsiv" >/dev/null 2>&1; then
    printf 'BASARISIZ: SHA-256 kontrolu bozuk arsivi kabul etti.\n' >&2
    exit 1
fi
rm -f -- "$bozuk_arsiv" "${bozuk_arsiv}.sha256"

# Geri yukleme mevcut hedef klasorun uzerine yazmamali.
if "$UYGULAMA" --geri-yukle "$arsiv" "$hedef" >/dev/null 2>&1; then
    printf 'BASARISIZ: Var olan hedef dizine ikinci kez geri yukleme yapildi.\n' >&2
    exit 1
fi

eski_arsiv="${TEST_DIZINI}/yedekler/eski_test_20200101_000000.tar.gz"
cp -- "$arsiv" "$eski_arsiv"
cp -- "${arsiv}.sha256" "${eski_arsiv}.sha256"
touch -d '40 days ago' "$eski_arsiv" "${eski_arsiv}.sha256"
if "$UYGULAMA" --temizle 30 >/dev/null 2>&1; then
    printf 'BASARISIZ: Onaysiz temizleme kabul edildi.\n' >&2
    exit 1
fi
"$UYGULAMA" --temizle 30 --force >/dev/null
[[ ! -e "$eski_arsiv" && ! -e "${eski_arsiv}.sha256" ]] || { printf 'BASARISIZ: Eski yedek silinmedi.\n' >&2; exit 1; }

# Yedek sayisi siniri, yas sinirina ulasmamis eski arsivleri de temizlemeli.
otomatik_eski_arsiv_1="${TEST_DIZINI}/yedekler/otomatik_temizleme_eski_1.tar.gz"
otomatik_eski_arsiv_2="${TEST_DIZINI}/yedekler/otomatik_temizleme_eski_2.tar.gz"
for otomatik_eski_arsiv in "$otomatik_eski_arsiv_1" "$otomatik_eski_arsiv_2"; do
    cp -- "$arsiv" "$otomatik_eski_arsiv"
    cp -- "${arsiv}.sha256" "${otomatik_eski_arsiv}.sha256"
done
touch -d '20 days ago' "$otomatik_eski_arsiv_1" "${otomatik_eski_arsiv_1}.sha256" \
    "$otomatik_eski_arsiv_2" "${otomatik_eski_arsiv_2}.sha256"
# Arsiv adlari saniyeye gore olusturuldugu icin ayni saniyede dosya ezilmesini onle.
sleep 1
"$UYGULAMA" --yedek-al "$kaynak" >/dev/null
[[ ! -e "$otomatik_eski_arsiv_1" && ! -e "${otomatik_eski_arsiv_1}.sha256" \
    && ! -e "$otomatik_eski_arsiv_2" && ! -e "${otomatik_eski_arsiv_2}.sha256" ]] || {
    printf 'BASARISIZ: Azami yedek sayisi asildiginda en eski arsivler otomatik silinmedi.\n' >&2
    exit 1
}
arsivler=("${TEST_DIZINI}/yedekler"/*.tar.gz)
(( ${#arsivler[@]} == 2 )) || {
    printf 'BASARISIZ: Otomatik temizlik en yeni iki yedegi korumadi.\n' >&2
    exit 1
}
printf 'GECTI: Azami yedek sayisi asildiginda yas sinirina ulasmamis en eski arsivler ve SHA-256 dosyalari silindi.\n'

# Hatalı uygulama ayarları başlamadan önce reddedilmelidir.
hatali_ayar="${TEST_DIZINI}/hatali_ayar.conf"
cat > "$hatali_ayar" <<'AYAR'
YEDEK_DIZINI="${PBM_TEST_DIZINI}/yedekler"
RAPOR_DIZINI="${PBM_TEST_DIZINI}/yedekler/raporlar"
LOG_DOSYASI="${PBM_TEST_DIZINI}/yedekler/test.log"
SAKLAMA_GUNU=0
CRON_TAKVIMI="0 9 * * *"
AYAR
if PBM_CONFIG="$hatali_ayar" "$UYGULAMA" --listele >/dev/null 2>&1; then
    printf 'BASARISIZ: Gecersiz SAKLAMA_GUNU degeri kabul edildi.\n' >&2
    exit 1
fi

# Gecersiz azami yedek sayisi da islem baslamadan reddedilmelidir.
hatali_sayi_ayar="${TEST_DIZINI}/hatali_sayi_ayar.conf"
cat > "$hatali_sayi_ayar" <<'AYAR'
YEDEK_DIZINI="${PBM_TEST_DIZINI}/yedekler"
RAPOR_DIZINI="${PBM_TEST_DIZINI}/yedekler/raporlar"
LOG_DOSYASI="${PBM_TEST_DIZINI}/yedekler/test.log"
SAKLAMA_GUNU=30
AZAMI_YEDEK_SAYISI=0
CRON_TAKVIMI="0 9 * * *"
AYAR
if PBM_CONFIG="$hatali_sayi_ayar" "$UYGULAMA" --listele >/dev/null 2>&1; then
    printf 'BASARISIZ: Gecersiz AZAMI_YEDEK_SAYISI degeri kabul edildi.\n' >&2
    exit 1
fi

# Yedeklerin kok dizine yazilmasi engellenmelidir.
kok_dizin_ayari="${TEST_DIZINI}/kok_dizin_ayar.conf"
cat > "$kok_dizin_ayari" <<'AYAR'
YEDEK_DIZINI="/"
RAPOR_DIZINI="${PBM_TEST_DIZINI}/raporlar"
LOG_DOSYASI="${PBM_TEST_DIZINI}/kok_test.log"
SAKLAMA_GUNU=30
CRON_TAKVIMI="0 9 * * *"
AYAR
if PBM_CONFIG="$kok_dizin_ayari" "$UYGULAMA" --listele >/dev/null 2>&1; then
    printf 'BASARISIZ: Kok dizin yedek dizini olarak kabul edildi.\n' >&2
    exit 1
fi

# CLI komutlari beklenen sayidan fazla parametreyi sessizce yoksaymamali.
if "$UYGULAMA" --listele fazladan >/dev/null 2>&1; then
    printf 'BASARISIZ: --listele fazladan parametreyi kabul etti.\n' >&2
    exit 1
fi
if "$UYGULAMA" --yedek-al "$kaynak" fazladan >/dev/null 2>&1; then
    printf 'BASARISIZ: --yedek-al fazladan parametreyi kabul etti.\n' >&2
    exit 1
fi
if "$UYGULAMA" --geri-yukle "$arsiv" >/dev/null 2>&1; then
    printf 'BASARISIZ: Eksik --geri-yukle parametresi kabul edildi.\n' >&2
    exit 1
fi
if "$UYGULAMA" --temizle 36501 --force >/dev/null 2>&1; then
    printf 'BASARISIZ: Desteklenen araligin disindaki saklama suresi kabul edildi.\n' >&2
    exit 1
fi
# Beklenen parametre hatasi tek ve acik mesaj vermeli; ERR trap ikinci bir
# "beklenmeyen hata" mesaji eklememelidir.
if cikti="$("$UYGULAMA" --temizle 30 2>&1)"; then
    printf 'BASARISIZ: --temizle eksik parametreyle calisti.\n' >&2
    exit 1
fi
if grep -q 'Beklenmeyen bir hata' <<< "$cikti"; then
    printf 'BASARISIZ: Beklenen CLI hatasina ikinci bir hata mesaji eklendi.\n' >&2
    exit 1
fi
if "$UYGULAMA" --cli --gui >/dev/null 2>&1; then
    printf 'BASARISIZ: --cli kipi GUI acma istegini kabul etti.\n' >&2
    exit 1
fi

# Log dosyasi yedek dizininden farkli ve henuz var olmayan bir konumda olabilir.
# Arsiv dogrulama sirasinda log dizininin de otomatik hazirlandigini kontrol et.
ayri_log_ayar="${TEST_DIZINI}/ayri_log_ayar.conf"
cat > "$ayri_log_ayar" <<'AYAR'
YEDEK_DIZINI="${PBM_TEST_DIZINI}/ayri_yedekler"
RAPOR_DIZINI="${PBM_TEST_DIZINI}/ayri_raporlar"
LOG_DOSYASI="${PBM_TEST_DIZINI}/olusturulacak/loglar/uygulama.log"
SAKLAMA_GUNU=30
CRON_TAKVIMI="0 9 * * *"
AYAR
PBM_CONFIG="$ayri_log_ayar" "$UYGULAMA" --icerik "$arsiv" >/dev/null
[[ -f "${TEST_DIZINI}/olusturulacak/loglar/uygulama.log" ]] || {
    printf 'BASARISIZ: Ayri log dizini otomatik olusturulmadi.\n' >&2
    exit 1
}

# Arsivde bir sembolik baglanti uzerinden gecici cikarma alaninin disina
# yazma denemesi varsa islem reddedilmeli ve yarim dosyalar birakilmamali.
saldiri_kaynagi="${TEST_DIZINI}/saldiri_kaynagi"
mkdir -p -- "${saldiri_kaynagi}/kok" "${TEST_DIZINI}/disari"
ln -s '../../../disari' "${saldiri_kaynagi}/kok/baglanti"
printf 'disariya yazilmamasi gereken veri\n' > "${TEST_DIZINI}/saldiri_dosyasi.txt"
saldiri_tar="${TEST_DIZINI}/sembolik_baglanti_test.tar"
saldiri_arsiv="${TEST_DIZINI}/sembolik_baglanti_test.tar.gz"
tar -cf "$saldiri_tar" -C "$saldiri_kaynagi" kok/baglanti
tar -rf "$saldiri_tar" --transform='s|^saldiri_dosyasi.txt$|kok/baglanti/kacak.txt|' -C "$TEST_DIZINI" saldiri_dosyasi.txt
gzip -c "$saldiri_tar" > "$saldiri_arsiv"
saldiri_hedef="${TEST_DIZINI}/saldiri_geri_yukleme"
if "$UYGULAMA" --geri-yukle "$saldiri_arsiv" "$saldiri_hedef" >/dev/null 2>&1; then
    printf 'BASARISIZ: Sembolik baglanti uzerinden disariya yazmaya calisan arsiv kabul edildi.\n' >&2
    exit 1
fi
[[ ! -e "${TEST_DIZINI}/disari/kacak.txt" ]] || {
    printf 'BASARISIZ: Arsiv geri yukleme hedefinin disina dosya yazdi.\n' >&2
    exit 1
}
if find "$saldiri_hedef" -mindepth 1 -maxdepth 1 -name '.pbm-restore.*' -print -quit | grep -q .; then
    printf 'BASARISIZ: Basarisiz geri yukleme gecici dosya birakti.\n' >&2
    exit 1
fi
printf 'GECTI: Guvenli olmayan sembolik baglanti arsivi reddedildi ve gecici dosyalar temizlendi.\n'

printf 'BASARILI: Yedekleme, listeleme, geri yukleme, rapor, temizleme, ayar, log dizini ve CLI girdi kontrolleri gecti.\n'
