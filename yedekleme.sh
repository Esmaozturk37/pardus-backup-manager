#!/usr/bin/env bash
# Pardus Backup Manager - Bash tabanli yedekleme ve geri yukleme araci
# GUI: Zenity | TUI: whiptail | CLI: parametreler
set -Eeuo pipefail
IFS=$'\n\t'

UYGULAMA_ADI="Pardus Backup Manager"
BETIK_YOLU="$(realpath -e -- "${BASH_SOURCE[0]}")"
BETIK_DIZINI="$(dirname -- "$BETIK_YOLU")"
AYAR_DOSYASI="${PBM_CONFIG:-${BETIK_DIZINI}/ayarlar.conf}"

if [[ ! -r "$AYAR_DOSYASI" ]]; then
    printf 'HATA: Ayar dosyasi okunamiyor: %s\n' "$AYAR_DOSYASI" >&2
    exit 1
fi
# shellcheck source=ayarlar.conf
source "$AYAR_DOSYASI"

YEDEK_DIZINI="${YEDEK_DIZINI:-${HOME}/PardusYedekleri}"
RAPOR_DIZINI="${RAPOR_DIZINI:-${YEDEK_DIZINI}/raporlar}"
LOG_DOSYASI="${LOG_DOSYASI:-${YEDEK_DIZINI}/uygulama.log}"
SAKLAMA_GUNU="${SAKLAMA_GUNU:-30}"
AZAMI_YEDEK_SAYISI="${AZAMI_YEDEK_SAYISI:-10}"
CRON_TAKVIMI="${CRON_TAKVIMI:-0 9 * * *}"

log_yaz() {
    local mesaj="${1:-Islem kaydi}"
    mkdir -p -- "$(dirname -- "$LOG_DOSYASI")" 2>/dev/null || true
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$mesaj" >> "$LOG_DOSYASI" 2>/dev/null || true
}

hata_yaz() {
    local mesaj="${1:-Bilinmeyen hata}"
    printf 'HATA: %s\n' "$mesaj" >&2
    log_yaz "HATA: ${mesaj}"
}

bilgi_yaz() {
    printf 'BILGI: %s\n' "${1:-}"
}

hata_yakalama() {
    local kod=$?
    local satir="${1:-bilinmiyor}"
    local komut="${2:-}"

    # Bir fonksiyon kendi anlasilir hata mesajini yazip return ile ciktiysa
    # ERR trap ikinci bir "beklenmeyen hata" mesaji eklemesin.
    if [[ "$komut" == return* ]]; then
        trap - ERR
        exit "$kod"
    fi

    hata_yaz "Beklenmeyen bir hata olustu (satir ${satir}, cikis kodu ${kod})."
    exit "$kod"
}
trap 'hata_yakalama "$LINENO" "$BASH_COMMAND"' ERR

bagimlilik_kontrol() {
    local gerekli_komutlar=(tar gzip date du df find awk grep sort sha256sum realpath mktemp sed wc)
    local eksik_komutlar=()
    local komut

    for komut in "${gerekli_komutlar[@]}"; do
        if ! command -v "$komut" >/dev/null 2>&1; then
            eksik_komutlar+=("$komut")
        fi
    done

    if (( ${#eksik_komutlar[@]} > 0 )); then
        hata_yaz "Eksik bagimlilik(lar): ${eksik_komutlar[*]}. Pardus'ta 'sudo apt install tar gzip coreutils findutils gawk grep sed' komutuyla gerekli paketleri kurabilirsiniz."
        return 1
    fi
}

ayar_kontrol() {
    local yedek_gercek_yol rapor_gercek_yol saklama_sayisi

    if [[ -z "$YEDEK_DIZINI" || -z "$RAPOR_DIZINI" || -z "$LOG_DOSYASI" ]]; then
        hata_yaz 'YEDEK_DIZINI, RAPOR_DIZINI ve LOG_DOSYASI ayarlari bos birakilamaz.'
        return 2
    fi

    # Saklama suresi icin tasma ve beklenmeyen degerleri onle.
    if [[ ! "$SAKLAMA_GUNU" =~ ^[0-9]{1,5}$ ]]; then
        hata_yaz 'SAKLAMA_GUNU 1 ile 36500 arasinda bir tam sayi olmalidir.'
        return 2
    fi
    saklama_sayisi=$((10#$SAKLAMA_GUNU))
    if (( saklama_sayisi < 1 || saklama_sayisi > 36500 )); then
        hata_yaz 'SAKLAMA_GUNU 1 ile 36500 arasinda olmalidir.'
        return 2
    fi

    if [[ ! "$AZAMI_YEDEK_SAYISI" =~ ^[0-9]{1,5}$ ]]         || (( 10#$AZAMI_YEDEK_SAYISI < 1 || 10#$AZAMI_YEDEK_SAYISI > 10000 )); then
        hata_yaz 'AZAMI_YEDEK_SAYISI 1 ile 10000 arasinda bir tam sayi olmalidir.'
        return 2
    fi

    if ! yedek_gercek_yol="$(realpath -m -- "$YEDEK_DIZINI")"; then
        hata_yaz 'YEDEK_DIZINI yolu cozumlenemedi.'
        return 2
    fi
    if [[ "$yedek_gercek_yol" == '/' ]]; then
        hata_yaz 'YEDEK_DIZINI kok dizin (/) olamaz.'
        return 2
    fi

    if ! rapor_gercek_yol="$(realpath -m -- "$RAPOR_DIZINI")"; then
        hata_yaz 'RAPOR_DIZINI yolu cozumlenemedi.'
        return 2
    fi
    if [[ "$rapor_gercek_yol" == '/' ]]; then
        hata_yaz 'RAPOR_DIZINI kok dizin (/) olamaz.'
        return 2
    fi
    if [[ -d "$LOG_DOSYASI" ]]; then
        hata_yaz 'LOG_DOSYASI bir dosya yolu olmalidir; mevcut bir dizin olamaz.'
        return 2
    fi

    return 0
}

dizinleri_hazirla() {
    local log_dizini
    log_dizini="$(dirname -- "$LOG_DOSYASI")"

    # Log dosyasi ayri bir dizinde tanimlanmissa onun ust dizinini de hazirla.
    if ! mkdir -p -- "$YEDEK_DIZINI" "$RAPOR_DIZINI" "$log_dizini"; then
        hata_yaz 'Yedek, rapor veya log dizini olusturulamadi. Dizin izinlerini kontrol edin.'
        return 1
    fi
}

arsivleri_getir() {
    local -n hedef_dizi=$1
    hedef_dizi=()
    if [[ -d "$YEDEK_DIZINI" ]]; then
        # Uc komutlu pipe zinciri: find -> grep (duzenli ifade) -> sort.
        mapfile -t hedef_dizi < <(find "$YEDEK_DIZINI" -maxdepth 1 -type f -name '*.tar.gz' -print | grep -E '\.tar\.gz$' | sort)
    fi
}

arsiv_dogrula() {
    local arsiv="${1:-}"
    local kontrol_dosyasi

    dizinleri_hazirla || return 1
    if [[ -z "$arsiv" || ! -f "$arsiv" ]]; then
        hata_yaz "Yedek dosyasi bulunamadi: ${arsiv:-belirtilmedi}"
        return 1
    fi
    if [[ "$arsiv" != *.tar.gz ]]; then
        hata_yaz 'Yedek dosyasi .tar.gz uzantisina sahip olmalidir.'
        return 1
    fi
    if ! tar -tzf "$arsiv" >/dev/null 2>> "$LOG_DOSYASI"; then
        hata_yaz 'Arsiv okunamiyor veya bozuk.'
        return 1
    fi

    kontrol_dosyasi="${arsiv}.sha256"
    if [[ -f "$kontrol_dosyasi" ]]; then
        if ! (cd -- "$(dirname -- "$arsiv")" && sha256sum -c -- "$(basename -- "$kontrol_dosyasi")") >/dev/null 2>> "$LOG_DOSYASI"; then
            hata_yaz 'SHA-256 kontrolu basarisiz. Yedek dosyasi degismis veya zarar gormus olabilir.'
            return 1
        fi
    fi
    return 0
}

yedek_al() {
    local kaynak_girdi="${1:-}"
    local kaynak_dizin kaynak_adi kaynak_ust_dizin zaman_damgasi arsiv_dosyasi
    local yedek_gercek_yol temizlik_ciktisi

    if [[ -z "$kaynak_girdi" ]]; then
        hata_yaz 'Yedeklenecek dizin belirtilmedi. Ornek: --yedek-al "$HOME/Belgeler"'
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
        hata_yaz 'Kok dizinin (/) yedeklenmesi guvenlik nedeniyle engellendi.'
        return 2
    fi

    dizinleri_hazirla || return 1
    yedek_gercek_yol="$(realpath -m -- "$YEDEK_DIZINI")"
    case "${yedek_gercek_yol}/" in
        "${kaynak_dizin}/"*)
            hata_yaz 'Yedek dizini, kaynak dizinin icinde olamaz. Farkli bir kaynak secin.'
            return 2
            ;;
    esac

    kaynak_adi="$(basename -- "$kaynak_dizin")"
    kaynak_ust_dizin="$(dirname -- "$kaynak_dizin")"
    zaman_damgasi="$(date '+%Y%m%d_%H%M%S')"
    arsiv_dosyasi="${YEDEK_DIZINI}/${kaynak_adi}_${zaman_damgasi}.tar.gz"

    bilgi_yaz "Yedekleme baslatildi: ${kaynak_dizin}"
    log_yaz "YEDEKLEME_BASLADI kaynak=${kaynak_dizin} arsiv=${arsiv_dosyasi}"

    if tar -czf "$arsiv_dosyasi" -C "$kaynak_ust_dizin" -- "$kaynak_adi" >> "$LOG_DOSYASI" 2>> "$LOG_DOSYASI"; then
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

        # Her basarili yedekten sonra once azami yedek sayisini, sonra yas sinirini uygula.
        if temizlik_ciktisi="$(yedek_sayisini_sinirla "$AZAMI_YEDEK_SAYISI" 2>&1)"; then
            if [[ -n "$temizlik_ciktisi" ]]; then
                bilgi_yaz "Otomatik yedek sayisi siniri: ${temizlik_ciktisi}"
            fi
        else
            hata_yaz "Yedek olusturuldu ancak azami yedek sayisi siniri uygulanamadi: ${temizlik_ciktisi}"
        fi

        if temizlik_ciktisi="$(eski_yedekleri_temizle "$SAKLAMA_GUNU" evet 2>&1)"; then
            if [[ -n "$temizlik_ciktisi" ]]; then
                bilgi_yaz "Otomatik eski yedek temizligi: ${temizlik_ciktisi}"
            fi
        else
            hata_yaz "Yedek olusturuldu ancak eski yedeklerin otomatik temizligi tamamlanamadi: ${temizlik_ciktisi}"
        fi
    else
        rm -f -- "$arsiv_dosyasi"
        hata_yaz 'Yedekleme sirasinda tar komutu basarisiz oldu.'
        return 1
    fi
}

yedekleri_listele() {
    local arsivler=() arsiv boyut
    arsivleri_getir arsivler
    if (( ${#arsivler[@]} == 0 )); then
        printf 'Henuz olusturulmus bir yedek bulunmuyor.\n'
        return 0
    fi
    printf '%-52s %12s\n' 'YEDEK DOSYASI' 'BOYUT'
    printf '%-52s %12s\n' '------------' '-----'
    for arsiv in "${arsivler[@]}"; do
        boyut="$(du -h -- "$arsiv" | awk '{print $1}')"
        printf '%-52s %12s\n' "$(basename -- "$arsiv")" "$boyut"
    done
}

arsiv_icerigini_goster() {
    local arsiv="${1:-}"
    arsiv_dogrula "$arsiv" || return 1
    printf 'Yedek: %s\n\n' "$arsiv"
    tar -tzf "$arsiv" | sed -n '1,100p'
}

arsiv_yol_guvenligi_kontrol() {
    local arsiv="${1:-}"
    local liste
    liste="$(tar -tzf "$arsiv")" || return 1
    # Mutlak yollar ve .. bilesenleri geri yukleme disina cikabilecegi icin reddedilir.
    if printf '%s\n' "$liste" | awk '
        substr($0, 1, 1) == "/" { hatali = 1 }
        {
            adet = split($0, parcalar, "/")
            for (i = 1; i <= adet; i++) if (parcalar[i] == "..") hatali = 1
        }
        END { exit hatali ? 1 : 0 }
    '; then
        return 0
    fi
    hata_yaz 'Arsiv guvenli olmayan dosya yolları iceriyor; geri yukleme engellendi.'
    return 1
}

geri_yukle() {
    local arsiv="${1:-}" hedef_girdi="${2:-}" hedef_dizin liste ilk_yol ust_dizin
    local gecici_dizin hedef_icerik
    local ust_seviyeler=()

    if [[ -z "$arsiv" || -z "$hedef_girdi" ]]; then
        hata_yaz 'Kullanim: --geri-yukle YEDEK.tar.gz HEDEF_DIZIN'
        return 2
    fi
    arsiv_dogrula "$arsiv" || return 1
    arsiv_yol_guvenligi_kontrol "$arsiv" || return 1

    if ! mkdir -p -- "$hedef_girdi"; then
        hata_yaz 'Hedef dizin olusturulamadi.'
        return 1
    fi
    if ! hedef_dizin="$(realpath -e -- "$hedef_girdi")"; then
        hata_yaz 'Geri yukleme hedefinin tam yolu belirlenemedi.'
        return 1
    fi

    liste="$(tar -tzf "$arsiv")" || { hata_yaz 'Arsiv icerigi okunamadi.'; return 1; }
    ilk_yol="${liste%%$'\n'*}"
    if [[ "$ilk_yol" != */* ]]; then
        hata_yaz 'Arsiv bir ana klasor icermiyor. Geri yukleme icin klasor yedegi gerekli.'
        return 1
    fi
    ust_dizin="${ilk_yol%%/*}"
    hedef_icerik="${hedef_dizin}/${ust_dizin}"

    if [[ -e "$hedef_icerik" || -L "$hedef_icerik" ]]; then
        hata_yaz "Hedefte '${ust_dizin}' adinda bir dosya/dizin zaten var. Veri kaybini onlemek icin uzerine yazilmadi."
        return 1
    fi

    # Arsivi dogrudan hedefe acmak, bozuk/kotu hazirlanmis bir arsivde yarim
    # dosyalar birakabilir. Once hedefin icinde gecici bir alana aciyoruz.
    if ! gecici_dizin="$(mktemp -d -- "${hedef_dizin}/.pbm-restore.XXXXXX")"; then
        hata_yaz 'Gecici geri yukleme dizini olusturulamadi.'
        return 1
    fi

    if ! tar -xzf "$arsiv" -C "$gecici_dizin" --no-same-owner >> "$LOG_DOSYASI" 2>> "$LOG_DOSYASI"; then
        rm -rf -- "$gecici_dizin"
        hata_yaz 'Arsiv guvenli bicimde acilamadi. Gecici dosyalar temizlendi.'
        return 1
    fi

    # Yedekleme fonksiyonu tek bir ana klasor uretir. Baska ust seviye
    # ogeler varsa bunlari hedefe tasimadan once islemi durdur.
    mapfile -d '' -t ust_seviyeler < <(find "$gecici_dizin" -mindepth 1 -maxdepth 1 -print0)
    if (( ${#ust_seviyeler[@]} != 1 )) || [[ "${ust_seviyeler[0]##*/}" != "$ust_dizin" ]] \
        || [[ ! -d "${gecici_dizin}/${ust_dizin}" || -L "${gecici_dizin}/${ust_dizin}" ]]; then
        rm -rf -- "$gecici_dizin"
        hata_yaz 'Arsiv beklenen tek ana klasor yapisinda degil. Gecici dosyalar temizlendi.'
        return 1
    fi

    # -T, hedef klasor varsa icine tasimayi engeller; -n ise mevcut bir ogenin
    # ustune yazilmasini onler. Tasima basarisizsa gecici alan temizlenir.
    if ! mv -Tn -- "${gecici_dizin}/${ust_dizin}" "$hedef_icerik"; then
        rm -rf -- "$gecici_dizin"
        hata_yaz 'Geri yuklenen klasor hedefe tasinamadi.'
        return 1
    fi
    if [[ -e "${gecici_dizin}/${ust_dizin}" || -L "${gecici_dizin}/${ust_dizin}" ]]; then
        rm -rf -- "$gecici_dizin"
        hata_yaz 'Hedefte ayni isimli bir oge olustugu icin geri yukleme iptal edildi.'
        return 1
    fi

    rm -rf -- "$gecici_dizin"
    bilgi_yaz "Geri yukleme tamamlandi: ${hedef_icerik}"
    log_yaz "GERI_YUKLEME_TAMAMLANDI arsiv=${arsiv} hedef=${hedef_dizin}"
}

yedek_sayisini_sinirla() {
    local sinir="${1:-$AZAMI_YEDEK_SAYISI}"
    local kayit arsiv i
    local -a arsiv_kayitlari=()

    if [[ ! "$sinir" =~ ^[0-9]{1,5}$ ]] || (( 10#$sinir < 1 || 10#$sinir > 10000 )); then
        hata_yaz 'AZAMI_YEDEK_SAYISI 1 ile 10000 arasinda olmalidir.'
        return 2
    fi
    sinir=$((10#$sinir))
    dizinleri_hazirla || return 1

    # En yeni arsivler once gelir; siniri asan en eski arsivler kaldirilir.
    mapfile -d '' -t arsiv_kayitlari < <(
        find "$YEDEK_DIZINI" -maxdepth 1 -type f -name '*.tar.gz' -printf '%T@ %p\\0' | sort -z -nr
    )

    for ((i = sinir; i < ${#arsiv_kayitlari[@]}; i++)); do
        kayit="${arsiv_kayitlari[i]}"
        arsiv="${kayit#* }"
        if rm -f -- "$arsiv" "${arsiv}.sha256"; then
            bilgi_yaz "Yedek sayisi siniri nedeniyle silindi: $(basename -- "$arsiv")"
            log_yaz "YEDEK_SAYISI_NEDENIYLE_SILINDI arsiv=${arsiv}"
        else
            hata_yaz "Yedek sayisi siniri nedeniyle arsiv silinemedi: ${arsiv}"
            return 1
        fi
    done
}

eski_yedekleri_temizle() {
    local gun="${1:-$SAKLAMA_GUNU}" onay="${2:-hayir}"
    local eski_arsivler=() arsiv gun_sayisi

    if [[ ! "$gun" =~ ^[0-9]{1,5}$ ]]; then
        hata_yaz 'Saklama suresi 1 ile 36500 arasinda bir tam sayi olmalidir.'
        return 2
    fi
    gun_sayisi=$((10#$gun))
    if (( gun_sayisi < 1 || gun_sayisi > 36500 )); then
        hata_yaz 'Saklama suresi 1 ile 36500 arasinda olmalidir.'
        return 2
    fi
    if [[ "$onay" != 'evet' ]]; then
        hata_yaz 'Silme islemi icin acik onay gerekir. GUI/TUI onayi kullanin veya CLI ile --force parametresi verin.'
        return 2
    fi
    dizinleri_hazirla || return 1
    mapfile -t eski_arsivler < <(find "$YEDEK_DIZINI" -maxdepth 1 -type f -name '*.tar.gz' -mmin "+$((gun_sayisi * 1440))" -print | sort)
    if (( ${#eski_arsivler[@]} == 0 )); then
        bilgi_yaz "${gun} gunden eski yedek bulunmadi."
        return 0
    fi

    for arsiv in "${eski_arsivler[@]}"; do
        if rm -f -- "$arsiv" "${arsiv}.sha256"; then
            bilgi_yaz "Silindi: $(basename -- "$arsiv")"
            log_yaz "ESKI_YEDEK_SILINDI arsiv=${arsiv}"
        else
            hata_yaz "Eski yedek silinemedi: ${arsiv}"
            return 1
        fi
    done
}

rapor_olustur() {
    local rapor_dosyasi yedek_sayisi toplam_boyut
    dizinleri_hazirla || return 1
    rapor_dosyasi="${RAPOR_DIZINI}/rapor_$(date '+%Y%m%d_%H%M%S').txt"
    yedek_sayisi="$(find "$YEDEK_DIZINI" -maxdepth 1 -type f -name '*.tar.gz' | wc -l | awk '{print $1}')"
    toplam_boyut="$(du -sh -- "$YEDEK_DIZINI" 2>/dev/null | awk '{print $1}')"

    {
        printf '%s\n' '============================================='
        printf ' %s - SISTEM YEDEKLEME RAPORU\n' "$UYGULAMA_ADI"
        printf ' Olusturulma: %s\n' "$(date '+%d.%m.%Y %H:%M:%S')"
        printf '%s\n\n' '============================================='
        printf 'Yedek dizini : %s\n' "$YEDEK_DIZINI"
        printf 'Rapor dizini : %s\n' "$RAPOR_DIZINI"
        printf 'Yedek sayisi : %s\n' "$yedek_sayisi"
        printf 'Toplam boyut : %s\n\n' "${toplam_boyut:-0}"
        printf '%s\n' '--- DISK DOLULUK (df -h) ---'
        df -h "$YEDEK_DIZINI"
        printf '\n%s\n' '--- INODE DOLULUK (df -i) ---'
        df -i "$YEDEK_DIZINI"
        printf '\n%s\n' '--- YEDEK DOSYALARI ---'
        if (( yedek_sayisi > 0 )); then
            find "$YEDEK_DIZINI" -maxdepth 1 -type f -name '*.tar.gz' -printf '%f\t%k KB\n' | sort
        else
            printf '%s\n' 'Henuz yedek bulunmuyor.'
        fi
    } > "$rapor_dosyasi"

    log_yaz "RAPOR_OLUSTURULDU dosya=${rapor_dosyasi}"
    printf '%s\n' "$rapor_dosyasi"
}

cron_alan_kontrol() {
    local alan="$1" en_kucuk="$2" en_buyuk="$3"
    local parca taban adim baslangic bitis sayi
    local -a parcalar=()

    IFS=',' read -r -a parcalar <<< "$alan"
    (( ${#parcalar[@]} > 0 )) || return 1

    for parca in "${parcalar[@]}"; do
        [[ -n "$parca" ]] || return 1
        taban="$parca"
        adim=''

        if [[ "$parca" == */* ]]; then
            [[ "$parca" != */*/* ]] || return 1
            taban="${parca%%/*}"
            adim="${parca#*/}"
            [[ "$adim" =~ ^[0-9]+$ ]] || return 1
            (( 10#$adim > 0 )) || return 1
        fi

        if [[ "$taban" == '*' ]]; then
            continue
        elif [[ "$taban" =~ ^([0-9]+)-([0-9]+)$ ]]; then
            baslangic=$((10#${BASH_REMATCH[1]}))
            bitis=$((10#${BASH_REMATCH[2]}))
            (( baslangic >= en_kucuk && bitis <= en_buyuk && baslangic <= bitis )) || return 1
        elif [[ "$taban" =~ ^[0-9]+$ ]]; then
            sayi=$((10#$taban))
            (( sayi >= en_kucuk && sayi <= en_buyuk )) || return 1
        else
            return 1
        fi
    done
}

cron_takvimi_kontrol() {
    local -a alanlar=()
    IFS=$' \t\n' read -r -a alanlar <<< "$CRON_TAKVIMI"
    (( ${#alanlar[@]} == 5 )) || return 1

    cron_alan_kontrol "${alanlar[0]}" 0 59 &&
        cron_alan_kontrol "${alanlar[1]}" 0 23 &&
        cron_alan_kontrol "${alanlar[2]}" 1 31 &&
        cron_alan_kontrol "${alanlar[3]}" 1 12 &&
        cron_alan_kontrol "${alanlar[4]}" 0 7
}

crontab_oku() {
    local cikti_dosyasi hata_dosyasi durum hata_detay

    if ! cikti_dosyasi="$(mktemp)"; then
        hata_yaz 'Mevcut crontab icin gecici cikti dosyasi olusturulamadi.'
        return 1
    fi
    if ! hata_dosyasi="$(mktemp)"; then
        rm -f -- "$cikti_dosyasi"
        hata_yaz 'Crontab hata kaydi icin gecici dosya olusturulamadi.'
        return 1
    fi

    if crontab -l > "$cikti_dosyasi" 2> "$hata_dosyasi"; then
        cat -- "$cikti_dosyasi"
    else
        durum=$?
        # Yeni kullanicilarda henuz crontab bulunmamasi normaldir. Ancak
        # izin veya servis hatalarinda bos liste varsayip mevcut gorevleri
        # yanlislikla ezmemek icin diger hatalari reddediyoruz.
        if [[ -s "$cikti_dosyasi" ]] || {
            [[ -s "$hata_dosyasi" ]] &&
            ! grep -qiE 'no crontab|crontab.*(yok|bulunamadi|bulunamıyor)' "$hata_dosyasi"
        }; then
            hata_yaz "Mevcut crontab okunamadi (cikis kodu ${durum}). Var olan gorevler korunmak icin islem durduruldu."
            if [[ -s "$hata_dosyasi" ]]; then
                hata_detay="$(sed -n '1,3p' "$hata_dosyasi")"
                log_yaz "CRONTAB_OKUMA_HATASI ${hata_detay}"
            fi
            rm -f -- "$cikti_dosyasi" "$hata_dosyasi"
            return 1
        fi
    fi

    rm -f -- "$cikti_dosyasi" "$hata_dosyasi"
}

cron_ekle() {
    local mevcut gecici betik_korumali yeni_satir
    if ! command -v crontab >/dev/null 2>&1; then
        hata_yaz 'crontab komutu bulunamadi. Pardus uzerinde cron paketini kurun: sudo apt install cron'
        return 1
    fi
    if ! cron_takvimi_kontrol; then
        hata_yaz "Cron zamanlamasi hatali veya alan araliklarinin disinda: ${CRON_TAKVIMI}"
        return 2
    fi
    if ! mevcut="$(crontab_oku)"; then
        return 1
    fi
    if grep -Fq '# PARDUS_BACKUP_MANAGER_REPORT' <<< "$mevcut"; then
        bilgi_yaz 'Cron gorevi zaten eklenmis.'
        return 0
    fi
    printf -v betik_korumali '%q' "$BETIK_YOLU"
    yeni_satir="${CRON_TAKVIMI} ${betik_korumali} --rapor >/dev/null 2>&1 # PARDUS_BACKUP_MANAGER_REPORT"
    gecici="$(mktemp)"
    { [[ -z "$mevcut" ]] || printf '%s\n' "$mevcut"; printf '%s\n' "$yeni_satir"; } > "$gecici"
    if crontab "$gecici"; then
        rm -f -- "$gecici"
        bilgi_yaz "Cron gorevi eklendi: ${CRON_TAKVIMI}"
        log_yaz "CRON_EKLENDI takvim=${CRON_TAKVIMI}"
    else
        rm -f -- "$gecici"
        hata_yaz "Cron gorevi crontab komutuna eklenemedi."
        return 1
    fi
}

cron_sil() {
    local mevcut gecici
    if ! command -v crontab >/dev/null 2>&1; then
        hata_yaz 'crontab komutu bulunamadi.'
        return 1
    fi
    if ! mevcut="$(crontab_oku)"; then
        return 1
    fi
    if ! grep -Fq '# PARDUS_BACKUP_MANAGER_REPORT' <<< "$mevcut"; then
        bilgi_yaz 'Silinecek uygulama cron gorevi bulunamadi.'
        return 0
    fi
    gecici="$(mktemp)"
    grep -v -F '# PARDUS_BACKUP_MANAGER_REPORT' <<< "$mevcut" > "$gecici" || true
    if crontab "$gecici"; then
        rm -f -- "$gecici"
        bilgi_yaz 'Uygulamaya ait cron gorevi kaldirildi.'
        log_yaz 'CRON_KALDIRILDI'
    else
        rm -f -- "$gecici"
        hata_yaz 'Cron gorevi kaldirilamadi.'
        return 1
    fi
}

yardim_goster() {
    cat <<'YARDIM'
Pardus Backup Manager - Sistem Yedekleme ve Geri Yukleme Araci

Kullanim:
  ./yedekleme.sh --gui                         Grafik arayuzu ac
  ./yedekleme.sh --tui                         Terminal arayuzunu ac
  ./yedekleme.sh --cli --rapor                 Acik CLI kipiyle rapor olustur
  ./yedekleme.sh --yedek-al DIZIN              Dizin yedegi olustur
  ./yedekleme.sh --listele                     Yedekleri listele
  ./yedekleme.sh --icerik YEDEK.tar.gz         Yedek icerigini goster
  ./yedekleme.sh --geri-yukle YEDEK HEDEF      Yedegi hedefe geri yukle
  ./yedekleme.sh --temizle GUN --force         Eski yedekleri onayla ve sil
  ./yedekleme.sh --rapor                       Sistem raporu olustur
  ./yedekleme.sh --cron-ekle                   Rapor gorevini cron'a ekle
  ./yedekleme.sh --cron-sil                    Rapor gorevini cron'dan kaldir
  ./yedekleme.sh --yardim                      Bu ekrani goster

Ornekler:
  ./yedekleme.sh --yedek-al "$HOME/Belgeler"
  ./yedekleme.sh --geri-yukle "$HOME/PardusYedekleri/Belgeler_20261208_120000.tar.gz" "$HOME/GeriYuklenenler"
  ./yedekleme.sh --temizle 30 --force

Not: Geri yukleme mevcut dosyalarin uzerine yazmaz. Hedefte ayni ana dizin varsa islem durdurulur.
YARDIM
}

arayuz_cikis_mi() {
    local metin="${1:-}" sonuc="${2:-0}"
    if [[ "$sonuc" -eq 0 ]]; then bilgi_yaz "$metin"; else hata_yaz "$metin"; fi
}

gui_yazi_goster() {
    local baslik="$1" metin="$2" gecici
    gecici="$(mktemp)"
    printf '%s\n' "$metin" > "$gecici"
    zenity --text-info --title="$baslik" --filename="$gecici" --width=760 --height=520 2>/dev/null || true
    rm -f -- "$gecici"
}

gui_arsiv_sec() {
    local arsivler=() arsivler_gosterilecek=() arsiv
    arsivleri_getir arsivler
    if (( ${#arsivler[@]} == 0 )); then
        zenity --info --title="$UYGULAMA_ADI" --text='Henüz yedek bulunmuyor.' 2>/dev/null || true
        return 1
    fi
    for arsiv in "${arsivler[@]}"; do arsivler_gosterilecek+=("$arsiv"); done
    zenity --list --title='Yedek sec' --column='Yedek dosyasi' --print-column=1 --width=850 --height=450 "${arsivler_gosterilecek[@]}" 2>/dev/null
}

gui_aksiyon_sonucu() {
    local baslik="$1" cikti="$2" durum="$3"
    if [[ "$durum" -eq 0 ]]; then gui_yazi_goster "$baslik" "$cikti"; else zenity --error --title="$baslik" --text="$cikti" 2>/dev/null || true; fi
}

gui_baslat() {
    command -v zenity >/dev/null 2>&1 || { hata_yaz 'Zenity bulunamadi. Kurulum: sudo apt install zenity'; return 1; }
    while true; do
        local secim cikti durum kaynak arsiv hedef gun rapor
        secim="$(zenity --list --title="$UYGULAMA_ADI" --text='Yapmak istediginiz islemi secin.' --column='Islem' \
            'Yedek olustur' 'Yedekleri listele' 'Yedek icerigini goruntule' 'Geri yukle' \
            'Eski yedekleri temizle' 'Sistem raporu olustur' 'Cron gorevi ekle' 'Cron gorevini kaldir' 'Cikis' \
            --width=480 --height=470 2>/dev/null)" || break
        case "$secim" in
            'Yedek olustur')
                kaynak="$(zenity --file-selection --directory --title='Yedeklenecek klasoru secin' 2>/dev/null)" || continue
                if cikti="$(yedek_al "$kaynak" 2>&1)"; then durum=0; else durum=$?; fi; gui_aksiyon_sonucu 'Yedekleme sonucu' "$cikti" "$durum" ;;
            'Yedekleri listele')
                if cikti="$(yedekleri_listele 2>&1)"; then durum=0; else durum=$?; fi; gui_yazi_goster 'Yedek listesi' "$cikti" ;;
            'Yedek icerigini goruntule')
                arsiv="$(gui_arsiv_sec)" || continue
                if cikti="$(arsiv_icerigini_goster "$arsiv" 2>&1)"; then durum=0; else durum=$?; fi; gui_aksiyon_sonucu 'Yedek icerigi' "$cikti" "$durum" ;;
            'Geri yukle')
                arsiv="$(gui_arsiv_sec)" || continue
                hedef="$(zenity --file-selection --directory --title='Geri yukleme hedefini secin' 2>/dev/null)" || continue
                if zenity --question --title='Geri yukleme onayi' --text="$(basename -- "$arsiv") yedegi ${hedef} konumuna acilsin mi? Mevcut dosyalarin uzerine yazilmaz." 2>/dev/null; then
                    if cikti="$(geri_yukle "$arsiv" "$hedef" 2>&1)"; then durum=0; else durum=$?; fi; gui_aksiyon_sonucu 'Geri yukleme sonucu' "$cikti" "$durum"
                fi ;;
            'Eski yedekleri temizle')
                gun="$(zenity --entry --title='Saklama suresi' --text='Kac gunden eski yedekler silinsin?' --entry-text="$SAKLAMA_GUNU" 2>/dev/null)" || continue
                if zenity --question --title='Silme onayi' --text="${gun} gunden eski yedekler ve SHA-256 dosyalari silinecek. Devam edilsin mi?" 2>/dev/null; then
                    if cikti="$(eski_yedekleri_temizle "$gun" evet 2>&1)"; then durum=0; else durum=$?; fi; gui_aksiyon_sonucu 'Temizlik sonucu' "$cikti" "$durum"
                fi ;;
            'Sistem raporu olustur')
                if rapor="$(rapor_olustur 2>&1)"; then durum=0; else durum=$?; fi
                if [[ "$durum" -eq 0 && -f "$rapor" ]]; then cikti="$(cat -- "$rapor")"; gui_yazi_goster 'Sistem raporu' "$cikti"; else gui_aksiyon_sonucu 'Rapor sonucu' "$rapor" "$durum"; fi ;;
            'Cron gorevi ekle')
                if zenity --question --title='Cron gorevi' --text="Rapor gorevi su zamanlamayla eklensin mi?\n${CRON_TAKVIMI}" 2>/dev/null; then
                    if cikti="$(cron_ekle 2>&1)"; then durum=0; else durum=$?; fi; gui_aksiyon_sonucu 'Cron sonucu' "$cikti" "$durum"
                fi ;;
            'Cron gorevini kaldir')
                if zenity --question --title='Cron gorevi' --text='Bu uygulamaya ait zamanlanmis rapor gorevi kaldirilsin mi?' 2>/dev/null; then
                    if cikti="$(cron_sil 2>&1)"; then durum=0; else durum=$?; fi; gui_aksiyon_sonucu 'Cron sonucu' "$cikti" "$durum"
                fi ;;
            'Cikis') break ;;
        esac
    done
}

tui_yazi_goster() {
    local baslik="$1" metin="$2" gecici
    gecici="$(mktemp)"
    printf '%s\n' "$metin" > "$gecici"
    whiptail --title="$baslik" --textbox "$gecici" 22 82 2>/dev/null || true
    rm -f -- "$gecici"
}

tui_arsiv_sec() {
    local arsivler=() secenekler=() arsiv
    arsivleri_getir arsivler
    if (( ${#arsivler[@]} == 0 )); then
        whiptail --title="$UYGULAMA_ADI" --msgbox 'Henuz yedek bulunmuyor.' 8 52
        return 1
    fi
    for arsiv in "${arsivler[@]}"; do secenekler+=("$arsiv" "$(basename -- "$arsiv")"); done
    whiptail --title='Yedek sec' --menu 'Islem yapilacak yedegi secin:' 20 90 10 "${secenekler[@]}" 3>&1 1>&2 2>&3
}

tui_baslat() {
    command -v whiptail >/dev/null 2>&1 || { hata_yaz 'whiptail bulunamadi. Kurulum: sudo apt install whiptail'; return 1; }
    while true; do
        local secim kaynak arsiv hedef gun cikti durum rapor
        secim="$(whiptail --title="$UYGULAMA_ADI" --menu 'Yapmak istediginiz islemi secin:' 22 76 12 \
            '1' 'Yedek olustur' '2' 'Yedekleri listele' '3' 'Yedek icerigini goruntule' \
            '4' 'Geri yukle' '5' 'Eski yedekleri temizle' '6' 'Sistem raporu olustur' \
            '7' 'Cron gorevi ekle' '8' 'Cron gorevini kaldir' '9' 'Cikis' 3>&1 1>&2 2>&3)" || break
        case "$secim" in
            1)
                kaynak="$(whiptail --inputbox 'Yedeklenecek klasorun tam yolunu girin:' 10 72 "$HOME" 3>&1 1>&2 2>&3)" || continue
                if cikti="$(yedek_al "$kaynak" 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Yedekleme sonucu' "$cikti" ;;
            2) if cikti="$(yedekleri_listele 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Yedek listesi' "$cikti" ;;
            3)
                arsiv="$(tui_arsiv_sec)" || continue
                if cikti="$(arsiv_icerigini_goster "$arsiv" 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Yedek icerigi' "$cikti" ;;
            4)
                arsiv="$(tui_arsiv_sec)" || continue
                hedef="$(whiptail --inputbox 'Geri yukleme hedef dizinini girin:' 10 72 "$HOME/GeriYuklenenler" 3>&1 1>&2 2>&3)" || continue
                if whiptail --yesno 'Yedek belirtilen konuma geri yuklensin mi? Mevcut dosyalarin uzerine yazilmaz.' 10 72; then
                    if cikti="$(geri_yukle "$arsiv" "$hedef" 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Geri yukleme sonucu' "$cikti"
                fi ;;
            5)
                gun="$(whiptail --inputbox 'Kac gunden eski yedekler silinsin?' 10 64 "$SAKLAMA_GUNU" 3>&1 1>&2 2>&3)" || continue
                if whiptail --yesno "${gun} gunden eski yedekler silinecek. Devam edilsin mi?" 10 70; then
                    if cikti="$(eski_yedekleri_temizle "$gun" evet 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Temizlik sonucu' "$cikti"
                fi ;;
            6)
                if rapor="$(rapor_olustur 2>&1)"; then durum=0; else durum=$?; fi
                if [[ "$durum" -eq 0 && -f "$rapor" ]]; then cikti="$(cat -- "$rapor")"; tui_yazi_goster 'Sistem raporu' "$cikti"; else tui_yazi_goster 'Rapor sonucu' "$rapor"; fi ;;
            7)
                if whiptail --yesno "Rapor gorevi ${CRON_TAKVIMI} zamanlamasiyla eklensin mi?" 10 72; then
                    if cikti="$(cron_ekle 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Cron sonucu' "$cikti"
                fi ;;
            8)
                if whiptail --yesno 'Uygulamaya ait cron gorevi kaldirilsin mi?' 10 72; then
                    if cikti="$(cron_sil 2>&1)"; then durum=0; else durum=$?; fi; tui_yazi_goster 'Cron sonucu' "$cikti"
                fi ;;
            9) break ;;
        esac
    done
}

parametre_sayisi_kontrol() {
    local komut="$1" beklenen="$2" alinan="$3"
    if (( alinan != beklenen )); then
        hata_yaz "${komut} komutu ${beklenen} parametre bekliyor; ${alinan} parametre alindi. Ayrintilar icin --yardim kullanin."
        return 2
    fi
}

cli_temizle() {
    local gun="${1:-$SAKLAMA_GUNU}" onay="${2:-}"
    if [[ "$onay" != '--force' ]]; then
        hata_yaz 'CLI uzerinden silme icin --force parametresi zorunludur. Ornek: --temizle 30 --force'
        return 2
    fi
    printf 'UYARI: %s gunden eski yedekler kalici olarak silinecek.\n' "$gun" >&2
    eski_yedekleri_temizle "$gun" evet
}

ana_islev() {
    local secim="${1:---yardim}" acik_cli='hayir'
    if (( $# > 0 )); then shift; fi
    if [[ "$secim" == "--cli" ]]; then
        acik_cli='evet'
        if (( $# == 0 )); then hata_yaz "--cli sonrasinda bir islem parametresi belirtin."; yardim_goster; return 2; fi
        secim="$1"
        shift
    fi

    case "$secim" in
        --yardim|-h|--help|--surum|-v)
            ;;
        *)
            ayar_kontrol || return $?
            ;;
    esac

    if [[ "$acik_cli" == 'evet' && ( "$secim" == '--gui' || "$secim" == '--tui' ) ]]; then
        hata_yaz '--cli kipi pencere acmaz. --gui veya --tui parametrelerini ayri kullanin.'
        return 2
    fi

    case "$secim" in
        --yardim|-h|--help)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            yardim_goster
            ;;
        --gui)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            bagimlilik_kontrol && gui_baslat
            ;;
        --tui)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            bagimlilik_kontrol && tui_baslat
            ;;
        --yedek-al)
            parametre_sayisi_kontrol "$secim" 1 "$#" || return $?
            bagimlilik_kontrol && yedek_al "$1"
            ;;
        --listele)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            bagimlilik_kontrol && dizinleri_hazirla && yedekleri_listele
            ;;
        --icerik)
            parametre_sayisi_kontrol "$secim" 1 "$#" || return $?
            bagimlilik_kontrol && arsiv_icerigini_goster "$1"
            ;;
        --geri-yukle)
            parametre_sayisi_kontrol "$secim" 2 "$#" || return $?
            bagimlilik_kontrol && geri_yukle "$1" "$2"
            ;;
        --temizle)
            parametre_sayisi_kontrol "$secim" 2 "$#" || return $?
            bagimlilik_kontrol && cli_temizle "$1" "$2"
            ;;
        --rapor)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            bagimlilik_kontrol && rapor_olustur
            ;;
        --cron-ekle)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            cron_ekle
            ;;
        --cron-sil)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            cron_sil
            ;;
        --surum|-v)
            parametre_sayisi_kontrol "$secim" 0 "$#" || return $?
            printf '%s\n' 'Pardus Backup Manager 1.0.0'
            ;;
        *)
            hata_yaz "Bilinmeyen parametre: ${secim}"
            yardim_goster
            return 2
            ;;
    esac
}

ana_islev "$@"
