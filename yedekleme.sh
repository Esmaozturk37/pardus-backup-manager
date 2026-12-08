#!/usr/bin/env bash
# Pardus Backup Manager - gelistirme surumu
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIZINI="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
AYAR_DOSYASI="${SCRIPT_DIZINI}/ayarlar.conf"

if [[ ! -r "$AYAR_DOSYASI" ]]; then
    printf 'HATA: Ayar dosyasi okunamadi: %s\n' "$AYAR_DOSYASI" >&2
    exit 1
fi

# shellcheck source=ayarlar.conf
source "$AYAR_DOSYASI"

log_yaz() {
    local mesaj="${1:-Bilinmeyen islem}"
    mkdir -p -- "$(dirname -- "$LOG_DOSYASI")"
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$mesaj" >> "$LOG_DOSYASI"
}

hata_yaz() {
    local mesaj="${1:-Bilinmeyen hata}"
    printf 'HATA: %s\n' "$mesaj" >&2
    log_yaz "HATA: ${mesaj}"
}

bilgi_yaz() {
    printf 'BILGI: %s\n' "${1:-}"
}

dizinleri_hazirla() {
    if ! mkdir -p -- "$YEDEK_DIZINI" "$RAPOR_DIZINI"; then
        hata_yaz 'Yedek veya rapor dizinleri olusturulamadi.'
        return 1
    fi
}

bagimlilik_kontrol() {
    local gerekli_komutlar=(tar date du df find awk grep sort sha256sum realpath)
    local eksik_komutlar=()
    local komut

    for komut in "${gerekli_komutlar[@]}"; do
        if ! command -v "$komut" >/dev/null 2>&1; then
            eksik_komutlar+=("$komut")
        fi
    done

    if (( ${#eksik_komutlar[@]} > 0 )); then
        hata_yaz "Eksik komutlar: ${eksik_komutlar[*]}"
        return 1
    fi
}

yardim_goster() {
    cat <<'YARDIM'
Pardus Backup Manager - Yedekleme ve Geri Yukleme Araci

Kullanim:
  ./yedekleme.sh --yedek-al DIZIN   Secilen dizinin yedegini olusturur.
  ./yedekleme.sh --listele          Olusturulan yedekleri listeler.
  ./yedekleme.sh --yardim           Bu yardim ekranini gosterir.

Ornek:
  ./yedekleme.sh --yedek-al "$HOME/Belgeler"
YARDIM
}

yedek_al() {
    local kaynak_girdi="${1:-}"
    local kaynak_dizin
    local yedek_adi
    local zaman_damgasi
    local arsiv_dosyasi
    local kaynak_ust_dizin

    if [[ -z "$kaynak_girdi" ]]; then
        hata_yaz 'Yedeklenecek dizin belirtilmedi. Kullanim: --yedek-al DIZIN'
        return 2
    fi

    if [[ ! -d "$kaynak_girdi" ]]; then
        hata_yaz "Kaynak dizin bulunamadi: ${kaynak_girdi}"
        return 2
    fi

    if ! kaynak_dizin="$(realpath -e -- "$kaynak_girdi")"; then
        hata_yaz 'Kaynak dizinin tam yolu belirlenemedi.'
        return 1
    fi

    if [[ "$kaynak_dizin" == '/' ]]; then
        hata_yaz 'Kok dizinin (/) tamamini yedeklemek guvenlik nedeniyle engellendi.'
        return 2
    fi

    if ! dizinleri_hazirla; then
        return 1
    fi

    local yedek_gercek_yol
    if ! yedek_gercek_yol="$(realpath -m -- "$YEDEK_DIZINI")"; then
        hata_yaz 'Yedek dizininin tam yolu belirlenemedi.'
        return 1
    fi

    case "${yedek_gercek_yol}/" in
        "${kaynak_dizin}/"*)
            hata_yaz 'Yedek dizini kaynak dizinin icinde. Kendi yedegini tekrar yedeklememek icin baska bir kaynak secin.'
            return 2
            ;;
    esac

    yedek_adi="$(basename -- "$kaynak_dizin")"
    kaynak_ust_dizin="$(dirname -- "$kaynak_dizin")"
    zaman_damgasi="$(date '+%Y%m%d_%H%M%S')"
    arsiv_dosyasi="${YEDEK_DIZINI}/${yedek_adi}_${zaman_damgasi}.tar.gz"

    bilgi_yaz "Yedekleme baslatiliyor: ${kaynak_dizin}"
    log_yaz "YEDEKLEME_BASLADI kaynak=${kaynak_dizin} arsiv=${arsiv_dosyasi}"

    if tar -czf "$arsiv_dosyasi" -C "$kaynak_ust_dizin" -- "$yedek_adi" >> "$LOG_DOSYASI" 2>> "$LOG_DOSYASI"; then
        if ! tar -tzf "$arsiv_dosyasi" >/dev/null 2>> "$LOG_DOSYASI"; then
            rm -f -- "$arsiv_dosyasi"
            hata_yaz 'Arsiv dogrulamasi basarisiz. Olusturulan arsiv silindi.'
            return 1
        fi

        if ! sha256sum "$arsiv_dosyasi" > "${arsiv_dosyasi}.sha256" 2>> "$LOG_DOSYASI"; then
            rm -f -- "$arsiv_dosyasi" "${arsiv_dosyasi}.sha256"
            hata_yaz 'SHA-256 kontrol dosyasi olusturulamadi.'
            return 1
        fi

        bilgi_yaz "Yedek basariyla olusturuldu: ${arsiv_dosyasi}"
        log_yaz "YEDEKLEME_TAMAMLANDI arsiv=${arsiv_dosyasi}"
    else
        rm -f -- "$arsiv_dosyasi"
        hata_yaz 'Yedekleme sirasinda tar komutu basarisiz oldu.'
        return 1
    fi
}

yedekleri_listele() {
    local arsivler=("${YEDEK_DIZINI}"/*.tar.gz)
    local arsiv

    if (( ${#arsivler[@]} == 0 )); then
        bilgi_yaz 'Henuz olusturulmus bir yedek bulunmuyor.'
        return 0
    fi

    printf '%-42s %12s\n' 'YEDEK DOSYASI' 'BOYUT'
    printf '%-42s %12s\n' '------------' '-----'

    for arsiv in "${arsivler[@]}"; do
        printf '%-42s %12s\n' "$(basename -- "$arsiv")" "$(du -h -- "$arsiv" | awk '{print $1}')"
    done
}

ana_islev() {
    local secim="${1:---yardim}"
    shift || true

    case "$secim" in
        --yardim|-h)
            yardim_goster
            ;;
        --yedek-al)
            bagimlilik_kontrol || return 1
            yedek_al "${1:-}"
            ;;
        --listele)
            dizinleri_hazirla || return 1
            yedekleri_listele
            ;;
        *)
            hata_yaz "Bilinmeyen parametre: ${secim}"
            yardim_goster
            return 2
            ;;
    esac
}

ana_islev "$@"
