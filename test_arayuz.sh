#!/usr/bin/env bash
# GUI ve TUI ana menulerinin gercek bir secim yapip cikabilmesini kontrol eder.
# Gercek masaustu pencereleri acilmaz; Zenity ve whiptail icin sahte komutlar kullanilir.
set -Eeuo pipefail

BETIK_DIZINI="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
UYGULAMA="${BETIK_DIZINI}/yedekleme.sh"
TEST_DIZINI="$(mktemp -d)"
trap 'rm -rf -- "$TEST_DIZINI"' EXIT

SAHTE_BIN="${TEST_DIZINI}/sahte-komutlar"
mkdir -p -- "$SAHTE_BIN"

cat > "${SAHTE_BIN}/zenity" <<'SAHTE_ZENITY'
#!/usr/bin/env bash
set -euo pipefail

komut="${1:-}"
case "$komut" in
    --list)
        sayac=0
        [[ -f "$PBM_ZENITY_SAYAC" ]] && read -r sayac < "$PBM_ZENITY_SAYAC"
        sayac=$((sayac + 1))
        printf '%s\n' "$sayac" > "$PBM_ZENITY_SAYAC"
        if (( sayac == 1 )); then
            # Ana menude "Yedekleri listele" secilmis gibi davran.
            printf '%s\n' 'Yedekleri listele'
        else
            printf '%s\n' 'Cikis'
        fi
        ;;
    --text-info)
        for arg in "$@"; do
            case "$arg" in
                --filename=*)
                    dosya="${arg#--filename=}"
                    [[ -f "$dosya" ]] && cat -- "$dosya" >> "$PBM_UI_CIKTI"
                    ;;
            esac
        done
        ;;
    --info|--error|--question|--entry|--file-selection)
        # Bu testte bu pencereler acilmiyor. Komutun taninmasi yeterli.
        ;;
    *)
        printf 'Beklenmeyen sahte Zenity komutu: %s\n' "$komut" >&2
        exit 2
        ;;
esac
SAHTE_ZENITY

cat > "${SAHTE_BIN}/whiptail" <<'SAHTE_WHIPTAIL'
#!/usr/bin/env bash
set -euo pipefail

komut=''
onceki=''
for arg in "$@"; do
    if [[ "$arg" == '--menu' || "$arg" == '--textbox' || "$arg" == '--msgbox' ]]; then
        komut="$arg"
        break
    fi
done

case "$komut" in
    --menu)
        sayac=0
        [[ -f "$PBM_WHIPTAIL_SAYAC" ]] && read -r sayac < "$PBM_WHIPTAIL_SAYAC"
        sayac=$((sayac + 1))
        printf '%s\n' "$sayac" > "$PBM_WHIPTAIL_SAYAC"
        if (( sayac == 1 )); then
            # Ana menude 2: "Yedekleri listele" secilmis gibi davran.
            printf '%s\n' '2' >&2
        else
            printf '%s\n' '9' >&2
        fi
        ;;
    --textbox)
        dosya=''
        bekle=0
        for arg in "$@"; do
            if (( bekle )); then dosya="$arg"; break; fi
            [[ "$arg" == '--textbox' ]] && bekle=1
        done
        [[ -n "$dosya" && -f "$dosya" ]] && cat -- "$dosya" >> "$PBM_UI_CIKTI"
        ;;
    --msgbox)
        ;;
    *)
        printf 'Beklenmeyen sahte whiptail komutu: %s\n' "$komut" >&2
        exit 2
        ;;
esac
SAHTE_WHIPTAIL

chmod +x "${SAHTE_BIN}/zenity" "${SAHTE_BIN}/whiptail"

export PBM_CONFIG="${TEST_DIZINI}/ayarlar.conf"
export PBM_UI_CIKTI="${TEST_DIZINI}/arayuz_cikti.txt"
export PBM_ZENITY_SAYAC="${TEST_DIZINI}/zenity_sayac"
export PBM_WHIPTAIL_SAYAC="${TEST_DIZINI}/whiptail_sayac"
cat > "$PBM_CONFIG" <<AYAR
YEDEK_DIZINI="${TEST_DIZINI}/yedekler"
RAPOR_DIZINI="${TEST_DIZINI}/raporlar"
LOG_DOSYASI="${TEST_DIZINI}/loglar/uygulama.log"
SAKLAMA_GUNU=30
CRON_TAKVIMI="0 9 * * *"
AYAR

export PATH="${SAHTE_BIN}:${PATH}"

bash -n "$UYGULAMA"
"$UYGULAMA" --gui >/dev/null 2>&1
grep -Fq 'Henuz olusturulmus bir yedek bulunmuyor.' "$PBM_UI_CIKTI" || {
    printf 'BASARISIZ: GUI menusu yedek listeleme secimini isleyemedi.\n' >&2
    exit 1
}
printf 'GECTI: GUI menusu yedek listeleme secimini isledi ve cikti penceresini gosterdi.\n'

: > "$PBM_UI_CIKTI"
"$UYGULAMA" --tui >/dev/null 2>&1
grep -Fq 'Henuz olusturulmus bir yedek bulunmuyor.' "$PBM_UI_CIKTI" || {
    printf 'BASARISIZ: TUI menusu yedek listeleme secimini isleyemedi.\n' >&2
    exit 1
}
printf 'GECTI: TUI menusu yedek listeleme secimini isledi ve sonuc ekranini gosterdi.\n'

printf '\nBASARILI: GUI ve TUI menulerinin secim, sonuc gosterme ve cikis akislari gecti.\n'
